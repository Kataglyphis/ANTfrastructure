#!/usr/bin/env bash
# Fixture subject functions are printed so this suite's definitions cannot mask their dead-code verdicts. -k basics|defs|mask|history|real|shared|root picks cases.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
source "${TESTS_DIR}/gate-tree.sh"
SCRIPTS_DIR="$(cd "${TESTS_DIR}/.." && pwd)"
GATE="${SCRIPTS_DIR}/verify_dead_functions.py"
PY="${PREFLIGHT_PYTHON:-python3}"
D='docs/'

DEAD=$'dead_fn() {\n  :\n}'
USED=$'used_fn() {\n  :\n}'
FROZEN_DEAD=$'linux/scripts/subject.sh\tdead_fn'
FROZEN_USED=$'linux/scripts/subject.sh\tused_fn'
MASKED=$'foo_fn() {\n  :\n}'
MASKING=$'foo_fn() {\n  :\n}\nfoo_fn "$@"'

# _fixture <subject.sh content> [allow content] -> tree path
_fixture() {
  gate_tree_subject dead-functions.allow "$1" "${2-}" \
    "${GATE}" "${SCRIPTS_DIR}/verify_code_size.py" "${SCRIPTS_DIR}/quality_allow.py" \
    "${SCRIPTS_DIR}/gate_scope.py"
}
_gate() { local d="$1"; shift; "${PY}" "${d}/linux/scripts/verify_dead_functions.py" "$@"; }
_run() { t_out _gate "$@"; }
_rc()  { t_rc _gate "$@"; }

# _expect rc|says|says-not|census|census-rc <want> <why> <subject> [allow] [caller-relpath caller-content]...
_expect() {
  local mode="$1" want="$2" why="$3" subject="$4" allow="${5-}" fix
  shift 4; [ $# -gt 0 ] && shift
  fix="$(_fixture "${subject}" "${allow}")"
  while [ $# -ge 2 ]; do
    mkdir -p "$(dirname "${fix}/$1")"; printf '%s\n' "$2" > "${fix}/$1"; shift 2
  done
  case "${mode}" in
    rc)        t_assert_eq "${want}" "$(_rc "${fix}")" "${why}" ;;
    says)      t_assert_contains "$(_run "${fix}")" "${want}" "${why}" ;;
    says-not)  t_assert_eq "0" "$(_run "${fix}" | grep -c -e "${want}" || true)" "${why}" ;;
    census)    t_assert_contains "$(_run "${fix}" --census)" "${want}" "${why}" ;;
    census-rc) t_assert_eq "${want}" "$(_rc "${fix}" --census)" "${why}" ;;
  esac
  rm -rf "${fix}"
}
_verdict()   { _expect rc "$@"; }
_says()      { _expect says "$@"; }
_says_not()  { _expect says-not "$@"; }
_census()    { _expect census "$@"; }
_census_rc() { _expect census-rc "$@"; }
# _called <rc> <why> <caller.sh content>: used_fn defined, one line in caller.sh
_called()  { _verdict "$1" "$2" "${USED}" "" linux/scripts/caller.sh "$3"; }
# _mask <assert fn> <want> <why> [rel content]...: subject.sh and other.sh both define foo_fn, unlinked.
_mask() { local fn="$1"; shift; "${fn}" "$1" "$2" "${MASKED}" "" \
  linux/scripts/other.sh "${MASKING}" "${@:3}"; }

# A runner that sources both definers, so they can meet in one shell.
LINKED=(linux/scripts/runner.sh $'. ./subject.sh\n. ./other.sh')

