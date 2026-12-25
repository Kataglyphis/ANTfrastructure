#!/usr/bin/env bash
# A fake Windows drive and fake build volumes: pins which Rust build trees go early, and that nothing else does.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/reclaim-fixture.sh"
work="$(reclaim_fixture_init "$@" | sed -n 1p)"
vols="${work}/vols" bb="${work}/vols/bb-build"
reclaim_fixture_idle "${work}/bin"
reclaim_fixture_nerdctl "${work}/bin"
# The WSL disk has room; only the Windows drive is short.
# shellcheck disable=SC2016 # the fake expands these when it runs
printf '%s\n' '#!/bin/bash' 'free=900' 'if [[ $* = *"${FAKE_DRIVE}"* ]]; then free="${FAKE_WIN_FREE}"; fi' 'echo Avail; echo "${free}G"' > "${work}/bin/df"
chmod +x "${work}/bin/df"

# tree <name> <age> <file>...: a tree whose files and folders were all written <age> ago.
tree() {
  local dir="${bb}/$1" age="$2" file
  shift 2
  for file in "$@"; do mkdir -p "$(dirname "${dir}/${file}")"; : > "${dir}/${file}"; done
  find "${dir}" -exec touch -d "${age} ago" {} +
}

fixture() {
  rm -rf "${vols}" "${work}/c"
  mkdir -p "${work}/c"
  tree rust-idle '8 hours' debug/.cargo-lock debug/deps/a.rlib debug/build/x/out/config.log
  tree rust-release '8 hours' release/.cargo-lock
  tree rust-recent '4 hours' debug/.cargo-lock
  tree rust-deep '8 hours' debug/.cargo-lock debug/deps/b.rlib
  touch "${bb}/rust-deep/debug/deps/b.rlib"
  tree rust-pictures '8 hours' debug/.cargo-lock debug/arena.png
  tree rust-logs '8 hours' debug/.cargo-lock run.log
  tree cmake '8 hours' CMakeCache.txt
  tree pictures '8 hours' arena.png
  : > "${work}/calls"
}

# run_reclaim <free GB on the drive> <args> [VAR=value...]: a fresh fixture, then sets out and rc.
run_reclaim() {
  local free="$1" args="$2"
  shift 2
  fixture
  rc=0
  # shellcheck disable=SC2086 # one argument per word
  out="$(reclaim_fixture_run "${work}" FAKE_DRIVE="${work}/c" FAKE_WIN_FREE="${free}" FAKE_VOLROOT="${vols}" FAKE_VOLUMES=bb-build \
    FAKE_MOUNT_NAME= FAKE_MOUNT_SOURCE=/srv/data "$@" -- --windows-drive="${work}/c" ${args} 2>&1)" || rc=$?
}
left() { (cd "${bb}" && printf '%s\n' *) | tr '\n' ' '; }
all="cmake pictures rust-deep rust-idle rust-logs rust-pictures rust-recent rust-release "

t_case "a short drive takes idle Rust trees and keeps results, fresh trees and other builds"
run_reclaim 50 --rust-trees-only
t_assert_eq 0 "${rc}" "exit status"
t_assert_eq "cmake pictures rust-deep rust-logs rust-pictures rust-recent " "$(left)" "what stays"
t_assert_contains "${out}" "unwritten for 6+ hours): bb-build:rust-idle"

t_case "a drive above its floor keeps every tree"
run_reclaim 150 --rust-trees-only
t_assert_eq "${all}" "$(left)" "what stays"

t_case "--rust-trees-only runs no other step"
run_reclaim 50 --rust-trees-only
t_assert_eq 1 "$(grep -c "\] step " <<< "${out}")" "one step ran"

t_case "the daily run with --windows takes them too"
run_reclaim 50 ""
t_assert_eq "cmake pictures rust-deep rust-logs rust-pictures rust-recent " "$(left)" "what stays"
t_assert_contains "${out}" "step stale_build_trees"

t_case "a mounted volume keeps every tree, an unrelated container does not"
run_reclaim 50 --rust-trees-only FAKE_CONTAINERS=c1 FAKE_MOUNT_NAME=bb-build
t_assert_eq "${all}" "$(left)" "what stays beside the volume's container"
run_reclaim 50 --rust-trees-only FAKE_CONTAINERS=c1
t_assert_eq no "$(exists "${bb}/rust-idle")" "the idle tree goes beside an unrelated one"

t_case "--rust-tree-age-hours moves the limit"
run_reclaim 50 "--rust-trees-only --rust-tree-age-hours=2"
t_assert_eq no "$(exists "${bb}/rust-recent")" "four hours is idle under a two-hour limit"
run_reclaim 50 "--rust-trees-only --rust-tree-age-hours=0"
t_assert_eq 2 "${rc}" "zero hours is refused"
t_assert_eq "${all}" "$(left)" "and removes nothing"

t_case "a dry run removes nothing"
run_reclaim 50 "--rust-trees-only --dry-run"
t_assert_contains "${out}" "would remove Rust build tree ("
t_assert_eq "${all}" "$(left)" "what stays"

t_case "a host without the Windows drive is left alone"
run_reclaim 50 "--rust-trees-only --windows-drive=${work}/none"
t_assert_eq 0 "${rc}" "exit status"
t_assert_eq "${all}" "$(left)" "what stays"

t_case "the hourly unit runs this step alone"
t_assert_grep "$(dirname "${BASH_SOURCE[0]}")/../../host-config/reclaim-rust-trees.service" 'reclaim-build-space\.sh --rust-trees-only$'

t_summary
