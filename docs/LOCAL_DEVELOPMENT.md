# Local development

This guide is for changing RoleSave's code. To use RoleSave, follow the
[self-hosting guide](SELF_HOSTING.md) instead: it runs everything in Docker
with one command.

For development, RoleSave runs entirely on your computer without paid services:
Supabase in Docker, the Next.js dashboard, the background worker, and a
sandboxed Chromium container that turns saved pages into PDFs.

## Prerequisites

- Node.js 24 (`.nvmrc` pins it) and pnpm 11.19 or newer
- A Docker-compatible runtime that is running: Docker Desktop, OrbStack, Colima,
  Rancher Desktop, or Podman
- Google Chrome 116 or newer, for the extension and the end-to-end tests

## First run

```sh
pnpm install
pnpm mhtml:image:build
pnpm supabase:start
cp .env.example apps/web/.env.local
pnpm supabase:status
```

Fill in `apps/web/.env.local` from the status output:

| Variable | Value from `supabase status` |
| --- | --- |
| `NEXT_PUBLIC_SUPABASE_URL` | API URL, usually `http://127.0.0.1:54321` |
| `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` | Publishable key (or the anon key) |
| `SUPABASE_SECRET_KEY` | Secret key (or the service role key). Only the worker, `pnpm seed:demo`, and the tests read it. |

These `NEXT_PUBLIC_` names are for development. A production build copies them
into its code, so the Docker image reads `SUPABASE_URL`, `SUPABASE_PUBLIC_URL`,
`SUPABASE_PUBLISHABLE_KEY`, and `SITE_URL` when it starts instead, and those
names win when both are set. `deploy/compose.yaml` shows them in use.

