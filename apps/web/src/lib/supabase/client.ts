"use client";

import { createBrowserClient } from "@supabase/ssr";
import { createContext, useContext } from "react";
import type { Database } from "./database.types";
import type { SupabaseEnvironment } from "./env";

/**
 * The server hands the browser its Supabase address and public key at request
 * time, so the same build works on every server. See SupabaseProvider.
 */
export const SupabaseEnvironmentContext = createContext<SupabaseEnvironment | null>(null);

export function useSupabaseEnvironment() {
  const environment = useContext(SupabaseEnvironmentContext);
  if (!environment) throw new Error("useSupabaseEnvironment must be used inside SupabaseProvider.");
  return environment;
}

export function createClient({ cookieOptions, key, url }: SupabaseEnvironment) {
  return createBrowserClient<Database>(url, key, { cookieOptions });
}
