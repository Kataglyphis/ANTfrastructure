#!/usr/bin/env bash
# run-tests.sh — every test-*.sh in its own bash process, so no suite leaks env or functions into the next.
set -uo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/lib-ordered-jobs.sh
source "${TESTS_DIR}/../lib-ordered-jobs.sh"

# --root <repo> [--lane]: the script suites of a repository that mounts the hub. See docs/test-tiers.md#a-consumers-script-suites
ROOT=""
LANE=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) [ -d "${2:-}" ] || { echo "run-tests: --root needs a repository, not '${2:-}'" >&2; exit 2; }
      ROOT="$(cd "$2" && pwd)"; shift 2 ;;
    --lane) LANE=1; shift ;;
    *) echo "usage: run-tests.sh [--root <repo> [--lane]]" >&2; exit 2 ;;
  esac
done
# The selector reads only the hub's tree, and the checkout to guard is the one under test.
if [ -n "${ROOT}" ]; then unset RUN_TESTS_RANGE RUN_TESTS_BUDGET; cd "${ROOT}" || exit 2; fi

# A fixture that misses its temp repo acts on the checkout the run started in: docs/linux-cross-failures.md#a-push-leaves-the-repo-bare-corebare-and-coreworktree-do-not-make-sense
_repo_state() {
  printf '%s|%s|%s' "$(git config --bool core.bare 2>/dev/null)" "$(git symbolic-ref -q HEAD 2>/dev/null)" "$(git rev-parse -q --verify HEAD 2>/dev/null)"
}
_REPO_STATE="$(_repo_state)"
FAILED=()
SKIPPED=()
SUITES=0
TOTAL_ASSERTS=0
# Only a Git Bash host may skip (t_skip_unless, exit 77); on Linux, where CI runs, every suite must run.
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) SKIP_OK=1 ;; *) SKIP_OK=0 ;; esac
# Git Bash lacks what a consumer's suites build packages with; they run in the CI image there, as the push hook's gates do.
if [ "${SKIP_OK}" -eq 1 ] && [ -n "${ROOT}" ] && [ -f scripts/linux/run-in-container.sh ]; then
  set -- --root .
  [ "${LANE}" -eq 0 ] || set -- "$@" --lane
  exec bash scripts/linux/run-in-container.sh bash "${TESTS_DIR#"${ROOT}/"}/run-tests.sh" "$@"
fi
# Windows' python writes its code page, not UTF-8, into a pipe; the suites compare UTF-8 text.
[ "${SKIP_OK}" -eq 0 ] || export PYTHONUTF8="${PYTHONUTF8:-1}"
# RUN_TESTS_JOBS: suites at once, default one per CPU; 1 runs them in turn.
JOBS="$(oj_count RUN_TESTS_JOBS)" || exit 2
# A hung suite is killed with its children after RUN_TESTS_SUITE_TIMEOUT; an interrupted run takes every running suite down.
export OJ_TIMEOUT="${RUN_TESTS_SUITE_TIMEOUT:-900}"
# One TMPDIR per suite names the leak and ignores other users of /tmp; not covered: a suite that writes /tmp by name or clears TMPDIR.
_RUN_TMP="$(mktemp -d "${TMPDIR:-/tmp}/run-tests.XXXXXX")" || exit 2
trap 'oj_reap; rm -rf "${_RUN_TMP}"' EXIT
# Deliberate tool caches outlive a suite, so they stay outside its TMPDIR.
export HADOLINT_CACHE_DIR="${HADOLINT_CACHE_DIR:-${TMPDIR:-/tmp}}" ACTIONLINT_CACHE_DIR="${ACTIONLINT_CACHE_DIR:-${TMPDIR:-/tmp}}"

