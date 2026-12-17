#!/usr/bin/env bash
# SC2155 misses `${y:-$(cmd)}`, and lint-shell.sh fails only on errors; see docs/windows-script-failures.md#a-declaration-that-masks-its-commands-exit-status
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
source "${TESTS_DIR}/gate-tree.sh"
GATE="${TESTS_DIR}/../verify_masked_assignments.py"
PY="${PREFLIGHT_PYTHON:-python3}"

t_case "the gate passes on the frozen tree"
t_assert_ok "${PY}" "${GATE}"

t_case "shellcheck really is blind to the \${y:-\$(cmd)} form"
_t="$(mktemp)"; printf 'f() {\n  local b="${B:-$(date)}"\n  echo "${b}"\n}\n' > "${_t}"
t_assert_eq "0" "$(shellcheck -S warning -f gcc "${_t}" 2>/dev/null | grep -c -e SC2155)" \
  "if this ever fires, shellcheck improved and the gate can narrow"
rm -f "${_t}"

t_case "the gate is registered in preflight"
t_assert_contains "$(cat "${TESTS_DIR}/../preflight.sh")" "masked-decls" \
  "an unwired gate is not a gate"

t_case "the allowlist keys on file+variable, not line number"
t_assert_eq "0" "$(grep -c -E '\t[0-9]+\t' "${TESTS_DIR}/../masked-assignments.allow")" \
  "a line number would re-flag every site whenever something above it moves"

# The cases above run on the real tree, so only gate_root_arm reaches --root.
t_case "--root grades the named tree, and reads its freeze file"
_root_subject=$'f() {\n  local b="${B:-$(date)}"\n  echo "${b}"\n}'
gate_root_arm "${PY}" "${GATE}" "${_root_subject}" masked-assignments.allow $'zz-sentinel.sh\tZZ_SENTINEL' ZZ_SENTINEL

t_case "a failed target-triplet lookup stops the real pkg-config resolver under errexit"
_src="$(t_fn_src "${TESTS_DIR}/../01-core/cross-apt.sh" cross_pkg_config_libdir)" || exit 1
_body="${_src}"$'\ncross_target_triplet() { return 37; }\ncross_pkg_config_libdir\nexit 0\n'
t_assert_eq "37" "$(t_rc bash -e -c "${_body}")" \
  "a declaration must not turn the failed lookup into an apparently successful search"

t_summary
