#!/usr/bin/env bash
# Read docs/dependency-updates.md#before-you-change-the-script before changing this driver.

# Callers branch on exit status; see docs/dependency-updates.md#what-a-caller-branches-on.
set -uo pipefail

_renovate_usage() {
  cat <<'HELP'
# renovate-local.sh - Renovate finds manifest updates; live remote HEADs locate submodule tips.
# Before changing it, read docs/dependency-updates.md#before-you-change-the-script
# Usage:
#   renovate-local.sh [--refresh] [<root>]        report what is behind (default)
#   renovate-local.sh --apply [--dry-run] <root>  update gitlinks, manifests and locks
#   --apply initializes direct submodules and checks out each remote default tip.
#   renovate-local.sh --managers <csv> <root>     default: whatever the tree HAS
#   --submodule-path <path>                       select one exact direct gitlink; repeatable
#   renovate-local.sh --print-bin                 the resolved renovate.js
#   --no-bump                                     skip the versions.env sweep (bump_versions.py) a hub run adds
#   --approve <KEY,...>                           owner-approved pins the sweep moves past their lock in this call
#   renovate-fleet.sh beside this one runs it over EVERY repo the family has
#   Every live run installs npm's latest Renovate CLI before the dependency scan.

# Exit codes -- branch on these, never on the text:
#   0  every selected update is now at its new value, or already was
#   1  the run could not complete; anything written (manifests, lockfiles,
#      gitlinks) was put back, so the tree is as it was
#   2  the run completed and the tree is consistent, but at least one reported
#      update was NOT applied; a human applies those
#   130/143/129/141  SIGINT / SIGTERM / SIGHUP / SIGPIPE, undone first (on_signal)
# What each code promises about the tree:
# docs/dependency-updates.md#what-a-caller-branches-on
HELP
}


# Only report_refusals() raises EXIT_CODE to 2; err() exits 1 directly.
EXIT_REFUSED=2
EXIT_CODE=0

# Sourced first, since everything below reports through it; the argument signs fatal messages.
# shellcheck source=renovate-say.sh
. "$(dirname "${BASH_SOURCE[0]}")/renovate-say.sh" renovate-local.sh \
  || { printf 'renovate-local.sh: cannot load renovate-say.sh beside me\n' >&2; exit 1; }

HUB_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Parsed, never sourced: the Node and Renovate pins sit in tool-pins.env, which no image build reads.
# shellcheck source=01-core/load-versions-env.sh disable=SC1091
. "${HUB_ROOT}/linux/scripts/01-core/load-versions-env.sh" 2>/dev/null \
  && [ -f "${HUB_ROOT}/linux/scripts/01-core/tool-pins.env" ] \
  && load_versions_env "${HUB_ROOT}/linux/scripts/01-core/tool-pins.env" \
  || err "cannot read the version pins at linux/scripts/01-core/tool-pins.env"

# shellcheck source=01-core/platform.sh disable=SC1091
. "${HUB_ROOT}/linux/scripts/01-core/platform.sh" 2>/dev/null \
  || err "cannot load 01-core/platform.sh (needed for arch_normalize)"

: "${RENOVATE_NODE_VERSION:?RENOVATE_NODE_VERSION missing from tool-pins.env}"
: "${RENOVATE_VERSION:?RENOVATE_VERSION missing from tool-pins.env}"

MODE=report
MANAGERS=""            # empty means: detect from the tree (see detect_managers)
MGR_DEFAULT_OFF=""
TARGET=""
# shellcheck disable=SC2034 # Used by the sourced option and submodule modules.
SELECTED_SUBMODULES=()
DRY_RUN=0
REFRESH=0
BUMP=1
APPROVE=""

# shellcheck source=renovate-cli.sh
. "$(dirname "${BASH_SOURCE[0]}")/renovate-cli.sh" || err "cannot load renovate-cli.sh beside me"
parse_renovate_options local _renovate_usage "repo root" TARGET "$@"

# shellcheck source=renovate-git.sh
. "$(dirname "${BASH_SOURCE[0]}")/renovate-git.sh" || err "cannot load renovate-git.sh beside me"
resolve_renovate_root TARGET

# A saved report JSON and resolved config let --apply run offline, with nothing bootstrapped.
INJECTED_REPORT="${RENOVATE_LOCAL_REPORT:-}"
INJECTED_CONFIG="${RENOVATE_LOCAL_CONFIG:-}"

# A missing GitHub token makes hosted lookups incomplete while still leaving a green report.
resolve_github_token() {
  local _gh_bin=""
  if [ -z "${GITHUB_COM_TOKEN:-}" ]; then
    GITHUB_COM_TOKEN="${GH_TOKEN:-}"
  fi
  if [ -z "${GITHUB_COM_TOKEN:-}" ]; then
    _gh_bin="$(renovate_github_cli)" || _gh_bin=""
    if [ -n "${_gh_bin}" ]; then
      GITHUB_COM_TOKEN="$("${_gh_bin}" auth token 2>/dev/null)" || GITHUB_COM_TOKEN=""
      GITHUB_COM_TOKEN="${GITHUB_COM_TOKEN%$'\r'}"
    fi
  fi
  [ -n "${GITHUB_COM_TOKEN:-}" ] || err "GitHub lookups need GITHUB_COM_TOKEN, GH_TOKEN or 'gh auth login'; refusing an incomplete report"
  export GITHUB_COM_TOKEN
}
if [ -z "${INJECTED_REPORT}" ] && [ "${MODE}" != print-bin ]; then
  resolve_github_token
fi

