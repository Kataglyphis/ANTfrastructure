#!/usr/bin/env bash
# run-lint-gates.sh - shellcheck, actionlint, gitleaks, ruff, shared config, pins, README length and badges, doc prose, pattern limits, shell line endings, mutation staleness (+ratchets) over ONE consumer tree.

#   run-lint-gates.sh <consumer-root> [--exclude <top-level-dir>]... [--ratchets] [--code-dupes|--code-dupes-report] [--allow-empty-shell] [--agents-drift] [--staged [--index <file>]]

# The root is mandatory: derived from BASH_SOURCE inside a submodule, it would grade ANTfrastructure instead.

# --exclude (default third_party) still keeps the tracked plain files directly inside the excluded directory.

# --ratchets reads freeze files at <consumer-root>/<gate>.allow; seed them from the first run.

# --staged runs only the checks of what the index holds, for a commit hook. See docs/shared-script-libraries.md#the-staged-checks---staged

# Without flags, the ones in <consumer-root>/quality-report.toml count. See docs/shared-script-libraries.md#the-lint-gates-table
set -uo pipefail

_LINT_GATES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=01-core/gates.sh
source "${_LINT_GATES_DIR}/01-core/gates.sh"
# shellcheck source=01-core/python-probe.sh
source "${_LINT_GATES_DIR}/01-core/python-probe.sh"

_LINT_GATES_EXCLUDE=()
_LINT_GATES_ROOT=""
_LINT_GATES_HUB_FILE=""
_LINT_GATES_RATCHETS=0
_LINT_GATES_CODE_DUPES=0
_LINT_GATES_CODE_DUPES_REPORT=0
_LINT_GATES_ALLOW_EMPTY_SHELL=0
_LINT_GATES_AGENTS_DRIFT=0
_LINT_GATES_STAGED=0
_LINT_GATES_INDEX=""
_LINT_GATES_PY=""

_lint_gates_die() { printf 'run-lint-gates.sh: %s\n' "$*" >&2; exit 2; }

# Publishes _LINT_GATES_HUB_FILE rather than printing it; a missing hub file is a broken checkout, never a skip.
_lint_gates_hub() {
  _LINT_GATES_HUB_FILE="${_LINT_GATES_DIR}/../../$1"
  [ -f "${_LINT_GATES_HUB_FILE}" ] && return 0
  printf '%s is missing from the hub half (looked at %s).\n' "$1" "${_LINT_GATES_HUB_FILE}" >&2
  printf 'It ships in this repo, so this is a broken checkout and not a gate to skip.\n' >&2
  return 1
}

# <flag>: sets the switch a flag without a value names; 1 when it names none.
_lint_gates_switch() {
  case "$1" in
    --ratchets) _LINT_GATES_RATCHETS=1 ;;
    --code-dupes) _LINT_GATES_CODE_DUPES=1 ;;
    --code-dupes-report) _LINT_GATES_CODE_DUPES_REPORT=1 ;;
    --allow-empty-shell) _LINT_GATES_ALLOW_EMPTY_SHELL=1 ;;
    --agents-drift) _LINT_GATES_AGENTS_DRIFT=1 ;;
    --staged) _LINT_GATES_STAGED=1 ;;
    *) return 1 ;;
  esac
}

# One flag the table could hold replaces it whole, so a call with flags runs exactly what it names.
_lint_gates_table() {
  local config="${_LINT_GATES_ROOT}/quality-report.toml" entries entry
  # Without a table no Python is needed, as a commit hook on a bare host relies on.
  grep -qsiE '^[^[:alnum:]#]*lint[-_.]?gate' "${config}" || return 0
  if [ "${#_LINT_GATES_EXCLUDE[@]}" -gt 0 ] || [ "${_LINT_GATES_RATCHETS}${_LINT_GATES_AGENTS_DRIFT}${_LINT_GATES_CODE_DUPES}${_LINT_GATES_ALLOW_EMPTY_SHELL}" != 0000 ]; then
    printf 'quality-report.toml [lint-gates] is not read: this call names its own flags\n'
    return 0
  fi
  entries="$(_lint_gates_hub linux/scripts/lint_gates_table.py && _lint_gates_interpreter \
    && _lint_gates_hub_python --root "${_LINT_GATES_ROOT}")" || _lint_gates_die "cannot apply [lint-gates] of ${config}"
  [ -n "${entries}" ] || return 0
  while IFS= read -r entry; do
    case "${entry}" in
      exclude=*) _LINT_GATES_EXCLUDE+=("${entry#*=}") ;;
      workflow-conventions=*) export WORKFLOW_CONVENTIONS_GATE="${WORKFLOW_CONVENTIONS_GATE:-${entry#*=}}" ;;
      *) _lint_gates_switch "${entry}" || _lint_gates_die "lint_gates_table.py names a flag this script lacks: ${entry}" ;;
    esac
  done <<< "${entries}"
  printf 'quality-report.toml [lint-gates]: %s\n' "${entries//$'\n'/ }"
}