# RUN_TESTS_TIER: unit, integration or all; only a '# test-tier: integration' line makes a suite integration. See docs/test-tiers.md
TIER="${RUN_TESTS_TIER:-all}"
case "${TIER}" in unit | integration | all) ;; *) echo "run-tests: RUN_TESTS_TIER is unit, integration or all, not '${TIER}'" >&2; exit 2 ;; esac
# RUN_TESTS_SHARD: K/N runs every Nth selected suite from the Kth, K from 0. See docs/test-tiers.md#shares-for-parallel-jobs
SHARD="${RUN_TESTS_SHARD:-0/1}"
if ! [[ "${SHARD}" =~ ^(0|[1-9][0-9]*)/([1-9][0-9]*)$ ]] || [ "${SHARD%/*}" -ge "${SHARD#*/}" ]; then
  echo "run-tests: RUN_TESTS_SHARD is K/N with K from 0 to N-1, not '${SHARD}'" >&2
  exit 2
fi
SELECTED=0
# RUN_TESTS_BUDGET: the pre-push hook's seconds on a slow host; the suites past it are CI's. See docs/push-budget.md
: "${RUN_TESTS_BUDGET:=}"
# RUN_TESTS_RANGE: space-separated git ranges; only test_impact.py's suites run, and a selector that fails runs every suite.
declare -A PICKED=()
if [ -n "${RUN_TESTS_RANGE:-}" ]; then
  _sel_args=(--tier "${TIER}")
  read -r -a _ranges <<< "${RUN_TESTS_RANGE}"
  for _r in "${_ranges[@]}"; do _sel_args+=(--range "${_r}"); done
  [ -z "${RUN_TESTS_BUDGET}" ] || _sel_args+=(--budget "${RUN_TESTS_BUDGET}")
  # shellcheck disable=SC2086 # PREFLIGHT_PYTHON may be a command line
  if _sel="$(${PREFLIGHT_PYTHON:-python3} "${TESTS_DIR}/../test_impact.py" select "${_sel_args[@]}")" && [ -n "${_sel}" ]; then
    # Windows python writes CRLF into the pipe; an unstripped CR keeps every key from matching a suite basename.
    while IFS= read -r _name; do PICKED["${_name%$'\r'}"]=1; done <<< "${_sel}"
  else
    echo "run-tests: the selector failed or picked nothing; running every suite" >&2
  fi
fi
# RUN_TESTS_ONLY: these suite files and no other; a name that matches none leaves nothing to run, which fails.
for _name in ${RUN_TESTS_ONLY:-}; do PICKED["${_name}"]=1; done
# A suite that drives run-tests.sh itself must not inherit this run's selection.
unset RUN_TESTS_RANGE RUN_TESTS_TIER RUN_TESTS_ONLY RUN_TESTS_BUDGET RUN_TESTS_SHARD

SUITE_NAMES=()
if [ -n "${ROOT}" ]; then
  # shellcheck source=linux/scripts/lib/suite-inventory.sh
  source "${TESTS_DIR}/../lib/suite-inventory.sh"
  suite_inventory "${ROOT}" "${LANE}" || FAILED+=("suite inventory")
else
  SUITES_HERE=("${TESTS_DIR}"/test-*.sh)
fi
# The directories the host trusts stay trusted, or git refuses a checkout that a container mounts from Windows.
_safe_dirs="$(git config --global --get-regexp '^safe\.directory$' 2>/dev/null | sed 's/^[^ ]* /\tdirectory = /' || true)"
for suite in "${SUITES_HERE[@]}"; do
  [ -f "${suite}" ] || continue
  [ "$(basename "${suite}")" = "test-harness.sh" ] && continue   # the harness, not a suite
  [ "${#PICKED[@]}" -eq 0 ] || [ -n "${PICKED[$(basename "${suite}")]:-}" ] || continue
  if [ "${TIER}" != all ]; then
    _tier=unit
    if grep -qx '# test-tier: integration' "${suite}"; then _tier=integration; fi
    [ "${_tier}" = "${TIER}" ] || continue
  fi
  SELECTED=$((SELECTED + 1))
  [ "$(((SELECTED - 1) % ${SHARD#*/}))" -eq "${SHARD%/*}" ] || continue
  mkdir "${_RUN_TMP}/${#SUITE_NAMES[@]}" || exit 2
  _run=(bash)
  # shellcheck disable=SC2206 # PREFLIGHT_PYTHON may be a command line
  [ "${suite}" = "${suite%.py}" ] || _run=(${PREFLIGHT_PYTHON:-python3} -I)
  # A suite that skips the harness still runs subjects that write `git config --global`, and commits that start git's maintenance.
  printf '[maintenance]\n\tauto = false\n[safe]\n%s\n' "${_safe_dirs}" > "${_RUN_TMP}/${#SUITE_NAMES[@]}.gitconfig"
  oj_add env "TMPDIR=${_RUN_TMP}/${#SUITE_NAMES[@]}" "GIT_CONFIG_GLOBAL=${_RUN_TMP}/${#SUITE_NAMES[@]}.gitconfig" "${_run[@]}" "${suite}"
  SUITE_NAMES+=("$(basename "${suite}")")
