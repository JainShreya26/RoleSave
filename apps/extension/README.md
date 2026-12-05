# RoleSave extension

A Manifest V3 extension that saves job postings to your own RoleSave server. It
detects the company and position, captures the page as MHTML, and uploads it to
your private storage. The server turns it into a PDF. It never downloads a PDF
to your computer.

## Connecting to a server

Every RoleSave server belongs to the person who runs it, so one extension works
with any of them. The first time it opens, the popup asks for the address you
open RoleSave at, such as `localhost:8080` or `rolesave.example.com`. It then:

1. Asks Chrome for permission to reach that address. The extension has no
   access to any site until then, and only gets the addresses you approve.
2. Reads `/api/extension-config` from the server, which gives the address and
   public key of its Supabase backend and the dashboard's address.
3. Asks for permission to reach the backend too, if it is at a different
   address.

The server is remembered in `chrome.storage.local`. To switch, sign out and
click **Change** next to the server name. That forgets the server and gives
back Chrome's permission for it.

Plain `http://` addresses are accepted only for this computer and private
networks, so a password never crosses the internet unencrypted.

## Saving

Saving runs in a background service worker, so it continues if the popup closes.
If a save fails, **Retry save** appears on that page and reuses the same capture
session instead of creating a duplicate application. Failed PDF conversions can
be requeued from the application page while the saved page is still kept.

After saving, the popup tells you to continue on the employer's site. RoleSave
remembers in-progress applications locally for seven days. When you open the
extension again after applying, **Mark as applied** moves the application from
`SAVED` to `APPLIED`, records the time, and adds a timeline event. Repeated
clicks change nothing, and an application already in a later stage is never
moved back.

## Development

```sh
pnpm --filter @rolesave/extension build:dev
```

Load `apps/extension/dist` in `chrome://extensions` with **Load unpacked**, and
click **Reload** there after each rebuild. The development build suggests
`http://127.0.0.1:3100` on the connect screen, or the address in
`NEXT_PUBLIC_SITE_URL` when you set it in the build command. It can already
reach `localhost` and `127.0.0.1` on any port, so Chrome does not ask.

```sh
pnpm --filter @rolesave/extension test        # unit tests
pnpm --filter @rolesave/extension typecheck
pnpm --filter @rolesave/extension lint
```

## Releases and the Chrome Web Store

`pnpm --filter @rolesave/extension build` makes the release build. It needs no
settings, because the server is chosen at runtime. Pushing a version tag such as
`v0.2.0` runs `.github/workflows/release.yml`, which checks the tag matches the
version in `package.json`, then attaches `rolesave-extension-<version>.zip` to a
GitHub release. That zip is what you upload to the Chrome Web Store developer
dashboard.

For the store's privacy and permission questions:

| Permission | Why RoleSave needs it |
| --- | --- |
| `activeTab` | Reads the job posting in the tab you are on, only when you open the popup. |
| `scripting` | Runs the code that finds the company and position on that page. |
| `pageCapture` | Saves that page as an MHTML archive, so the posting is kept even if it is taken down. |
| `storage` | Remembers your server, your session, and the applications in progress. |
| Optional host access | Reaches the one RoleSave server you connect, after you approve it. |

RoleSave collects no data for its developers. Everything goes to the server the
user runs. For the store's privacy policy field, use
`https://github.com/JainShreya26/RoleSave/blob/main/PRIVACY.md`.
