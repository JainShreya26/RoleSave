# The RoleSave background worker. Build it from the repository root:
#   docker build -f apps/worker/Dockerfile -t rolesave-worker .
# In this image it asks the converter sidecar for PDFs over a Unix socket, so
# it never needs access to Docker itself. See deploy/compose.yaml.
FROM node:24-alpine AS build
WORKDIR /repo

COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
COPY apps/worker/package.json apps/worker/
COPY packages/config/package.json packages/config/
COPY packages/types/package.json packages/types/
COPY packages/validation/package.json packages/validation/
RUN npm install --global "$(node -p "require('./package.json').packageManager")" \
  && pnpm install --frozen-lockfile --filter @rolesave/worker...

COPY packages packages
COPY apps/worker apps/worker
RUN pnpm --filter @rolesave/worker bundle

FROM node:24-alpine
ENV MHTML_CONVERTER_RUNTIME=socket \
  MHTML_CONVERTER_SOCKET=/run/rolesave-converter/converter.sock \
  NODE_ENV=production

# A new volume takes this folder's permissions, so the converter and the
# worker can both use it.
RUN mkdir -p /run/rolesave-converter && chmod 0777 /run/rolesave-converter
COPY --from=build /repo/apps/worker/dist/worker.mjs /app/worker.mjs

USER node
CMD ["node", "/app/worker.mjs"]