_section_basics() {
t_case "a function nothing names fails, and says which"
_verdict 1 "printing is not enough; it must fail" "${DEAD}"
_says "NEW dead function" "the heading names the failure class" "${DEAD}"
_says "linux/scripts/subject.sh  dead_fn" "file and name, tab shown as two spaces" "${DEAD}"
_says "1 shell functions; 1 named nowhere else" "the census line is printed" "${DEAD}"

t_case "a function called from another shell file passes"
_called 0 "a plain call is a use" 'used_fn "$@"'
_says "OK: no new dead functions" "the pass line" "${USED}" "" \
  linux/host-config/tool.sh 'used_fn'

t_case "linux/host-config is scanned for definitions, not only for calls"
_verdict 1 "an operator tool's dead helper must fail too" ':' "" \
  linux/host-config/tool.sh "${DEAD}"
_says "linux/host-config/tool.sh  dead_fn" "the host-config path is reported" ':' "" \
  linux/host-config/tool.sh "${DEAD}"

t_case "a mention only inside a comment is still dead"
_called 1 "a whole-line comment is not a use" '# used_fn documents itself here'
_called 1 "a trailing comment is not a use" 'true # then used_fn would run'
_called 1 "a tab-indented comment is not a use" $'\t# used_fn would run here'
_called 1 "a comment above other code is not a use" $'# used_fn documents itself\ntrue'

t_case "a hash that is not a comment does not swallow the call after it"
_called 0 '${#arr[@]} is arithmetic, not a comment' 'n="${#arr[@]}"; used_fn "${n}"'
_called 0 '$# is the argument count, not a comment' '[ "$#" -gt 0 ] && used_fn'

t_case "a Dockerfile RUN naming the function is a use"
_verdict 0 "bash -c from a Dockerfile is how stages call helpers" "${USED}" "" \
  linux/Dockerfile.subject 'RUN bash -c ". /opt/subject.sh && used_fn"'
_verdict 1 "but a commented-out RUN is not" "${USED}" "" \
  linux/Dockerfile.subject '# RUN bash -c ". /opt/subject.sh && used_fn"'

t_case "workflows, docs/scripts tooling and the Makefile are corpus too"
_verdict 0 "a workflow step is a use" "${USED}" "" \
  .github/workflows/ci.yml $'jobs:\n  x:\n    steps:\n      - run: used_fn'
_verdict 0 "a python tool shelling out is a use" "${USED}" "" \
  docs/scripts/tool.py 'subprocess.run(["bash", "-c", "used_fn"])'
_verdict 0 "a Makefile recipe is a use" "${USED}" "" \
  Makefile $'x:\n\tused_fn'

t_case "prose, the Windows lane, built bundles and the gate's own baselines are not corpus"
_verdict 1 "docs/*.md never counts" "${USED}" "" \
  "${D}guide.md" 'Call used_fn to do the thing.'
_verdict 1 "windows/ is its own lane" "${USED}" "" \
  windows/scripts/x.ps1 'bash -c used_fn'
_verdict 1 "a built web bundle is an artifact, not a caller" "${USED}" "" \
  linux/webserver/dist/main.dart.js 'var a=used_fn(1);'
_verdict 0 "only the web bundle is excluded, not every dist/ path" "${USED}" "" \
  linux/scripts/dist/tool.sh 'used_fn'
_verdict 1 "a quality-gate .allow row describes code, it does not run it" "${USED}" "" \
  linux/scripts/function-size.allow 'linux/scripts/subject.sh | used_fn | 90 | baseline'
_verdict 1 "a .patch quotes code, it does not run it" "${USED}" "" \
  linux/scripts/fix.patch $'@@ -1 +1 @@\n+used_fn'
_verdict 1 "a .diff quotes code, it does not run it" "${USED}" "" \
  linux/scripts/fix.diff $'@@ -1 +1 @@\n+used_fn'
_verdict 1 "a patches/ directory holds upstream source, not callers" "${USED}" "" \
  linux/scripts/patches/fix.sh 'used_fn'
_verdict 1 "a pytest cache is a test-run artifact" "${USED}" "" \
  linux/scripts/.pytest_cache/v/cache/nodeids '["tests/x.py::used_fn"]'
_verdict 1 "a dart tool cache is generated too" "${USED}" "" \
  linux/webserver/.dart_tool/package_config.json '{"name": "used_fn"}'
_verdict 1 "a mutation manifest quotes code, it does not run it" "${USED}" "" \
  docs/scripts/mutations.d/linux__scripts__x.sh.json '[{"find": "used_fn", "replace": ":"}]'
}

