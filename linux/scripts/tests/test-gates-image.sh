#!/usr/bin/env bash
# The gates image's smoke on stubbed tools, its builder plans and its in-image gate run on a stub nerdctl; see docs/gates-image.md#the-contract
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SMOKE="${TESTS_DIR}/../06-packaging/smoke-gates-image.sh"
BUILDER="${TESTS_DIR}/../build-addon-image.sh"
CHECK="${TESTS_DIR}/../check-gates-image.sh"
CORE="${TESTS_DIR}/../01-core"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
_sbin="${_work}/sbin"
mkdir -p "${_sbin}"
_gersemi_project="${TESTS_DIR}/../../../quality/gersemi/pyproject.toml"
install -D "${_gersemi_project}" "${_work}/gates/quality/gersemi/pyproject.toml"
for _tool in bash env id sed head mktemp rm mkdir printf cat dirname chmod; do
  _path="$(command -v "${_tool}")" && ln -s "${_path}" "${_sbin}/${_tool}"
done
cat > "${_work}/pins.env" <<'PINS'
SHELLCHECK_VERSION=v0.12.0
ACTIONLINT_VERSION=1.7.12
HADOLINT_VERSION=v2.15.1
GITLEAKS_VERSION=8.30.1
RUFF_VERSION=0.17.7
TY_VERSION=0.0.115
PINS

# <name> <version output>: a stub that prints its version banner, or its FAKE_<NAME> override.
_stub() {
  local var="FAKE_${1//-/_}"
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "${%s:-%s}"\n' "${var^^}" "$2" > "${_sbin}/$1"
  chmod +x "${_sbin}/$1"
}
_stub shellcheck $'ShellCheck\nversion: 0.12.0'
_stub actionlint '1.7.12'
_stub hadolint 'Haskell Dockerfile Linter 2.15.1'
_stub gitleaks 'gitleaks version 8.30.1'
_stub ruff 'ruff 0.17.7'
_stub ty 'ty 0.0.115 (abc 2026-12-01)'
_stub gersemi "gersemi $(grep -o '[0-9][0-9.]*[0-9]"\]' "${_gersemi_project}" | tr -d '"]')"
_stub git 'git version 2'
printf '#!/usr/bin/env bash\necho 1\n' > "${_sbin}/jq"
printf '#!/usr/bin/env bash\nexit "${FAKE_PY_RC:-0}"\n' > "${_sbin}/python3"
# uv sync plants the entry points FAKE_UV_PLANT names, then exits FAKE_UV_RC.
cat > "${_sbin}/uv" <<'STUB'
#!/usr/bin/env bash
mkdir -p "${UV_PROJECT_ENVIRONMENT}/bin"
for t in ${FAKE_UV_PLANT-ruff ty}; do
  printf '#!/bin/sh\n' > "${UV_PROJECT_ENVIRONMENT}/bin/${t}"
  chmod +x "${UV_PROJECT_ENVIRONMENT}/bin/${t}"
done
exit "${FAKE_UV_RC:-0}"
STUB
chmod +x "${_sbin}/jq" "${_sbin}/python3" "${_sbin}/uv"

_smoke() {
  env -i PATH="${_sbin}" RUNTIME_UID="$(id -u)" LOAD_VERSIONS_ENV="${CORE}/load-versions-env.sh" \
    FAKE_SHELLCHECK="${FAKE_SHELLCHECK:-}" FAKE_RUFF="${FAKE_RUFF:-}" FAKE_TY="${FAKE_TY:-}" FAKE_GERSEMI="${FAKE_GERSEMI:-}" \
    FAKE_PY_RC="${FAKE_PY_RC:-0}" FAKE_UV_RC="${FAKE_UV_RC:-0}" FAKE_UV_PLANT="${FAKE_UV_PLANT-ruff ty}" \
    bash "${SMOKE}" "${_work}/pins.env" "${_work}/gates" 2>&1
}

t_case "every row passes on a good image, and the summary counts them"
t_assert_contains "$(_smoke)" "gates-smoke: 14 ok, 0 failed"

t_case "a tool off its pin fails its row"
t_assert_contains "$(FAKE_SHELLCHECK=$'ShellCheck\nversion: 0.11.0' _smoke)" "FAIL shellcheck-pin"
t_assert_contains "$(FAKE_RUFF='ruff 0.16.4' _smoke)" "FAIL ruff-pin"
t_assert_contains "$(FAKE_TY='ty 0.0.114' _smoke)" "FAIL ty-pin"
t_assert_contains "$(FAKE_GERSEMI='gersemi 0.0.1' _smoke)" "FAIL gersemi-pin"

t_case "a pin the row cannot read fails it, even beside a tool that prints no version"
sed 's/\["gersemi/[\n"gersemi/' "${_gersemi_project}" > "${_work}/gates/quality/gersemi/pyproject.toml"
t_assert_contains "$(FAKE_GERSEMI=crashed _smoke)" "FAIL gersemi-pin"
cp "${_gersemi_project}" "${_work}/gates/quality/gersemi/pyproject.toml"

t_case "a tool missing from PATH fails its row"
mv "${_sbin}/actionlint" "${_work}/actionlint.off"
t_assert_contains "$(_smoke)" "FAIL actionlint-pin"
mv "${_work}/actionlint.off" "${_sbin}/actionlint"

