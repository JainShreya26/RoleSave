// The converter as a long-running sidecar, for the Docker Compose setup. It has
// no network: the worker reaches it through a Unix socket in a volume the two
// share. It converts one page, then exits, and Docker restarts the container
// from its read-only image. So a page that broke into Chromium cannot stay
// around to read or change the next person's page, just as when the worker
// starts a fresh container for each page.
import fs from "node:fs/promises";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import process from "node:process";
import { convertMhtmlToPdf, UnreadablePageError } from "./convert.mjs";

const socketPath = process.env.MHTML_CONVERTER_SOCKET || "/run/rolesave-converter/converter.sock";
const conversionTimeoutMs = 110_000;
// The temporary-captures bucket accepts up to 25 MB.
const maxPageBytes = 26 * 1024 * 1024;
// Docker resets its restart back-off only for containers that ran at least 10
// seconds. Living that long keeps every restart quick.
const minimumLifetimeMs = 11_000;
const startedAt = Date.now();

function readMetadata(header) {
  try {
    const value = JSON.parse(Buffer.from(String(header ?? ""), "base64url").toString("utf8"));
    const text = (field) => (typeof value?.[field] === "string" ? value[field].slice(0, 2_000) : "");
    return {
      capturedAt: text("capturedAt") || new Date().toISOString(),
      company: text("company"),
      originalUrl: text("originalUrl"),
      position: text("position"),
    };
  } catch {
    return { capturedAt: new Date().toISOString(), company: "", originalUrl: "", position: "" };
  }
}

async function readBody(request) {
  const chunks = [];
  let size = 0;
  for await (const chunk of request) {
    size += chunk.byteLength;
    if (size > maxPageBytes) throw Object.assign(new Error("The page is too large."), { status: 413 });
    chunks.push(chunk);
  }
  return Buffer.concat(chunks);
}

function withTimeout(promise) {
  let timer;
  const timeout = new Promise((_, reject) => {
    timer = setTimeout(() => reject(Object.assign(new Error("Conversion timed out."), { status: 504 })), conversionTimeoutMs);
  });
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

function send(response, status, body, contentType) {
  response.writeHead(status, { "Content-Length": body.byteLength, "Content-Type": contentType });
  response.end(body);
}

async function exitWhenDone() {
  const wait = minimumLifetimeMs - (Date.now() - startedAt);
  if (wait > 0) await new Promise((resolve) => setTimeout(resolve, wait));
  process.exit(0);
}

let busy = false;

const server = http.createServer(async (request, response) => {
  if (request.method !== "POST" || request.url !== "/convert") {
    request.resume();
    send(response, 404, Buffer.from("Not found"), "text/plain");
    return;
  }
  if (busy) {
    request.resume();
    send(response, 503, Buffer.from("Busy"), "text/plain");
    return;
  }
  busy = true;
  // Stop taking new pages. The worker retries until the next container is up.
  server.close();

  const directory = await fs.mkdtemp(path.join(os.tmpdir(), "rolesave-page-"));
  try {
    const page = await readBody(request);
    const input = path.join(directory, "capture.mhtml");
    const output = path.join(directory, "job-description.pdf");
    await fs.writeFile(input, page);
    await withTimeout(convertMhtmlToPdf({ ...readMetadata(request.headers["x-rolesave-metadata"]), input, output }));
    send(response, 200, await fs.readFile(output), "application/pdf");
    console.log(`Converted a page (${Math.ceil(page.byteLength / 1024)} KB)`);
  } catch (error) {
    const status = error instanceof UnreadablePageError ? 422 : error?.status ?? 500;
    console.error(error instanceof Error ? error.message : String(error));
    send(response, status, Buffer.from(JSON.stringify({ status })), "application/json");
  } finally {
    if (!response.writableFinished) {
      await new Promise((resolve) => {
        response.once("finish", resolve);
        response.once("close", resolve);
      });
    }
    await exitWhenDone();
  }
});

// A socket left by the previous container would block listening. That
// container may have run as another user, which is why the socket folder has
// no sticky bit (see the Dockerfile).
await fs.unlink(socketPath).catch((error) => {
  if (error.code !== "ENOENT") throw error;
});
server.listen(socketPath, async () => {
  // The worker runs as a different user in its own container.
  await fs.chmod(socketPath, 0o666);
  console.log(`RoleSave converter is waiting for a page on ${socketPath}`);
});
