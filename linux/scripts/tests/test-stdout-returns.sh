#!/usr/bin/env bash
# verify_stdout_returns.py on throwaway trees, since it roots itself at its own path; see docs/code-quality-tooling.md#stdout-return-gate-stdout-returns
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
source "${TESTS_DIR}/gate-tree.sh"
GATE="$(cd "${TESTS_DIR}/.." && pwd)/verify_stdout_returns.py"
PY="${PREFLIGHT_PYTHON:-python3}"
SUBJ="linux/scripts/subject.sh"

# _subject <line-inside-f> [<tail>]: <tail> defaults to a substitution consuming f's stdout.
_subject() { printf 'f() {\n  %s\n  printf "%%s" /opt/x\n}\n%s\n' "$1" "${2-p=\$(f)}"; }
CONSUMER='p=$(f)'

_plant() { mkdir -p "$(dirname "${fix}/$1")"; printf '%s\n' "$2" > "${fix}/$1"; }
# _check <relpath> <content> [<relpath> <content>]: sets ${out} and ${rc}.
_check() {
  fix="$(mktemp -d)"
  mkdir -p "${fix}/linux/scripts"
  # The gate imports gate_scope.py; without it the fixture yields a traceback, not a verdict.
  cp "${GATE}" "$(dirname "${GATE}")/gate_scope.py" "${fix}/linux/scripts/"
  _plant "$1" "$2"
  [ $# -le 2 ] || _plant "$3" "$4"
  # gate_scope.tracked() reads `git ls-files`, so the files must be in the index.
  git -C "${fix}" init -q 2>/dev/null || true
  git -C "${fix}" add -A 2>/dev/null || true
  out="$("${PY}" "${fix}/linux/scripts/verify_stdout_returns.py" 2>&1)"; rc=$?
  rm -rf "${fix}"
}

t_case "a consumed function that logs on stdout is reported, and the run fails"
_check "${SUBJ}" "$(_subject 'log "starting"')"
t_assert_eq "1" "${rc}" "printing a finding is not enough; it must exit non-zero"
t_assert_contains "${out}" "function(s) log on STDOUT"
t_assert_contains "${out}" "linux/scripts/subject.sh: f()"
t_assert_contains "${out}" 'log "starting"' "the offending line is quoted back"

t_case "info() reaches fd 1 too"
_check "${SUBJ}" "$(_subject 'info "starting"')"
t_assert_eq "1" "${rc}"

t_case "the same line redirected to fd 2 is clean"
_check "${SUBJ}" "$(_subject 'log "starting" >&2')"
t_assert_eq "0" "${rc}" ">&2 is the documented fix; the gate must accept it"
t_assert_contains "${out}" "stdout-return gate OK"

t_case "warn/err/die reach fd 2 by construction and are not loggers here"
for _l in warn err die; do
  _check "${SUBJ}" "$(_subject "${_l} \"boom\"")"
  t_assert_eq "0" "${rc}" "${_l} is not a stdout logger"
done

t_case "a function nobody consumes in a substitution may log on stdout"
_check "${SUBJ}" "$(_subject 'log "starting"' 'f')"
t_assert_eq "0" "${rc}" "stdout is not its return value, so a log line breaks nothing"
t_assert_contains "${out}" "stdout-return gate OK"

t_case "the consumer may live in another file"
_check "${SUBJ}" "$(_subject 'log "starting"' ':')" linux/scripts/caller.sh "${CONSUMER}"
t_assert_eq "1" "${rc}" "the substitution set is corpus-wide, not per-file"

t_case "'log' must OPEN the line: the word in argument position is text"
_check "${SUBJ}" "$(_subject 'printf "%s" "see the log file"')"
t_assert_eq "0" "${rc}" "matching mid-line would flag every message that mentions a log"

t_case "a one-line function is its own body, not the next function's"
_check "${SUBJ}" "$(printf 'g() { printf %%s x; }\nh() {\n  log \"noise\"\n}\np=\$(g)')"
t_assert_eq "0" "${rc}" "g's value is clean; the log line belongs to h, whose stdout nobody consumes: ${out}"

t_case "the Windows lane is out of scope"
_check linux/scripts/windows/subject.sh "$(_subject 'log "starting"' ':')" \
  linux/scripts/caller.sh "${CONSUMER}"
t_assert_eq "0" "${rc}" "that lane has its own backlog"

t_case "the REAL tree is clean today"
t_assert_eq "0" "$(t_rc "${PY}" "${GATE}")"

# Fixtures above plant the tree around the gate, so only this case tells --root from its own repo.
t_case "--root grades the named tree"
_root_subject="$(_subject 'log "starting"')"
gate_root_arm "${PY}" "${GATE}" "${_root_subject}"

t_summary
