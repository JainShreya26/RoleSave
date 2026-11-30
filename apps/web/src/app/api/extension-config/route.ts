import { siteOrigin } from "@/lib/site-origin";
import { getPublicSupabaseEnvironment, isSupabaseConfigured } from "@/lib/supabase/env";

export const dynamic = "force-dynamic";

// The extension calls this when someone types in their server's address, so
// one extension build works with every RoleSave server. Everything here is
// already public: the web app sends the same address and key to every browser.
const headers = {
  "Access-Control-Allow-Origin": "*",
  "Cache-Control": "no-store",
  "Cross-Origin-Resource-Policy": "cross-origin",
};

export async function GET() {
  if (!isSupabaseConfigured()) {
    return Response.json({ error: "This RoleSave server is not set up yet." }, { headers, status: 503 });
  }
  const { key, url } = getPublicSupabaseEnvironment();
  return Response.json({
    app: "rolesave",
    configVersion: 1,
    siteUrl: await siteOrigin(),
    supabasePublishableKey: key,
    supabaseUrl: url,
  }, { headers });
}