t_case "the quality venv's modules and the offline locked sync are rows"
t_assert_contains "$(FAKE_PY_RC=1 _smoke)" "FAIL python-modules"
t_assert_contains "$(FAKE_UV_RC=1 _smoke)" "FAIL uv-offline-sync"
t_assert_contains "$(FAKE_UV_PLANT=ruff _smoke)" "FAIL uv-offline-sync"

t_case "pwsh or a compiler on PATH breaks the profile"
_stub pwsh 'PowerShell 7'
t_assert_contains "$(_smoke)" "FAIL no-pwsh"
rm -f "${_sbin}/pwsh"
_stub gcc 'gcc 15'
t_assert_contains "$(_smoke)" "FAIL no-toolchain"
rm -f "${_sbin}/gcc"

t_case "the smoke's exit status follows its rows"
t_assert_eq 1 "$(FAKE_RUFF='ruff 0' _smoke >/dev/null; echo $?)"
t_assert_eq 0 "$(_smoke >/dev/null; echo $?)"

t_case "a row table that asserted nothing is red"
t_assert_eq 1 "$(bash -c 'source "$1"; smoke_rows_verdict empty-smoke' _ "${TESTS_DIR}/../06-packaging/smoke-rows.sh" >/dev/null 2>&1; echo $?)"

# A dry run pins the source; the stub answers offline (test-registry-digest.sh covers the index path).
_fix="${TESTS_DIR}/fixtures/registry-digest"
_dry() {
  NERDCTL_BIN="${_fix}/nerdctl" STUB_VERBOSE="${_fix}/verbose-manifest.json" STUB_INDEX="${_fix}/index.json" \
    STUB_CALLS="${_work}/calls" bash "${BUILDER}" --addon gates --dry-run "$@" 2>&1
}

t_case "gates plans amd64 and arm64 by default, as :latest-gates, from the published :latest-slim"
: > "${_work}/calls"
t_assert_contains "$(_dry)" "latest-gates for amd64,arm64"
t_assert_grep "${_work}/calls" ':latest-slim$'

# addon_build_arch alone, on stubs that record what it runs.
_build_arch() {
  local fn
  fn="$(t_fn_src "${BUILDER}" addon_build_arch)" || return 1
  ADDON_NAME="$1" REPO_ROOT=/hub bash -c "${fn}"'
    addon_parent_ref() { printf "src@sha256:c"; }
    append_common_build_args() { :; }
    append_script_closure_context() { :; }
    ancestry_label_args() { :; }
    addon_dockerfile() { printf "linux/Dockerfile.%s" "${ADDON_NAME}"; }
    addon_image_tag() { printf "img:latest-%s-%s" "$1" "$2"; }
    run_nerdctl_build() { :; }
    log() { :; }
    run() { printf "RUN %s\n" "$*"; }
    addon_build_arch idx amd64'
}

t_case "a gates build runs the gates inside the image it tagged; another add-on does not"
t_assert_contains "$(_build_arch gates)" "RUN bash /hub/linux/scripts/check-gates-image.sh --platform linux/amd64 img:latest-gates-amd64"
t_assert_eq "" "$(_build_arch slim)"

t_case "gates refuses riscv64, which actionlint and gitleaks do not build"
t_assert_contains "$(_dry --arches riscv64)" "publish no Linux build for riscv64"
t_assert_eq 1 "$(_dry --arches riscv64 >/dev/null; echo $?)"

# A stub nerdctl records its argv and what the mounted copy holds, then exits FAKE_RC.
_repo="${_work}/repo"
mkdir -p "${_repo}"
printf 'gate input\n' > "${_repo}/tracked.txt"
git -C "${_repo}" init -q
t_git_commit "${_repo}"
printf 'not committed\n' > "${_repo}/dirty.txt"
cat > "${_work}/nerdctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$@" > "${STUB_ARGS}"
for a in "$@"; do case "${a}" in *:/workspace) src="${a%:/workspace}" ;; esac; done
ls "${src}" > "${STUB_TREE}"
git -C "${src}" log --oneline | wc -l > "${STUB_COMMITS}"
exit "${FAKE_RC:-0}"
STUB
chmod +x "${_work}/nerdctl"
_check() {
  NERDCTL_BIN="${_work}/nerdctl" STUB_ARGS="${_work}/args" STUB_TREE="${_work}/tree" STUB_COMMITS="${_work}/commits" \
    bash "${CHECK}" --repo "${_repo}" "$@"
}

t_case "the in-image run is offline, skips only the T2 slugs and runs preflight over committed HEAD"
t_assert_ok _check --platform linux/arm64 img:gates
t_assert_grep "${_work}/args" '^none$'
t_assert_grep "${_work}/args" '^PREFLIGHT_SKIP=mutations,script-tests,cmake-presets,powershell-lint$'
t_assert_grep "${_work}/args" '^linux/arm64$'
t_assert_grep "${_work}/args" '^linux/scripts/preflight.sh$'
t_assert_grep "${_work}/tree" '^tracked.txt$'
t_assert_no_grep "${_work}/tree" '^dirty.txt$'
t_assert_eq 2 "$(tr -d ' ' < "${_work}/commits")"

t_case "a red gate inside the image fails the check"
t_assert_eq 3 "$(FAKE_RC=3 _check img:gates >/dev/null 2>&1; echo $?)"

t_summary