# Bootstrap pinned tools; probe python, since on Windows `python3` can be the Microsoft Store stub.
PY_BIN="${PREFLIGHT_PYTHON:-python3}"
if ! "${PY_BIN}" -c 'pass' >/dev/null 2>&1; then
  if python -c 'pass' >/dev/null 2>&1; then
    PY_BIN=python
  else
    err "no working python3 (tried '${PY_BIN}' and 'python'); set PREFLIGHT_PYTHON"
  fi
fi

CACHE_ROOT="${RENOVATE_LOCAL_CACHE:-${XDG_CACHE_HOME:-${HOME}/.cache}/kataglyphis}"
RENOVATE_NPM_DIR="${HUB_ROOT}/linux/scripts/renovate-npm"
RENOVATE_BOOTSTRAP_PY="${HUB_ROOT}/linux/scripts/renovate_bootstrap.py"
NPM_PREFIX=""
RENOVATE_JS=""
NODE_BIN=""
NPM_BIN=""
RENOVATE_RUN_VERSION=""

rb_py() { "${PY_BIN}" "${RENOVATE_BOOTSTRAP_PY}" "$@"; }

renovate_lock_check() {
  local lock="${RENOVATE_NPM_DIR}/package-lock.json" locked declared
  [ -f "${RENOVATE_BOOTSTRAP_PY}" ] || err "no ${RENOVATE_BOOTSTRAP_PY}: Renovate bootstrap metadata cannot be checked"
  [ -f "${lock}" ] || err "no ${lock}: the bootstrap installs Renovate from it"
  locked="$(rb_py lock-version "${lock}")" \
    || err "cannot read the renovate version from ${lock}"
  [ "${locked}" = "${RENOVATE_VERSION}" ] \
    || err "${lock} installs renovate ${locked}, tool-pins.env pins ${RENOVATE_VERSION}: set it in package.json beside the lock and run 'npm install --package-lock-only --ignore-scripts' there with Node ${RENOVATE_NODE_VERSION}"
  declared="$(rb_py manifest-version "${RENOVATE_NPM_DIR}/package.json")" \
    || err "cannot read the renovate version from ${RENOVATE_NPM_DIR}/package.json"
  [ "${declared}" = "${RENOVATE_VERSION}" ] \
    || err "${RENOVATE_NPM_DIR}/package.json declares renovate ${declared}, tool-pins.env pins ${RENOVATE_VERSION}"
}

resolve_renovate_version() {
  local latest
  NPM_BIN="$(dirname "${NODE_BIN}")/npm"
  [ -x "${NPM_BIN}" ] || err "npm is missing beside ${NODE_BIN}"
  latest="$(PATH="$(dirname "${NODE_BIN}"):${PATH}" "${NPM_BIN}" view renovate dist-tags.latest --json --prefer-online --no-update-notifier --loglevel=error)" \
    || err "cannot check npm's latest Renovate version; dependency scan was not started"
  RENOVATE_RUN_VERSION="$(printf '%s' "${latest}" | rb_py latest)" \
    || err "npm returned an invalid latest Renovate version; dependency scan was not started"
  if [ "${RENOVATE_RUN_VERSION}" = "${RENOVATE_VERSION}" ]; then
    NPM_PREFIX="${CACHE_ROOT}/renovate-${RENOVATE_VERSION}-$(sha256sum "${RENOVATE_NPM_DIR}/package-lock.json" | cut -c1-12)"
  else
    NPM_PREFIX="${CACHE_ROOT}/renovate-${RENOVATE_RUN_VERSION}-$(sha256sum "${RENOVATE_NPM_DIR}/package.json" | cut -c1-12)"
    note "Renovate ${RENOVATE_VERSION} is pinned; npm latest is ${RENOVATE_RUN_VERSION}. Preparing the newer CLI before scanning." >&2
  fi
  RENOVATE_JS="${NPM_PREFIX}/node_modules/renovate/dist/renovate.js"
}

verify_renovate_install() {
  local actual
  [ -f "${RENOVATE_JS}" ] || return 1
  actual="$(rb_py installed-version "${NPM_PREFIX}/node_modules/renovate/package.json" 2>/dev/null)" || return 1
  [ "${actual}" = "${RENOVATE_RUN_VERSION}" ] || return 1
  actual="$("${NODE_BIN}" "${RENOVATE_JS}" --version 2>/dev/null)" || return 1
  [ "${actual}" = "${RENOVATE_RUN_VERSION}" ] || return 1
  return 0
}

bootstrap_stage_error() {
  local stage="$1"
  shift
  case "${stage}" in
    "${CACHE_ROOT}"/.renovate-install.*|"${CACHE_ROOT}"/.node-install.*) rm -rf -- "${stage}" || err "cannot clean ${stage}" ;;
    *) err "refusing to clean non-cache stage ${stage}" ;;
  esac
  err "$@"
}

BOOTSTRAP_LOCK_FD=""
bootstrap_cache_lock() {
  local target="$1"
  mkdir -p "${CACHE_ROOT}" || err "cannot create ${CACHE_ROOT}"
  command -v flock >/dev/null 2>&1 || err "flock is required to coordinate cache installs"
  exec {BOOTSTRAP_LOCK_FD}>"${target}.lock" || err "cannot lock ${target}"
  flock -x "${BOOTSTRAP_LOCK_FD}" || err "cannot lock ${target}"
}

bootstrap_cache_unlock() { exec {BOOTSTRAP_LOCK_FD}>&-; }

# shellcheck source=renovate-node.sh
. "$(dirname "${BASH_SOURCE[0]}")/renovate-node.sh" || err "cannot load renovate-node.sh beside me"

