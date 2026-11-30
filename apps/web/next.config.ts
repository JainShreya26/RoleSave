import path from "node:path";
import type { NextConfig } from "next";

const isDevelopment = process.env.NODE_ENV === "development";
// The browser talks to Supabase directly for file uploads and counts. Allow the
// configured project as well as supabase.co, so local Supabase and self-hosted
// Supabase on its own domain both work. These headers are fixed when the app
// is built. The self-hosted image serves Supabase from its own origin, which
// 'self' already allows.
const buildSupabaseUrl = process.env.SUPABASE_PUBLIC_URL || process.env.NEXT_PUBLIC_SUPABASE_URL;
const configuredSupabaseOrigin = buildSupabaseUrl ? ` ${new URL(buildSupabaseUrl).origin}` : "";
const contentSecurityPolicy = [
  "default-src 'self'",
  "base-uri 'self'",
  `connect-src 'self' https://*.supabase.co${configuredSupabaseOrigin}`,
  "font-src 'self'",
  "form-action 'self'",
  "frame-ancestors 'none'",
  "img-src 'self' data: blob:",
  "object-src 'none'",
  `script-src 'self' 'unsafe-inline'${isDevelopment ? " 'unsafe-eval'" : ""}`,
  "style-src 'self' 'unsafe-inline'",
].join("; ");

const securityHeaders = [
  { key: "Content-Security-Policy", value: contentSecurityPolicy },
  { key: "Cross-Origin-Opener-Policy", value: "same-origin" },
  { key: "Cross-Origin-Resource-Policy", value: "same-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=(), browsing-topics=()" },
  // This also makes browsers send "Origin: null" when a form posts natively, and
  // Next.js refuses that. The root layout stops forms posting that way.
  { key: "Referrer-Policy", value: "no-referrer" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "X-Frame-Options", value: "DENY" },
  ...(process.env.NODE_ENV === "production"
    ? [{ key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains" }]
    : []),
];

const nextConfig: NextConfig = {
  allowedDevOrigins: ["127.0.0.1"],
  headers() {
    return [{ headers: securityHeaders, source: "/:path*" }];
  },
  // A self-contained server for the Docker image. Tracing starts at the
  // repository root so the shared workspace packages are included.
  output: "standalone",
  outputFileTracingRoot: path.join(import.meta.dirname, "../.."),
  poweredByHeader: false,
  transpilePackages: ["@rolesave/types", "@rolesave/validation"],
};

export default nextConfig;
