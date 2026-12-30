#!/usr/bin/env bash
# Fixture roots isolate hub and consumer lint verdicts; see docs/code-quality-tooling.md#proving-a-gate-can-go-red.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
S="$(cd "${TESTS_DIR}/.." && pwd)"
PIN="$(sed -n 's/^RUFF_VERSION=//p' "${S}/01-core/tool-pins.env")"

if ! command -v ruff >/dev/null 2>&1 && ! command -v uvx >/dev/null 2>&1; then
  t_case "ruff or uvx is on PATH (the gate bootstraps from one, and so does this suite)"
  t_assert_ok command -v uvx
  t_summary
fi

# A complete fixture keeps extractor failures separate from Ruff verdicts.
_mkroot() {
  local d
  d="$(mktemp -d)"
  mkdir -p "${d}/linux/scripts/01-core" "${d}/docs/scripts" \
           "${d}/linux/host-config/git-hooks"
  cp "${S}/lint-python.sh" "${S}/extract_embedded_python.py" "${S}/verify_python_exec_flag.py" \
     "${S}/verify_blob_eol.py" "${d}/linux/scripts/"
  # The executable-flag check reads git's index, so the fixture is a checkout.
  git -C "${d}" init -q
  # The gate sources these 01-core files; without them every case fails on a missing source.
  cp "${S}/01-core/load-versions-env.sh" "${S}/01-core/lint-root.sh" "${S}/01-core/lint-scope-init.sh" \
     "${S}/01-core/python-probe.sh" \
     "${d}/linux/scripts/01-core/"
  printf 'RUFF_VERSION=%s\n' "${PIN}" > "${d}/linux/scripts/01-core/tool-pins.env"
  printf '%s\n' "${d}"
}

# _run <root> [targets...] -> the gate's output plus `rc=<n>`; consumes the root.
_run() {
  local out rc
  local root="$1"; shift
  out="$(bash "${root}/linux/scripts/lint-python.sh" "$@" 2>&1)"; rc=$?
  rm -rf "${root}"
  printf '%s\nrc=%s\n' "${out}" "${rc}"
}

# _lint <subject.py body> -> the gate's output plus `rc=<n>`
_lint() {
  local d
  d="$(_mkroot)"
  printf '%s\n' "$1" > "${d}/docs/scripts/subject.py"
  _run "${d}" "${d}/docs/scripts/subject.py"
}

# _targets <subject.py> <heredoc py> [hook heredoc py]: every target shape; openers are printf args, so this suite is not extracted.
_targets() {
  local d
  d="$(_mkroot)"
  printf '%s\n' "$1" > "${d}/docs/scripts/subject.py"
  { printf 'probe() {\n'
    printf '  python3 - %s\n' "<<'PY'"
    printf '%s\nPY\n}\n' "$2"
  } > "${d}/linux/scripts/probe.sh"
  { printf '#!/usr/bin/env bash\n'
    printf 'hook_probe() {\n'
    printf '  python3 - %s\n' "<<'PY'"
    printf '%s\nPY\n}\n' "${3:-print(\"ok\")}"
  } > "${d}/linux/host-config/git-hooks/pre-commit"
  { printf 'emit_head() {\n'
    printf '  cat %s\n' "<<'TPL_PY_HEAD'"
    printf 'location / {\nTPL_PY_HEAD\n}\n'
    printf 'emit_tail() {\n'
    printf '  cat %s\n' "<<'TPL_PY_TAIL'"
    printf '  proxy_pass http://app;\n}\nTPL_PY_TAIL\n}\n'
  } > "${d}/linux/scripts/tpl.sh"
  _run "${d}"
}

t_case "the pin the fixture carries is the one tool-pins.env holds"
t_assert_ok test -n "${PIN}"

t_case "reading the pin makes no noise: tool-pins.env is data, and is never sourced"
# `source tool-pins.env` would run 86, 89 and 90 from CUDA_ARCHITECTURES as commands.
_d="$(_mkroot)"
printf 'CUDA_ARCHITECTURES=80;86;89;90\nRUFF_VERSION=%s\n' "${PIN}" \
  > "${_d}/linux/scripts/01-core/tool-pins.env"