install_renovate_stage() {
  local stage="$1"
  if [ "${RENOVATE_RUN_VERSION}" = "${RENOVATE_VERSION}" ]; then
    cp "${RENOVATE_NPM_DIR}/package.json" "${RENOVATE_NPM_DIR}/package-lock.json" "${stage}/" \
      || bootstrap_stage_error "${stage}" "cannot stage the committed Renovate lock"
  else
    rb_py stage-manifest "${RENOVATE_NPM_DIR}/package.json" "${stage}/package.json" "${RENOVATE_RUN_VERSION}" \
      || bootstrap_stage_error "${stage}" "cannot stage Renovate ${RENOVATE_RUN_VERSION} manifest"
    (cd "${stage}" && PATH="$(dirname "${NODE_BIN}"):${PATH}" \
      "${NPM_BIN}" install --package-lock-only --ignore-scripts --no-fund --no-audit --no-update-notifier --loglevel=error >&2) \
      || bootstrap_stage_error "${stage}" "cannot resolve an integrity lock for renovate@${RENOVATE_RUN_VERSION}"
  fi
  rb_py verify-lock "${stage}/package-lock.json" "${RENOVATE_RUN_VERSION}" \
    || bootstrap_stage_error "${stage}" "Renovate lock lacks renovate@${RENOVATE_RUN_VERSION} with integrity"
  note "installing renovate ${RENOVATE_RUN_VERSION} into ${NPM_PREFIX} from its integrity lock" >&2
  (cd "${stage}" && PATH="$(dirname "${NODE_BIN}"):${PATH}" \
    "${NPM_BIN}" ci --engine-strict --no-fund --no-audit --no-update-notifier --loglevel=error >&2) \
    || bootstrap_stage_error "${stage}" "npm ci of renovate@${RENOVATE_RUN_VERSION} failed"
}

# stdout stays the --print-bin answer, so the install talks on stderr.
bootstrap_renovate() {
  local stage
  bootstrap_cache_lock "${NPM_PREFIX}"
  if verify_renovate_install; then bootstrap_cache_unlock; return 0; fi
  stage="$(mktemp -d "${CACHE_ROOT}/.renovate-install.XXXXXXXX")" || err "cannot stage Renovate install"
  install_renovate_stage "${stage}"
  rm -rf "${NPM_PREFIX:?}" || bootstrap_stage_error "${stage}" "cannot replace ${NPM_PREFIX}"
  mv "${stage}" "${NPM_PREFIX}" || bootstrap_stage_error "${stage}" "cannot publish ${NPM_PREFIX}"
  verify_renovate_install || err "installed Renovate ${RENOVATE_RUN_VERSION} failed its version smoke"
  bootstrap_cache_unlock
}

if [ -z "${INJECTED_REPORT}" ] || [ "${MODE}" = print-bin ]; then
  renovate_lock_check
  bootstrap_node
  resolve_renovate_version
  bootstrap_renovate
fi

if [ "${MODE}" = print-bin ]; then
  printf '%s\n' "${RENOVATE_JS}"
  exit 0
fi

# Reading the report and placing values live in the planner, so --dry-run and --apply cannot disagree.
PLANNER="${HUB_ROOT}/linux/scripts/renovate_planner.py"
LOCATOR="${HUB_ROOT}/linux/scripts/renovate_locator.py"
[ -f "${PLANNER}" ] || err "the planner is missing at ${PLANNER}"
[ -f "${LOCATOR}" ] || err "the locator is missing at ${LOCATOR}"

rl_py() { "${PY_BIN}" "${PLANNER}" "$@"; }

rl_plan_to_tsv() {
  local -n output="$1"
  local failure="$2"
  shift 2
  output="$(mktemp)" || err "mktemp failed"
  rl_py "$@" > "${output}" || err "${failure}"
}

# The lockfile half; sourced after note()/err()/refuse_listing(), which it calls.
LOCKS="${HUB_ROOT}/linux/scripts/renovate-locks.sh"
[ -f "${LOCKS}" ] || err "the lockfile half is missing at ${LOCKS}"
# shellcheck source=renovate-locks.sh
. "${LOCKS}"

# The tree half; sourced after the lockfile half, whose undo_run() it calls.
TREE="${HUB_ROOT}/linux/scripts/renovate-tree.sh"
[ -f "${TREE}" ] || err "the tree half is missing at ${TREE}"
# shellcheck source=renovate-tree.sh
. "${TREE}"

SUBMODULES="${HUB_ROOT}/linux/scripts/renovate-submodules.sh"
[ -f "${SUBMODULES}" ] || err "the submodule half is missing at ${SUBMODULES}"
# shellcheck source=renovate-submodules.sh
. "${SUBMODULES}"

# shellcheck source=renovate-uv-exports.sh
. "${HUB_ROOT}/linux/scripts/renovate-uv-exports.sh" || err "cannot load renovate-uv-exports.sh beside me"

# Manager selection: by default every manager whose own file patterns match a tracked file.
MGR_CFG=""
RUN_DIR=""
# Not mktemp: Renovate lowercases the LOG_FILE value and rejects a config file with no extension.
run_scratch() {
  local lower
  [ -n "${RUN_DIR}" ] && return 0
  RUN_DIR="${CACHE_ROOT}/run-$$"
  lower="$(printf '%s' "${RUN_DIR}" | tr '[:upper:]' '[:lower:]')"
  [ "${RUN_DIR}" = "${lower}" ] \
    || err "scratch path ${RUN_DIR} has uppercase in it; Renovate lowercases LOG_FILE and would write to ${lower}. Point RENOVATE_LOCAL_CACHE at an all-lowercase directory."
  rm -rf "${RUN_DIR:?}"
  mkdir -p "${RUN_DIR}" || err "cannot create ${RUN_DIR}"
}

