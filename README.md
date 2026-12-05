# RoleSave

**Keep the details. Lose the spreadsheet.**

RoleSave is a private job-application tracker. It saves job descriptions before
listings disappear, and keeps every application, status, and next step in one place.

Save a job description from the browser, mark the role as applied, and update its
status yourself as confirmations, assessments, interviews, rejections, or offers
arrive.

RoleSave runs on your own computer, free, with no account anywhere else. Your job
search stays with you. [Run it in three commands.](#run-rolesave)

![RoleSave landing page with the headline "Keep the details. Lose the spreadsheet." beside the sign-in form](docs/media/landing-hero.webp)

## Contents

- [What RoleSave does](#what-rolesave-does)
- [How it works](#how-it-works)
- [Run RoleSave](#run-rolesave)
- [Chrome extension](#chrome-extension)
- [Project structure](#project-structure)
- [Technology](#technology)
- [Development](#development)
- [Common commands](#common-commands)
- [Documentation](#documentation)
- [Status](#status)
- [Privacy](#privacy)
- [License](#license)

## What RoleSave does

- Saves job descriptions before listings disappear.
- Records applications from the Chrome extension or manual entry.
- Tracks dated next actions and shows due or overdue reminders inside the dashboard.
- Shows application status and evidence in a private web dashboard.
- Optionally stores PDFs or DOCX files you upload for a role.
- Preserves a chronological history for every application.

RoleSave is focused on tracking. It does not submit applications, score resumes,
write cover letters, or recommend jobs.

## How it works

![A run through the landing page's interactive demo: adding the extension, saving a job, marking it as applied, and tracking the outcome](docs/media/rolesave-demo.webp)

1. **Add the extension.** Run RoleSave, create an account, install the Chrome
   extension, and connect it to your RoleSave. Sign in with the same email and
   password.
2. **Save the job.** Open a job posting and click **Save job description**. The
   extension captures the page, and the background worker converts it into a PDF in an
   isolated container, so the original listing is preserved even after it goes offline.
3. **Apply as usual.** Submit on the employer's site, then open the extension again and
   click **Mark as applied**. The time is recorded for you.
4. **Track what happens next.** Update the status as replies come in, add next actions
   with reminders, and see each role's full history in the dashboard.

Saving a posting you already track reuses its existing record. If a duplicate slips
through, you can merge it from the application page.

If a page cannot be turned into a PDF, the role's page says why in plain words and
offers a retry. Failed saves also appear under **Processing issues** in the sidebar.

Reminders are in-app only. They appear while the dashboard is open or the next
time you visit; RoleSave does not send email or browser notifications.

## Run RoleSave

You need [Docker](https://www.docker.com/products/docker-desktop/) running, git,
and about 6 GB of disk. Then:

```sh
git clone https://github.com/JainShreya26/RoleSave.git
cd RoleSave/deploy
./rolesave setup
```

Press Enter at each question. When setup finishes, open
[http://localhost:8080](http://localhost:8080), create your account, and connect
the extension to `localhost:8080`. Only your computer can reach it.

`./rolesave backup` saves everything to one file, and `./rolesave upgrade`
updates to the newest version. To keep RoleSave running while your computer is
off, or to open it from your phone, move it to a server or a computer at home
later. The [self-hosting guide](docs/SELF_HOSTING.md) covers all of it.

## Chrome extension

![The landing page's Chrome extension section, headed "Save a role from the page you're on."](docs/media/landing-extension.webp)

The extension reads the company and position from the job posting, lets you fix
anything it got wrong, and saves the page to your account. Saving carries on in the
background, even if you close the popup. You can also add roles by hand from the
dashboard.

The first time you open it, it asks for your RoleSave's address and asks Chrome to
let it reach that one address, so one extension works with everyone's own server.
It is coming soon to the Chrome Web Store. Until then, load it unpacked from the zip
on the [latest release](https://github.com/JainShreya26/RoleSave/releases), as the
[self-hosting guide](docs/SELF_HOSTING.md#connect-the-extension) describes.

## Project structure

```text
apps/
  converter/   Chromium converter that turns saved pages into PDFs, and its Docker image
  extension/   Chrome extension for saving roles and capturing job pages
  web/         Next.js landing page, dashboard, authentication, and end-to-end tests
  worker/      Background worker that runs the converter, plus test and demo scripts
deploy/        Docker Compose setup and the ./rolesave script for running it yourself
packages/
  config/      Shared configuration
  types/       Shared TypeScript types
  validation/  Shared input validation
supabase/      Local configuration, migrations, email templates, and database tests
docs/          Self-hosting and development guides, feature map, and README media
```

## Technology

- TypeScript monorepo managed with pnpm
- Next.js and React for the web application
- React and Vite for the Manifest V3 Chrome extension
- Supabase for authentication, PostgreSQL, and private file storage
- Chromium in a disposable, networkless Docker or Podman container for PDF conversion
- Docker Compose and Caddy for running it yourself, with a trimmed Supabase

## Development

This sets RoleSave up for changing its code. To use RoleSave, see
[Run RoleSave](#run-rolesave) instead.

### Prerequisites

- Node.js 24 (the version CI uses)
- pnpm 11.19 or newer
- A Docker-compatible runtime for local Supabase and isolated PDF conversion
- Chrome 116 or newer for the extension

Install dependencies:

```sh
pnpm install
pnpm mhtml:image:build
```

Start the local Supabase stack:

```sh
pnpm supabase:start
pnpm supabase:status
```

Copy the example environment configuration:

```sh
cp .env.example apps/web/.env.local
```

Replace the placeholders in `apps/web/.env.local` with the local values printed by
Supabase. Keep `SUPABASE_SECRET_KEY` on the server only.

Start the web application and the background worker together:

```sh
pnpm dev
```

Then open [http://127.0.0.1:3100](http://127.0.0.1:3100). The worker turns saved job pages into PDFs, so saves wait in a queue until it is running.

For sample data, run `pnpm seed:demo` and sign in as `demo@rolesave.test` with the
password `rolesave-demo`. It only works against local Supabase.

Build the extension to save real job pages:

```sh
pnpm --filter @rolesave/extension build:dev
```

Then open `chrome://extensions`, turn on Developer mode, click **Load unpacked**, and
choose `apps/extension/dist`. It suggests the local dashboard on its connect screen.
Sign in with the same account you use on the dashboard.

For detailed Supabase and local setup instructions, see
[Local development](docs/LOCAL_DEVELOPMENT.md).

## Common commands

| Command | Purpose |
| --- | --- |
| `pnpm dev` | Start the web dashboard and background worker together |
| `pnpm dev:web` | Start only the web dashboard |
| `pnpm dev:extension` | Run the extension popup on a Vite dev server |
| `pnpm --filter @rolesave/extension build:dev` | Build the extension to load unpacked in Chrome |
| `pnpm dev:worker` | Start only the background worker |
| `pnpm test` | Run the test suite |
| `pnpm test:authorization` | Run two-user database, storage, and replay isolation tests |
| `pnpm test:e2e` | Run browser tests against the running local stack |
| `pnpm seed:demo` | Create a local demo account with sample roles |
| `pnpm mhtml:image:build` | Build the isolated MHTML converter image |
| `pnpm converter:verify:image` | Check the converter image turns a page into a PDF inside its sandbox |
| `pnpm typecheck` | Type-check all workspaces |
| `pnpm lint` | Run configured linters |
| `pnpm build` | Build all buildable workspaces |
| `pnpm supabase:reset` | Recreate local data from migrations and seed data |
| `pnpm exec supabase test db supabase/tests/database` | Run the database tests (pgTAP), including duplicate matching |

## Documentation

- [Self-hosting guide](docs/SELF_HOSTING.md)
- [Local development guide](docs/LOCAL_DEVELOPMENT.md)
- [Feature map](docs/FEATURES.md)
- [Extension README](apps/extension/README.md)
- [Web app README](apps/web/README.md)
- [Contributing](CONTRIBUTING.md), [security policy](SECURITY.md), [privacy policy](PRIVACY.md), and [changelog](CHANGELOG.md)

## Status

RoleSave 0.1.0 is the first release, and you can run it yourself today, as above.
The extension is not on the Chrome Web Store yet. There is no hosted version: each
person runs their own.

## Privacy

RoleSave runs on your own computer or server, and its developers never receive your
data. The [privacy policy](PRIVACY.md) says what the extension reads and where your
data goes.

Application data and saved job descriptions can contain sensitive personal
information. Keep deployments private, use server-only credentials for privileged
operations, and never commit local environment files or captured job data.

## License

RoleSave is open source under the [MIT License](LICENSE).
