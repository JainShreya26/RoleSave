import "server-only";

import { headers } from "next/headers";
import { configuredSiteUrl } from "./supabase/env";

/**
 * The public origin of the web app. Prefers SITE_URL (or NEXT_PUBLIC_SITE_URL), then the
 * forwarded or Host header, so redirects and email links stay on the host the
 * user actually visited (not an internal hostname behind a proxy).
 */
export async function siteOrigin() {
  const configured = configuredSiteUrl();
  if (configured) return configured;
  const requestHeaders = await headers();
  const host = requestHeaders.get("x-forwarded-host") ?? requestHeaders.get("host");
  const protocol =
    requestHeaders.get("x-forwarded-proto") ?? (host?.startsWith("localhost") || host?.startsWith("127.") ? "http" : "https");
  return `${protocol}://${host}`;
}
