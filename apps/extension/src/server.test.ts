import assert from "node:assert/strict";
import test from "node:test";
import { fetchServerConfig, normalizeServerAddress, originPatterns, parseServerConfig, ServerAddressError } from "./server.ts";

const reply = {
  app: "rolesave",
  configVersion: 1,
  siteUrl: "https://rolesave.example.com",
  supabasePublishableKey: "public-key",
  supabaseUrl: "https://rolesave.example.com",
};

test("accepts an address however it is typed", () => {
  assert.equal(normalizeServerAddress("rolesave.example.com"), "https://rolesave.example.com");
  assert.equal(normalizeServerAddress("  https://RoleSave.example.com/dashboard  "), "https://rolesave.example.com");
  assert.equal(normalizeServerAddress("localhost:8080"), "http://localhost:8080");
  assert.equal(normalizeServerAddress("http://127.0.0.1:3100/"), "http://127.0.0.1:3100");
  assert.equal(normalizeServerAddress("192.168.1.20:8080"), "http://192.168.1.20:8080");
});

test("plain HTTP is refused unless the server is on this computer or a private network", () => {
  assert.throws(() => normalizeServerAddress("http://rolesave.example.com"), /https/);
  assert.throws(() => normalizeServerAddress("ftp://rolesave.example.com"), /https/);
  assert.equal(normalizeServerAddress("http://nas.local:8080"), "http://nas.local:8080");
  assert.equal(normalizeServerAddress("http://100.101.102.103"), "http://100.101.102.103");
});

test("an empty or broken address explains what to type", () => {
  assert.throws(() => normalizeServerAddress(" "), /Enter the address/);
  assert.throws(() => normalizeServerAddress("https://user:pass@example.com"), ServerAddressError);
  assert.throws(() => normalizeServerAddress("http://exa mple.com"), /web address/);
});

test("reads the server's settings", () => {
  assert.deepEqual(parseServerConfig({ ...reply, supabaseUrl: "https://db.example.com/" }), {
    siteUrl: "https://rolesave.example.com",
    supabaseKey: "public-key",
    supabaseUrl: "https://db.example.com",
  });
});

test("a page that is not a RoleSave server is not trusted", () => {
  assert.throws(() => parseServerConfig({ ...reply, app: "other" }), /isn't a RoleSave server/);
  assert.throws(() => parseServerConfig("<html>"), /isn't a RoleSave server/);
  assert.throws(() => parseServerConfig({ ...reply, supabasePublishableKey: "" }), /sign-in key/);
  assert.throws(() => parseServerConfig({ ...reply, supabaseUrl: "http://db.example.com" }), /https/);
  assert.throws(() => parseServerConfig({ ...reply, siteUrl: 42 }), /dashboard/);
});

test("asks for each address once", () => {
  assert.deepEqual(originPatterns("https://rolesave.example.com", "https://rolesave.example.com/rest"), ["https://rolesave.example.com/*"]);
  assert.deepEqual(originPatterns("http://127.0.0.1:3100", "http://127.0.0.1:54321"), ["http://127.0.0.1:3100/*", "http://127.0.0.1:54321/*"]);
});

test("fetching explains an unreachable server, a missing endpoint, and a server that is starting", async () => {
  const unreachable = (async () => { throw new TypeError("Failed to fetch"); }) as typeof fetch;
  await assert.rejects(fetchServerConfig("https://rolesave.example.com", unreachable), /couldn't reach https:\/\/rolesave.example.com/);

  const answer = (status: number, body: unknown) => (async () => new Response(JSON.stringify(body), { status })) as typeof fetch;
  await assert.rejects(fetchServerConfig("https://rolesave.example.com", answer(404, {})), /older version/);
  await assert.rejects(fetchServerConfig("https://rolesave.example.com", answer(503, {})), /isn't ready/);

  let requested = "";
  const ok = (async (url: string | URL | Request) => {
    requested = String(url);
    return new Response(JSON.stringify(reply));
  }) as typeof fetch;
  assert.equal((await fetchServerConfig("https://rolesave.example.com", ok)).supabaseKey, "public-key");
  assert.equal(requested, "https://rolesave.example.com/api/extension-config");
});