# Manager defaults depend on the Renovate version, not the repo: probe an empty checkout once per version.
probe_manager_config() {
  MGR_CFG="${INJECTED_CONFIG}"
  [ -n "${MGR_CFG}" ] && return 0
  MGR_CFG="${CACHE_ROOT}/renovate-managers-${RENOVATE_RUN_VERSION}.json"
  [ -s "${MGR_CFG}" ] && return 0
  [ -n "${NODE_BIN}" ] || err "manager detection needs Renovate; pass --managers <csv> or RENOVATE_LOCAL_CONFIG"
  local tmp log
  run_scratch
  tmp="$(mktemp -d)" || err "mktemp failed"
  log="${RUN_DIR}/probe.ndjson"
  ( cd "${tmp}" && git init -q . \
    && RENOVATE_BASE_DIR="${CACHE_ROOT}/base" LOG_LEVEL=warn \
       RENOVATE_LOG_FILE="${log}" RENOVATE_LOG_FILE_LEVEL=info \
       RENOVATE_ONBOARDING=false RENOVATE_REQUIRE_CONFIG=optional \
       "${NODE_BIN}" "${RENOVATE_JS}" --platform=local --print-config \
         --enabled-managers=git-submodules >/dev/null 2>&1 )
  mkdir -p "${CACHE_ROOT}"
  rl_py config "${log}" > "${MGR_CFG}" || { rm -f "${MGR_CFG}"; err "could not read Renovate's manager defaults"; }
  rm -rf "${tmp}" "${log}"
}

include_torch_tag_manager() {
  local needed
  case ",${MANAGERS}," in *,pep621,*) ;; *) return 0 ;; esac
  case ",${MANAGERS}," in *,custom.regex,*|*,regex,*) return 0 ;; esac
  needed="$(rl_py pep-git-manager "${TARGET}")" \
    || err "cannot inspect pinned Torch Git sources in ${TARGET}/pyproject.toml"
  case "${needed}" in
    required) MANAGERS="${MANAGERS},custom.regex" ;;
    absent) ;;
    *) err "unrecognized Torch Git manager verdict: ${needed}" ;;
  esac
}

detect_managers() {
  if [ -n "${MANAGERS}" ]; then
    # pep621 marks tagged Torch Git URLs invalid; their regex tag lookup completes the scan.
    include_torch_tag_manager
    note "managers: ${MANAGERS} -- explicit --managers, tree detection skipped."
    return 0
  fi
  probe_manager_config
  local list mgr en file csv=""
  local -a why=()
  list="$(mktemp)" || err "mktemp failed"
  MGR_TSV="$(mktemp)" || err "mktemp failed"
  git -C "${TARGET}" ls-files > "${list}" || err "git ls-files failed in ${TARGET}"
  # A file, not `< <(...)`, whose exit status the loop cannot see: a dead planner would read as zero rows.
  if ! rl_py managers "${MGR_CFG}" "${list}" > "${MGR_TSV}"; then
    rm -f "${list}"
    err "could not read the manager file patterns out of ${MGR_CFG} (above)"
  fi
  while IFS=$'\t' read -r mgr en file; do
    [ -n "${mgr}" ] || continue
    csv="${csv:+${csv},}${mgr}"
    if [ "${en}" = false ]; then
      why+=("${mgr}  <- ${file}  (ships DISABLED in Renovate; enabled for this run)")
      MGR_DEFAULT_OFF="${MGR_DEFAULT_OFF:+${MGR_DEFAULT_OFF},}${mgr}"
    else
      why+=("${mgr}  <- ${file}")
    fi
  done < "${MGR_TSV}"
  rm -f "${list}" "${MGR_TSV}"
  # Custom regex managers live in the repository's resolved preset, not Renovate's built-in pattern table.
  csv="${csv:+${csv},}custom.regex"
  why+=("custom.regex  <- configured custom managers (when present)")
  MANAGERS="${csv}"
  note "managers selected from what this tree HAS (override with --managers <csv>):"
  printf '  %s\n' "${why[@]}"
}

# --enabled-managers alone does not undo a shipped `enabled: false`; this global layer does, and a repo's own config still wins.
GLOBAL_CFG=""
write_global_config() {
  run_scratch
  GLOBAL_CFG="${RUN_DIR}/global.json"
  local mgr sep=""
  local -a off=()
  # Not ${x//,/ }: that also splits on spaces inside a value.
  IFS=',' read -r -a off <<<"${MGR_DEFAULT_OFF}"
  printf '{' > "${GLOBAL_CFG}"
  for mgr in ${off[@]+"${off[@]}"}; do
    [ -n "${mgr}" ] || continue
    printf '%s"%s":{"enabled":true}' "${sep}" "${mgr}" >> "${GLOBAL_CFG}"
    sep=,
  done
  printf '}\n' >> "${GLOBAL_CFG}"
}

# Report: the console names pending updates only at debug level, so read the file report instead.
REPORT_JSON=""
RUN_LOG=""
REPO_CFG=""

