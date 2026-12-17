#!/usr/bin/env bash
# uv.lock is the one source: uv-lock-export.sh makes the hashed file where it is read, and the guard fails a committed export or a reader of a path that is gone. See docs/dependency-pins-and-lockfiles.md#uv-exports-are-made-not-committed
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare WORK HUB
t_fixture_workspace_init WORK HUB || exit 1
read -r -a PY <<< "${PREFLIGHT_PYTHON:-python3}"
GUARD="${HUB}/linux/scripts/uv_lock_single_source.py"
EXPORT="${HUB}/linux/scripts/01-core/uv-lock-export.sh"
VERIFY="${HUB}/linux/scripts/verify-uv-exports.sh"

source "${TESTS_DIR}/test-uv-fixture.sh"
t_uv_fixture_write "${WORK}/stub"
_stubbed() { env PATH="${WORK}/stub:${PATH}" UV_CALLS="${WORK}/calls" "$@"; }

t_case "the helper exports a locked project with hashes, its dependencies only, overrides cleared"
mkdir -p "${WORK}/proj"
: > "${WORK}/proj/pyproject.toml"
: > "${WORK}/proj/uv.lock"
rm -f "${WORK}/calls"
EXPORT_HASHED=1 t_assert_rc 0 _stubbed UV_NO_DEV=1 UV_NO_GROUP=g UV_WORKING_DIR=/elsewhere UV_PROJECT=/other UV_PYTHON=/py bash "${EXPORT}" "${WORK}/proj" "${WORK}/out.txt"
t_assert_contains "$(cat "${WORK}/calls")" "CALL:export --project ${WORK}/proj --frozen --no-dev --no-default-groups --no-emit-project --no-header --no-annotate --format requirements-txt --output-file ${WORK}/out.txt"
t_assert_contains "$(cat "${WORK}/calls")" "ENV:unset:unset:unset:unset" "a caller's directory or interpreter override does not reach uv"
t_assert_contains "$(cat "${WORK}/calls")" "GROUPS:unset:unset:unset" "a caller's group override does not reach uv"
rm -f "${WORK}/calls"
EXPORT_HASHED=1 t_assert_rc 0 _stubbed bash "${EXPORT}" --locked "${WORK}/proj" "${WORK}/out.txt"
t_assert_contains "$(cat "${WORK}/calls")" "CALL:export --project ${WORK}/proj --locked --no-dev"
t_assert_contains "$(cat "${WORK}/out.txt")" "--hash=sha256:"
rm -f "${WORK}/calls"
EXPORT_HASHED=1 t_assert_rc 0 _stubbed bash "${EXPORT}" --locked --python "${WORK}/py" "${WORK}/proj" "${WORK}/out.txt"
t_assert_contains "$(cat "${WORK}/calls")" "CALL:export --project ${WORK}/proj --python ${WORK}/py --locked --no-dev" "--python resolves for that interpreter"
t_assert_rc 2 _stubbed bash "${EXPORT}" --python "" "${WORK}/proj" "${WORK}/out.txt"

t_case "the helper fails on a failed, empty or hashless export, a missing project and a bad call"
EXPORT_HASHED=1 FAIL_EXPORT=7 t_assert_rc 7 _stubbed bash "${EXPORT}" "${WORK}/proj" "${WORK}/out.txt"
# The stub writes nothing for an empty export; the file a failed export leaves must not pass either, so FAIL_EXPORT runs on one.
rm -f "${WORK}/out.txt"
EXPORT_HASHED=1 EMPTY_EXPORT=1 t_assert_rc 1 _stubbed bash "${EXPORT}" "${WORK}/proj" "${WORK}/out.txt"
EXPORT_HASHED=0 t_assert_rc 1 _stubbed bash "${EXPORT}" "${WORK}/proj" "${WORK}/out.txt"
t_assert_rc 1 _stubbed bash "${EXPORT}" "${WORK}/no-such-project" "${WORK}/out.txt"
t_assert_contains "$(_stubbed bash "${EXPORT}" "${WORK}/no-such-project" "${WORK}/out.txt" 2>&1)" "no-such-project holds no pyproject.toml and uv.lock"
t_assert_rc 2 _stubbed bash "${EXPORT}" "${WORK}/proj"
t_assert_rc 2 _stubbed bash "${EXPORT}" "${WORK}/proj" "${WORK}/out.txt" extra