printf 'print("ok")\n' > "${_d}/docs/scripts/subject.py"
t_assert_eq "" "$(bash "${_d}/linux/scripts/lint-python.sh" 2>&1 >/dev/null)" \
  "a gate that runs in every hook must not print shell errors from its own pin lookup"
t_assert_contains "$(_run "${_d}")" "rc=0" "and the value must still load, not break the gate"

t_case "an undefined name fails the gate tier"
_out="$(_lint 'print(nope)')"
t_assert_contains "${_out}" "python gate pass failed" "F82 is the whole point of the gate tier"
t_assert_contains "${_out}" "rc=1" "printing findings is not enough; it must exit non-zero"

t_case "a syntax error fails the gate tier"
_out="$(_lint 'def f(:')"
t_assert_contains "${_out}" "rc=1" "an E9 syntax error is a real crash waiting to happen"

t_case "a return in finally cannot silence an exception"
_out="$(_lint $'def broken():\n    try:\n        raise RuntimeError("lost")\n    finally:\n        return 1')"
t_assert_contains "${_out}" "B012" "the stricter tier must inspect exception cleanup"
t_assert_contains "${_out}" "rc=1"

t_case "a loop closure must bind the value it captures"
_out="$(_lint $'callbacks = []\nfor value in range(2):\n    callbacks.append(lambda: value)')"
t_assert_contains "${_out}" "B023" "late binding silently makes every callback use the last value"
t_assert_contains "${_out}" "rc=1"

t_case "safe cleanup and explicitly bound loop closures pass"
_out="$(_lint $'def safe():\n    try:\n        return 1\n    finally:\n        print("cleanup")\ncallbacks = []\nfor value in range(2):\n    callbacks.append(lambda value=value: value)')"
t_assert_contains "${_out}" "gate pass (E9,F63,F7,F82,B012,B023): clean"
t_assert_contains "${_out}" "rc=0"

t_case "a clean file passes both tiers"
_out="$(_lint 'print("ok")')"
t_assert_contains "${_out}" "gate pass (E9,F63,F7,F82,B012,B023): clean"
t_assert_contains "${_out}" "advisory pass: clean"
t_assert_contains "${_out}" "rc=0" "nothing to report, nothing to fail"

t_case "the full hub sweep fails on a default Ruff rule outside the focused passes"
_d="$(_mkroot)"
printf 'message = f"plain text"\n' > "${_d}/docs/scripts/subject.py"
_out="$(_run "${_d}")"
t_assert_contains "${_out}" "F541" "the full Ruff default ruleset must cover every hub file"
t_assert_contains "${_out}" "full Ruff ruleset failed"
t_assert_contains "${_out}" "rc=1" "a report-only Ruff finding must fail the hub sweep"

t_case "a tree with no embedded Python still passes after a complete extraction"
_d="$(_mkroot)"
printf 'print("ok")\n' > "${_d}/docs/scripts/subject.py"
printf 'echo hello\n' > "${_d}/linux/scripts/plain.sh"
_out="$(_run "${_d}")"
t_assert_contains "${_out}" "gate pass (E9,F63,F7,F82,B012,B023): clean"
t_assert_contains "${_out}" "rc=0"

t_case "a missing extractor makes the gate fail before Ruff"
_d="$(_mkroot)"
printf 'print("ok")\n' > "${_d}/docs/scripts/subject.py"
rm -f "${_d}/linux/scripts/extract_embedded_python.py"
_out="$(_run "${_d}")"
t_assert_contains "${_out}" "Embedded Python extraction failed"
t_assert_contains "${_out}" "rc=1"