_section_defs() {
t_case "a definition naming ITSELF is not a use: a diagnostic is not a caller"
_verdict 1 "the corpus scan strips comments and heads, never string literals" \
  $'dead_fn() {\n  printf \'dead_fn: no toolchain\\n\' >&2\n}'
_verdict 1 "and recursion is not an external caller either" \
  $'dead_fn() {\n  [ "$#" -gt 0 ] && dead_fn "${@:2}"\n}'
_verdict 0 "a real caller elsewhere still wins over the discount" "${USED}" "" \
  linux/scripts/caller.sh 'used_fn'
_verdict 0 "a self-mention next to a real call does not subtract that call away" \
  $'used_fn() {\n  printf \'used_fn: ok\\n\'\n}' "" \
  linux/scripts/caller.sh 'used_fn'

t_case "word boundaries: a longer identifier is not a use"
_called 1 "a suffix is a different name" 'used_fn_extra'
_called 1 "a prefix is a different name" 'my_used_fn'
_called 0 "but a hyphen is a boundary" 'run-used_fn'

t_case "a second definition is not a use: two heads and zero calls is still dead"
_verdict 1 "definitions never count" "${DEAD}" "" \
  linux/scripts/other.sh "${DEAD}"
_says "linux/scripts/other.sh  dead_fn" "both copies are reported" "${DEAD}" "" \
  linux/scripts/other.sh "${DEAD}"
_verdict 1 "an indented one-liner head does not count as a use either" "${DEAD}" "" \
  linux/scripts/caller.sh '  dead_fn() { :; }'
_verdict 1 "nor does a head below the first line of the caller" "${DEAD}" "" \
  linux/scripts/caller.sh $'true\n  dead_fn() { :; }'
_verdict 1 "nor does the subject's own head below its first line" $'set -u\n'"${DEAD}"

t_case "a one-line function on the last line of a file is a definition"
_verdict 1 "the old brace walker never yielded a one-liner at EOF" 'dead_fn() { :; }'

t_case "the function keyword form is a definition too"
_verdict 1 "function name { is bash" $'function dead_fn {\n  :\n}'
_verdict 1 "function name() { is bash" $'function dead_fn() {\n  :\n}'

t_case "a frozen dead function passes -- the allow file itself is not a use"
_verdict 0 "frozen is the contract" "${DEAD}" "${FROZEN_DEAD}"
_verdict 0 "reason comments are allowed between rows" "${DEAD}" $'# reason\n'"${FROZEN_DEAD}"

t_case "a stale freeze fails, both when the function is called again and when it is gone"
_verdict 1 "a freeze must not outlive its subject" "${USED}" "${FROZEN_USED}" \
  linux/Dockerfile.x 'RUN used_fn'
_says "STALE entr" "the stale heading" "${USED}" "${FROZEN_USED}" \
  linux/scripts/caller.sh 'used_fn'
_says "linux/scripts/subject.sh  used_fn" "names the row to delete" "${USED}" "${FROZEN_USED}" \
  .github/ci.yml 'run: used_fn'
_verdict 1 "a frozen name that is no longer defined is stale" ':' "${FROZEN_DEAD}"

}

