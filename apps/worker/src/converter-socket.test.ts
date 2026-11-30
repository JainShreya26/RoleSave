import assert from "node:assert/strict";
import fs from "node:fs/promises";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import test from "node:test";
import { convertWithSidecar } from "./converter-socket";
import { describeCaptureFailure } from "./index";

const metadata = {
  capturedAt: "2026-08-23T14:00:00-04:00",
  company: "Example",
  originalUrl: "https://jobs.example.test/engineer",
  position: "Engineer",
};
const fastRetry = { connectTimeoutMs: 1_500, retryDelayMs: 20, timeoutMs: 2_000 };

async function socketPath() {
  const directory = await fs.mkdtemp(path.join(os.tmpdir(), "rolesave-sidecar-"));
  return path.join(directory, "converter.sock");
}

function listen(socket: string, handle: http.RequestListener) {
  const server = http.createServer(handle);
  return new Promise<http.Server>((resolve) => server.listen(socket, () => resolve(server)));
}

function reply(status: number, body: string | Buffer = ""): http.RequestListener {
  return (request, response) => {
    request.resume();
    request.on("end", () => {
      response.writeHead(status);
      response.end(body);
    });
  };
}

test("sends the page and its header details, and returns the PDF", async () => {
  const socket = await socketPath();
  let received: { body: string; metadata: unknown } | undefined;
  const server = await listen(socket, (request, response) => {
    const chunks: Buffer[] = [];
    request.on("data", (chunk: Buffer) => chunks.push(chunk));
    request.on("end", () => {
      received = {
        body: Buffer.concat(chunks).toString(),
        metadata: JSON.parse(Buffer.from(String(request.headers["x-rolesave-metadata"]), "base64url").toString()),
      };
      response.end("%PDF-1.7 example");
    });
  });
  try {
    const pdf = await convertWithSidecar(socket, Buffer.from("MIME-Version: 1.0"), metadata, fastRetry);
    assert.equal(pdf.toString(), "%PDF-1.7 example");
    assert.deepEqual(received, { body: "MIME-Version: 1.0", metadata });
  } finally {
    server.close();
  }
});

test("waits for a converter that is restarting between pages", async () => {
  const socket = await socketPath();
  let server: http.Server | undefined;
  const started = setTimeout(async () => {
    server = await listen(socket, reply(200, "%PDF-1.7 late"));
  }, 200);
  try {
    const pdf = await convertWithSidecar(socket, Buffer.from("page"), metadata, fastRetry);
    assert.equal(pdf.toString(), "%PDF-1.7 late");
  } finally {
    clearTimeout(started);
    server?.close();
  }
});

test("a page with no readable text fails at once with the plain message", async () => {
  const socket = await socketPath();
  const server = await listen(socket, reply(422));
  try {
    const error = await convertWithSidecar(socket, Buffer.from("page"), metadata, fastRetry).catch((caught: unknown) => caught);
    assert.deepEqual(describeCaptureFailure(error).retryable, false);
    assert.match(describeCaptureFailure(error).message, /no readable text/);
  } finally {
    server.close();
  }
});

test("a slow or missing converter is reported as a failure that can be retried", async () => {
  const slowSocket = await socketPath();
  const server = await listen(slowSocket, reply(504));
  try {
    const slow = await convertWithSidecar(slowSocket, Buffer.from("page"), metadata, fastRetry).catch((caught: unknown) => caught);
    assert.deepEqual(describeCaptureFailure(slow), { message: "Making the PDF took too long.", retryable: true });
  } finally {
    server.close();
  }

  const missing = await convertWithSidecar(await socketPath(), Buffer.from("page"), metadata, { ...fastRetry, connectTimeoutMs: 100 })
    .catch((caught: unknown) => caught);
  assert.deepEqual(describeCaptureFailure(missing), { message: "The PDF converter is not available right now.", retryable: true });
});

test("a reply that is not a PDF is refused", async () => {
  const socket = await socketPath();
  const server = await listen(socket, reply(200, "<html>not a pdf</html>"));
  try {
    await assert.rejects(convertWithSidecar(socket, Buffer.from("page"), metadata, fastRetry), /HTTP 200/);
  } finally {
    server.close();
  }
});