t_case "large shell scopes reach Ruff through multiple bounded extractor calls"
_batch_d="$(_mkroot)"
printf 'print("ok")\n' > "${_batch_d}/docs/scripts/subject.py"
for _batch_n in $(seq -w 1 33); do
  _batch_file="${_batch_d}/linux/scripts/batch-${_batch_n}.sh"
  if [ "${_batch_n}" = 01 ] || [ "${_batch_n}" = 33 ]; then
    { printf 'python3 - %s\n' "<<'PY'"
      printf 'print(nope_batch_%s)\nPY\n' "${_batch_n}"
    } > "${_batch_file}"
  else
    printf 'echo ok\n' > "${_batch_file}"
  fi
done
_batch_py="${_batch_d}/python-wrapper"
cat > "${_batch_py}" <<'BATCH_SH'
#!/usr/bin/env bash
if [ "$1" = linux/scripts/extract_embedded_python.py ]; then
  printf '%s\n' "$#" >> "${EXTRACT_BATCH_LOG}"
  [ "${FAIL_EXTRACT_BATCH:-0}" -ne "$(wc -l < "${EXTRACT_BATCH_LOG}")" ] || exit 42
fi
exec python3 "$@"
BATCH_SH
chmod +x "${_batch_py}"
_batch_log="$(mktemp)"
_batch_out="$(PREFLIGHT_PYTHON="${_batch_py}" EXTRACT_BATCH_LOG="${_batch_log}" bash "${_batch_d}/linux/scripts/lint-python.sh" 2>&1)"
t_assert_eq "2" "$(wc -l < "${_batch_log}")" "one child with every tracked script exceeds Git Bash's argument limit"
t_assert_eq "34" "$(sort -nr "${_batch_log}" | head -1)" "each child gets at most 32 shell paths plus two fixed arguments"
t_assert_contains "${_batch_out}" "nope_batch_01" "the first batch must reach Ruff"
t_assert_contains "${_batch_out}" "nope_batch_33" "the last batch must reach Ruff"

_batch_failure() {
  : > "${_batch_log}"
  _batch_out="$(PREFLIGHT_PYTHON="${_batch_py}" EXTRACT_BATCH_LOG="${_batch_log}" FAIL_EXTRACT_BATCH="$1" \
    bash "${_batch_d}/linux/scripts/lint-python.sh" 2>&1)"; _batch_rc=$?
  t_assert_contains "${_batch_out}" "Embedded Python extraction failed"
  t_assert_eq "$1" "$(wc -l < "${_batch_log}")"
  t_assert_eq "1" "${_batch_rc}"
}

t_case "a later extractor batch failure makes the whole lint verdict fail"
_batch_failure 2
t_case "a full extractor batch failure stops before later batches run"
_batch_failure 1
rm -rf "${_batch_d}" "${_batch_log}"

# A logging ruff on PATH counts each call's files; the gate prefers a PATH ruff over uvx.
_rb_bin="$(mktemp -d)"
_rb_real="$(command -v ruff || true)"
{ printf '#!/usr/bin/env bash\n'
  printf 'printf "%%s\n" "$#" >> "${RUFF_BATCH_LOG}"\n'
  if [ -n "${_rb_real}" ]; then printf 'exec "%s" "$@"\n' "${_rb_real}"
  else printf 'exec uvx "ruff@%s" "$@"\n' "${PIN}"; fi
} > "${_rb_bin}/ruff"
chmod +x "${_rb_bin}/ruff"
_rb_log="$(mktemp)"

# _rb_run <bad file numbers...> -> the gate's output plus `rc=<n>` over 130 files, the named ones undefined.
_rb_run() {
  local d n
  d="$(_mkroot)"
  for n in $(seq -w 1 130); do printf 'print("ok")\n' > "${d}/docs/scripts/f${n}.py"; done
  for n in "$@"; do printf 'print(nope_ruff_%s)\n' "${n}" > "${d}/docs/scripts/f${n}.py"; done
  : > "${_rb_log}"
  PATH="${_rb_bin}:${PATH}" RUFF_BATCH_LOG="${_rb_log}" _run "${d}"
}

