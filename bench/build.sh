#!/bin/sh
set -eu

# Each marker carries the wall-clock time in epoch milliseconds, so a parser does not depend on the time at which
# the provider received the log line. A `date` without %N (BusyBox, macOS) falls back to whole seconds.
mark() {
  now="$(date +%s%3N)"
  case "$now" in *[!0-9]*) now="$(date +%s)000" ;; esac
  printf '::bench::%s %s%s\n' "$1" "$now" "${2:+ $2}"
}

# Every provider runs the same pnpm: the version in package.json `packageManager`, through Corepack (Node 24).
# The provider's own pnpm version would differ between providers.
export COREPACK_ENABLE_DOWNLOAD_PROMPT=0
pnpm() { corepack pnpm "$@"; }

OUT=.vitepress/dist

# The commit is fixed at build time. BENCH_COMMIT is the harness override (Fly build arg, Vercel build env);
# the others are provider variables.
commit_sha() {
  for sha in "${BENCH_COMMIT:-}" "${RENDER_GIT_COMMIT:-}" "${RAILWAY_GIT_COMMIT_SHA:-}" "${VERCEL_GIT_COMMIT_SHA:-}"; do
    if [ -n "$sha" ]; then
      printf '%s\n' "$sha"
      return
    fi
  done
  git rev-parse HEAD 2>/dev/null || printf '%s\n' unknown
}

install() {
  # Print the versions before the marker: on Render the first `node` call installs Node, and the first `pnpm` call
  # downloads pnpm through Corepack. Both are toolchain setup, which other providers do before the install step.
  node --version
  pnpm --version
  mark install_start
  pnpm install --frozen-lockfile
  mark install_done
}

# The CPU and memory that the build can use (see "Builder resources" in the harness guide interpreting-results.md). It
# reads only files and never fails the build; the harness leaves its time out of the totals.
probe() {
  mark probe_start
  cpus="$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || true)"
  cpu_max="$(cat /sys/fs/cgroup/cpu.max 2>/dev/null ||
    echo "$(cat /sys/fs/cgroup/cpu/cpu.cfs_quota_us 2>/dev/null || true) $(cat /sys/fs/cgroup/cpu/cpu.cfs_period_us 2>/dev/null || true)")"
  mem_max="$(cat /sys/fs/cgroup/memory.max 2>/dev/null || cat /sys/fs/cgroup/memory/memory.limit_in_bytes 2>/dev/null || true)"
  mem_kb="$(awk '/^MemTotal:/ { print $2 }' /proc/meminfo 2>/dev/null || true)"
  model="$(awk -F': ' '/^model name/ { print $2; exit }' /proc/cpuinfo 2>/dev/null | tr -d '"\\' || true)"
  mark probe_done "$(printf '{"nproc":"%s","cpu_max":"%s","mem_total_kb":"%s","mem_max":"%s","cpu_model":"%s"}' \
    "$cpus" "$cpu_max" "$mem_kb" "$mem_max" "$model")"
}

# Railway's Website upload hangs on an empty file: it times out the release upload every 30 s and starts it again,
# without end (Railway Websites, 2026-12-10). On Railway only, give each empty file of the output one newline.
fill_empty_files() {
  [ -n "${RAILWAY_ENVIRONMENT_ID:-}" ] || return 0
  find "$1" -type f -empty -print -exec sh -c 'for f; do printf "\n" > "$f"; done' sh {} +
}

build() {
  probe
  mark build_start
  pnpm run build
  # A CDN cannot answer from runtime env, so the build writes the deployment identity as a file that is served at
  # /version. BENCH_RUN_ID reaches the build on Render and Railway (service env) and on Vercel (--build-env).
  printf '{"commit":"%s","run":"%s"}\n' "$(commit_sha)" "${BENCH_RUN_ID:-unknown}" > "$OUT/version"
  fill_empty_files "$OUT"
  mark build_done
}

case "${1:-all}" in
  install) install ;;
  build) build ;;
  all) install; build ;;
  *) printf 'Usage: %s {install|build|all}\n' "$0" >&2; exit 2 ;;
esac