t_case "another uv than the versions.env pin is named, and still exports the same lock"
_pin="$(sed -n 's/^UV_VERSION=//p' "${HUB}/linux/scripts/01-core/versions.env")"
export EXPORT_HASHED=1
t_assert_contains "$(STUB_UV_VERSION=0.0.1 _stubbed bash "${EXPORT}" "${WORK}/proj" "${WORK}/out.txt" 2>&1)" "not the pinned uv ${_pin}"
t_assert_eq "" "$(STUB_UV_VERSION="${_pin}" _stubbed bash "${EXPORT}" "${WORK}/proj" "${WORK}/out.txt" 2>&1)" "the pinned uv exports quietly"
unset EXPORT_HASHED

t_case "sourced, the helper defines uv_lock_export and leaves the caller's shell options alone"
t_assert_eq "function same" "$(bash -c 'before="$-"; source "$1"; type -t uv_lock_export; [ "$-" = "${before}" ] && echo same' _ "${EXPORT}" | xargs)"

t_case "the real lock exports with the hashes it records"
t_needs uv command -v uv
_DD="${HUB}/quality/dartdoc"
t_assert_rc 0 bash "${EXPORT}" "${_DD}" "${WORK}/dartdoc.txt"
_md="$(sed -n 's/^markdown-it-py==\([^ ]*\).*/\1/p' "${WORK}/dartdoc.txt")"
t_assert_eq "${_md}" "$(sed -n '/^name = "markdown-it-py"$/{n;s/^version = "\(.*\)"$/\1/p;}' "${_DD}/uv.lock")" "the export pins the lock's version"
for _h in $(grep -o 'sha256:[0-9a-f]\{64\}' "${WORK}/dartdoc.txt"); do
  grep -qF "${_h}" "${_DD}/uv.lock" || t_assert_eq "in the lock" "${_h}" "every exported hash comes from the lock"
done

# _repo: a fresh git fixture holding a copy of quality/dartdoc and a reader that exports it.
_repo() {
  rm -rf "${WORK}/repo"
  mkdir -p "${WORK}/repo/quality/dartdoc" "${WORK}/repo/linux/scripts" "${WORK}/repo/.github/workflows"
  cp "${HUB}/quality/dartdoc/pyproject.toml" "${HUB}/quality/dartdoc/uv.lock" "${WORK}/repo/quality/dartdoc/"
  printf 'run: bash linux/scripts/01-core/uv-lock-export.sh quality/dartdoc "$T/r.txt" && pip install --require-hashes -r "$T/r.txt"\n' \
    > "${WORK}/repo/.github/workflows/ci.yml"
  git -C "${WORK}/repo" init -q
  t_git_commit "${WORK}/repo"
}
_guard() { "${PY[@]}" "${GUARD}" check "${WORK}/repo"; }
_commit() { printf '%b' "$2" > "${WORK}/repo/$1"; t_git_commit "${WORK}/repo"; }

t_case "the guard passes this repository and lists the projects its readers export"
# A mutation workspace is a copy without .git; there the fixtures below carry the proof.
if git -C "${HUB}" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  t_assert_rc 0 "${PY[@]}" "${GUARD}" check "${HUB}"
  t_assert_contains "$("${PY[@]}" "${GUARD}" projects "${HUB}")" "quality/dartdoc"
fi

t_case "a committed export of a tracked uv.lock fails, under any name"
_repo
t_assert_rc 0 _guard
t_assert_eq "quality/dartdoc" "$("${PY[@]}" "${GUARD}" projects "${WORK}/repo")"
cp "${WORK}/dartdoc.txt" "${WORK}/repo/linux/scripts/renamed.txt"
t_git_commit "${WORK}/repo"
t_assert_rc 1 _guard
t_assert_contains "$(_guard 2>&1)" "linux/scripts/renamed.txt: a committed export of quality/dartdoc/uv.lock"
git -C "${WORK}/repo" rm -q linux/scripts/renamed.txt && t_git_commit "${WORK}/repo"
t_assert_rc 0 _guard
_commit other.txt 'fixture==1 \\\n    --hash=sha256:'"$(printf '%064d' 1)"'\n'
# Hashes no tracked lock records are another tool's pins, not an export.
t_assert_rc 0 _guard

