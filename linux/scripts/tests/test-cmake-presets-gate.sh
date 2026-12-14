#!/usr/bin/env bash
# verify-cmake-presets.sh over the hub's base and over broken copies; the resolver itself: WindowsCMakePresets.Resolver.Tests.ps1. See cmake/README.md#presets
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
GATE="${TESTS_DIR}/../verify-cmake-presets.sh"
W="$(mktemp -d)"
trap 'rm -rf "${W}"' EXIT

# _base <file> <configure presets JSON>: a presets file holding exactly those configure presets.
_base() { printf '{"version": 10, "configurePresets": %s}\n' "$2" > "$1"; }

t_case "the hub's own base passes"
t_assert_eq 0 "$(t_rc bash "${GATE}")" "cmake/presets/KataglyphisPresets.json is the default subject"

t_case "a visible preset fails and is named"
_base "${W}/visible.json" '[{"name": "kataglyphis-a", "hidden": true}, {"name": "kataglyphis-b", "inherits": "kataglyphis-a"}]'
t_assert_eq 1 "$(t_rc bash "${GATE}" "${W}/visible.json")"
t_assert_contains "$(t_out bash "${GATE}" "${W}/visible.json")" "configure kataglyphis-b is visible"

t_case "a hidden preset outside the kataglyphis- names fails and is named"
_base "${W}/prefix.json" '[{"name": "kataglyphis-a", "hidden": true}, {"name": "debug", "hidden": true}]'
t_assert_eq 1 "$(t_rc bash "${GATE}" "${W}/prefix.json")"
t_assert_contains "$(t_out bash "${GATE}" "${W}/prefix.json")" "configure preset debug is not named kataglyphis-*"

t_case "a graph issue fails with the reader's own kind"
_base "${W}/parent.json" '[{"name": "kataglyphis-a", "hidden": true, "inherits": "kataglyphis-missing"}]'
t_assert_eq 1 "$(t_rc bash "${GATE}" "${W}/parent.json")"
t_assert_contains "$(t_out bash "${GATE}" "${W}/parent.json")" "cmake-presets: inherits:"

t_case "a file CMake would refuse fails"
printf '{"version": 10, "configurePresets": [{"name": "kataglyphis-a", "hidden": true}, {"name": "kataglyphis-a", "hidden": true}]}\n' \
  > "${W}/duplicate.json"
t_assert_eq 1 "$(t_rc bash "${GATE}" "${W}/duplicate.json")"
t_assert_contains "$(t_out bash "${GATE}" "${W}/duplicate.json")" 'Duplicate preset: "kataglyphis-a"'

t_case "without pwsh, or without the file, the gate refuses instead of passing"
mkdir -p "${W}/bin"
ln -s "$(command -v dirname)" "${W}/bin/dirname"
t_assert_eq 2 "$(t_rc env PATH="${W}/bin" "$(command -v bash)" "${GATE}")" "no pwsh is broken input, not a pass"
t_assert_contains "$(env PATH="${W}/bin" "$(command -v bash)" "${GATE}" 2>&1)" "pwsh is not on PATH"
t_assert_eq 2 "$(t_rc bash "${GATE}" "${W}/absent.json")" "a missing subject is broken input"

t_summary
