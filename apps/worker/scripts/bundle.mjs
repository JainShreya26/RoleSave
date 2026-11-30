// Bundles the worker and its dependencies into one file for the Docker image,
// so the image needs neither pnpm nor TypeScript.
import { build } from "esbuild";

await build({
  bundle: true,
  // Some bundled CommonJS dependencies call require() for Node built-ins.
  banner: { js: 'import { createRequire } from "node:module"; const require = createRequire(import.meta.url);' },
  entryPoints: ["src/index.ts"],
  format: "esm",
  legalComments: "external",
  outfile: "dist/worker.mjs",
  platform: "node",
  target: "node24",
});