run_renovate() {
  : "${RENOVATE_LOG_LEVEL:=warn}"
  if [ -n "${INJECTED_REPORT}" ]; then
    REPORT_JSON="${INJECTED_REPORT}"
    [ -s "${REPORT_JSON}" ] || err "RENOVATE_LOCAL_REPORT names no readable report: ${REPORT_JSON}"
    note "reading the injected report ${REPORT_JSON} (Renovate not run)"
    return 0
  fi
  run_scratch
  REPORT_JSON="${RUN_DIR}/report.json"
  RUN_LOG="${RUN_DIR}/run.ndjson"
  # A cache written before a push reports the old tip as an update, i.e. a downgrade.
  if [ "${REFRESH}" -eq 1 ]; then
    note "dropping the lookup cache at ${CACHE_ROOT}/base"
    rm -rf "${CACHE_ROOT:?}/base"
  fi
  write_global_config
  # No token needed: git-refs is anonymous `git ls-remote`; other datasources say so themselves.
  ( cd "${TARGET}" \
    && RENOVATE_BASE_DIR="${CACHE_ROOT}/base" \
       LOG_LEVEL="${RENOVATE_LOG_LEVEL}" \
       RENOVATE_CONFIG_FILE="${GLOBAL_CFG}" \
       RENOVATE_LOG_FILE="${RUN_LOG}" \
       RENOVATE_LOG_FILE_LEVEL=info \
       RENOVATE_REPORT_TYPE=file \
       RENOVATE_REPORT_PATH="${REPORT_JSON}" \
       RENOVATE_ONBOARDING=false \
       RENOVATE_REQUIRE_CONFIG=optional \
       "${NODE_BIN}" "${RENOVATE_JS}" \
         --platform=local \
         --print-config \
         --enabled-managers="${MANAGERS}" ) \
    || err "renovate exited non-zero"
  [ -s "${REPORT_JSON}" ] || err "renovate wrote no report to ${REPORT_JSON}"
}

# The resolved config, `extends` expanded: the shared preset is what enables git-submodules.
resolve_repo_config() {
  [ -n "${REPO_CFG}" ] && return 0
  REPO_CFG="${INJECTED_CONFIG}"
  [ -n "${REPO_CFG}" ] && return 0
  [ -s "${RUN_LOG}" ] || err "no Renovate log to read the resolved config from"
  REPO_CFG="$(mktemp)" || err "mktemp failed"
  rl_py config "${RUN_LOG}" > "${REPO_CFG}" \
    || err "could not read the resolved config out of ${RUN_LOG}"
}

run_report() {
  local n=0 mgr file dep cur new
  ROWS_TSV="$(mktemp)" || err "mktemp failed"
  # Same `< <(...)` trap as detect_managers: a dead planner must not print "up to date".
  rl_py rows "${REPORT_JSON}" > "${ROWS_TSV}" \
    || err "could not read the report at ${REPORT_JSON} (above)"
  while IFS=$'\t' read -r mgr file dep cur new; do
    [ -n "${dep}" ] || continue
    [ "${mgr}" = git-submodules ] && continue
    if [ "${n}" -eq 0 ]; then
      printf '%-16s %-34s %-14s %s\n' 'MANAGER' 'DEPENDENCY' 'CURRENT' 'AVAILABLE'
    fi
    printf '%-16s %-34s %-14s %s\n' "${mgr}" "${dep}" "${cur}" "${new}"
    n=$((n + 1))
  done < "${ROWS_TSV}"
  if [ "${n}" -eq 0 ] && [ "${#APPLY_PATHS[@]}" -eq 0 ]; then
    note "up to date: nothing behind for manager(s) ${MANAGERS}"
  else
    note ""
    note "$((n + ${#APPLY_PATHS[@]})) update(s) available (manager(s): ${MANAGERS})"
  fi
  report_skipped
}

# The hub's versions.env keys no datasource can own (vendor feeds, paired checksums) ride the same call. docs/dependency-updates.md#the-sweep-rides-the-renovate-call
pin_sweep_tool() {
  [ "${BUMP}" = 1 ] || return 1
  [ -f "${TARGET}/docs/scripts/bump_versions.py" ] || return 1
  printf '%s\n' "${TARGET}/docs/scripts/bump_versions.py"
}

# An approval names versions.env pins, so a run without the sweep would drop it silently. docs/dependency-updates.md#owner-decided-pins
check_approve_target() {
  [ -n "${APPROVE}" ] || return 0
  pin_sweep_tool >/dev/null || err "--approve ${APPROVE}: only the versions.env sweep moves an approved pin, and this run has none (--no-bump, or no docs/scripts/bump_versions.py)"
}

report_pin_sweep() {
  local tool
  tool="$(pin_sweep_tool)" || return 0
  note ""
  note "versions.env pins outside Renovate's reach (bump_versions.py --check):"
  "${PY_BIN}" "${tool}" --check ${APPROVE:+--approve "${APPROVE}"} || err "the versions.env sweep could not check every key (above); nothing is reported as current"
}

# Names what this call cannot move, so a hand-moved pin beside a Renovate-moved one is seen. docs/dependency-updates.md#what-one-call-does-not-move
report_pin_coverage() {
  local tool
  tool="$(pin_sweep_tool)" || return 0
  [ -f "$(dirname "${tool}")/bump_coverage.py" ] || return 0
  note ""
  note "pins this call does not move (bump_versions.py --audit-coverage --coverage-brief):"
  "${PY_BIN}" "${tool}" --audit-coverage --coverage-brief && return 0
  note "a pin has no updater or a coverage table row is stale (above)"
  EXIT_CODE=${EXIT_REFUSED}
  return 0
}