_section_mask() {
t_case "same-name masking: the unlinked-definer arm fails what the name table cannot see"
_mask _verdict 1 "no mention of foo_fn can be about this copy, so the gate must say so"
_mask _says "[unlinked definer]" "the row is tagged so the author knows which arm fired"
_mask _says "1 more unlinked from every other definer" "the header counts the arm separately"
_mask _census $'linux/scripts/subject.sh\tfoo_fn' "--census is the pass that does see it"
_mask _census "1 of them unlinked" "the census header carries the arm's count"
_verdict 0 "and a frozen row still passes, same two-way contract" \
  "${MASKED}" $'linux/scripts/subject.sh\tfoo_fn' linux/scripts/other.sh "${MASKING}"

t_case "the unlinked-definer arm keeps quiet wherever the two definers could meet"
_mask _verdict 0 "a third file naming both basenames can load them into one shell" "${LINKED[@]}"
_mask _verdict 0 "one mention from a file that does NOT define the name is a real caller" \
  linux/scripts/caller.sh 'foo_fn'
_verdict 0 "the peer naming the subject is that same link seen from one side" \
  "${MASKED}" "" linux/scripts/other.sh $'# loads subject.sh\n'"${MASKING}"
_verdict 0 "the subject naming the peer is the link from the other side" \
  $'# loads other.sh\n'"${MASKED}" "" linux/scripts/other.sh "${MASKING}"
_verdict 0 "a definition its own file names again was never a candidate" \
  $'foo_fn() {\n  :\n}\nfoo_fn' "" linux/scripts/other.sh "${MASKING}"
_verdict 1 "a stale unlinked freeze fails once the two files are linked" \
  "${MASKED}" $'linux/scripts/subject.sh\tfoo_fn' linux/scripts/other.sh "${MASKING}" \
  "${LINKED[@]}"
# A disarmed row must name the file that disarmed it, or the reader deletes a freeze that still holds.
_says "unlinked arm DISARMED by" "a disarmed row must not read as a revived function" \
  "${MASKED}" $'linux/scripts/subject.sh\tfoo_fn' linux/scripts/other.sh "${MASKING}" \
  "${LINKED[@]}"
_says "which now names both subject.sh and other.sh" "name the two basenames, so the claim is checkable" \
  "${MASKED}" $'linux/scripts/subject.sh\tfoo_fn' linux/scripts/other.sh "${MASKING}" \
  "${LINKED[@]}"
_says "the function is not called again" "the correction the heading needs" \
  "${MASKED}" $'linux/scripts/subject.sh\tfoo_fn' linux/scripts/other.sh "${MASKING}" \
  "${LINKED[@]}"
# A row stale because subject.sh now calls foo_fn stays plain: a file naming one definer disarms nothing.
_says_not DISARMED "a file naming ONE definer cannot disarm anything, so the row stays plain" \
  "${MASKING}" $'linux/scripts/subject.sh\tfoo_fn' \
  linux/scripts/other.sh "${MASKING}" \
  linux/scripts/third.sh $'# loads subject.sh\n:' 

_mask _census "1 definition(s) their own file never names again" "the considered count"
_mask _census "1 of those in a file that sources nothing" "the isolated tier counts it too"
_census_rc 0 "the census reports, it never fails a build" "${MASKED}"

t_case "the masked census tier is keyed on (file, name), not on the file's reachability"
_census "masked (1)" "a second definer is what the one name table cannot separate" \
  $'. ./lib.sh\n'"${MASKED}" "" linux/scripts/other.sh "${MASKING}"
_census $'linux/scripts/subject.sh\tfoo_fn' "the masked row names file AND function" \
  $'. ./lib.sh\n'"${MASKED}" "" linux/scripts/other.sh "${MASKING}"
_census "none -- every candidate owns its name" "a name only one file defines is not masked" \
  "${DEAD}"
_mask _census "1 share their name with another file's definition" "the masked count is in the header"

t_case "the census lists only files that source nothing and that nothing else names"
_census "0 of those in a file that sources nothing" "a file that sources a library can be called back into it" \
  $'. ./lib.sh\n'"${MASKED}" "" linux/scripts/other.sh "${MASKING}"
_census "none -- every candidate sits in a sourced or externally named file" \
  "the isolated tier says so in its own words" \
  "${MASKED}" "" linux/scripts/runner.sh 'bash subject.sh'
_census "0 of those in a file that sources nothing" "a file another file names by basename may be run from there" \
  "${MASKED}" "" linux/scripts/runner.sh 'bash subject.sh'
}

