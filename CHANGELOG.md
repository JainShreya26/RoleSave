# Changelog

Notable changes to RoleSave, newest first.

## Unreleased

Nothing yet.

## 0.1.0 - 2026-12-05

The first release.

### Added

- RoleSave is open source under the MIT License, in `LICENSE` and in every
  `package.json`.
- Run RoleSave yourself with Docker Compose. `deploy/rolesave setup` creates the
  secrets and starts it on this computer at `http://localhost:8080`, or on a
  server with HTTPS. The same script adds accounts, resets passwords, backs up,
  restores, and upgrades. See the [self-hosting guide](docs/SELF_HOSTING.md).
- Docker images for the web app, worker, converter, and migrations, for x86 and
  ARM, published to GitHub Container Registry by `images.yml`.
- The extension asks for the address of your RoleSave server and works with any
  server, so a release build needs no settings. It asks Chrome for access to
  that server only.
- `/api/extension-config`, which tells the extension where the server's Supabase
  is, and `/api/health` for container health checks.
- A database test that pins which roles can call each function and use each
  table.
- CI runs the end-to-end and authorization tests against the self-hosted stack.
  `release.yml` attaches the extension zip to each GitHub release.
- A [privacy policy](PRIVACY.md), which the Chrome Web Store listing links to.
- Roles list with search, status tabs, sorting, bulk selection, bulk delete, and
  Excel export.
- Browser end-to-end tests (`pnpm test:e2e`) covering sign-up, tracking a role,
  duplicates, export, saving a page as a PDF, account isolation, and sign-out.
  CI runs them against a production build.
- `pnpm seed:demo` creates a local demo account with sample roles and actions.
- `pnpm converter:verify:image` checks the converter image inside its sandbox,
  and CI runs it.
- A **Processing issues** link in the sidebar while a save has failed, with a
  count.
- Roles saved from the extension start their timeline with "Saved from the
  browser extension".
- CONTRIBUTING, SECURITY, and CODE_OF_CONDUCT files, and issue and pull
  request templates.

### Changed

- The 41 database migrations are squashed into one baseline,
  `20261129000000_baseline.sql`, which builds the same schema, grants, default
  privileges, and storage policies. It starts by removing the access a fresh
  Supabase database gives every new table and function, which the old
  migrations took away one at a time. A database built from the old migrations keeps its data but
  needs its migration history repaired once, as described in
  [Local development](docs/LOCAL_DEVELOPMENT.md#databases-created-before-the-baseline).
- The fingerprint and duplicate-matching SQL tests are now pgTAP tests in
  `supabase/tests/database`, so they run with the other database tests against
  the real schema instead of a hand-built stub.
- The PDF converter moved from `spikes/mhtml-capture` to `apps/converter`.
- The web app reads its Supabase settings when it starts (`SUPABASE_URL`,
  `SUPABASE_PUBLIC_URL`, `SUPABASE_PUBLISHABLE_KEY`, and `SITE_URL`), so one
  build runs on any server. The `NEXT_PUBLIC_` names still work for development.
- The session cookie is named after the public Supabase address, so the server
  can reach Supabase at another address, and it is secure whenever the site uses
  HTTPS.
- The converter image has only Chromium's headless shell and its fonts, on
  Debian. It is about a third the size of Playwright's image with every browser,
  and makes the same PDFs.
- The worker can use the converter as a sidecar over a Unix socket
  (`MHTML_CONVERTER_RUNTIME=socket`), so in Docker Compose it needs no access to
  Docker.
- Signed links to PDFs and files use the public Supabase address.
- When the extension can't reach the server, it says to check that the server is
  running, not only the internet connection.
- A save that cannot become a PDF shows a plain reason on the role's page and on
  Processing issues. A page with no readable text fails at once instead of being
  retried three times.
- Timeline headings use plain words, such as "Status changed" instead of
  "Manual Correction".
- The worker claims saves with time-limited leases, so a crashed worker cannot
  hold a save forever.
- Updated React to 19.3, Next.js to 16.4.6, Supabase JS to 2.119, Playwright
  to 1.65 (including the converter image), Vite to 8.3, and the GitHub Actions
  used by CI to their current major versions.
- The converter image installs pnpm with npm, because its Node 26 base no
  longer includes corepack.
- The converter container allows 256 processes instead of 128. Chromium 1.65
  needs about 150 to open a page, and crashed under the old limit.

### Fixed

- The worker logs the message of a Supabase error instead of "[object Object]".
- The sidebar's action count now updates as soon as an action is added or
  edited, not up to 30 seconds later.
- A production build now allows the configured Supabase address in its content
  security policy, so self-hosted Supabase on its own domain works.
- Running pnpm commands inside `apps/web` no longer fails on a leftover
  workspace file.
- Type checking no longer depends on `next-env.d.ts` left behind by
  `next dev`. It runs `next typegen` first, so it also passes on a fresh
  clone and in CI.

### Removed

- The `spikes/` folder of early experiments, and its scripts.
- `pnpm test:fingerprint` and its separate scratch database. The same tests run
  in `pnpm exec supabase test db supabase/tests/database`.
- New databases no longer get the unused `inbound-emails` storage bucket.
- The extension build no longer reads Supabase settings or a site address.
- The Pursue, Maybe, and Pass decision for saved roles, and the pausing of
  actions on passed roles. The database columns remain so no data is lost.

### Security

- Failed saves no longer show the converter command, server paths, or user IDs
  to the person who saved the job. Existing stored errors are replaced.
- Patched transitive `brace-expansion` and `uuid` advisories from `exceljs`.
