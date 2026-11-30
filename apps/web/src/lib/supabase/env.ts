// Supabase settings are read when the server runs, not when it is built, so one
// prebuilt image works on any server. Next.js copies NEXT_PUBLIC_ values into
// the build, so those names are only fallbacks for `pnpm dev`.
//
// A self-hosted server can reach Supabase at an internal address
// (SUPABASE_URL) while browsers and the extension use the public one
// (SUPABASE_PUBLIC_URL). Without SUPABASE_PUBLIC_URL both use the same address.

function firstValue(...values: (string | undefined)[]) {
  return values.find((value) => value && value.trim())?.trim();
}

function serverUrl() {
  return firstValue(process.env.SUPABASE_URL, process.env.NEXT_PUBLIC_SUPABASE_URL);
}

function publicUrl() {
  return firstValue(process.env.SUPABASE_PUBLIC_URL, process.env.NEXT_PUBLIC_SUPABASE_URL, process.env.SUPABASE_URL);
}

function publishableKey() {
  return firstValue(
    process.env.SUPABASE_PUBLISHABLE_KEY,
    process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
  );
}

/** The public origin of the web app, if it is configured. */
export function configuredSiteUrl() {
  return firstValue(process.env.SITE_URL, process.env.NEXT_PUBLIC_SITE_URL)?.replace(/\/$/, "");
}

export interface AuthCookieOptions {
  name: string;
  secure: boolean;
}

/**
 * Supabase names the session cookie after the host it talks to. The server and
 * the browser can use different addresses, so both name it after the public one.
 */
function authCookieOptions(supabasePublicUrl: string): AuthCookieOptions {
  const siteUrl = configuredSiteUrl();
  return {
    name: `sb-${new URL(supabasePublicUrl).hostname.split(".")[0]}-auth-token`,
    // A site served over HTTPS must never send the session over HTTP. A site
    // on plain HTTP, such as http://localhost, could not keep a secure cookie.
    secure: siteUrl ? siteUrl.startsWith("https:") : process.env.NODE_ENV === "production",
  };
}

export function isSupabaseConfigured() {
  return Boolean(serverUrl() && publicUrl() && publishableKey());
}

export interface SupabaseEnvironment {
  cookieOptions: AuthCookieOptions;
  key: string;
  url: string;
}

function missingConfiguration(): never {
  throw new Error(
    "Supabase is not configured. Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY, or NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY for local development.",
  );
}

/** What the web server uses to reach Supabase. */
export function getSupabaseEnvironment(): SupabaseEnvironment {
  const url = serverUrl();
  const key = publishableKey();
  const visibleUrl = publicUrl();
  if (!url || !key || !visibleUrl) missingConfiguration();
  return { cookieOptions: authCookieOptions(visibleUrl), key, url };
}

/** What browsers and the extension use to reach Supabase. The key is public. */
export function getPublicSupabaseEnvironment(): SupabaseEnvironment {
  const url = publicUrl();
  const key = publishableKey();
  if (!url || !key) missingConfiguration();
  return { cookieOptions: authCookieOptions(url), key, url };
}

/** Only for server code that must bypass row-level security. */
export function getSupabaseSecretEnvironment() {
  const url = serverUrl();
  const key = firstValue(process.env.SUPABASE_SECRET_KEY, process.env.SUPABASE_SERVICE_ROLE_KEY);
  if (!url || !key) throw new Error("Server-side Supabase credentials are not configured.");
  return { key, url };
}

/**
 * A signed storage link made on the server names the address the server used.
 * Browsers must get the public address instead.
 */
export function toPublicSupabaseUrl(link: string) {
  const internal = serverUrl()?.replace(/\/$/, "");
  const visible = publicUrl()?.replace(/\/$/, "");
  if (!internal || !visible || internal === visible || !link.startsWith(`${internal}/`)) return link;
  return `${visible}${link.slice(internal.length)}`;
}