_section_history() {
t_case "the 2026-09-04 DEAD group is deleted, rows and all"
ROOT="$(cd "${SCRIPTS_DIR}/../.." && pwd)"
FFMPEG_SH="linux/scripts/03-media/build/ffmpeg/build-ffmpeg.sh"
# _defs <path> <name> -> how many `<name>() {` definitions live under <path>
_defs() { ( cd "${ROOT}" && grep -rhE "^[[:space:]]*$2\(\)[[:space:]]*\{" "$1" \
            --include='*.sh' 2>/dev/null | wc -l | tr -d ' ' ); }
for _fn in cpython_ext_dev_packages_optional cpython_ext_modules_optional \
           cpython_ext_modules_required _cpython_ext_modules_by_class \
           verify_shared_lib_optional; do
  t_assert_eq "0" "$(_defs linux "${_fn}")" "${_fn} was deleted as dead"
  t_assert_eq "0" "$(grep -c -e "${_fn}" "${SCRIPTS_DIR}/dead-functions.allow")" \
    "and its freeze went with it"
done
t_assert_eq "0" "$(_defs "${FFMPEG_SH}" cleanup)" \
  "same-name masking hides ffmpeg's cleanup() from the gate; only this pin sees it"

t_case "the verify-parity row the masking used to make unwritable"
# Assembled, never spelled: a literal in this corpus file would switch the unlinked arm back off.
_CP="$(printf 'check_%s' python)"
_PKG="linux/scripts/06-packaging"
PARITY_SH="${_PKG}/$(printf 'verify-%s.sh' parity)"
SMOKE_TC="${_PKG}/$(printf 'smoke-%s.sh' toolchain)"
t_assert_eq "1" "$(_defs "${PARITY_SH}" "${_CP}")" \
  "still reached as check_\${check_name} over CHECK_LIST"
t_assert_eq "1" "$(_defs "${SMOKE_TC}" "${_CP}")" \
  "and the smoke script still owns the name that masked it"
t_assert_eq "0" "$(grep -c -e "$(printf '%s\t%s' "${PARITY_SH##*/}" "${_CP}")" \
  "${SCRIPTS_DIR}/dead-functions.allow")" \
  "a contract suite names it now, so no freeze is left to hold"
t_assert_grep "${TESTS_DIR}/test-verify-parity-checks.sh" "${_CP}"
}

_section_real() {
t_case "the REAL tree is clean today"
t_assert_eq "0" "$( "${PY}" "${GATE}" >/dev/null 2>&1; echo $? )"
t_assert_eq "0" "$( "${PY}" "${GATE}" --census >/dev/null 2>&1; echo $? )"
}

