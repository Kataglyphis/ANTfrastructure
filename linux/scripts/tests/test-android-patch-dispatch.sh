#!/usr/bin/env bash
# Records patch argv and status with a fake bash; no patch tool, SDK or build runs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
PREAMBLE="${1:-${TESTS_DIR}/../03-media/android-build-preamble.sh}"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
scripts="$work/scripts"
driver="$scripts/03-media/build/gstreamer/android/driver.sh"
helper="$scripts/03-media/android-build-preamble.sh"
project="$work/project with spaces"
mkdir -p "$(dirname "$driver")" "$project"
t_fn_src "$PREAMBLE" android_apply_patch > "$helper"
cat > "$driver" <<'DRIVER'
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$1"
layout="$2" patch_status="$3" trace="$4"
cd "$5"
function [ {
  if [[ "$1" = -f && "$2" = /opt/scripts/core/apply-patch.sh ]]; then
    if [[ "$layout" = container ]]; then return 0; fi
    return 1
  fi
  builtin [ "$@"
}
bash() { printf '%s\n' "$#" "$@" > "$trace"; return "$patch_status"; }
DRIVER
printf 'android_apply_patch project/001-fix.patch "$(pwd)" "a fix"\nprintf "FINISHED\\n"\n' >> "$driver"

for layout in container repository; do
  for scenario in complete failed-patch; do
    t_case "$layout patch dispatch: $scenario"
    patch_status=0 expected_status=0
    if [ "$scenario" = failed-patch ]; then patch_status=7; expected_status=7; fi
    trace="$work/trace"
    rm -f "$trace"
    status=0
    output="$(bash "$driver" "$helper" "$layout" "$patch_status" "$trace" "$project" 2>&1)" || status=$?
    t_assert_eq "$expected_status" "$status"
    expected_output=FINISHED
    [ "$scenario" != failed-patch ] || expected_output=''
    t_assert_eq "$expected_output" "$output" 'selected patch failure remains fatal'
    prefix="$scripts"
    [ "$layout" != container ] || prefix=/opt/scripts
    expected="$(printf '%s\n' 4 "$prefix/core/apply-patch.sh" "$prefix/patches/project/001-fix.patch" "$project" 'a fix')"
    if [ "$layout" = repository ]; then expected="${expected/\/core\//\/01-core\/}"; fi
    t_assert_eq "$expected" "$(cat "$trace")" 'tool, patch, target and description retain exact argv'
  done
done
t_summary
