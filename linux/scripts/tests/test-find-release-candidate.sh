#!/usr/bin/env bash
# find-release-candidate.sh over a stubbed gh that answers the --jq lines, and release-finished.yml's guards; not covered: the jq filters against GitHub's real payload.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare _work
t_fixture_workspace_init _work || exit 1
FIND="${TESTS_DIR}/../06-packaging/find-release-candidate.sh"
WORKFLOW="${TESTS_DIR}/../../../.github/workflows/release-finished.yml"
mkdir -p "${_work}/bin"
# The runs answer ${FIX}/runs, the uploads of run N ${FIX}/uploads.N; <file>.rc is the exit code.
cat > "${_work}/bin/gh" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${GH_LOG}"
file=runs
if [[ "$2" =~ /actions/runs/([0-9]+)/artifacts ]]; then file="uploads.${BASH_REMATCH[1]}"; fi
cat "${FIX}/${file}" 2>/dev/null
exit "$(cat "${FIX}/${file}.rc" 2>/dev/null || echo 0)"
STUB
chmod +x "${_work}/bin/gh"
HEAD_SHA="$(printf 'a%.0s' {1..40})"
OLD_SHA="$(printf 'b%.0s' {1..40})"
UPLOAD=release-candidate-files
declare out rc
_find() {
  local file
  for file in log output summary; do : > "${_work}/${file}"; done
  local -a given=(REPO=o/r "SHA=${HEAD_SHA}" "REF=${REF:-refs/heads/main}")
  given+=("WORKFLOW_REF=${WREF:-o/r/.github/workflows/release.yml@refs/heads/main}" "PATH=${_work}/bin:${PATH}")
  given+=("DRY_RUN=${DRY:-false}" "GITHUB_STEP_SUMMARY=${_work}/summary" "GITHUB_OUTPUT=${_work}/output" "FIX=${_work}" "GH_LOG=${_work}/log")
  out="$(env "${given[@]}" timeout 30 bash "${FIND}" 2>&1)"
  rc=$?
}
# <id|sha|branch|event|conclusion|repository>...: the runs the API lists, newest first.
_runs() {
  rm -f "${_work}"/runs* "${_work}"/uploads*
  : > "${_work}/runs"
  local run
  for run in "$@"; do tr '|' '\t' <<<"${run}" >> "${_work}/runs"; done
}
# <run> <artifact|name>...: the uploads that the run still keeps.
_uploads() {
  local run="$1" upload
  shift
  : > "${_work}/uploads.${run}"
  for upload in "$@"; do tr '|' '\t' <<<"${upload}" >> "${_work}/uploads.${run}"; done
}
_good() { printf '%s|%s|develop|workflow_dispatch|success|o/r' "$1" "${HEAD_SHA}"; }
_builds() {
  t_assert_eq 0 "${rc}" "$1"
  t_assert_eq $'run=\nartifact=' "$(cat "${_work}/output")" "$1"
}

t_case "a finished candidate of this commit: its run and its newest upload"
_runs "$(_good 7)"
_uploads 7 "70|${UPLOAD}" "72|${UPLOAD}" "71|${UPLOAD}" "99|other"
_find
t_assert_eq 0 "${rc}"
t_assert_eq $'run=7\nartifact=72' "$(cat "${_work}/output")"
t_assert_contains "$(cat "${_work}/log")" "actions/workflows/release.yml/runs?head_sha=${HEAD_SHA}&branch=develop&event=workflow_dispatch&status=success"
t_assert_contains "$(cat "${_work}/log")" "actions/runs/7/artifacts?name=${UPLOAD}"
t_assert_contains "$(cat "${_work}/summary")" "candidate run 7"

t_case "no run, or a run without the upload such as a dry run: main builds"
_runs
_find
_builds "no run"
_runs "$(_good 7)"
_uploads 7 "99|other"
_find
_builds "a dry run"
t_assert_contains "${out}" "run 7 has no ${UPLOAD}"

t_case "an older candidate still counts when the newest run has no upload"
_runs "$(_good 8)" "$(_good 7)"
_uploads 8
_uploads 7 "70|${UPLOAD}"
_find
t_assert_eq $'run=7\nartifact=70' "$(cat "${_work}/output")"

t_case "another commit, branch, event, result or repository never counts, whatever the API lists"
for run in "7|${OLD_SHA}|develop|workflow_dispatch|success|o/r" "7|${HEAD_SHA}|feature|workflow_dispatch|success|o/r" \
  "7|${HEAD_SHA}|develop|pull_request|success|o/r" "7|${HEAD_SHA}|develop|workflow_dispatch|failure|o/r" \
  "7|${HEAD_SHA}|develop|workflow_dispatch|success|fork/r"; do
  _runs "${run}"
  _uploads 7 "70|${UPLOAD}"
  _find
  _builds "${run}"
done

t_case "outside main nothing is asked"
_runs "$(_good 7)"
_uploads 7 "70|${UPLOAD}"
REF=refs/heads/develop _find
_builds "develop"
t_assert_eq "" "$(cat "${_work}/log")"

t_case "a dry run on main never publishes the candidate"
DRY=true _find
_builds "a dry run on main"

t_case "an unreadable answer stops the release instead of building for an hour"
_runs
echo 1 > "${_work}/runs.rc"
_find
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "could not be read"
_runs "$(_good 7)"
echo 1 > "${_work}/uploads.7.rc"
_find
t_assert_eq 1 "${rc}"
_runs "x|${HEAD_SHA}|develop|workflow_dispatch|success|o/r"
_find
t_assert_eq 1 "${rc}"
WREF=nonsense _find
t_assert_eq 1 "${rc}"

# _job <name>: the lines of one job of the workflow, from its key to the next job's.
_job() { awk -v job="  $1:" '{ sub(/\r$/, "") } $0 == job { on = 1; next } on && /^  [a-z-]+:$/ { exit } on' "${WORKFLOW}"; }

t_case "release-finished.yml: the search only reads; publishing needs main, a run and unchanged bytes"
t_assert_contains "$(_job find)" "contents: read"
t_assert_eq 0 "$(_job find | grep -c 'contents: write')"
publish="$(_job publish)"
t_assert_contains "${publish}" "if: github.ref == 'refs/heads/main' && needs.find.outputs.run != '' && !inputs.dry-run"
t_assert_contains "${publish}" "digest-mismatch: error"
t_assert_contains "${publish}" "artifact-ids: \${{ needs.find.outputs.artifact }}"
t_assert_contains "${publish}" "run-id: \${{ needs.find.outputs.run }}"
t_assert_contains "${publish}" "files=(--assets candidate/files)"

t_summary