_lint_gates_parse_args() {
  [ "$#" -ge 1 ] || _lint_gates_die "the consumer repo root is required (got no arguments)"
  _LINT_GATES_ROOT="$(cd "$1" 2>/dev/null && pwd)" \
    || _lint_gates_die "consumer root not found: $1"
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --exclude)
        [ "$#" -ge 2 ] || _lint_gates_die "--exclude needs a top-level directory name"
        _LINT_GATES_EXCLUDE+=("${2%/}")
        shift 2
        ;;
      --index)
        [ "$#" -ge 2 ] || _lint_gates_die "--index needs the index file of the commit"
        _LINT_GATES_INDEX="$2"
        shift 2
        ;;
      *)
        _lint_gates_switch "$1" \
          || _lint_gates_die "unknown argument '$1' (expected --exclude <dir>, --ratchets, --code-dupes, --code-dupes-report, --allow-empty-shell, --agents-drift, --staged or --index <file>)"
        shift
        ;;
    esac
  done
  _lint_gates_table
  [ "${#_LINT_GATES_EXCLUDE[@]}" -gt 0 ] || _LINT_GATES_EXCLUDE=(third_party)
  git -C "${_LINT_GATES_ROOT}" rev-parse --git-dir >/dev/null 2>&1 \
    || _lint_gates_die "${_LINT_GATES_ROOT} is not a git checkout; every scope here comes from git ls-files"
}

# 0 when the path's FIRST segment is an excluded directory.
_lint_gates_excluded() {
  local path="$1" head="${1%%/*}" skip
  for skip in "${_LINT_GATES_EXCLUDE[@]}"; do
    [ "${head}" = "${skip}" ] && [ "${path}" != "${head}" ] && return 0
  done
  return 1
}

# File walk: git ls-files, as a glob without globstar skips subdirectories. See docs/shared-script-libraries.md#the-empty-scope-rule
_lint_gates_scope() {
  local label="$1" spec="$2" on_empty="${3:-refuse-empty}" f
  _LINT_GATES_SCOPE=()
  # -z: otherwise git quotes a non-ASCII path, and the quoted string names nothing.
  while IFS= read -r -d '' f; do
    _lint_gates_excluded "${f}" || _LINT_GATES_SCOPE+=("${f}")
  done < <(git -C "${_LINT_GATES_ROOT}" ls-files -z -- "${spec}")
  if [ "${#_LINT_GATES_SCOPE[@]}" -eq 0 ]; then
    if [ "${on_empty}" = allow-empty ]; then
      printf '%s: no tracked %s outside %s - nothing to grade in this repo.\n' \
        "${label}" "${spec}" "${_LINT_GATES_EXCLUDE[*]}"
      printf '  (safe here: this gate passes explicit paths, so an empty list\n'
      printf '   cannot fall back to grading ANTfrastructure OWN tree.)\n'
      return 2
    fi
    printf 'no tracked %s outside %s - the list driving this gate is empty;\n' \
      "${spec}" "${_LINT_GATES_EXCLUDE[*]}" >&2
    printf 'refusing to report green over nothing. (the underlying linter with\n' >&2
    printf 'zero file arguments falls back to ANTfrastructure OWN tree and passes.)\n' >&2
    return 1
  fi
  printf '%s scope (%d file(s)):\n' "${label}" "${#_LINT_GATES_SCOPE[@]}"
  printf '  %s\n' "${_LINT_GATES_SCOPE[@]}"
}

_lint_gates_shell() {
  local rc=0
  if [ "${_LINT_GATES_ALLOW_EMPTY_SHELL}" -eq 1 ]; then
    _lint_gates_scope shellcheck '*.sh' allow-empty || rc=$?
    [ "${rc}" -eq 2 ] && return 0
    [ "${rc}" -eq 0 ] || return "${rc}"
  else
    _lint_gates_scope shellcheck '*.sh' || return 1
  fi
  bash "${_LINT_GATES_DIR}/lint-shell.sh" "${_LINT_GATES_SCOPE[@]}"
}

# Ruff's EXE rules pass on Windows and under WSL; git's index knows the flag on every host.
_lint_gates_python_exec_flag() {
  local scope=('*.py') skip
  for skip in "${_LINT_GATES_EXCLUDE[@]}"; do scope+=(":(exclude,literal)${skip}/"); done
  _lint_gates_hub linux/scripts/verify_python_exec_flag.py || return 1
  _lint_gates_interpreter || return 1
  _lint_gates_hub_python --root "${_LINT_GATES_ROOT}" "${scope[@]}"
}

