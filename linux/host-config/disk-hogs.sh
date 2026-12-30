#!/usr/bin/env bash
# Lists the biggest disk users, each with the tool that governs it; reads only ([--top=N] [--depth=N] [--root=DIR]... [--classify=PATH]): docs/linux-host-setup.md#b7-reclaiming-disk-without-losing-the-compile-caches
set -euo pipefail

TOP=30
DEPTH=3
ROOTS=()
CLASSIFY=""

die() { printf 'disk-hogs: %s\n' "$*" >&2; exit 2; }

for arg in "$@"; do
  case "${arg}" in
    --top=*) TOP="${arg#*=}" ;;
    --depth=*) DEPTH="${arg#*=}" ;;
    --root=*) ROOTS+=("${arg#*=}") ;;
    --classify=*) CLASSIFY="${arg#*=}" ;;
    -h|--help) sed -n '2p' "$0"; exit 0 ;;
    *) die "no such option: ${arg} (see --help)" ;;
  esac
done
for n in "${TOP}" "${DEPTH}"; do
  case "${n}" in ''|*[!0-9]*) die "--top and --depth take whole numbers, got '${n}'" ;; esac
done

# Rules in order: kind|how|text|hint; how is exact, prefix, suffix or contains. The first match decides.
CHAIN_HINT="chain store: do not touch while a build runs; preview with DRY_RUN=1 bash linux/host-config/prune-safe.sh"
IMAGES_HINT="only through the chain mechanism, and only after the run; list with nerdctl image ls"
UV_HINT="uv package cache, refetched on demand; managed by uv itself"
ARCHIVE_HINT="archive or duplicate: your call"
PROJECT_HINT="project data: check each one, then decide"
PARENT_HINT="folder of folders; read the entries under it"
SYSTEM_HINT="system packages: not by hand"
DATA_HINT="your files: your call only"
APP_HINT="application data: not without a look"
TOOLCHAIN_HINT="only with a look at the versions"
RULES=(
  "total|exact|${HOME}|sum of everything below; read the entries under it"
  "parent|exact|${HOME}/.local|${PARENT_HINT}"
  "parent|exact|${HOME}/.local/share|${PARENT_HINT}"
  "parent|exact|${HOME}/.cache|${PARENT_HINT}"
  "chain|exact|${HOME}/.cache/kata-buildcache|${CHAIN_HINT}"
  "chain|prefix|${HOME}/.cache/kata-buildcache/|${CHAIN_HINT}"
  "chain|exact|${HOME}/.local/share/buildkit|${CHAIN_HINT}"
  "chain|suffix|/cross-stage-contexts|${CHAIN_HINT}"
  "chain|contains|/cross-stage-contexts/|${CHAIN_HINT}"
  "mixed|exact|${HOME}/.cache/opencode|holds the chain stage contexts; read the children, not while a build runs"
  "images|exact|${HOME}/.local/share/containerd|${IMAGES_HINT}"
  "images|exact|${HOME}/.local/share/nerdctl|${IMAGES_HINT}"
  "cache|exact|${HOME}/.cache/uv|${UV_HINT}"
  "cache|prefix|${HOME}/.cache/uv/|${UV_HINT}"
  "cache|exact|${HOME}/.cache/pip|pip package cache; managed by pip itself"
  "cache|exact|${HOME}/.npm|npm package cache, refetched on demand; managed by npm itself"
  "cache|exact|${HOME}/.gradle|Gradle caches; Gradle refetches them"
  "build|suffix|/target|build output, regenerable from source (cargo, in the project)"
  "build|suffix|-target|build output, regenerable from source (cargo, in the project)"
  "logs|suffix|/logs|run logs: read them, then decide; logs/ is git-ignored"
  "archive|contains|archive|${ARCHIVE_HINT}"
  "archive|contains|dupes|${ARCHIVE_HINT}"
  "archive|contains|backup|${ARCHIVE_HINT}"
  "project|exact|${HOME}/.cache/kataglyphis|${PROJECT_HINT}"
  "project|prefix|${HOME}/.cache/kataglyphis/|${PROJECT_HINT}"
  "cache|prefix|${HOME}/.cache/|cache, regenerated on demand: check the name, then decide"
  "system|exact|/var/cache/apt|system package cache: managed with sudo through apt"
  "system|exact|/var/log/journal|system journal: size limited with sudo through journalctl"
  "app|exact|${HOME}/.local/share/flatpak|flatpak: unused runtimes through flatpak itself (--unused)"
  "data|prefix|${HOME}/work|${DATA_HINT}"
  "data|prefix|${HOME}/GitHub|${DATA_HINT}"
  "data|prefix|${HOME}/Documents|${DATA_HINT}"
  "data|prefix|${HOME}/Nextcloud|${DATA_HINT}"
  "toolchain|prefix|${HOME}/.cargo|${TOOLCHAIN_HINT}"
  "toolchain|prefix|${HOME}/.rustup|${TOOLCHAIN_HINT}"
  "app|prefix|${HOME}/.claude|${APP_HINT}"
  "app|prefix|${HOME}/.codex|${APP_HINT}"
  "app|prefix|${HOME}/.vscode|${APP_HINT}"
  "app|prefix|${HOME}/.config|${APP_HINT}"
  "system|prefix|/usr|${SYSTEM_HINT}"
  "system|prefix|/opt|${SYSTEM_HINT}"
  "system|prefix|/var|${SYSTEM_HINT}"
)

