#!/usr/bin/env bash
# [--platform P] [--repo DIR] <image>: the T1 gates and the Ansible checks inside a gates image, offline, over a clean copy of HEAD; see docs/gates-image.md#the-in-image-gate-run
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
NERDCTL_BIN="${NERDCTL_BIN:-nerdctl}"
# The mutation gate and the suite run are T2; the last two run PowerShell, and the image has no pwsh.
T1_SKIP="mutations,script-tests,cmake-presets,powershell-lint"

err() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

platform=""
# Every option takes a value, so the loop consumes pairs until the image.
while [ "${1#--}" != "${1:-}" ]; do
  [ "$#" -ge 2 ] || err "$1 needs a value"
  case "$1" in
    --platform) platform="$2" ;;
    --repo) REPO_ROOT="$(cd "$2" && pwd)" ;;
    *) err "unknown option: $1" ;;
  esac
  shift 2
done
image="${1:?usage: check-gates-image.sh [--platform P] [--repo DIR] <image>}"

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
# A committed copy, not the checkout: the blob gates read HEAD, and a worktree's .git file points outside the mount.
git -C "${REPO_ROOT}" archive --format=tar HEAD | tar -x -C "${work}"
git -C "${work}" init -q
# An empty base commit as origin/develop, so the blob gates grade every file; origin names the hub the convention gates key on.
_commit() { git -C "${work}" -c user.name=gates-image -c user.email=gates-image@localhost -c core.hooksPath=/dev/null commit -q "$@"; }
_commit --allow-empty -m base
git -C "${work}" update-ref refs/remotes/origin/develop HEAD
git -C "${work}" add -A
_commit -m "gates image check"
git -C "${work}" remote add origin "$(git -C "${REPO_ROOT}" remote get-url origin 2>/dev/null || printf 'https://github.com/Kataglyphis/ANTfrastructure.git')"
git -C "${work}" config core.hooksPath linux/host-config/git-hooks

args=(run --rm --network none --user 0:0 -e HOME=/tmp -e PREFLIGHT_SKIP="${T1_SKIP}" -e UV_OFFLINE=1 -v "${work}:/workspace" -w /workspace)
[ -z "${platform}" ] || args+=(--platform "${platform}")
# Root inside a rootless container is the host user, the only uid that can write the bind-mounted copy.
"${NERDCTL_BIN}" "${args[@]}" "${image}" bash linux/scripts/preflight.sh
# Preflight reads the playbooks as text; this runs them, and offline a pin the image lacks cannot be installed.
"${NERDCTL_BIN}" "${args[@]}" "${image}" bash linux/ansible/scripts/check-playbooks.sh