t_case "Ruff gets a large tree in bounded batches, past Git Bash's argument limit"
_rb_out="$(_rb_run)"
t_assert_contains "${_rb_out}" "rc=0" "a clean 130-file tree passes"
t_assert_eq "68" "$(sort -nr "${_rb_log}" | head -1)" "each call gets at most 64 files plus the check and selector arguments"
t_case "a finding in the last Ruff batch still fails the gate"
_rb_out="$(_rb_run 130)"
t_assert_contains "${_rb_out}" "nope_ruff_130"
t_assert_contains "${_rb_out}" "rc=1"
t_case "a finding in an earlier Ruff batch is not cleared by a clean later one"
_rb_out="$(_rb_run 001)"
t_assert_contains "${_rb_out}" "nope_ruff_001"
t_assert_contains "${_rb_out}" "rc=1"
rm -rf "${_rb_bin}" "${_rb_log}"

t_case "an advisory-only finding is reported but does not fail"
_out="$(_lint 'import os')"
t_assert_contains "${_out}" "gate pass (E9,F63,F7,F82,B012,B023): clean" "F401 is outside the gate tier"
t_assert_contains "${_out}" "ADVISORY: findings above are informational"
t_assert_contains "${_out}" "rc=0" "the adoption ramp must stay advisory"

t_case "Unicode advisory diagnostics survive a Windows code-page Python"
_unicode_d="$(_mkroot)"
printf 'print("ok")\n' > "${_unicode_d}/docs/scripts/subject.py"
mkdir -p "${_unicode_d}/bin"
cat > "${_unicode_d}/bin/ruff" <<'RUFF_STUB'
#!/usr/bin/env bash
case " $* " in *" --select "*) exit 0 ;; esac
printf '%s\n' 'subject.py:1:1: UP031 diagnostic → readable'
exit 1
RUFF_STUB
chmod +x "${_unicode_d}/bin/ruff"
_out="$(PYTHONIOENCODING=cp1252 PATH="${_unicode_d}/bin:${PATH}" \
  _run "${_unicode_d}" "${_unicode_d}/docs/scripts/subject.py")"
t_assert_contains "${_out}" "UP031 diagnostic → readable"
t_assert_contains "${_out}" "ADVISORY: findings above are informational"
t_assert_contains "${_out}" "rc=0"

t_case "a full hub sweep rejects unused Python imports"
_out="$(_targets 'import os' 'print("ok")')"
t_assert_contains "${_out}" "F401"
t_assert_contains "${_out}" "hub unused-binding gate failed"
t_assert_contains "${_out}" "rc=1"

t_case "a full hub sweep rejects unused imports in shell heredocs"
_out="$(_targets 'print("ok")' 'import os')"
t_assert_contains "${_out}" "F401"
t_assert_contains "${_out}" "linux/scripts/probe.sh:3:"
t_assert_contains "${_out}" "rc=1"

t_case "the focused hub unused-binding gate rejects unused assignments"
_out="$(_targets $'def answer():\n    unused = 42\n    return 1' 'print("ok")')"
t_assert_contains "${_out}" "F841"
t_assert_contains "${_out}" "hub unused-binding gate failed" \
  "the full default sweep must not hide a missing F841 selector"
t_assert_contains "${_out}" "rc=1"

t_case "a full hub sweep rejects unused unpacked variables"
_out="$(_targets $'def answer():\n    first, second = (1, 2)\n    return first\nprint(answer())' 'print("ok")')"
t_assert_contains "${_out}" "RUF059"
t_assert_contains "${_out}" "rc=1"

t_case "a full hub sweep rejects abbreviated regex flags in Python"
_out="$(_targets $'import re\nprint(re.search("a", "a", re.M))' 'print("ok")')"
t_assert_contains "${_out}" "FURB167"
t_assert_contains "${_out}" "hub regex-flag gate failed"
t_assert_contains "${_out}" "rc=1"

t_case "a full hub sweep rejects abbreviated regex flags in shell heredocs"
_out="$(_targets 'print("ok")' $'import re\nprint(re.search("a", "a", re.M))')"
t_assert_contains "${_out}" "FURB167"
t_assert_contains "${_out}" "linux/scripts/probe.sh:"
t_assert_contains "${_out}" "rc=1"

