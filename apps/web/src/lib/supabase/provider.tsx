"use client";

import type { SupabaseEnvironment } from "./env";
import { SupabaseEnvironmentContext } from "./client";

export function SupabaseProvider({ children, environment }: {
  children: React.ReactNode;
  environment: SupabaseEnvironment;
}) {
  return <SupabaseEnvironmentContext value={environment}>{children}</SupabaseEnvironmentContext>;
}
