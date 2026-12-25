#!/usr/bin/env bash
# Sourced by reclaim-build-space.sh: below the Windows drive's floor, Rust build trees go after hours instead of days: docs/automatic-reclaim.md#rust-build-trees-on-a-short-drive

RUST_TREE_AGE_HOURS=6

# 0 when it took the argument; the caller checks the values afterwards.
rust_tree_parse_arg() {
  case "$1" in
    --rust-tree-age-hours=*) RUST_TREE_AGE_HOURS="${1#*=}" ;;
    *) return 1 ;;
  esac
}

rust_tree_args_valid() { _disk_guard_positive_integer "${RUST_TREE_AGE_HOURS}"; }

# 0 when <tree> is a cargo target folder without a picture or a log near its top, which would be a result somebody wants to read.
is_plain_rust_tree() {
  local results
  [ -f "$1/debug/.cargo-lock" ] || [ -f "$1/release/.cargo-lock" ] || return 1
  results="$(find "$1" -maxdepth 2 -type f \( -iname '*.png' -o -iname '*.jpg' -o -iname '*.log' \) -print -quit 2>/dev/null)" || return 1
  if [ -n "${results}" ]; then return 1; fi
}

reclaim_rust_trees() {
  # No such drive means no WSL host.
  [ -d "${WINDOWS_DRIVE}" ] || return 0
  if drive_has_floor "${WINDOWS_DRIVE}" "${WINDOWS_MIN_FREE_GB}"; then return 0; fi
  say "step rust_trees (${WINDOWS_DRIVE} is below its ${WINDOWS_MIN_FREE_GB}G floor)"
  remove_build_trees "Rust build tree" "${RUST_TREE_AGE_HOURS} hours" is_plain_rust_tree
}