t_case "explicit targets keep regex aliases advisory during consumer adoption"
_out="$(_lint $'import re\nprint(re.search("a", "a", re.M))')"
t_assert_contains "${_out}" "FURB167"
t_assert_contains "${_out}" "ADVISORY: findings above are informational"
t_assert_contains "${_out}" "rc=0"

t_case "long regex flag names pass the hub gate"
_out="$(_targets $'import re\n\nprint(re.search("a", "a", re.MULTILINE))' 'print("ok")')"
t_assert_contains "${_out}" "hub regex-flag gate (FURB167): clean"
t_assert_contains "${_out}" "rc=0"

t_case "a full hub sweep rejects adjacent strings in a collection"
_out="$(_targets 'print(["a" "b"])' 'print("ok")')"
t_assert_contains "${_out}" "ISC004"
t_assert_contains "${_out}" "hub string-concatenation gate failed"
t_assert_contains "${_out}" "rc=1"

t_case "explicit targets keep adjacent strings advisory during consumer adoption"
_out="$(_lint 'print(["a" "b"])')"
t_assert_contains "${_out}" "ISC004"
t_assert_contains "${_out}" "ADVISORY: findings above are informational"
t_assert_contains "${_out}" "rc=0"

t_case "parenthesized adjacent strings pass the hub gate"
_out="$(_targets 'print([("a" "b")])' 'print("ok")')"
t_assert_contains "${_out}" "hub string-concatenation gate (ISC004): clean"
t_assert_contains "${_out}" "rc=0"

t_case "a full hub sweep rejects format calls in Python"
_out="$(_targets $'who = "world"\nprint("hello {}".format(who))' 'print("ok")')"
t_assert_contains "${_out}" "UP032"
t_assert_contains "${_out}" "hub string-format gate failed"
t_assert_contains "${_out}" "rc=1"

t_case "a full hub sweep rejects format calls in shell heredocs"
_out="$(_targets 'print("ok")' $'who = "world"\nprint("hello {}".format(who))')"
t_assert_contains "${_out}" "UP032"
t_assert_contains "${_out}" "linux/scripts/probe.sh:"
t_assert_contains "${_out}" "rc=1"

t_case "explicit targets keep format calls advisory during consumer adoption"
_out="$(_lint $'who = "world"\nprint("hello {}".format(who))')"
t_assert_contains "${_out}" "UP032"
t_assert_contains "${_out}" "ADVISORY: findings above are informational"
t_assert_contains "${_out}" "rc=0"

t_case "a full hub sweep rejects a constant getattr in Python"
_out="$(_targets $'class Sample:\n    value = 1\nprint(getattr(Sample, "value"))' 'print("ok")')"
t_assert_contains "${_out}" "B009"
t_assert_contains "${_out}" "hub literal-attribute gate failed"
t_assert_contains "${_out}" "rc=1"

t_case "a full hub sweep rejects a constant getattr in a shell heredoc"
_out="$(_targets 'print("ok")' $'class Sample:\n    value = 1\nprint(getattr(Sample, "value"))')"
t_assert_contains "${_out}" "B009"
t_assert_contains "${_out}" "linux/scripts/probe.sh:"
t_assert_contains "${_out}" "rc=1"

t_case "explicit targets keep constant getattr advisory during consumer adoption"
_out="$(_lint $'class Sample:\n    value = 1\nprint(getattr(Sample, "value"))')"
t_assert_contains "${_out}" "B009"
t_assert_contains "${_out}" "ADVISORY: findings above are informational"
t_assert_contains "${_out}" "rc=0"

t_case "direct and dynamic attribute access pass the hub literal-attribute gate"
_out="$(_targets $'class Sample:\n    value = 1\nname = "value"\nprint(Sample.value, getattr(Sample, name))' 'print("ok")')"
t_assert_contains "${_out}" "hub literal-attribute gate (B009): clean"
t_assert_contains "${_out}" "rc=0"