t_case "a retired export's name fails outside the changelogs"
_repo
_commit linux/scripts/read.sh '#!/usr/bin/env bash\npin "${LIB}/dartdoc-guides.requirements.txt"\n'
t_assert_rc 1 _guard
t_assert_contains "$(_guard 2>&1)" "linux/scripts/read.sh:2: names the retired export dartdoc-guides.requirements.txt"
git -C "${WORK}/repo" rm -q linux/scripts/read.sh
mkdir -p "${WORK}/repo/docs"
_commit CHANGELOG.md '- removed linux/scripts/cmake-format.requirements.txt\n'
_archive="docs/changelog-archive-2026-01-01"
_commit "${_archive}.md" '- linux/scripts/lib/dartdoc-guides.requirements.txt\n'
t_assert_rc 0 _guard

t_case "a reader of a requirements path that is not tracked fails"
_repo
_commit linux/scripts/install.sh '#!/usr/bin/env bash\npip install --require-hashes -r linux/scripts/gone.requirements.txt\n'
t_assert_rc 1 _guard
t_assert_contains "$(_guard 2>&1)" "linux/scripts/install.sh:2: reads linux/scripts/gone.requirements.txt, which is not tracked"
_commit linux/scripts/gone.requirements.txt 'hand-written==1\n'
t_assert_rc 0 _guard

t_case "an export of, or a Dockerfile copy from, a directory without a uv project fails"
_repo
_commit .github/workflows/ci.yml 'run: bash linux/scripts/01-core/uv-lock-export.sh quality/gone "$T/r.txt"\n'
t_assert_rc 1 _guard
t_assert_contains "$(_guard 2>&1)" "exports quality/gone, which holds no pyproject.toml and uv.lock"
_commit .github/workflows/ci.yml 'run: bash linux/scripts/01-core/uv-lock-export.sh --locked quality/dartdoc "$T/r.txt"\n'
t_assert_rc 0 _guard
t_assert_eq "quality/dartdoc" "$("${PY[@]}" "${GUARD}" projects "${WORK}/repo")" "the --locked form names its project too"
_commit linux/scripts/read.sh '#!/usr/bin/env bash\nuv_lock_export --locked --python "$P" quality/gone "$T/r.txt"\n'
t_assert_contains "$(_guard 2>&1)" "exports quality/gone" "the --python form names its project too"
_repo
mkdir -p "${WORK}/repo/linux"
_commit linux/Dockerfile.x 'FROM scratch\nCOPY quality/gone/pyproject.toml quality/gone/uv.lock /opt/p/\n'
t_assert_rc 1 _guard
t_assert_contains "$(_guard 2>&1)" "linux/Dockerfile.x:2: copies quality/gone"
_commit linux/Dockerfile.x 'FROM scratch\nCOPY quality/dartdoc/pyproject.toml quality/dartdoc/uv.lock /opt/p/\n'
t_assert_rc 0 _guard

t_case "verify-uv-exports.sh runs the guard, then checks each exported lock with --locked"
_repo
rm -f "${WORK}/calls"
EXPORT_HASHED=1 t_assert_rc 0 _stubbed bash "${VERIFY}" "${WORK}/repo"
t_assert_contains "$(cat "${WORK}/calls")" "CALL:export --project ${WORK}/repo/quality/dartdoc --locked "
EXPORT_HASHED=1 FAIL_EXPORT=3 t_assert_fails _stubbed bash "${VERIFY}" "${WORK}/repo"
EXPORT_HASHED=0 t_assert_rc 1 _stubbed bash "${VERIFY}" "${WORK}/repo"
cp "${WORK}/dartdoc.txt" "${WORK}/repo/committed.txt"
t_git_commit "${WORK}/repo"
rm -f "${WORK}/calls"
EXPORT_HASHED=1 t_assert_rc 1 _stubbed bash "${VERIFY}" "${WORK}/repo"
t_assert_eq absent "$([ -e "${WORK}/calls" ] && echo present || echo absent)" "a committed export fails before any lock is checked"
_repo
_commit .github/workflows/ci.yml 'run: true\n'
EXPORT_HASHED=1 t_assert_rc 1 _stubbed bash "${VERIFY}" "${WORK}/repo"
t_assert_contains "$(EXPORT_HASHED=1 _stubbed bash "${VERIFY}" "${WORK}/repo" 2>&1)" "No reader exports a uv lock"

t_summary
