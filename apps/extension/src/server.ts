// Each person runs their own RoleSave server, so the extension asks for its
// address once and reads everything else from the server's
// /api/extension-config. One published extension then works with every server.

/** What the extension remembers about the server it is connected to. */
export interface ServerConfig {
  siteUrl: string;
  supabaseKey: string;
  supabaseUrl: string;
}

export const serverStorageKey = "rolesave.server";
const configPath = "/api/extension-config";

/** Thrown with a message that can be shown as it is. */
export class ServerAddressError extends Error {
  override name = "ServerAddressError";
}

function isLocalOrPrivateHost(hostname: string) {
  const host = hostname.replace(/^\[|\]$/g, "").replace(/\.$/, "").toLowerCase();
  if (host === "localhost" || host.endsWith(".localhost") || host === "::1") return true;
  if (/\.(local|lan|internal|home\.arpa)$/.test(host)) return true;
  const ipv4 = host.match(/^(\d+)\.(\d+)\.(\d+)\.(\d+)$/);
  if (!ipv4) return false;
  const [a, b] = [Number(ipv4[1]), Number(ipv4[2])];
  // Loopback, private networks, and the range Tailscale uses.
  return a === 127 || a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168) || (a === 100 && b >= 64 && b <= 127);
}

/**
 * Plain HTTP would send the password and session over the open internet, so
 * it is only accepted on this computer or a private network.
 */
function checkProtocol(url: URL, what: string) {
  if (url.protocol === "https:") return;
  if (url.protocol === "http:" && isLocalOrPrivateHost(url.hostname)) return;
  if (url.protocol === "http:") {
    throw new ServerAddressError(`${what} must use https:// unless it is on this computer or your own network.`);
  }
  throw new ServerAddressError(`${what} must start with https://.`);
}

/**
 * Turns what someone typed, such as "rolesave.example.com" or
 * "http://localhost:8080/dashboard", into the server's origin.
 */
export function normalizeServerAddress(input: string): string {
  const trimmed = input.trim();
  if (!trimmed) throw new ServerAddressError("Enter the address you open RoleSave at.");
  const withProtocol = /^[a-z][a-z0-9+.-]*:\/\//i.test(trimmed)
    ? trimmed
    : `${isLocalOrPrivateHost(trimmed.split(/[/:]/)[0] ?? "") ? "http" : "https"}://${trimmed}`;
  let url: URL;
  try {
    url = new URL(withProtocol);
  } catch {
    throw new ServerAddressError("That doesn't look like a web address. Try something like rolesave.example.com.");
  }
  if (!url.hostname || url.username || url.password) {
    throw new ServerAddressError("That doesn't look like a web address. Try something like rolesave.example.com.");
  }
  checkProtocol(url, "The server address");
  return url.origin;
}

function originOf(value: unknown, what: string) {
  if (typeof value !== "string") throw new ServerAddressError(`The server didn't say where its ${what} is.`);
  let url: URL;
  try {
    url = new URL(value);
  } catch {
    throw new ServerAddressError(`The server gave an invalid ${what} address.`);
  }
  checkProtocol(url, `The server's ${what} address`);
  return url;
}

/** Checks the server's reply, so a page that isn't RoleSave is never trusted. */
export function parseServerConfig(body: unknown): ServerConfig {
  const reply = (body && typeof body === "object" ? body : {}) as Record<string, unknown>;
  if (reply.app !== "rolesave") {
    throw new ServerAddressError("That address answered, but it isn't a RoleSave server.");
  }
  if (typeof reply.supabasePublishableKey !== "string" || !reply.supabasePublishableKey) {
    throw new ServerAddressError("The server didn't send its sign-in key. Update the server and try again.");
  }
  const site = originOf(reply.siteUrl, "dashboard");
  const supabase = originOf(reply.supabaseUrl, "database");
  return {
    siteUrl: site.origin,
    supabaseKey: reply.supabasePublishableKey,
    supabaseUrl: supabase.href.replace(/\/$/, ""),
  };
}

/** The host permissions the extension needs to reach this server. */
export function originPatterns(...urls: string[]) {
  return [...new Set(urls.map((url) => `${new URL(url).origin}/*`))];
}

export async function fetchServerConfig(origin: string, fetchImpl: typeof fetch = fetch): Promise<ServerConfig> {
  let response: Response;
  try {
    response = await fetchImpl(`${origin}${configPath}`, {
      cache: "no-store",
      credentials: "omit",
      signal: AbortSignal.timeout(15_000),
    });
  } catch {
    throw new ServerAddressError(`RoleSave couldn't reach ${origin}. Check the address and that the server is running.`);
  }
  if (response.status === 404) {
    throw new ServerAddressError("That address answered, but it isn't a RoleSave server, or it runs an older version.");
  }
  if (!response.ok) {
    throw new ServerAddressError(`The server at ${origin} isn't ready (error ${response.status}). Try again in a minute.`);
  }
  let body: unknown;
  try {
    body = await response.json();
  } catch {
    throw new ServerAddressError("That address answered, but it isn't a RoleSave server.");
  }
  return parseServerConfig(body);
}

export function isServerConfig(value: unknown): value is ServerConfig {
  const config = value as Partial<ServerConfig> | null;
  return Boolean(config)
    && typeof config?.siteUrl === "string"
    && typeof config.supabaseKey === "string"
    && typeof config.supabaseUrl === "string";
}

export async function readServerConfig(): Promise<ServerConfig | null> {
  const stored = (await chrome.storage.local.get(serverStorageKey))[serverStorageKey] as unknown;
  return isServerConfig(stored) ? stored : null;
}

export async function saveServerConfig(config: ServerConfig) {
  await chrome.storage.local.set({ [serverStorageKey]: config });
}

/** Forgets the server and gives back the access Chrome granted to it. */
export async function forgetServerConfig(config: ServerConfig | null) {
  await chrome.storage.local.remove(serverStorageKey);
  if (!config) return;
  const granted = (await chrome.permissions.getAll()).origins ?? [];
  const origins = originPatterns(config.siteUrl, config.supabaseUrl).filter((origin) => granted.includes(origin));
  // Development builds list localhost as required, and Chrome refuses to
  // remove a required permission.
  await chrome.permissions.remove({ origins }).catch(() => false);
}