# Prints "kind<TAB>hint" for the first rule that matches the path.
classify_path() {
  local p="$1" rule kind how text hint
  for rule in "${RULES[@]}"; do
    IFS='|' read -r kind how text hint <<< "${rule}"
    case "${how}" in
      exact) [[ "${p}" == "${text}" ]] || continue ;;
      prefix) [[ "${p}" == "${text}"* ]] || continue ;;
      suffix) [[ "${p}" == *"${text}" ]] || continue ;;
      contains) [[ "${p}" == *"${text}"* ]] || continue ;;
      *) continue ;;
    esac
    printf '%s\t%s\n' "${kind}" "${hint}"; return 0
  done
  printf 'unknown\tlook, then decide\n'
}

# The shared check sees a chain by its processes, whatever unit or shell started it.
build_running() {
  # shellcheck source=../scripts/01-core/disk-guard.sh
  source "$(dirname "${BASH_SOURCE[0]}")/../scripts/01-core/disk-guard.sh"
  if [ -n "$(_disk_guard_busy_builds)" ]; then return 0; fi
  return 1
}

# Turns KiB into a short size with K, M, G or T.
human() {
  awk -v k="$1" 'BEGIN { split("K M G T", u, " "); i = 1; while (k >= 1024 && i < 4) { k /= 1024; i++ } printf "%.1f%s", k, u[i] }'
}

# Prints "KiB<TAB>path" for each folder down to DEPTH under every root, on that root's filesystem.
scan_roots() {
  local r
  for r in "${ROOTS[@]}"; do
    # du exits 1 on any unreadable folder; the rest of the listing still counts.
    du -xk -d "${DEPTH}" "${r}" 2>/dev/null || true
  done
}

report() {
  local kib path kind hint root
  for root in / "${ROOTS[@]}"; do df -h --output=target,avail,pcent "${root}" 2>/dev/null | tail -n +2; done \
    | awk '!seen[$1]++ { print "Free space on " $1 ": " $2 " free, " $3 " used" }'
  if build_running; then echo "Build running: yes"; else echo "Build running: no"; fi
  echo "Roots: ${ROOTS[*]}, depth ${DEPTH}"
  while IFS=$'\t' read -r kib path; do
    IFS=$'\t' read -r kind hint < <(classify_path "${path}")
    printf '%9s  [%s]  %s\n' "$(human "${kib}")" "${kind}" "${path}"
    printf '%11s%s\n' '' "${hint}"
  done < <(scan_roots | sort -rn | awk -v n="${TOP}" 'NR <= n')
  echo "Nothing was changed. Hints are suggestions; check each entry before you act."
}

if [ -n "${CLASSIFY}" ]; then
  classify_path "${CLASSIFY}"
  exit 0
fi
if [ "${#ROOTS[@]}" -eq 0 ]; then
  ROOTS=("${HOME}" /var /opt /usr)
  # du stays on one disk, so an image store with a disk of its own needs a root of its own.
  store="${HOME}/.local/share/containerd"
  if [ -d "${store}" ] && [ "$(stat -c %d "${store}")" != "$(stat -c %d "${HOME}")" ]; then ROOTS+=("${store}"); fi
fi
report
