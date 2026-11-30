# The converter: Chromium turns a saved job page into a PDF. Build it from the
# repository root:
#   docker build -f apps/converter/Dockerfile -t rolesave-mhtml-converter:local .
# Only Chromium's headless shell and the fonts it needs are installed, so the
# image is about a third the size of Playwright's image with every browser.
FROM node:24-bookworm-slim

WORKDIR /workspace
ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright

COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY apps/converter/package.json ./apps/converter/package.json

# Installs the pnpm release that package.json names, then the Chromium build
# that matches playwright-core, with its system libraries and fonts.
RUN npm install --global "$(node -p "require('./package.json').packageManager")" \
  && pnpm install --frozen-lockfile --prod --filter @rolesave/converter... \
  && node apps/converter/node_modules/playwright-core/cli.js install --with-deps --only-shell chromium \
  && browser_path="$(find /ms-playwright -type f -name chrome-headless-shell | head -n 1)" \
  && test -n "$browser_path" \
  && ln -s "$browser_path" /usr/local/bin/rolesave-chromium \
  && npm uninstall --global pnpm \
  && rm -rf /root/.cache /root/.npm /root/.local/share/pnpm /var/lib/apt/lists/*

COPY apps/converter/src/convert.mjs apps/converter/src/server.mjs ./apps/converter/src/

# Where the sidecar listens in the Docker Compose setup. A new volume takes this
# folder's permissions, so the converter and the worker can both use it. No
# sticky bit, so a new image that runs as another user can still replace the
# socket an older one left behind.
RUN mkdir -p /run/rolesave-converter && chmod 0777 /run/rolesave-converter

ENV HOME=/tmp \
  MHTML_CHROME_PATH=/usr/local/bin/rolesave-chromium \
  MHTML_CONTAINERIZED=1 \
  NODE_ENV=production

USER node
# Converts one page given on the command line. The Docker Compose setup runs
# server.mjs instead, which waits for pages from the worker.
ENTRYPOINT ["node", "/workspace/apps/converter/src/convert.mjs"]