# Absolute paths: lint-python.sh cds to the hub root before resolving its arguments.
_lint_gates_python() {
  local rc=0 verdict=0
  local abs=() f
  _lint_gates_scope ruff '*.py' allow-empty || rc=$?
  [ "${rc}" -eq 0 ] || [ "${rc}" -eq 2 ] || return "${rc}"
  if [ "${rc}" -eq 0 ]; then
    for f in "${_LINT_GATES_SCOPE[@]}"; do abs+=("${_LINT_GATES_ROOT}/${f}"); done
    _lint_gates_python_exec_flag || verdict=1
  fi
  rc=0
  _lint_gates_scope embedded-python '*.sh' allow-empty || rc=$?
  [ "${rc}" -eq 0 ] || [ "${rc}" -eq 2 ] || return "${rc}"
  if [ "${rc}" -eq 0 ]; then
    for f in "${_LINT_GATES_SCOPE[@]}"; do abs+=("${_LINT_GATES_ROOT}/${f}"); done
  fi
  [ "${#abs[@]}" -gt 0 ] || return 0
  bash "${_LINT_GATES_DIR}/lint-python.sh" "${abs[@]}" || verdict=1
  return "${verdict}"
}

_lint_gates_workflows() {
  bash "${_LINT_GATES_DIR}/lint-workflows.sh" "${_LINT_GATES_ROOT}"
}

# Shared-config drift via the bash half (no hub Linux image ships pwsh); a missing manifest fails, never skips.
_lint_gates_shared_config() {
  _lint_gates_hub shared/config/sync-shared-config.sh || return 1
  local sync="${_LINT_GATES_HUB_FILE}"
  local manifest="${_LINT_GATES_ROOT}/.antfrastructure-shared.manifest"
  if [ ! -f "${manifest}" ]; then
    printf 'no .antfrastructure-shared.manifest at %s\n' "${_LINT_GATES_ROOT}" >&2
    printf 'This gate compares the ANTfrastructure-owned files this repo holds a COPY of, and\n' >&2
    printf 'it will not guess which those are: guessing is what made it unrunnable before.\n' >&2
    printf 'Declare them - one id per line, from the registry in\n' >&2
    printf '  third_party/ANTfrastructure/shared/config/shared-assets.manifest\n' >&2
    printf 'A repo that takes only the two bootstrap templates writes exactly:\n' >&2
    printf '  antfrastructure-sh\n  resolve-build-module\n' >&2
    printf 'An asset left out is never compared - that is how an intentional\n' >&2
    printf 'project-owned override is recorded. See shared/config/README.md.\n' >&2
    return 1
  fi
  bash "${sync}" --repo-root "${_LINT_GATES_ROOT}" --check
}

# Consumer pins: only a consumer lane sees hand-copied pins drift. See docs/gate-history.md#the-two-that-stay-frozen-with-better-reasons
_lint_gates_consumer_pins() {
  _lint_gates_hub docs/scripts/sync_versions.py || return 1
  _lint_gates_interpreter || return 1
  ${_LINT_GATES_PY} "${_LINT_GATES_HUB_FILE}" --consumer-pins --consumer-root "${_LINT_GATES_ROOT}"
}

# The README rule binds every repository of the family. See docs/repository-family.md#the-readme-rule
_lint_gates_readme() {
  _lint_gates_hub linux/scripts/verify_readme_length.py || return 1
  _lint_gates_interpreter || return 1
  ${_LINT_GATES_PY} "${_LINT_GATES_HUB_FILE}" --root "${_LINT_GATES_ROOT}"
}

# Off until <root>/readme-badges.allow exists. See docs/code-quality-tooling.md#readme-badges-readme-badges
_lint_gates_readme_badges() {
  _lint_gates_hub linux/scripts/verify_readme_badges.py || return 1
  _lint_gates_interpreter || return 1
  ${_LINT_GATES_PY} "${_LINT_GATES_HUB_FILE}" --root "${_LINT_GATES_ROOT}"
}

# On without any file: a repository calls every quality lane its tree needs. See docs/code-quality-tooling.md#consumer-lanes-consumer-lanes
_lint_gates_consumer_lanes() {
  _lint_gates_hub linux/scripts/verify_consumer_lanes.py || return 1
  _lint_gates_interpreter || return 1
  ${_LINT_GATES_PY} "${_LINT_GATES_HUB_FILE}" --root "${_LINT_GATES_ROOT}"
}