# After run_apply, outside its rollback: a failed sweep leaves the Renovate half applied and exits 2, as a refused update does.
flet_lock_tool() {
  [ -f "${TARGET}/docs/scripts/flet_lock.py" ] || return 1
  printf '%s\n' "${TARGET}/docs/scripts/flet_lock.py"
}
# The Flet lock follows FLET_BUILD_VERSION: report names a stale lock, apply re-locks it with the pinned uv (CON305).
report_flet_lock() {
  local tool
  tool="$(flet_lock_tool)" || return 0
  note ""
  note "flet-build.requirements.txt against FLET_BUILD_VERSION (flet_lock.py --check):"
  "${PY_BIN}" "${tool}" --check || note "the Flet lock is stale; apply re-locks it with the pinned uv"
}
# One skeleton for both sweeps, so their dry-run and refusal contract cannot drift apart.
_apply_step() {
  local dry="$1" header="$2" failed="$3"
  shift 3
  [ "${DRY_RUN}" = 0 ] || { note ""; note "${dry}"; return 0; }
  note ""
  note "${header}"
  if "$@"; then
    return 0
  fi
  note "${failed}"
  EXIT_CODE=${EXIT_REFUSED}
  return 0
}
_flet_lock_write() { "${PY_BIN}" "$1" --write --uv uv; }
apply_flet_lock() {
  local tool
  tool="$(flet_lock_tool)" || return 0
  _apply_step "dry run: flet_lock.py --write would follow" \
    "flet-build.requirements.txt (flet_lock.py --write, uv pinned by FLET_LOCK_UV_VERSION):" \
    "the Flet lock was not re-locked (above); Renovate's updates stay applied" \
    _flet_lock_write "${tool}"
}
_pin_sweep_write() {
  "${PY_BIN}" "$1" --write ${APPROVE:+--approve "${APPROVE}"} || return $?
  "${PY_BIN}" "${TARGET}/docs/scripts/sync_versions.py" --write
}
apply_pin_sweep() {
  local tool
  tool="$(pin_sweep_tool)" || return 0
  _apply_step "dry run: bump_versions.py --write and sync_versions.py --write would follow" \
    "versions.env sweep (bump_versions.py --write, then sync_versions.py --write):" \
    "the versions.env sweep did not complete (above); Renovate's updates stay applied" \
    _pin_sweep_write "${tool}"
}

# A skipped dep is never "behind", so without this list an unreadable pin (ROCm's 10.0 under semver) reads as up to date.
report_skipped() {
  local kind mgr file dep cur why k=0 design=""
  rl_plan_to_tsv SKIP_TSV "could not read the skipped dependencies out of ${REPORT_JSON} (above)" \
    skipped "${REPORT_JSON}" "${TARGET}"
  while IFS=$'\t' read -r kind mgr file dep cur why; do
    [ "${mgr}" = git-submodules ] && continue
    case "${kind}" in
      SKIP)
        if [ "${k}" -eq 0 ]; then
          note ""
          note "NOT CHECKED - Renovate skipped these, so no update to them is ever reported:"
          printf '%-16s %-34s %-14s %s\n' 'MANAGER' 'DEPENDENCY' 'CURRENT' 'REASON'
        fi
        printf '%-16s %-34s %-14s %s  (%s)\n' "${mgr}" "${dep}" "${cur}" "${why}" "${file}"
        k=$((k + 1)) ;;
      DESIGN) design="${design:+${design}, }${mgr} ${file}" ;;
    esac
  done < "${SKIP_TSV}"
  if [ "${k}" -gt 0 ]; then
    note "${k} dependency(ies) not checked: fix the annotation or the value (docs/dependency-updates.md#a-skipped-pin-is-not-up-to-date)"
  fi
  if [ -n "${design}" ]; then note "skipped by design (nothing to look up): ${design}"; fi
  [ "${k}" -eq 0 ] || err "Renovate left ${k} dependency(ies) unchecked; refusing a complete-result verdict"
  return 0
}

# Renovate builds lockFileMaintenance and never reports it under --platform=local. See docs/dependency-updates.md#lock-file-maintenance
MAINT_TSV=""; MAINT_JOBS=(); MAINT_ROWS=(); MAINT_SKIP=(); MAINT_SEEN=()
plan_lock_maintenance() {
  local mgr file amb
  local -a saved=(${LOCK_JOBS[@]+"${LOCK_JOBS[@]}"})
  # An injected report without a config (the offline report) has no setting to read.
  [ -n "${INJECTED_CONFIG}" ] || [ -s "${RUN_LOG}" ] || return 0
  resolve_repo_config
  MAINT_TSV="$(mktemp)" || err "mktemp failed"
  rl_py lockmaint "${REPORT_JSON}" "${REPO_CFG}" > "${MAINT_TSV}" \
    || err "could not read lockFileMaintenance out of the resolved config (above)"
  # The same walk as every lock job, over candidate jobs; run_apply appends the kept ones.
  LOCK_JOBS=()
  while IFS=$'\t' read -r mgr file; do
    if [ -n "${file}" ]; then LOCK_JOBS+=("${mgr}|${file}|${LOCK_ALL}|${LOCK_ALL}"); fi
  done < "${MAINT_TSV}"
  for_each_lock maint_plan_one
  for amb in ${LOCK_AMBIGUOUS[@]+"${LOCK_AMBIGUOUS[@]}"}; do
    MAINT_SKIP+=("${amb}, so which tool owns it is not knowable")
  done
  LOCK_JOBS=(${saved[@]+"${saved[@]}"})
}

