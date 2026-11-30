export const dynamic = "force-dynamic";

/** For container health checks. It only shows that the web server answers. */
export function GET() {
  return Response.json({ ok: true }, { headers: { "Cache-Control": "no-store" } });
}