t_case "a #! line without git's executable flag fails the hub sweep, also where Ruff cannot see it"
_d="$(_mkroot)"
printf '#!/usr/bin/env python3\nprint("ok")\n' > "${_d}/docs/scripts/subject.py"
chmod +x "${_d}/docs/scripts/subject.py"
git -C "${_d}" add docs/scripts/subject.py && git -C "${_d}" update-index --chmod=-x docs/scripts/subject.py
_out="$(_run "${_d}")"
t_assert_contains "${_out}" "docs/scripts/subject.py has a #! line but no executable flag"
t_assert_contains "${_out}" "python executable-flag gate failed"
t_assert_contains "${_out}" "rc=1"

t_case "a clean tree of every target shape passes"
_out="$(_targets 'print("ok")' 'print("ok")')"
t_assert_contains "${_out}" "gate pass (E9,F63,F7,F82,B012,B023): clean" \
  "the nginx TPL_PY_* family must not be linted as Python"
t_assert_contains "${_out}" "rc=0"

t_case "a gate-tier error in a plain .py still fails with heredocs in the tree"
_out="$(_targets 'print(nope_in_py)' 'print("ok")')"
t_assert_contains "${_out}" "nope_in_py" "the plain-.py target must survive the extraction step"
t_assert_contains "${_out}" "rc=1"

t_case "a gate-tier error inside a shell heredoc fails the gate"
_out="$(_targets 'print("ok")' 'print(nope_in_heredoc)')"
t_assert_contains "${_out}" "nope_in_heredoc" \
  "switching extraction off leaves ~775 heredoc lines outside the gate, silently"
t_assert_contains "${_out}" "python gate pass failed"
t_assert_contains "${_out}" "rc=1"

t_case "a late-bound closure inside a shell heredoc fails the gate"
_out="$(_targets 'print("ok")' $'callbacks = []\nfor value in range(2):\n    callbacks.append(lambda: value)')"
t_assert_contains "${_out}" "B023" "new correctness rules must cover extracted shell Python too"
t_assert_contains "${_out}" "rc=1"

t_case "the heredoc finding names the shell file and the line the reader must open"
t_needs "a POSIX python3 (Windows' python sees drive-letter paths)" t_posix_python
_out="$(_targets 'print("ok")' 'print(nope_in_heredoc)')"
t_assert_contains "${_out}" "linux/scripts/probe.sh:3:" \
  "probe__2.py:1: is two numbers the reader has to add up by hand: opener line 2 plus body line 1"
t_assert_eq 0 "$(printf '%s' "${_out}" | grep -c 'probe__2\.py')" \
  "and the throwaway name must be gone, not printed alongside"

t_case "a gate-tier error inside a git-hook heredoc fails the gate"
_out="$(_targets 'print("ok")' 'print("ok")' 'print(nope_in_hook)')"
t_assert_contains "${_out}" "nope_in_hook" \
  "a hook carries no .sh suffix: dropping the git-hooks half of the file list leaves the pre-commit hook's embedded Python outside the gate, silently"
t_assert_contains "${_out}" "python gate pass failed"
t_assert_contains "${_out}" "rc=1"

t_case "the git-hook finding names the hook file and the line the reader must open"
t_needs "a POSIX python3 (Windows' python sees drive-letter paths)" t_posix_python
_out="$(_targets 'print("ok")' 'print("ok")' 'print(nope_in_hook)')"
t_assert_contains "${_out}" "linux/host-config/git-hooks/pre-commit:4:" \
  "a hook has no .sh suffix and no line of its own in the extracted name -- opener 3 plus body 1"

t_case "the gate is registered in preflight"
t_assert_contains "$(cat "${S}/preflight.sh")" "python-lint" "an unwired gate is not a gate"