# The for_each_lock callback: one job per lock, since workspace members share the root lock.
maint_plan_one() {
  local cmd behind=""
  rl_has "$4" ${MAINT_SEEN[@]+"${MAINT_SEEN[@]}"} && return 0
  MAINT_SEEN+=("$4")
  cmd="$(maint_argv "$1" | tr '\n' ' ')"
  if [ -z "${cmd}" ]; then
    MAINT_SKIP+=("$4  ($1: no lock file maintenance command known here; refresh it by hand)")
    return 0
  fi
  MAINT_JOBS+=("${LOCK_JOB_NOW}")
  # Report only: --apply runs the upgrade itself, and a dry run there would only slow it.
  if [ "${MODE}" = report ]; then
    behind="  ($(maint_behind "$1" "${TARGET}/$3" "${4##*/}"))"
  fi
  MAINT_ROWS+=("$(printf '%-34s %s%s' "$4" "${cmd% }" "${behind}")")
}

report_lock_maintenance() {
  plan_lock_maintenance
  if [ "${#MAINT_ROWS[@]}" -gt 0 ]; then
    note ""
    note "LOCK FILE MAINTENANCE - on in the resolved config. Renovate never reports"
    note "it here, so no row above shows how far these locks are behind; the count"
    note "is each tool's own dry run, which writes no lock. --apply moves every"
    note "entry to the newest release its manifest allows:"
    printf '  %s\n' "${MAINT_ROWS[@]}"
  fi
  note_listing "NOT CARRIED - under lock file maintenance, but with no command here:" \
    -- ${MAINT_SKIP[@]+"${MAINT_SKIP[@]}"} || true
}

# Globals: bash cannot return a list, and a $() round-trip would re-run the classification.
APPLY_DIRTY=(); APPLY_EOL=()
PLAN_TSV=""; PLAN_JSON=""; MGR_TSV=""; ROWS_TSV=""; SKIP_TSV=""
PLAN_EDITS=(); PLAN_REFUSE=(); PLAN_SKIP=(); PLAN_DONE=()
EDIT_FILES=(); EDIT_LINES=0

# The JSON plan written here is what gets applied, so --dry-run and --apply cannot disagree.
build_plan() {
  local kind mgr file dep cur new line detail before after key
  resolve_repo_config
  PLAN_JSON="$(mktemp)" || err "mktemp failed"
  rl_plan_to_tsv PLAN_TSV "planning the updates failed" \
    plan "${REPORT_JSON}" "${REPO_CFG}" "${TARGET}" "${PLAN_JSON}"
  while IFS=$'\t' read -r kind mgr file dep cur new line detail before after; do
    case "${kind}" in
      REFUSE) PLAN_REFUSE+=("${mgr}  ${file}  ${dep}  ${cur} -> ${new}  ${detail}") ;;
      SKIP)   PLAN_SKIP+=("${mgr}  ${file}  ${dep}  ${cur} -> ${new}  -- ${detail}") ;;
      DONE)   PLAN_DONE+=("${file}:${line}  ${dep} is already at ${new}") ;;
      EDIT)   plan_edit_row "${mgr}" "${file}" "${dep}" "${cur}" "${new}" \
                            "${line}" "${before}" "${after}" ;;
    esac
  done < "${PLAN_TSV}"
}

# One EDIT row: a reviewable diff, a file that must be clean, and a lockfile job.
plan_edit_row() {
  local mgr="$1" file="$2" dep="$3" cur="$4" new="$5" line="$6" before="$7" after="$8"
  local key
  PLAN_EDITS+=("${file}:${line}  ${dep}  ${cur} -> ${new}" "  - ${before}" "  + ${after}")
  EDIT_LINES=$((EDIT_LINES + 1))
  case " ${EDIT_FILES[*]-} " in *" ${file} "*) ;; *) EDIT_FILES+=("${file}") ;; esac
  # The declared value disambiguates a crate the lockfile holds twice (renovate-locks.sh cargo_spec).
  key="${mgr}|${file}|${dep}|${cur}"
  case " ${LOCK_JOBS[*]-} " in *" ${key} "*) ;; *) LOCK_JOBS+=("${key}") ;; esac
}

# Every target is checked before anything is written.
assert_targets_applyable() {
  refuse_listing "wrong git for this working tree" \
    "The REPORT half is safe from anywhere -- it only reads. Run --apply with the
git that owns the working tree (on Windows: Git Bash or PowerShell)." \
    "REFUSING to apply: this git disagrees with the checkout about line endings." \
    "Every text file in the path(s) below differs by CR only, which means" \
    "the tree was written by a DIFFERENT git (the classic case: a Windows" \
    "checkout with core.autocrlf=true, read from WSL without git.exe on PATH):" \
    -- ${APPLY_EOL[@]+"${APPLY_EOL[@]}"}
  refuse_listing "clean or stash them, then re-run" "" \
    "REFUSING to apply: these paths have local changes, and writing over them" \
    "would mix this run's edits into work that is already there:" \
    -- ${APPLY_DIRTY[@]+"${APPLY_DIRTY[@]}"}
  # Before the --dry-run branch, so a plan that cannot fully apply is refused, not printed as clean.
  rl_py verify "${TARGET}" "${PLAN_JSON}" \
    || err "the planned edits cannot all be written (above); nothing was written"
  assert_locks_runnable
  assert_uv_exports_tracked
}

print_plan_notes() {
  note_listing \
    "REFUSED - the repo's own Renovate config sends these to a human" \
    "(dependencyDashboardApproval), so --apply will not write them:" \
    -- ${PLAN_REFUSE[@]+"${PLAN_REFUSE[@]}"} || true
  note_listing \
    "NOT APPLIED - the report named these, but placing the value would have" \
    "been a guess: either the locator would not read the line, or a real" \
    "parser will not sanction the edit. The reason is exact; by hand, then:" \
    -- ${PLAN_SKIP[@]+"${PLAN_SKIP[@]}"} || true
  note_listing \
    "already applied - the dependency's own line is at the new value:" \
    -- ${PLAN_DONE[@]+"${PLAN_DONE[@]}"} || true
}

print_dry_run() {
  LOCK_PLANNED=()
  for_each_lock lock_planned_one
  note ""
  note "--dry-run: the exact writes this would make, and nothing else -- the"
  note "audit that runs AFTER a write has already been run over this text."
  if [ "${#APPLY_PATHS[@]}" -gt 0 ]; then
    note "gitlink(s), moved to their remote default branch HEAD:"
    for_each_pending_submodule print_default_submodule_target
  fi
  note_listing "file edit(s) -- <file>:<line>, then that line before and after:" \
    -- ${PLAN_EDITS[@]+"${PLAN_EDITS[@]}"} || true
  note_listing "lockfile(s) that would then be refreshed:" \
    -- ${LOCK_PLANNED[@]+"${LOCK_PLANNED[@]}"} || true
  note_listing "uv compatibility export(s) that would then be refreshed:" \
    -- ${UV_EXPORT_PATHS[@]+"${UV_EXPORT_PATHS[@]}"} || true
}

