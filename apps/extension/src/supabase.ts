import { createClient, type SupabaseClient, type SupportedStorage } from "@supabase/supabase-js";
import { readServerConfig, type ServerConfig } from "./server.ts";

const storage: SupportedStorage = {
  async getItem(key) {
    const result = await chrome.storage.local.get(key);
    return typeof result[key] === "string" ? result[key] : null;
  },
  async setItem(key, value) {
    await chrome.storage.local.set({ [key]: value });
  },
  async removeItem(key) {
    await chrome.storage.local.remove(key);
  },
};

let cached: { client: SupabaseClient; key: string } | null = null;

/**
 * The client for the server this extension is connected to. Supabase keeps a
 * separate session for each server address, so switching servers never mixes
 * up accounts.
 */
export function supabaseFor(config: ServerConfig): SupabaseClient {
  const key = `${config.supabaseUrl} ${config.supabaseKey}`;
  if (cached?.key !== key) {
    cached = {
      client: createClient(config.supabaseUrl, config.supabaseKey, {
        auth: { autoRefreshToken: true, detectSessionInUrl: false, persistSession: true, storage },
      }),
      key,
    };
  }
  return cached.client;
}

/** The connected server's client, or null before someone connects one. */
export async function connectedSupabase() {
  const config = await readServerConfig();
  return config ? { client: supabaseFor(config), config } : null;
}