# <mode...>: no shell script with CR in it, the working tree's bytes or with --staged the commit's.
_lint_gates_shell_eol() {
  _lint_gates_hub linux/scripts/verify-shell-eol.sh || return 1
  bash "${_LINT_GATES_HUB_FILE}" "${_LINT_GATES_ROOT}" "$@"
}

# Report-only until <root>/doc-prose.census exists. See docs/code-quality-tooling.md#doc-prose-doc-prose
_lint_gates_doc_prose() {
  _lint_gates_hub linux/scripts/verify_doc_prose.py || return 1
  _lint_gates_interpreter || return 1
  _lint_gates_hub_python --root "${_LINT_GATES_ROOT}"
}

# A quality-report.toml pattern row with `max` binds here; without one this prints a line and passes.
_lint_gates_pattern_limits() {
  _lint_gates_hub linux/scripts/verify_pattern_limits.py || return 1
  _lint_gates_interpreter || return 1
  _lint_gates_hub_python --root "${_LINT_GATES_ROOT}"
}

# A recipe whose find text a refactor moved fails before the push, not in the mutation lane after it.
_lint_gates_mutation_staleness() {
  local manifest out rc=0
  _lint_gates_scope "mutation staleness" ':(glob)scripts/linux/tests/*mutations*.json' allow-empty || rc=$?
  [ "${rc}" -ne 2 ] || return 0
  [ "${rc}" -eq 0 ] || return "${rc}"
  _lint_gates_hub docs/scripts/verify_mutations.py || return 1
  _lint_gates_interpreter || return 1
  for manifest in "${_LINT_GATES_SCOPE[@]}"; do
    if out="$(_lint_gates_hub_python --manifest "${_LINT_GATES_ROOT}/${manifest}" --root "${_LINT_GATES_ROOT}" --stale-check 2>&1)"; then
      printf '%s: %s\n' "${manifest}" "$(printf '%s\n' "${out}" | sed '1d; s/^ *//' | paste -sd' ' -)"
    else
      printf '== verify_mutations.py --stale-check --manifest %s ==\n%s\n' "${manifest}" "${out}" >&2
      rc=1
    fi
  done
  return "${rc}"
}

# _LINT_GATES_PY is expanded unquoted: it may be a command line such as `uv run --no-project python`.
_lint_gates_interpreter() {
  preflight_python_require run-lint-gates.sh || return 1
  _LINT_GATES_PY="${PREFLIGHT_PYTHON}"
}

# Ratchets are opt-in: a tree without freeze files is red on its first run. See docs/code-quality-tooling.md#the-scan-root-contract
_LINT_GATES_RATCHET_GATES=(verify_stdout_returns verify_masked_assignments verify_trailing_conditional
  verify_comment_size verify_code_size verify_code_complexity verify_dead_functions verify_shellcheck_warnings)
# Shell-independent, so they also grade pure Dart and Python consumers; the large-file freeze is <root>/large-files.allow.
_LINT_GATES_RATCHET_DOC_GATES=(docs/scripts/verify_doc_links.py linux/scripts/verify_large_files.py)
# The caller decides an empty shell scope is allowed; exit 0 grade, 1 nothing to grade, 2 unusable root.
_lint_gates_ratchet_scope() {
  # shellcheck disable=SC2086  # a multi-word PREFLIGHT_PYTHON is a command line
  ${_LINT_GATES_PY} - "${_LINT_GATES_DIR}" "${_LINT_GATES_ROOT}" <<'RATCHETSCOPE'
import sys

sys.path.insert(0, sys.argv[1])
import gate_scope  # noqa: E402

ROOT = sys.argv[2]
try:
    RELS = gate_scope.tracked(ROOT, ["*.sh"])
except gate_scope.ScopeError as exc:
    sys.exit(gate_scope.die(exc))
sys.exit(0 if gate_scope.assert_non_empty(RELS, ROOT, ["*.sh"], "allow", "ratchets") else 1)
RATCHETSCOPE
}

_lint_gates_hub_python() {
  # shellcheck disable=SC2086  # a multi-word PREFLIGHT_PYTHON is a command line
  ${_LINT_GATES_PY} "${_LINT_GATES_HUB_FILE}" "$@"
}

# A consumer page restating a hub page; off until <root>/doc-dupes-hub.allow exists. See docs/code-quality-tooling.md#consumer-pages-against-the-hub-doc-dupes---against-hub
_lint_gates_doc_dupes_hub() {
  _lint_gates_hub docs/scripts/verify_doc_dupes.py || return 1
  _lint_gates_interpreter || return 1
  printf '== verify_doc_dupes.py --against-hub --root %s ==\n' "${_LINT_GATES_ROOT}"
  _lint_gates_hub_python --against-hub --root "${_LINT_GATES_ROOT}"
}

