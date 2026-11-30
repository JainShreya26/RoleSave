// Runs the converter image the way the worker does, with no network and a
// read-only file system, then checks its output, both as a one-page container
// and as the Docker Compose sidecar. Build the image first with
// `pnpm mhtml:image:build`.
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import fs from "node:fs/promises";
import os from "node:os";
import path from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { UNREADABLE_PAGE_EXIT_CODE } from "../src/convert.mjs";

const executeFile = promisify(execFile);
const converterRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const engine = process.env.MHTML_CONTAINER_ENGINE ?? "docker";
const image = process.env.MHTML_CONVERTER_IMAGE ?? "rolesave-mhtml-converter:local";
const user = typeof process.getuid === "function" && typeof process.getgid === "function"
  ? `${process.getuid()}:${process.getgid()}`
  : "1000:1000";

async function convertInContainer(directory) {
  return executeFile(engine, [
    "run", "--rm", "--network=none", "--read-only", "--cap-drop=ALL",
    "--security-opt=no-new-privileges", "--pids-limit=256", "--memory=768m", "--cpus=1",
    "--shm-size=256m", "--tmpfs=/tmp:rw,nosuid,nodev,noexec,size=128m",
    `--user=${user}`, "--env=HOME=/tmp", `--volume=${directory}:/work:rw`, image,
    "--input", "/work/capture.mhtml", "--output", "/work/job-description.pdf", "--metadata", "/work/metadata.json",
  ], { timeout: 120_000 });
}

async function workDirectory(capture) {
  const directory = await fs.mkdtemp(path.join(os.tmpdir(), "rolesave-converter-image-"));
  await fs.writeFile(path.join(directory, "capture.mhtml"), capture);
  await fs.writeFile(path.join(directory, "metadata.json"), JSON.stringify({
    capturedAt: "2026-08-22T14:10:00-04:00",
    company: "Example Labs",
    originalUrl: "https://jobs.example.test/systems-engineer",
    position: "Systems Engineer",
  }));
  return directory;
}

// The Docker Compose setup runs the image as a sidecar on a Unix socket. Kill one
// sidecar so it leaves its socket behind, as `docker compose stop` can, running
// as another user, as an older image might. Then check the next one still
// starts, converts a page, and exits so Docker can replace it.
const sidecarFlags = [
  "--network=none", "--read-only", "--cap-drop=ALL", "--security-opt=no-new-privileges", "--pids-limit=256",
  "--memory=768m", "--shm-size=256m", "--tmpfs=/tmp:rw,nosuid,nodev,noexec,size=128m", "--init",
];
// Runs inside a container on the same volume, because a socket in a volume
// cannot be reached from outside Docker Desktop's virtual machine.
const sidecarClient = `
const http = require("node:http");
const body = require("node:fs").readFileSync(0);
const metadata = Buffer.from(JSON.stringify({ company: "Example Labs", position: "Systems Engineer" })).toString("base64url");
function send(attempt) {
  const request = http.request({ socketPath: "/run/rolesave-converter/converter.sock", path: "/convert", method: "POST",
    headers: { "Content-Length": body.length, "X-RoleSave-Metadata": metadata } }, (response) => {
    const chunks = [];
    response.on("data", (chunk) => chunks.push(chunk));
    response.on("end", () => process.stdout.write(response.statusCode + " " + Buffer.concat(chunks).subarray(0, 5).toString()));
  });
  request.on("error", () => attempt < 60 ? setTimeout(() => send(attempt + 1), 500) : process.exit(2));
  request.end(body);
}
send(0);`;

async function verifySidecar(fixture) {
  const name = `rolesave-verify-sidecar-${process.pid}`;
  const volume = `${name}-socket`;
  const start = (container, user = []) => executeFile(engine, [
    "run", "-d", "--name", container, ...sidecarFlags, ...user, `--volume=${volume}:/run/rolesave-converter`,
    "--entrypoint", "node", image, "/workspace/apps/converter/src/server.mjs",
  ]);
  try {
    await start(`${name}-1`, ["--user=1001:1001", "--env=HOME=/tmp"]);
    for (let attempt = 0; attempt < 60; attempt += 1) {
      const probe = await executeFile(engine, ["exec", `${name}-1`, "test", "-S", "/run/rolesave-converter/converter.sock"]).then(() => true, () => false);
      if (probe) break;
      await new Promise((resolve) => setTimeout(resolve, 500));
    }
    await executeFile(engine, ["kill", `${name}-1`]);
    await start(`${name}-2`);

    const client = executeFile(engine, [
      "run", "--rm", "-i", "--network=none", `--volume=${volume}:/run/rolesave-converter`,
      "--entrypoint", "node", image, "-e", sidecarClient,
    ], { timeout: 120_000 });
    client.child.stdin.end(fixture);
    const { stdout } = await client;
    assert.equal(stdout, "200 %PDF-", "the sidecar must answer with a PDF");
    const { stdout: exitCode } = await executeFile(engine, ["wait", `${name}-2`], { timeout: 60_000 });
    assert.equal(exitCode.trim(), "0", "the sidecar must exit after one page, so Docker restarts it fresh");
    console.log(`Verified ${image} works as a sidecar, even after one left its socket behind`);
  } finally {
    await executeFile(engine, ["rm", "-f", `${name}-1`, `${name}-2`]).catch(() => {});
    await executeFile(engine, ["volume", "rm", "-f", volume]).catch(() => {});
  }
}

const fixture = await fs.readFile(path.join(converterRoot, "fixtures", "static-job.mhtml"));
const page = await workDirectory(fixture);
const blank = await workDirectory("this is not a job page");
try {
  await convertInContainer(page);
  const pdf = await fs.readFile(path.join(page, "job-description.pdf"));
  assert.equal(pdf.subarray(0, 5).toString(), "%PDF-", "output must be a PDF");
  assert.ok(pdf.byteLength > 10_000, "output PDF should contain rendered page content");
  console.log(`Verified ${image} converts the fixture (${Math.ceil(pdf.byteLength / 1024)} KB)`);

  await assert.rejects(convertInContainer(blank), (error) => error.code === UNREADABLE_PAGE_EXIT_CODE,
    `a page with no readable text must exit with code ${UNREADABLE_PAGE_EXIT_CODE}`);
  console.log(`Verified ${image} refuses a page with no readable text`);

  await verifySidecar(fixture);
} finally {
  await Promise.all([page, blank].map((directory) => fs.rm(directory, { force: true, recursive: true })));
}