# The consumer root (--root): the SHIPPED gate over a throwaway consumer, the invocation a submodule checkout needs.
# shellcheck source=linux/scripts/tests/lint-consumer-fixture.sh
source "${TESTS_DIR}/lint-consumer-fixture.sh"
# Heredoc openers are printf ARGUMENTS so this suite is not itself a target.
_plant() {  # <dir> <shape>
  case "$2" in
    broken)   printf 'print(nope_in_consumer)\n' > "$1/app.py" ;;
    vendored) printf 'print(nope_in_vendored)\n' > "$1/vendored.py" ;;
    clean)    printf 'print("ok")\n' > "$1/app.py" ;;
    heredoc)  printf 'print("ok")\n' > "$1/app.py"
              { printf 'probe() {\n'
                printf '  python3 - %s\n' "<<'PY'"
                printf 'print(nope_in_consumer_heredoc)\nPY\n}\n'
              } > "$1/probe.sh" ;;
  esac
}
# _consumer <clean|broken|empty|heredoc> [vendored] -> a consumer checkout.

_at_root() { bash "${S}/lint-python.sh" --root "$1" 2>&1; }

t_case "--root decides WHICH tree is graded, and the verdicts follow the argument"
_c_clean="$(_consumer clean)"
_c_broken="$(_consumer broken)"
t_assert_eq "0" "$(t_rc bash "${S}/lint-python.sh" --root "${_c_clean}")" \
  "the gate must be able to be green over a consumer, or the red below proves only that it is broken"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" --root "${_c_broken}")" \
  "a gate that ignored --root would grade ANTfrastructure -- which is clean -- and report OK"
t_assert_contains "$(_at_root "${_c_broken}")" "nope_in_consumer" \
  "the finding has to name the consumer's undefined name to be actionable"

t_case "the banner names the tree that was graded, and how much of it"
_out="$(_at_root "${_c_clean}")"
t_assert_contains "${_out}" "python lint under ${_c_clean}"
t_assert_contains "${_out}" ": 1 file(s)" \
  "a count that included this repo's own Python would be a verdict about the wrong tree"

t_case "a vendored checkout inside the consumer is a gitlink, and is not graded"
_c_vendored="$(_consumer clean vendored)"
t_assert_ok test -f "${_c_vendored}/${T_VENDORED}/vendored.py"
t_assert_eq "0" "$(t_rc bash "${S}/lint-python.sh" --root "${_c_vendored}")" \
  "grading the vendored hub AS the consumer is the same wrong-tree bug from the other direction"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" \
  "${_c_vendored}/${T_VENDORED}/vendored.py")" \
  "and the vendored file really is broken, so the green above is about scope, not a clean file"

t_case "--root grades the executable flags of the consumer's own files"
_c_flag="$(_consumer clean)"
printf '#!/usr/bin/env python3\nprint("ok")\n' > "${_c_flag}/app.py"
chmod +x "${_c_flag}/app.py"
git -C "${_c_flag}" add app.py && git -C "${_c_flag}" update-index --chmod=-x app.py
t_assert_contains "$(_at_root "${_c_flag}")" "app.py has a #! line but no executable flag"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" --root "${_c_flag}")"

t_case "heredoc Python in the CONSUMER's shell reaches ruff too"
# Heredoc Python in a consumer must reach ruff too; skipping extraction under --root would be a half-gate.
_c_heredoc="$(_consumer heredoc)"
t_assert_contains "$(_at_root "${_c_heredoc}")" "nope_in_consumer_heredoc"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" --root "${_c_heredoc}")"

t_case "an explicit shell file reaches the embedded Python check alongside a Python file"
_out="$(bash "${S}/lint-python.sh" "${_c_heredoc}/app.py" "${_c_heredoc}/probe.sh" 2>&1)"
t_assert_contains "${_out}" "nope_in_consumer_heredoc"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" "${_c_heredoc}/app.py" "${_c_heredoc}/probe.sh")"

t_case "an explicit shell-only list with embedded Python still fails on its bug"
_out="$(bash "${S}/lint-python.sh" "${_c_heredoc}/probe.sh" 2>&1)"
t_assert_contains "${_out}" "nope_in_consumer_heredoc"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" "${_c_heredoc}/probe.sh")"