If `apps/web/.env.local` already holds hosted values, put the local ones in
`apps/web/.env.development.local` instead. It wins over `.env.local` for
`pnpm dev`, `pnpm dev:web`, `pnpm dev:worker`, `pnpm seed:demo`, and the test
scripts. The extension does not read either file: see [The extension](#the-extension).

Then start the dashboard and the worker together:

```sh
pnpm dev
```

Open [http://127.0.0.1:3100](http://127.0.0.1:3100) and create an account, or
run `pnpm seed:demo` and sign in as `demo@rolesave.test` with the password
`rolesave-demo`. Running it again replaces the demo account. Without Supabase
values, the root page shows a setup guide instead.

`pnpm dev:web` and `pnpm dev:worker` start the two halves separately. Saves wait
in a queue until the worker is running.

## Emails

Local Supabase delivers sign-up and password reset emails to Mailpit at
[http://127.0.0.1:54324](http://127.0.0.1:54324). Links use `site_url` from
`supabase/config.toml`, which matches `http://127.0.0.1:3100`. After changing it,
run `pnpm supabase:stop` and `pnpm supabase:start`. Emails sent before the
change keep their old links.

## The extension

```sh
pnpm --filter @rolesave/extension build:dev
```

Open `chrome://extensions`, turn on **Developer mode**, click **Load unpacked**,
and choose `apps/extension/dist`. Click **Reload** there after each rebuild.

The extension asks which server to use. The development build suggests
`http://127.0.0.1:3100`, so click **Connect**, then sign in with the same
account as the dashboard. It reads the local Supabase address from the
dashboard's `/api/extension-config`, and can reach `localhost` and `127.0.0.1`
on any port without asking. To point it at another local server, such as the
self-hosted stack, sign out, click **Change**, and enter its address.

## The PDF converter

The worker runs `apps/converter/src/convert.mjs` inside the image built by
`pnpm mhtml:image:build`, with no network, a read-only file system, and no Linux
capabilities. Rebuild the image after changing the converter.

| Setting | Default | Notes |
| --- | --- | --- |
| `MHTML_CONVERTER_RUNTIME` | `container` | `local` uses the Chrome on your computer instead. It is faster to iterate with, opens untrusted pages without a sandbox, and is refused when `NODE_ENV=production`. `socket` asks the converter sidecar of the Docker Compose setup, which the worker image does. |
| `MHTML_CONVERTER_SOCKET` | `/run/rolesave-converter/converter.sock` | Where the sidecar listens, for `socket`. |
| `MHTML_CONTAINER_ENGINE` | `docker` | Set to `podman` to use Podman. |
| `MHTML_CONVERTER_IMAGE` | `rolesave-mhtml-converter:local` | |
| `FAILED_PAYLOAD_RETENTION_DAYS` | `7` | Days a failed save's page is kept for retries. Minimum 1. |
| `FAILED_JOB_RETENTION_DAYS` | `90` | Days a failed save's record is kept. Minimum 30. |

Useful commands:

```sh
pnpm converter:verify          # convert the fixture page with your local Chrome
pnpm converter:verify:image    # the same, inside the container, as the worker runs it
pnpm converter:convert --input page.mhtml --output page.pdf
```

A page with no readable text fails at once with a plain message. Other failures
are retried twice, after 5 and 30 seconds. Saves that fail for good appear on the
role's page and under **Processing issues** in the sidebar, where they can be
retried while the saved page is still kept. The worker's terminal shows the full
error.

## Tests

| Command | Needs | Covers |
| --- | --- | --- |
| `pnpm lint`, `pnpm typecheck`, `pnpm test`, `pnpm build` | Nothing running | Lint, types, unit tests, builds |
| `pnpm exec supabase test db supabase/tests/database` | Supabase | Row-level security, who can call each function and use each table, database functions, and duplicate matching (pgTAP) |
| `pnpm test:authorization` | Supabase | Two-user isolation through the real APIs and storage |
| `pnpm test:e2e` | Supabase, `pnpm dev`, the converter image | The app in Chrome, from sign-up to a saved PDF |

The authorization and end-to-end tests create and delete their own accounts, and
refuse to run against anything but local Supabase.

CI also runs the end-to-end and authorization tests against the self-hosted
stack in `deploy/`, built from the checkout. [Contributing](../CONTRIBUTING.md)
shows how to start that stack yourself.

## Database changes

```sh
pnpm exec supabase migration new describe_the_change
pnpm exec supabase migration up --local          # apply new migrations, keep your data
pnpm exec supabase gen types typescript --local > apps/web/src/lib/supabase/database.types.ts
```

`pnpm supabase:reset` rebuilds the database from every migration and deletes all
local data, including accounts. Run `pnpm seed:demo` afterward for sample data.
`pnpm supabase:stop` stops the stack and keeps its data.

### Databases created before the baseline

The schema now starts from one baseline migration,
`20261129000000_baseline.sql`, which replaced 41 earlier migrations. A database
built from those already has the same schema, but its migration history still
lists the old versions, so `supabase migration up` and `supabase db push` refuse
to run.

If you don't need the data, `pnpm supabase:reset` rebuilds the database from the
baseline. To keep the data, mark the old versions as reverted and the baseline
as applied. This changes only the history table, so it is only safe on a
database that has applied all 41 old migrations. If `supabase migration list`
shows any missing, apply them first from a checkout of commit `60c0f02`, the
last one before the baseline. Then run:

```sh
pnpm exec supabase migration repair --local --status reverted \
  20260823190000 20260823220000 20260823233000 20260823234500 \
  20260824010000 20260824011000 20260824020000 20260824030000 \
  20260824040000 20260824050000 20260824060000 20260824061000 \
  20260824062000 20260824063000 20260824064000 20260824065000 \
  20260825010000 20260825120000 20260825130000 20260825140000 \
  20260825141000 20260825142000 20260825143000 20260825144000 \
  20260826010000 20260914010000 20260915000000 20260917010000 \
  20261104010000 20261105010000 20261105020000 20261105030000 \
  20261105040000 20261105050000 20261105060000 20261105070000 \
  20261105080000 20261105090000 20261105100000 20261122010000 \
  20261122020000
pnpm exec supabase migration repair --local --status applied 20261129000000
pnpm exec supabase migration list --local
```

The list should show only `20261129000000`, in both the Local and Remote columns. For a
hosted project, run the same commands with `--linked` instead of `--local`, after
the same check.

Such a database also keeps an unused `inbound-emails` storage bucket from the
removed email pipeline. It is harmless, and you can delete it from the Storage
page in Supabase Studio.

## Troubleshooting

- **`supabase start` cannot connect to Docker.** Start your container runtime
  first, then try again.
- **A save stays on "waiting for the worker".** The worker is not running. Start
  it with `pnpm dev` or `pnpm dev:worker`.
- **"The PDF converter is not available right now."** The worker cannot start
  the converter container. Check that Docker is running and that
  `pnpm mhtml:image:build` succeeded, then use **Retry conversion**.
- **Signing in works but every page sends you back to sign-in.** The app and the
  extension must use the same Supabase project. Check that the URL in
  `.env.development.local` or `.env.local` matches `pnpm supabase:status`.
- **Port 3100 is taken.** Stop the other process, or run
  `pnpm --filter @rolesave/web exec next dev -p 3200 -H 127.0.0.1` and add that
  address to `additional_redirect_urls` in `supabase/config.toml`.