done

# <i> <rc> <log>: one suite's block and verdict; ordered-jobs calls it in name order.
_report() {
  local name="${SUITE_NAMES[$1]}" _out _n _left _now
  _out="$(cat "$3")"
  printf '== %s ==\n' "${name}"
  SUITES=$((SUITES + 1))
  printf '%s\n' "${_out}"
  [ "$2" -ne 124 ] || printf '  TIMEOUT: killed after %ss (RUN_TESTS_SUITE_TIMEOUT)\n' "${OJ_TIMEOUT}"
  _now="$(_repo_state)"
  if [ "${_now}" != "${_REPO_STATE}" ]; then
    printf '  REPO CHANGED: %s went from %s to %s (core.bare|HEAD ref|HEAD commit) by this report\n' "${PWD}" "${_REPO_STATE}" "${_now}"
    FAILED+=("${name}")
    _REPO_STATE="${_now}"
  fi
  if [ "$2" -eq 77 ] && [ "${SKIP_OK}" -eq 1 ]; then
    SKIPPED+=("${name}")
  elif [ "$2" -ne 0 ]; then
    FAILED+=("${name}")
  else
    # Summed from the harness's "N assertion(s) passed" lines.
    _n="$(printf '%s\n' "${_out}" | sed -n 's/^  \([0-9][0-9]*\) assertion(s) passed$/\1/p' | tail -1)"
    TOTAL_ASSERTS=$((TOTAL_ASSERTS + ${_n:-0}))
    _left="$(find "${_RUN_TMP}/$1" -mindepth 1 -maxdepth 1 -printf '%f ' 2>/dev/null || true)"
    if [ -n "${_left}" ]; then
      printf '  LEFTOVER: this suite left in TMPDIR: %s(use t_mktemp or t_private_tmpdir)\n' "${_left}"
      FAILED+=("${name}")
    fi
  fi
  rm -rf "${_RUN_TMP:?}/$1" "${_RUN_TMP:?}/$1.gitconfig"
}
# See docs/gate-operations.md#the-gates-run-side-by-side.
if ! oj_run "${JOBS}" _report; then
  printf 'ordered-job runner failed; refusing a green summary\n' >&2
  exit 1
fi

# Listed before the verdict, so a red run still says how much it never ran.
for suite in "${SKIPPED[@]}"; do
  printf '\nskipped on this host: %s (its SKIP line above names what the host lacks)' "${suite}"
done
if [ "${#FAILED[@]}" -gt 0 ]; then
  printf '\n%d suite(s) failed: %s\n' "${#FAILED[@]}" "${FAILED[*]}" >&2
  exit 1
elif [ "${#SUITE_NAMES[@]}" -eq 0 ] && [ "${SELECTED}" -gt 0 ]; then
  printf '\nShare %s holds none of the %d selected suite(s); the other shares run them.\n' "${SHARD}" "${SELECTED}"
elif [ "$((SUITES - ${#SKIPPED[@]}))" -eq 0 ]; then
  printf '\nNo linux script test suites ran successfully (discovered: %d, skipped: %d).\n' "${SUITES}" "${#SKIPPED[@]}" >&2
  exit 1
else
  # The aggregate makes a coverage collapse visible ("24 suites, 3 assertions" reads as the alarm it is).
  printf '\nAll linux script test suites passed (%d suites, %d assertions).\n' "$((SUITES - ${#SKIPPED[@]}))" "${TOTAL_ASSERTS}"
fi