t_case "a shell-only explicit list with no embedded blocks is an honest empty Python scope"
printf 'echo hello\n' > "${_c_heredoc}/plain.sh"
_out="$(bash "${S}/lint-python.sh" "${_c_heredoc}/plain.sh" 2>&1)"
t_assert_contains "${_out}" "No Python source or embedded blocks"
t_assert_eq "0" "$(t_rc bash "${S}/lint-python.sh" "${_c_heredoc}/plain.sh")"

t_case "a missing explicit shell file fails the gate rather than losing its extraction scope"
_out="$(bash "${S}/lint-python.sh" "${_c_clean}/app.py" "${_c_clean}/gone.sh" 2>&1)"
t_assert_contains "${_out}" "cannot read"
t_assert_contains "${_out}" "Embedded Python extraction failed"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" "${_c_clean}/app.py" "${_c_clean}/gone.sh")"

t_case "an empty file list under an explicit root is an ERROR, never a green pass"
_c_empty="$(_consumer empty)"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" --root "${_c_empty}")"
t_assert_contains "$(_at_root "${_c_empty}")" "No Python files found to lint under ${_c_empty}"

t_case "a root that is not a git checkout refuses instead of guessing a scope"
_c_nogit="$(mktemp -d "${_work}/nogit.XXXXXX")"
printf 'print("ok")\n' > "${_c_nogit}/app.py"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" --root "${_c_nogit}")"
t_assert_contains "$(_at_root "${_c_nogit}")" "is not a git checkout" \
  "guessing a scope out of a non-checkout is a scope nobody chose"

t_case "a root that does not exist refuses, it does not fall back to this repo"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" --root "${_work}/no-such-checkout")" \
  "falling back would grade a clean tree and report OK for a checkout nobody looked at"

t_case "--root with no value is a usage error, not a silent default"
t_assert_eq "1" "$(t_rc bash "${S}/lint-python.sh" --root)"

# The gate's pin is read from versions.env, and an older interpreter is refused rather than used.
source "${S}/01-core/pinned-python.sh"
_pin_work="$(t_mktemp -d)"
_pin_real="$(command -v python3)"
_pin_minor="$("${_pin_real}" -c 'import sys; print("%d.%d" % sys.version_info[:2])')"
_pin_next="${_pin_minor%%.*}.$(( ${_pin_minor#*.} + 1 ))"
printf 'PYTHON_VERSION=%s.9\n' "${_pin_minor}" > "${_pin_work}/pinned.env"
printf 'PYTHON_VERSION=%s.0\n' "${_pin_next}" > "${_pin_work}/newer.env"
printf 'NOT_A_PIN=1\n' > "${_pin_work}/none.env"
mkdir -p "${_pin_work}/only-here"
ln -s "${_pin_real}" "${_pin_work}/only-here/python3"
_pin_path="${_pin_work}/only-here:/usr/bin:/bin"
t_case "the pin's minor is read from versions.env, and a file without a pin reads empty"
t_assert_eq "${_pin_minor}" "$(pinned_python_major_minor "${_pin_work}/pinned.env")" "the pin's minor is read"
t_assert_eq "" "$(pinned_python_major_minor "${_pin_work}/none.env")" "a versions file without a pin reads empty"
t_case "the pinned interpreter resolves, and an older python3 is refused for a newer pin"
_pin_got="$(PATH="${_pin_path}" resolve_pinned_python "${_pin_work}/pinned.env")"; _pin_rc=$?
t_assert_eq 0 "${_pin_rc}" "the pinned interpreter resolves"
_pin_ver="$(PATH="${_pin_path}" "${_pin_got}" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null)"
t_assert_eq "${_pin_minor}" "${_pin_ver}" "the resolved interpreter is the pinned minor"
_pin_none="$(PATH="${_pin_path}" resolve_pinned_python "${_pin_work}/newer.env")"; _pin_rc2=$?
t_assert_eq 1 "${_pin_rc2}" "an older python3 is refused for a newer pin"
t_assert_eq "" "${_pin_none}" "a refused lookup prints nothing"

t_summary
