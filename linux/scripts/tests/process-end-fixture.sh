#!/usr/bin/env bash
# For suites whose processes must end by themselves; sourced after test-harness.sh.

# t_wait_gone <pid> [tries]: waits 0.1 s a try (default 100) for that process to end; rc 1 if it still runs. A zombie has ended: not every pid 1 reaps.
t_wait_gone() {
  local _i
  for _i in $(seq 1 "${2:-100}"); do
    kill -0 "$1" 2>/dev/null || return 0
    [ "$(ps -o state= -p "$1" 2>/dev/null)" != Z ] || return 0
    sleep 0.1
  done
  return 1
}

# t_assert_orphan_ends <pid file> <command...>: runs the command, then asserts that the process whose pid it left there ends by itself.
t_assert_orphan_ends() {
  local file="$1"
  shift
  { ( "$@" ) >/dev/null 2>&1 || true; } 2>/dev/null
  t_assert_ok test -n "$(cat "${file}")"
  t_assert_ok t_wait_gone "$(cat "${file}")"
  t_stop_children "$(cat "${file}")"
}