# Opt-in: it needs the six-section AGENTS.md and quality-report.toml only the AI consumers carry. See docs/code-quality-tooling.md#agents-drift-agents-drift
_lint_gates_agents_drift() {
  _lint_gates_hub linux/scripts/verify_agents_drift.py || return 1
  _lint_gates_interpreter || return 1
  _lint_gates_hub_python --root "${_LINT_GATES_ROOT}"
}

# Pure Python consumers have no units in this scanner yet; only that empty scope may pass.
_lint_gates_code_dupes() {
  local mode="${1:-strict}" report rc=0
  local args=(--root "${_LINT_GATES_ROOT}" --allow-empty --report)
  _lint_gates_hub docs/scripts/verify_code_dupes.py || return 1
  _lint_gates_interpreter || return 1
  if [ "${mode}" = report ]; then args+=(--report-only); fi
  report="${_LINT_GATES_ROOT}/logs/code-quality/code-dupes.txt"
  mkdir -p "$(dirname "${report}")" || return 1
  printf '== verify_code_dupes.py --root %s ==\n' "${_LINT_GATES_ROOT}"
  # shellcheck disable=SC2086  # a multi-word PREFLIGHT_PYTHON is a command line
  ${_LINT_GATES_PY} "${_LINT_GATES_HUB_FILE}" "${args[@]}" > "${report}" 2>&1 || rc=$?
  if [ "${mode}" = report ] && [ "${rc}" -eq 0 ]; then
    if ! grep -qE '^code duplication (gate:|gate OK:|: no supported files in scope)' "${report}"; then
      cat "${report}" >&2
      printf 'code duplication report produced no verdict\n' >&2
      return 2
    fi
    printf 'code duplication report: %s\n' "${report}"
    sed -n '/^code duplication gate:/p; /^code duplication gate OK:/p; /^code duplication: no supported files in scope/p' "${report}" | head -n 1
  else
    cat "${report}" >&2
  fi
  return "${rc}"
}

_lint_gates_ratchet() {
  local gate rc=0
  _lint_gates_interpreter || return 1
  _lint_gates_ratchet_scope
  local shell_scope="$?"
  if [ "${shell_scope}" -eq 2 ]; then
    return 1
  fi
  for gate in "${_LINT_GATES_RATCHET_DOC_GATES[@]}"; do
    _lint_gates_hub "${gate}" || return 1
    printf '== %s --root %s ==\n' "${gate##*/}" "${_LINT_GATES_ROOT}"
    # shellcheck disable=SC2086  # a multi-word PREFLIGHT_PYTHON is a command line
    ${_LINT_GATES_PY} "${_LINT_GATES_HUB_FILE}" --root "${_LINT_GATES_ROOT}" || rc=1
  done
  _lint_gates_doc_dupes_hub || rc=1
  if [ "${shell_scope}" -eq 1 ]; then
    return "${rc}"
  fi
  for gate in "${_LINT_GATES_RATCHET_GATES[@]}"; do
    _lint_gates_hub "linux/scripts/${gate}.py" || return 1
    printf '== %s --root %s ==\n' "${gate}" "${_LINT_GATES_ROOT}"
    # shellcheck disable=SC2086  # a multi-word PREFLIGHT_PYTHON is a command line
    ${_LINT_GATES_PY} "${_LINT_GATES_HUB_FILE}" --root "${_LINT_GATES_ROOT}" || rc=1
  done
  return "${rc}"
}

