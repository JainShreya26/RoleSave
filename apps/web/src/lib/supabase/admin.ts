import "server-only";

import { createClient } from "@supabase/supabase-js";
import type { Database } from "./database.types";
import { getSupabaseSecretEnvironment } from "./env";

export function createAdminClient() {
  const { key, url } = getSupabaseSecretEnvironment();
  return createClient<Database>(url, key, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
}
