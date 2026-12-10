# Build-deploy benchmark fixture: static-small (Vue docs, VitePress)

## Source

- Upstream: https://github.com/vuejs/docs at `40aa88af0094f7bab4aaf786e55c748a6a251d88` (2026-09-15). The text is CC BY 4.0 (`LICENSE`). The images are not under that license and keep their authors' copyright.
- This repo: https://github.com/build-deploy-bench/vuejs-docs-static (independent copy). The first commit is the unmodified upstream tree at the pinned commit, without its history.
- Output: `.vitepress/dist`, about 30 MB and 545 files (544 upstream files, plus `/version` and the touch page). Source 6 MB. The build makes no network requests.
- Two builds of the same commit are not byte-identical: the CSS hash changes, and about 113 files differ. This is accepted.

## Patches

1. Upstream GitHub automation removed (`.github/workflows/automerge.yml` and `.github/dependabot.yml`). Dependabot would open PRs in this copy.
2. `engines.node` changed from `>=20` to `24.x` in `package.json`. Vercel takes the Node version from `engines.node` and ignores the project setting: `>=20` gave Node 26. `.node-version` (`24.22.3`) pins Render, and the Dockerfile pins `node:24.22.3-slim` for Railway and Fly.
3. `vercel.json`: added `framework`, `installCommand`, `buildCommand`, `outputDirectory` and `git.deploymentEnabled: false` in front of the upstream headers and rewrites, which stay.
4. Added `bench/build.sh`, `bench/serve.sh`, `Caddyfile`, `Dockerfile`, `.dockerignore`, `fly.toml`, `.node-version` and the touch page `src/bench-touch.md`.
5. Removed on 2026-12-10: `Dockerfile`, `Caddyfile`, `bench/serve.sh` and `fly.toml`. Railway now serves the site as a Website, and with a root `Dockerfile` it runs a container instead. On Railway only, `bench/build.sh` gives each empty output file one newline (`fill_empty_files`), because Railway's Website upload hangs on an empty file.
6. Added `railpack.json` on 2026-12-10. Railway reads the Website files from the Railpack image, and this file makes that image only `.vitepress/dist` on `busybox:1.37.0`, with no apt packages. Railpack's default image adds Caddy and a Debian runtime, which Render and Vercel do not build.

## Commands

| Step | Command | Markers |
|---|---|---|
| Toolchain | `node --version`, `corepack pnpm --version` (before the install marker) | |
| Install | `./bench/build.sh install` = `corepack pnpm install --frozen-lockfile` | `::bench::install_start` / `::bench::install_done` |
| Build | `./bench/build.sh build` = `corepack pnpm run build`, then write `.vitepress/dist/version` | `::bench::build_start` / `::bench::build_done` |
| Health | `GET /` returns 200 | |

pnpm is 10.33.0 from `packageManager` through Corepack on every provider. On Render, the first `node` call installs Node and the first `pnpm` call downloads pnpm, so the build script makes both calls before `install_start`.

`/version` is a file with no extension in the output: `{"commit":"<sha>","run":"<BENCH_RUN_ID>"}`. Every provider serves it without a rewrite rule (Render and Vercel as `application/octet-stream`). The commit comes from the first value set in `BENCH_COMMIT`, `RENDER_GIT_COMMIT`, `RAILWAY_GIT_COMMIT_SHA` or `VERCEL_GIT_COMMIT_SHA`, then `git rev-parse HEAD`, then `unknown`. `BENCH_RUN_ID` reaches the build on Render and Railway (service env) and Vercel (`--build-env`).

Docker image until 2026-12-10 (Railway and Fly): build stage `node:24.22.3-slim`, final stage `caddy:2.11.9-alpine` plus `coreutils` (BusyBox `date` has no milliseconds for the markers). 96 MB on Fly (linux/amd64, uncompressed).

## Providers

Render, Vercel and Railway serve the output from their CDNs, with no instance. Fly has no static hosting product and does not run this fixture. Compare only `build_total` and `e2e` across the four providers.