# <path>: publishes the entry its scan runs under; 1 for a vendored subtree, which its own repository grades, but not for a file directly inside it.
_LINT_GATES_SECRET_ENTRY=""
_lint_gates_secret_entry() {
  _LINT_GATES_SECRET_ENTRY="${1%%/*}"
  _lint_gates_excluded "$1" || return 0
  _LINT_GATES_SECRET_ENTRY="$1"
  case "$1" in */*/*) return 1 ;; esac
  return 0
}

# <work> <copier>: the paths of <work>/listed a scan reads, written under <work>/tree by the copier, and their scan entries, published.
_LINT_GATES_SECRET_SCOPE=()
_lint_gates_secret_export() {
  local work="$1" copier="$2" path entry
  local -a paths=() entries=()
  _LINT_GATES_SECRET_SCOPE=()
  while IFS= read -r -d '' path; do
    _lint_gates_secret_entry "${path}" || continue
    paths+=("${path}")
    entries+=("${_LINT_GATES_SECRET_ENTRY}")
  done < "${work}/listed"
  [ "${#paths[@]}" -gt 0 ] || return 0
  mkdir -p "${work}/tree" || return 1
  printf '%s\0' "${paths[@]}" | "${copier}" "${work}/tree" || return 1
  while IFS= read -r entry; do
    # A link holds a path, and a gitlink inside a vendored directory holds a commit: neither is content.
    [ ! -L "${work}/tree/${entry}" ] || continue
    if _lint_gates_excluded "${entry}" && [ ! -f "${work}/tree/${entry}" ]; then continue; fi
    _LINT_GATES_SECRET_SCOPE+=("${entry}")
  done < <(printf '%s\n' "${entries[@]}" | sort -u)
}

# <dest>: the working-tree bytes of the NUL-separated paths on stdin.
_lint_gates_tree_copy() {
  tar -c -f - -C "${_LINT_GATES_ROOT}" --null -T - | tar -x -f - -C "$1"
}

# <work>: the files a commit could take from the working tree, tracked or untracked and not ignored, exported; a failed git call or copy returns 1.
_lint_gates_tree_export() {
  local work="$1" path
  git -C "${_LINT_GATES_ROOT}" ls-files -z -co --exclude-standard > "${work}/files" || return 1
  while IFS= read -r -d '' path; do
    # A deleted file, a gitlink and a nested repository are no file to copy.
    if [ -f "${_LINT_GATES_ROOT}/${path}" ]; then printf '%s\0' "${path}"; fi
  done < "${work}/files" > "${work}/listed"
  _lint_gates_secret_export "${work}" _lint_gates_tree_copy
}

# The consumer's own .gitleaks.toml wins: its allowlist carries its justifications.
_lint_gates_secret_config() {
  if [ -f "${_LINT_GATES_ROOT}/.gitleaks.toml" ]; then
    printf '%s\n' "${_LINT_GATES_ROOT}/.gitleaks.toml"
  fi
}

# Published, not returned: a non-zero exit alone would accept a gate that never started.
_LINT_GATES_SCAN_RC=0
_lint_gates_scan() {
  _LINT_GATES_SCAN_RC=0
  bash "${_LINT_GATES_DIR}/lint-secrets.sh" "$1" > "$2" 2>&1 || _LINT_GATES_SCAN_RC=$?
}

_lint_gates_selftest_fail() {
  local log="$1"
  shift
  cat "${log}" >&2
  printf 'secret-gate self-test FAILED: %s\n' "$*" >&2
  return 1
}

# (1) An empty tree must scan clean, before the canary, so a bootstrap failure cannot pass as detection.
_lint_gates_selftest_clean() {
  local dir="$1" log="$2"
  _lint_gates_scan "${dir}" "${log}"
  if [ "${_LINT_GATES_SCAN_RC}" -ne 0 ] || ! grep -qF 'secret scan: clean' "${log}"; then
    _lint_gates_selftest_fail "${log}" \
      "it could not complete a scan of an empty tree (exit ${_LINT_GATES_SCAN_RC}). gitleaks did not bootstrap or could not run, so every result below would be meaningless."
    return 1
  fi
  return 0
}

# (2) A planted PAT must be reported at the given path, proving the scan root was honoured.
_lint_gates_selftest_canary() {
  local dir="$1" log="$2" alnum tok file
  alnum='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
  tok=""
  for _ in $(seq 1 36); do tok="${tok}${alnum:RANDOM%62:1}"; done
  # gitleaks runs from the scan root, so its fingerprint path is relative.
  local rel="planted-credential.txt"
  file="${dir}/${rel}"
  printf 'token = "ghp_%s"\n' "${tok}" > "${file}"
  _lint_gates_scan "${dir}" "${log}"
  if ! grep -qF "${rel}:github-pat:" "${log}"; then
    _lint_gates_selftest_fail "${log}" \
      "the planted GitHub token at ${file} was not reported (exit ${_LINT_GATES_SCAN_RC}). It scanned another tree, the rule is allowlisted away, or it never ran."
    return 1
  fi
  if [ "${_LINT_GATES_SCAN_RC}" -eq 0 ]; then
    _lint_gates_selftest_fail "${log}" \
      "the planted token was REPORTED and the gate still exited 0 - a finding is not fatal, so the real scan below could not fail on a real leak."
    return 1
  fi
  return 0
}

_lint_gates_secret_selftest() {
  local work rc=0
  work="$(mktemp -d)" || return 1
  mkdir -p "${work}/clean" "${work}/canary" || rc=1
  [ "${rc}" -eq 0 ] && { _lint_gates_selftest_clean "${work}/clean" "${work}/clean.log" || rc=1; }
  [ "${rc}" -eq 0 ] && { _lint_gates_selftest_canary "${work}/canary" "${work}/canary.log" || rc=1; }
  rm -rf "${work}"
  [ "${rc}" -eq 0 ] && printf 'self-test: the gate bootstraps, scans the path it is given, detects a planted credential and exits non-zero on it\n'
  return "${rc}"
}

# <exporter> <what> <pass|refuse>: the exported files scanned under a temporary tree; the last word is the verdict when none is left to scan.
_lint_gates_secret_copy_scan() {
  local exporter="$1" what="$2" empty="$3" work config rc=0
  work="$(mktemp -d)" || return 1
  if ! "${exporter}" "${work}"; then
    rm -rf "${work}"
    printf 'could not read the %s of %s\n' "${what}" "${_LINT_GATES_ROOT}" >&2
    return 1
  fi
  if [ "${#_LINT_GATES_SECRET_SCOPE[@]}" -eq 0 ]; then
    rm -rf "${work}"
    if [ "${empty}" = pass ]; then
      printf 'no %s outside a vendored subtree - nothing to scan in this commit.\n' "${what}"
      return 0
    fi
    printf 'no %s outside a vendored subtree - the list driving this gate is empty;\n' "${what}" >&2
    printf 'refusing to report green over nothing.\n' >&2
    return 1
  fi
  printf 'secret-scan scope, %s (%d path(s)):\n' "${what}" "${#_LINT_GATES_SECRET_SCOPE[@]}"
  printf '  %s\n' "${_LINT_GATES_SECRET_SCOPE[@]}"
  config="$(_lint_gates_secret_config)"
  _lint_gates_secret_selftest || rc=1
  if [ "${rc}" -eq 0 ]; then
    _LINT_GATES_ROOT="${work}/tree" _lint_gates_secret_scan_all "${config}" "${_LINT_GATES_SECRET_SCOPE[@]}" || rc=1
  fi
  rm -rf "${work}"
  return "${rc}"
}

# A copy, not the scope directories: an ignored virtualenv inside a tracked directory failed the dev host and passed CI.
_lint_gates_secrets() {
  _lint_gates_secret_copy_scan _lint_gates_tree_export "working-tree files" refuse
}

# <config> <path>...: one invocation per path, since lint-secrets.sh grades its FIRST argument only; a scan that wrote no status fails.
_lint_gates_secret_scan_all() {
  local config="$1" jobs="${LINT_GATES_SECRET_JOBS:-}" work index=0 path rc=0
  local scan='rc=0; bash "$1/lint-secrets.sh" "$2/$6" ${3:+"$3"} > "$4/$5.log" 2>&1 || rc=$?; printf "%s" "${rc}" > "$4/$5.rc"'
  shift
  [ -n "${jobs}" ] || jobs="$(nproc 2>/dev/null || echo 1)"
  case "${jobs}" in
    ''|*[!0-9]*|0) printf 'LINT_GATES_SECRET_JOBS=%s is not a positive integer\n' "${jobs}" >&2; return 2 ;;
  esac
  work="$(mktemp -d)" || return 1
  for path in "$@"; do
    printf '%s\0%s\0' "${index}" "${path}"
    index=$((index + 1))
  done | xargs -0 -r -n 2 -P "${jobs}" bash -c "${scan}" _ "${_LINT_GATES_DIR}" "${_LINT_GATES_ROOT}" "${config}" "${work}" || true
  for (( index = 0; index < $#; index++ )); do
    cat "${work}/${index}.log" 2>/dev/null || true
    [ "$(cat "${work}/${index}.rc" 2>/dev/null || echo missing)" = 0 ] || rc=1
  done
  rm -rf "${work}"
  return "${rc}"
}

# The freeze is <root>/large-files.allow, and the sizes come from the index, so a staged file is graded before its commit.
_lint_gates_large_files() {
  _lint_gates_hub linux/scripts/verify_large_files.py || return 1
  _lint_gates_interpreter || return 1
  printf '== verify_large_files.py --root %s ==\n' "${_LINT_GATES_ROOT}"
  _lint_gates_hub_python --root "${_LINT_GATES_ROOT}"
}

# <dest>: the staged blobs of the NUL-separated paths on stdin.
_lint_gates_staged_copy() {
  git -C "${_LINT_GATES_ROOT}" checkout-index -z --stdin --prefix="$1/"
}

# <work>: the staged blobs of added, copied, modified, renamed and type-changed paths, exported; a failed git call returns 1.
_lint_gates_staged_export() {
  git -C "${_LINT_GATES_ROOT}" diff --cached --name-only --diff-filter=ACMRT -z > "$1/listed" || return 1
  _lint_gates_secret_export "$1" _lint_gates_staged_copy
}

# The staged blobs through the tree scan's own driver: the working tree may hold edits this commit does not carry.
_lint_gates_staged_secrets() {
  _lint_gates_secret_copy_scan _lint_gates_staged_export "staged files" pass
}

# One line and never a verdict: without a hook these gates run only when someone remembers them.
_lint_gates_hook_notice() {
  local hub line set_to
  [ -z "${CI:-}" ] || return 0
  git -C "${_LINT_GATES_ROOT}" rev-parse --git-dir >/dev/null 2>&1 || return 0
  set_to="$(git -C "${_LINT_GATES_ROOT}" config --get core.hooksPath 2>/dev/null)"
  hub="$(cd "${_LINT_GATES_DIR}/../.." && pwd)"
  line="git config core.hooksPath ${hub}/shared/linux/templates/git-hooks"
  # The hub's own pair is the other one, and make hooks sets it.
  [ "${hub}" != "${_LINT_GATES_ROOT}" ] || line="make hooks"
  if [ -z "${set_to}" ]; then
    printf 'run-lint-gates.sh: WARNING: core.hooksPath is unset in %s, so no git hook runs these gates; set it once: %s\n' \
      "${_LINT_GATES_ROOT}" "${line}" >&2
  elif [ "${set_to}" = "${hub#"${_LINT_GATES_ROOT}/"}/shared/linux/templates/git-hooks" ]; then
    # Relative to each worktree: one without the hub submodule finds no hooks directory, and git says nothing.
    printf 'run-lint-gates.sh: WARNING: core.hooksPath is relative in %s, so a linked worktree without the hub runs no hook; set it absolute: %s\n' \
      "${_LINT_GATES_ROOT}" "${line}" >&2
  fi
}

# The commit hook's half; --index is this commit's index, which `git commit -a` keeps in a lock file.
_lint_gates_staged_main() {
  if [ -n "${_LINT_GATES_INDEX}" ]; then
    # A missing file would read as an empty index, and an empty index as nothing to check.
    [ -f "${_LINT_GATES_INDEX}" ] || _lint_gates_die "--index: no such file: ${_LINT_GATES_INDEX}"
    export GIT_INDEX_FILE="${_LINT_GATES_INDEX}"
  fi
  printf 'staged checks over %s (excluding: %s)\n' "${_LINT_GATES_ROOT}" "${_LINT_GATES_EXCLUDE[*]}"
  gate_reset "STAGED CHECKS"
  if [ "${_LINT_GATES_RATCHETS}" -eq 1 ]; then
    run_gate "large files" _lint_gates_large_files
  fi
  run_gate "gitleaks (staged files)" _lint_gates_staged_secrets
  run_gate "shell line endings (staged)" _lint_gates_shell_eol --staged
  _lint_gates_hook_notice
  assert_gates
}

_lint_gates_main() {
  _lint_gates_parse_args "$@"
  cd "${_LINT_GATES_ROOT}" || _lint_gates_die "cannot enter ${_LINT_GATES_ROOT}"
  if [ "${_LINT_GATES_STAGED}" -eq 1 ]; then
    _lint_gates_staged_main
    return
  fi
  [ -z "${_LINT_GATES_INDEX}" ] || _lint_gates_die "--index belongs to --staged; the full gates read the working tree"
  printf 'lint gates over %s (excluding: %s)\n' "${_LINT_GATES_ROOT}" "${_LINT_GATES_EXCLUDE[*]}"
  gate_reset "LINT GATES"
  run_gate "shellcheck" _lint_gates_shell
  run_gate "shell line endings" _lint_gates_shell_eol
  run_gate "actionlint + CI image refs" _lint_gates_workflows
  run_gate "gitleaks" _lint_gates_secrets
  run_gate "ruff" _lint_gates_python
  run_gate "shared-config drift" _lint_gates_shared_config
  run_gate "consumer pins" _lint_gates_consumer_pins
  run_gate "README length" _lint_gates_readme
  run_gate "README badges" _lint_gates_readme_badges
  run_gate "consumer lanes" _lint_gates_consumer_lanes
  run_gate "doc prose" _lint_gates_doc_prose
  run_gate "pattern limits" _lint_gates_pattern_limits
  run_gate "mutation staleness" _lint_gates_mutation_staleness
  if [ "${_LINT_GATES_RATCHETS}" -eq 1 ]; then
    run_gate "ratchets" _lint_gates_ratchet
  fi
  if [ "${_LINT_GATES_AGENTS_DRIFT}" -eq 1 ]; then
    run_gate "agents drift" _lint_gates_agents_drift
  fi
  if [ "${_LINT_GATES_CODE_DUPES}" -eq 1 ]; then
    run_gate "code duplication" _lint_gates_code_dupes strict
  elif [ "${_LINT_GATES_CODE_DUPES_REPORT}" -eq 1 ]; then
    run_gate "code duplication report" _lint_gates_code_dupes report
  fi
  _lint_gates_hook_notice
  assert_gates
}

# Sourceable, so test-lint-gates.sh can drive the scope construction without network.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  _lint_gates_main "$@"
fi
