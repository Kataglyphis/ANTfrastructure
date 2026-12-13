#!/usr/bin/env bash
# renovate-local.sh runs bump_versions.py in the same call: --check on report, --write (+ sync) on apply. docs/dependency-updates.md#the-sweep-rides-the-renovate-call
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
_local="$(cat "${TESTS_DIR}/../renovate-local.sh")"
_cli="$(cat "${TESTS_DIR}/../renovate-cli.sh")"

t_case "both modes end in the sweep, after Renovate's own halves"
t_assert_contains "${_local}" '  report) run_report; report_default_submodules; report_lock_maintenance; report_pin_sweep; report_flet_lock; report_pin_coverage ;;' "report ends in --check, then the coverage summary"
t_assert_contains "${_local}" '  apply)  run_report; report_default_submodules; report_lock_maintenance; run_apply; apply_pin_sweep; apply_flet_lock; report_pin_coverage ;;' "apply writes after run_apply, then the coverage summary"

t_case "the report half fails loudly on an incomplete check; the apply half exits 2 and keeps Renovate's writes"
t_assert_contains "${_local}" '"${PY_BIN}" "${tool}" --check ${APPROVE:+--approve "${APPROVE}"} || err "the versions.env sweep could not check every key' "a failed lookup is never 'up to date'"
t_assert_contains "${_local}" '"${PY_BIN}" "$1" --write ${APPROVE:+--approve "${APPROVE}"} || return $?' "a failed write stops before the derived files sync"
t_assert_contains "${_local}" '"${PY_BIN}" "${TARGET}/docs/scripts/sync_versions.py" --write' "then sync the derived files"
t_assert_contains "${_local}" '  EXIT_CODE=${EXIT_REFUSED}' "a failed sweep is a refused update, not a rolled-back run"
t_assert_contains "${_local}" '[ "${DRY_RUN}" = 0 ] || { note ""; note "${dry}"; return 0; }' "a dry run writes nothing: the one guard in the apply step, before any command"
t_assert_contains "${_local}" '_apply_step "dry run: bump_versions.py --write and sync_versions.py --write would follow"' "the sweep names its dry run and hands its write to that guard"
t_assert_contains "${_local}" '_pin_sweep_write "${tool}"' "the sweep's write is the command that guard runs"

t_case "the coverage summary names what the call cannot move, and an unclassified pin refuses the run"
t_assert_contains "${_local}" '"${PY_BIN}" "${tool}" --audit-coverage --coverage-brief && return 0' "the brief audit runs on the swept tree"
t_assert_contains "${_local}" '[ -f "$(dirname "${tool}")/bump_coverage.py" ] || return 0' "a tree that predates the audit skips it"

t_case "--no-bump is a local flag, and a tree without the tool (a consumer) skips the sweep"
t_assert_contains "${_cli}" '    local:--no-bump) assign_renovate_options BUMP 0 ;;' "the flag"
t_assert_contains "${_local}" '  [ "${BUMP}" = 1 ] || return 1' "honoured by the selector"
t_assert_contains "${_local}" '  [ -f "${TARGET}/docs/scripts/bump_versions.py" ] || return 1' "consumers have no versions.env sweep"

t_case "--approve rides both halves of the sweep, and a run without the sweep refuses it before Renovate starts"
t_assert_contains "${_cli}" '[ "${flavor}" != local ] || values[--approve]=APPROVE' "a local option with a value"
t_assert_contains "${_local}" $'assert_no_wreckage\ncheck_approve_target\ndetect_managers' "checked before any scan"
eval "$(sed -n '/^pin_sweep_tool() {$/,/^}$/p;/^check_approve_target() {$/,/^}$/p' "${TESTS_DIR}/../renovate-local.sh")"
err() { printf 'ERR %s\n' "$*"; return 1; }
_w="$(mktemp -d)"
mkdir -p "${_w}/docs/scripts" && : > "${_w}/docs/scripts/bump_versions.py"
t_assert_eq "rc=0" "$(TARGET="${_w}" BUMP=1 APPROVE=WIX_VERSION check_approve_target; echo "rc=$?")" "the sweep is there to carry it"
t_assert_contains "$(TARGET="${_w}" BUMP=0 APPROVE=WIX_VERSION check_approve_target)" "ERR --approve WIX_VERSION: only the versions.env sweep moves an approved pin"
t_assert_contains "$(TARGET=/nonexistent BUMP=1 APPROVE=WIX_VERSION check_approve_target)" "ERR --approve WIX_VERSION"
t_assert_eq "rc=0" "$(TARGET=/nonexistent BUMP=0 APPROVE='' check_approve_target; echo "rc=$?")" "no approval, nothing to check"
rm -rf "${_w}"

t_summary