# Every target was copied aside first, so a failing lock tool puts all back. See docs/dependency-updates.md#all-of-it-or-none-of-it
apply_files() {
  [ "${#LOCK_JOBS[@]}" -gt 0 ] || [ "${EDIT_LINES}" -gt 0 ] || return 0
  if [ "${EDIT_LINES}" -gt 0 ]; then
    note ""
    note "rewriting one value on ${EDIT_LINES} line(s) across ${#EDIT_FILES[@]} file(s):"
    if ! rl_py edit "${TARGET}" "${PLAN_JSON}"; then
      undo_run "the planned edits were not written"
    fi
  fi
  # Lock tools may rewrite the manifest, so hash the audited bytes now and re-check after them.
  manifest_record_shas ${EDIT_FILES[@]+"${EDIT_FILES[@]}"}
  refresh_locks
  if [ -n "${LOCK_FAILED}" ]; then
    undo_run "${LOCK_FAILED}"
  fi
  assert_manifests_unchanged
  assert_locks_sane
  refresh_uv_exports || undo_run "uv compatibility export failed"
}

# The only place EXIT_CODE becomes 2; --dry-run runs it too, so a reviewer sees the real rc.
report_refusals() {
  local n
  n=$(( ${#PLAN_REFUSE[@]} + ${#PLAN_SKIP[@]} + ${#MAINT_SKIP[@]} ))
  [ "${n}" -gt 0 ] || return 0
  EXIT_CODE="${EXIT_REFUSED}"
  note ""
  note "NOT EVERYTHING WAS APPLIED: ${n} reported update(s) are listed above as"
  note "REFUSED / NOT APPLIED, and this run did not"
  note "write them. Exiting ${EXIT_REFUSED} -- rc 0 from --apply means every"
  note "reported update is at its new value, and nothing else does."
}

run_apply() {
  build_plan
  # After the edits' jobs, so a maintained lock is refreshed last and ends at the newest it allows.
  LOCK_JOBS+=(${MAINT_JOBS[@]+"${MAINT_JOBS[@]}"})
  plan_uv_exports
  print_plan_notes

  if [ "${#APPLY_PATHS[@]}" -eq 0 ] && [ "${#LOCK_JOBS[@]}" -eq 0 ] && [ "${EDIT_LINES}" -eq 0 ]; then
    note ""
    note "nothing to apply"
    report_refusals
    return 0
  fi

  select_git_for_tree
  assert_targets_applyable

  # --dry-run stops after the pre-flight: a plan's value is that it ran the blocking checks.
  if [ "${DRY_RUN}" -eq 1 ]; then
    print_dry_run
    report_refusals
    return 0
  fi

  prefetch_default_submodules

  # One snapshot over both halves, tree first, so not even the in-flight marker reads as a tool's write.
  tree_snapshot
  snapshot_targets ${EDIT_FILES[@]+"${EDIT_FILES[@]}"} ${UV_EXPORT_PATHS[@]+"${UV_EXPORT_PATHS[@]}"}
  # Either half failing restores both, so this order is for reviewability only.
  apply_files
  apply_default_submodules
  # See docs/dependency-updates.md#nothing-else-in-the-repo-moved
  assert_no_collateral
  # Only now is the tree worth keeping: cleanup() may drop the copies and the in-flight marker.
  settle_targets
  note ""
  note "Nothing is staged or committed. Stage the paths you reviewed."
  report_refusals
}

# Leaving: on_signal() and discard_backups() live in renovate-locks.sh, beside the copies.
trap 'on_signal INT 130' INT
trap 'on_signal TERM 143' TERM
trap 'on_signal HUP 129' HUP
# SIGPIPE is the one a human sends (`| head`, `| less` then q); it can cut between manifest and lock.
trap 'on_signal PIPE 141' PIPE

cleanup() {
  local f
  if [ -n "${UV_EXPORT_TEMP:-}" ]; then rm -f -- "${UV_EXPORT_TEMP}"; fi
  # Every mktemp of this run; never PLANNER/LOCATOR or an injected report/config, which are not ours.
  for f in "${PLAN_TSV}" "${PLAN_JSON}" "${MGR_TSV}" "${ROWS_TSV}" "${SKIP_TSV}" "${MAINT_TSV}" \
           "${TREE_BEFORE}" "${TREE_BEFORE_PATHS}" "${TREE_BEFORE_HASH}" \
           "${TREE_BEFORE_IGNORED}"; do
    if [ -n "${f}" ]; then rm -f "${f}"; fi
  done
  if [ -n "${REPO_CFG}" ] && [ -z "${INJECTED_CONFIG}" ]; then rm -f "${REPO_CFG}"; fi
  discard_backups
  # The scratch dir is ours alone: named after this PID, created only by run_scratch.
  if [ -n "${RUN_DIR}" ]; then rm -rf "${RUN_DIR:?}"; fi
  return 0
}
trap cleanup EXIT

# A SIGKILLed earlier --apply may have left the tree half-applied; check before reading anything.
assert_no_wreckage
check_approve_target
detect_managers
run_renovate
scan_default_submodules
case "${MODE}" in
  report) run_report; report_default_submodules; report_lock_maintenance; report_pin_sweep; report_flet_lock; report_pin_coverage ;;
  apply)  run_report; report_default_submodules; report_lock_maintenance; run_apply; apply_pin_sweep; apply_flet_lock; report_pin_coverage ;;
  *)      err "unreachable mode ${MODE}" ;;
esac
# Explicit: the status of that case's last command is no contract.
exit "${EXIT_CODE}"
