# RoleSave converter

Turns a saved job page (MHTML from the extension) into a PDF with Chromium. The
page it opens is untrusted, so it always runs inside the Docker image built from
this folder, with no network, a read-only file system, and no Linux
capabilities. The image holds only Chromium's headless shell and its fonts.

It runs in one of two ways:

- **One container per page.** In development, the worker starts the image for
  each page with `docker run` and reads the PDF back from a shared folder.
- **A sidecar.** In the Docker Compose setup (`deploy/compose.yaml`), the
  worker has no access to Docker. The converter runs `src/server.mjs` instead,
  which waits for one page on a Unix socket in a volume it shares only with the
  worker, answers with the PDF, and exits. Docker then starts a fresh copy.

```sh
pnpm mhtml:image:build         # build rolesave-mhtml-converter:local
pnpm converter:verify:image    # check the image both ways, as the worker uses it
pnpm converter:verify          # the same with the Chrome on this computer
pnpm converter:convert --input page.mhtml --output page.pdf [--metadata page.json]
```

Before printing, the converter blocks every network request, removes fixed and
sticky page chrome that would repeat on each page, and hides icon-font text. It
refuses a page with fewer than 50 visible characters and exits with code 3 (or
answers HTTP 422 as a sidecar), so the worker reports it at once instead of
retrying.

`MHTML_CHROME_PATH` chooses the Chrome binary. The image sets it to its
Chromium headless shell.
