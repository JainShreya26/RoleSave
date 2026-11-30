# Running RoleSave yourself

RoleSave runs on your own computer, with nothing to pay for and no account
anywhere else. Your roles, saved job descriptions, and files stay on that
computer.

Most people should start there. You save jobs from the browser on the same
computer anyway, and you can move to a server later without losing anything.
A server only helps if you want RoleSave to keep running while your computer
is off, or to open it from your phone.

- [What you need](#what-you-need)
- [Run it on your computer](#run-it-on-your-computer)
- [Connect the extension](#connect-the-extension)
- [Everyday commands](#everyday-commands)
- [Accounts and email](#accounts-and-email)
- [Backups](#backups)
- [Updating](#updating)
- [Run it on a server](#run-it-on-a-server)
- [How it fits together](#how-it-fits-together)
- [Troubleshooting](#troubleshooting)

## What you need

- **Docker**: [Docker Desktop](https://www.docker.com/products/docker-desktop/)
  on Mac, Windows, or Linux, [OrbStack](https://orbstack.dev) on a Mac, or
  Docker Engine on Linux. It must be running.
- **git**, to download RoleSave. On Windows, run the commands below in a WSL
  terminal (Docker Desktop sets up WSL for you).
- **Disk**: about 6 GB for the images.
- **Memory**: about 800 MB while RoleSave is running, and up to 768 MB more
  for a few seconds while it turns a page into a PDF.
- **Google Chrome** 116 or newer, for the extension.

## Run it on your computer

```sh
git clone https://github.com/JainShreya26/RoleSave.git
cd RoleSave/deploy
./rolesave setup
```

Press Enter to accept each suggestion. Setup creates the secrets that protect
your data, saves them in `deploy/.env`, downloads RoleSave, and starts it. The
first start takes a few minutes. When it says **RoleSave is running at
http://localhost:8080**, open that address and create your account.

Only your computer can reach this address. Nothing is exposed to your network
or the internet.

RoleSave starts again by itself whenever Docker starts. Turn on Docker Desktop's
**Start Docker Desktop when you sign in** setting so it is always there when
you look for jobs. If you save a job while RoleSave is stopped, the extension
says so and keeps the save, so you can retry it later from the same page.

## Connect the extension

1. Install the RoleSave extension in Chrome.
2. Click its icon. It asks where your RoleSave is: type `localhost:8080` and
   click **Connect**.
3. Chrome asks to let RoleSave reach that address. Click **Allow**. The
   extension can reach only your server, never other sites.
4. Sign in with the account you created.

Open a job posting and click **Save job description**. A few seconds later
the dashboard has the role and a PDF of the posting.

The extension is not in the Chrome Web Store yet. Until it is, download
`rolesave-extension-<version>.zip` from the
[latest release](https://github.com/JainShreya26/RoleSave/releases), unzip
it, open `chrome://extensions`, turn on **Developer mode**, click **Load
unpacked**, and choose the unzipped folder.

## Everyday commands

Run these in the `deploy` folder.

| Command | What it does |
| --- | --- |
| `./rolesave start` | Start RoleSave, or apply changes to `.env`. |
| `./rolesave stop` | Stop it. Your data stays. |
| `./rolesave status` | Show what is running. |
| `./rolesave logs` | Follow the logs. Add a service name, such as `worker`, for one part. |
| `./rolesave setup` | Change the address, email, or sign-up settings. Your secrets and data stay. |
| `./rolesave add-user` | Create an account, even when sign-ups are turned off. |
| `./rolesave set-password` | Choose a new password for an account. |
| `./rolesave backup` | Save everything to `deploy/backups/`. |
| `./rolesave restore <file>` | Replace everything with a backup. |
| `./rolesave upgrade` | Back up, update to the newest version, and restart. |

## Accounts and email

RoleSave sends email only to confirm a new address and to reset a password. It
needs an email service for that, so setup lets you skip it:

- **Without email** (the default): new accounts work at once, and
  `./rolesave set-password` resets a forgotten password.
- **With email**: run `./rolesave setup` again and enter an SMTP server, for
  example from Resend, Postmark, Amazon SES, or your email provider. New
  accounts must then confirm their address, and **Forgot password?** works.

Setup also asks whether anyone who opens RoleSave can create an account. On
your own computer that is harmless. On a server, answer **n** and create your
account with `./rolesave add-user`.

## Backups

```sh
./rolesave backup
```

This stops RoleSave for a few seconds, then saves the database, your files, and
`.env` to `deploy/backups/rolesave-<date>-<time>.tar.gz`. Keep a copy somewhere
other than this computer, such as an external drive or cloud storage. The
backup holds your secrets as well as your data, so keep it private.

To bring a backup back, on this computer or a new one, set up RoleSave as above
and run:

```sh
./rolesave restore backups/rolesave-20261201-090000.tar.gz
```

It replaces everything with the backup, including `.env`, because the data only
opens with its own secrets.

## Updating

```sh
./rolesave upgrade
```

This backs up first, runs `git pull` to update the `deploy` folder, downloads
the matching version, and restarts. Database changes apply automatically on
start.

`ROLESAVE_VERSION` in `.env` chooses the version. Setup sets it to match your
checkout: a release such as `0.2.0`, or `main` for the newest code. If no
images exist for it yet, `./rolesave start` builds them from your checkout
instead, which takes several minutes. `./rolesave start --build` always builds.

## Run it on a server

Move to a server when you want RoleSave always on, or reachable from your
phone. Back up on your computer, set up on the server, then restore the backup
there. The images are built for both x86 and ARM machines.

Run `./rolesave setup` on the server and pick one of these.

### A domain name, with HTTPS (option 2)

For a cloud server, such as a small VPS or
[Oracle Cloud's free ARM server](https://www.oracle.com/cloud/free/):

1. Point a domain or subdomain, such as `rolesave.example.com`, at the server's
   address with a DNS `A` record.
2. Open ports 80 and 443 in the server's firewall.
3. Choose option 2 and enter the domain.

Caddy gets a certificate from Let's Encrypt and renews it by itself. In the
extension, connect to `rolesave.example.com`.

### Behind a proxy or tunnel (option 3)

For a computer at home, such as an old laptop or a Raspberry Pi 4 or 5 with at
least 4 GB of memory, [Tailscale](https://tailscale.com) lets your own devices
reach it from anywhere without opening ports:

```sh
sudo tailscale serve --bg 8080
```

Then choose option 3, enter the HTTPS address Tailscale shows, such as
`https://raspberrypi.your-tailnet.ts.net`, and keep port 8080. The same option
works behind Cloudflare Tunnel, nginx, or another proxy that already handles
HTTPS and forwards to that port.

A plain `http://` address works only on your own computer or home network. The
extension refuses one on the open internet, because it would send your password
unencrypted.

## How it fits together

`deploy/compose.yaml` runs these containers:

| Service | What it does |
| --- | --- |
| `caddy` | The only part reachable from outside. It serves the web app and the Supabase APIs on one address, with HTTPS for a domain. |
| `web` | The RoleSave dashboard (Next.js). |
| `worker` | Picks up saved pages, asks the converter for PDFs, and cleans up old files. |
| `converter` | Chromium, turning saved pages into PDFs. |
| `db` | PostgreSQL, with Supabase's roles and extensions. |
| `auth`, `rest`, `storage` | Supabase's sign-in, database API, and file storage. |
| `migrate` | Applies database changes on each start, then exits. |

Saved pages come from anywhere on the web, so the converter is locked down: it
has no network at all, a read-only file system, and no Linux capabilities. It
talks to the worker only through a socket in a volume the two share. It
converts one page and exits, and Docker starts a fresh copy, so a page that
broke into Chromium cannot stay around to read the next one. Because of that,
back-to-back saves are converted about 11 seconds apart.

Your data lives in Docker volumes: `db-data` for the database and
`storage-data` for files. `./rolesave stop` and restarting your computer keep
them. Only `docker compose down -v` deletes them.

### Settings in `.env`

`./rolesave setup` writes this file, and you can edit it, then run
`./rolesave start`.

| Setting | Meaning |
| --- | --- |
| `ROLESAVE_URL` | The address people open, such as `http://localhost:8080`. |
| `CADDY_SITE_ADDRESS` | What Caddy answers: `:80` for plain HTTP, or a domain for HTTPS. |
| `HTTP_PORT`, `HTTPS_PORT` | Where the ports are published. `127.0.0.1:8080` means only this computer. |
| `ROLESAVE_VERSION`, `ROLESAVE_IMAGE_PREFIX` | Which images to run. |
| `DISABLE_SIGNUP` | `true` stops new sign-ups. |
| `MAILER_AUTOCONFIRM`, `SMTP_*` | Email settings. Setup fills these in. |
| `FAILED_PAYLOAD_RETENTION_DAYS`, `FAILED_JOB_RETENTION_DAYS` | How long failed saves are kept, 7 and 90 days by default. |
| `POSTGRES_PASSWORD`, `JWT_SECRET`, `ANON_KEY`, `SERVICE_ROLE_KEY` | Secrets. Never change them after the first start, or the data stops opening. |

## Troubleshooting

**Port 8080 is already in use.** Run `./rolesave setup`, keep option 1, and
choose another port.

**The first start is slow.** It downloads the images, or builds them if none
are published for your version yet. `./rolesave logs` shows progress.

**The extension says it can't reach the server.** Check that `./rolesave status`
shows RoleSave running, and that the address in the extension matches the one
setup printed. To use a different address, sign out in the extension and click
**Change** next to the server name.

**A save says the PDF converter is not available.** Run `./rolesave logs
converter`. The role is still saved, and **Processing issues** in the dashboard
can retry the PDF.

**Something else.** `./rolesave logs` shows what each part is doing. Open an
[issue](https://github.com/JainShreya26/RoleSave/issues) with what you tried,
leaving out anything from `.env`.