_section_shared() {
t_case "a declared shared bootstrap has a real image-consumer caller, not an inert name"
shared_hub="$(_fixture ':')"
mkdir -p "${shared_hub}/linux/scripts/01-core"
cp "${SCRIPTS_DIR}/image-acceptance.py" "${shared_hub}/linux/scripts/"
cp "${SCRIPTS_DIR}/01-core/registry_client.py" "${shared_hub}/linux/scripts/01-core/"
mkdir -p "${shared_hub}/shared/config"
cp "${SCRIPTS_DIR}/../../shared/config/shared-assets.manifest" "${shared_hub}/shared/config/"
shared_plan="${shared_hub}/shared/config/image-consumers.json"
cat > "${shared_plan}" <<'JSON'
{"schema_version":1,"platform":"linux/amd64","timeout_seconds":60,"consumers":[{"name":"consumer","repository":"Example/Consumer","ref":"develop","command":["bash","-lc","source scripts/lib/antfrastructure.sh; antfrastructure_source linux/scripts/01-core/platform.sh"]}]}
JSON
shared_consumer="$(gate_tree_git $'antfrastructure_source() {\n  source "$1"\n}' scripts/lib/antfrastructure.sh)"
printf 'antfrastructure-sh scripts/lib/antfrastructure.sh\n' > "${shared_consumer}/.antfrastructure-shared.manifest"
t_git_commit "${shared_consumer}"
shared_gate="${shared_hub}/linux/scripts/verify_dead_functions.py"
t_assert_eq 0 "$(t_rc "${PY}" "${shared_gate}" --root "${shared_consumer}")" \
  "the checked image command calls the declared mirror API"

_shared_command() {
  "${PY}" - "${shared_plan}" "$1" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as source:
    plan = json.load(source)
plan["consumers"][0]["command"][2] = sys.argv[2]
with open(sys.argv[1], "w", encoding="utf-8") as target:
    json.dump(plan, target)
PY
}
mkdir -p "${shared_consumer}/scripts/linux/lib"
mv "${shared_consumer}/scripts/lib/antfrastructure.sh" "${shared_consumer}/scripts/linux/lib/antfrastructure.sh"
printf 'antfrastructure-sh\n' > "${shared_consumer}/.antfrastructure-shared.manifest"
_shared_command 'source scripts/linux/lib/antfrastructure.sh; antfrastructure_source linux/scripts/01-core/platform.sh'
t_git_commit "${shared_consumer}"
t_assert_eq 0 "$(t_rc "${PY}" "${shared_gate}" --root "${shared_consumer}")" \
  "the registry default resolves a declaration without a path override"
mv "${shared_consumer}/scripts/linux/lib/antfrastructure.sh" "${shared_consumer}/scripts/lib/antfrastructure.sh"
printf 'antfrastructure-sh scripts/lib/antfrastructure.sh\n' > "${shared_consumer}/.antfrastructure-shared.manifest"
_shared_command 'source scripts/lib/antfrastructure.sh; echo antfrastructure_source'
t_git_commit "${shared_consumer}"
t_assert_eq 1 "$(t_rc "${PY}" "${shared_gate}" --root "${shared_consumer}")" \
  "echoing the API name is not a shell call"
t_assert_contains "$("${PY}" "${shared_gate}" --root "${shared_consumer}" 2>&1)" \
  "scripts/lib/antfrastructure.sh  antfrastructure_source" "the missing real call names the mirror"

_shared_command 'source scripts/lib/antfrastructure.sh; printf "%s" "antfrastructure_source"'
t_assert_eq 1 "$(t_rc "${PY}" "${shared_gate}" --root "${shared_consumer}")" \
  "a quoted API name is not a shell call"

_shared_command 'antfrastructure_source linux/scripts/01-core/platform.sh; source scripts/lib/antfrastructure.sh'
t_assert_eq 1 "$(t_rc "${PY}" "${shared_gate}" --root "${shared_consumer}")" \
  "calling before sourcing the mirror is not executable shared API evidence"

_shared_command 'source scripts/lib/antfrastructure.sh; antfrastructure_source linux/scripts/01-core/platform.sh'
printf '# no shared bootstrap declaration\n' > "${shared_consumer}/.antfrastructure-shared.manifest"
t_assert_eq 1 "$(t_rc "${PY}" "${shared_gate}" --root "${shared_consumer}")" \
  "a missing manifest declaration cannot import another consumer's call"
printf 'antfrastructure-sh scripts/lib/antfrastructure.sh\n' > "${shared_consumer}/.antfrastructure-shared.manifest"
printf '%s\n' "${DEAD}" > "${shared_consumer}/scripts/local.sh"
t_git_commit "${shared_consumer}"
t_assert_eq 1 "$(t_rc "${PY}" "${shared_gate}" --root "${shared_consumer}")" \
  "real local dead code still fails with external shared API evidence"
rm -rf "${shared_hub}" "${shared_consumer}"
}

_section_root() {
# Every fixture above plants its tree around the gate, so only gate_root_arm reaches --root.
t_case "--root grades the named tree, and reads its freeze file"
_root_subject="${DEAD}"
gate_root_arm "${PY}" "${GATE}" "${_root_subject}" dead-functions.allow $'zz-sentinel.sh\tzz_sentinel' zz_sentinel
}

t_sections _section_basics _section_defs _section_mask _section_history _section_real _section_shared _section_root -- "$@"
t_summary