### Render

- Pro workspace. Static site `bdb-vuejs-docs-static`, https://bdb-vuejs-docs-static.onrender.com. Static sites are free and have no region or instance plan. Build pipeline `starter`.
- Build command `./bench/build.sh all`, publish path `.vitepress/dist`. Env: `SKIP_INSTALL_DEPS=true` (Render would otherwise run its own `pnpm install` before the build command), `BENCH_RUN_ID` (set by the harness; it reaches the build). Auto-deploy off, PR previews off.
- Logs: `==> Uploading build...`, then `==> Your site is live 🎉`, with no end-of-upload line and no `==> Deploying...`. `build_ended` comes at the live line.
- The new `/version` answers about 20 s after `Your site is live`, also with a cache-busting query string, so the delay is Render's publish and not the CDN cache (`s-maxage=300`).

### Railway

- Website (`kind: WEBSITE`, since 2026-12-10). Project and service `bdb-vuejs-docs-static`, environment `production`, https://bdb-vuejs-docs-static-production.up.railway.app. IDs: project `d08d78b9-c413-4165-b37d-b08a4491010c`, service `dc216a1f-2b6a-470a-b044-31af7c86f9bd`.
- Source `build-deploy-bench/vuejs-docs-static` branch `main`, built by Railpack. Variables: `RAILPACK_SPA_OUTPUT_DIR=.vitepress/dist`, `RAILPACK_INSTALL_CMD=sh bench/build.sh install`, `RAILPACK_BUILD_CMD=sh bench/build.sh build`, and `BENCH_RUN_ID` (set by the harness before each deploy). No health check: no container runs.
- Auto-deploy disabled with `serviceInstanceAutoDeployUpdate` and confirmed with `serviceInstanceAutoDeployStatus`.
- `railpack.json` (patch 6) makes the pushed image about 9 MB (125 MB with Railpack's default Caddy image).
- `/version` returns the commit and `BENCH_RUN_ID`. VitePress writes an empty `vp-icons.css`, which hung the first Website deploys.
- Railway drops the `/(.*).png` header rule of `vercel.json` and lines 63 and 65 of `_redirects`, which it cannot compile, and logs them.

### Vercel

- Team `build-deploy-bench`. Project `bdb-vuejs-docs-static`, https://bdb-vuejs-docs-static.vercel.app. No Git link; deploys upload a `git archive` of the commit with `vercel deploy --prod`.
- Framework preset `vitepress` (from `vercel.json`). Project Node version `24.x`. Build machine `standard` (4 cores, 8 GB), selection `fixed`.
- The harness passes `--build-env BENCH_RUN_ID=<id> --build-env BENCH_COMMIT=<sha>`, so `/version` has the right commit and run.
- Above the fast-static threshold (10 HTML files, 5 MB), so Vercel runs the build.

### Fly.io

Fly no longer runs this fixture: it has no static hosting, and the Caddy image files were removed on 2026-12-10. The notes below are from before.

- Org `personal`. App `bdb-vuejs-docs-static`, https://bdb-vuejs-docs-static.fly.dev. One Machine, `iad`, `shared-cpu-1x` with 1 GB (the `fly launch` default). Health check `/`.
- Deploy: `flyctl deploy --config fly.toml -a bdb-vuejs-docs-static --remote-only --depot=false --ha=false --yes --strategy bluegreen --build-arg BENCH_COMMIT=<sha> --env BENCH_RUN_ID=<id>` from a `git archive` of the commit.
- The build step is slow on Fly's remote builder (`shared-cpu-8x`, 8 GB): `pnpm run build` took 297 s while other Fly builds shared the builder, and 124 s alone (2026-11-12). It takes about 12 s on Render and 6 s on a laptop. Shared-CPU throttling of the builder is the likely cause; it applies to every fixture that uses this builder.

## Local checkout

The harness checkout in `build-deploy-bench-projects/` uses the HTTPS remote with `gh auth git-credential` (repo-local config), because the SSH agent refuses to sign for the harness when it runs in the background.
