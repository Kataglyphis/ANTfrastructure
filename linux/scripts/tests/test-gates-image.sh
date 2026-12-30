#!/usr/bin/env bash
# The gates image's smoke on stubbed tools, its builder plans and its in-image gate run on a stub nerdctl; see docs/gates-image.md#the-contract
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/ansible/playbooks/*.yml linux/ansible/tasks/*.yml linux/scripts/tests/*_tests.py
SMOKE="${TESTS_DIR}/../06-packaging/smoke-gates-image.sh"
BUILDER="${TESTS_DIR}/../build-addon-image.sh"
CHECK="${TESTS_DIR}/../check-gates-image.sh"
CORE="${TESTS_DIR}/../01-core"
ANSIBLE="${TESTS_DIR}/../../ansible"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
_sbin="${_work}/sbin"
mkdir -p "${_sbin}"
_gersemi_project="${TESTS_DIR}/../../../quality/gersemi/pyproject.toml"
install -D "${_gersemi_project}" "${_work}/gates/quality/gersemi/pyproject.toml"
mkdir -p "${_work}/gates/ansible"
printf '# a comment\nansible==15.1.0\n' > "${_work}/gates/ansible/requirements.txt"
printf 'ansible-lint==26.11.1\n' > "${_work}/gates/ansible/requirements-lint.txt"
for _tool in bash env id sed head mktemp rm mkdir printf cat dirname chmod grep; do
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
_stub ansible-community 'Ansible community version 15.1.0'
_stub ansible-lint 'ansible-lint 26.11.1 using ansible-core:2.22.1'
_stub ansible-playbook 'ansible-playbook [core 2.22.1]'
_stub ansible-galaxy $'Collection Version\nansible.posix 2.1.0\nansible.windows 3.2.0\ncommunity.general 12.0.1\ncommunity.windows 3.0.1'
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
    FAKE_ANSIBLE_COMMUNITY="${FAKE_ANSIBLE_COMMUNITY:-}" FAKE_ANSIBLE_LINT="${FAKE_ANSIBLE_LINT:-}" FAKE_ANSIBLE_GALAXY="${FAKE_ANSIBLE_GALAXY:-}" \
    ANSIBLE_PLAYBOOK="${FAKE_PLAYBOOK_ENV-${_sbin}/ansible-playbook}" \
    FAKE_PY_RC="${FAKE_PY_RC:-0}" FAKE_UV_RC="${FAKE_UV_RC:-0}" FAKE_UV_PLANT="${FAKE_UV_PLANT-ruff ty}" \
    bash "${SMOKE}" "${_work}/pins.env" "${_work}/gates" 2>&1
}

t_case "every row passes on a good image, and the summary counts them"
t_assert_contains "$(_smoke)" "gates-smoke: 18 ok, 0 failed"

t_case "a tool off its pin fails its row"
t_assert_contains "$(FAKE_SHELLCHECK=$'ShellCheck\nversion: 0.11.0' _smoke)" "FAIL shellcheck-pin"
t_assert_contains "$(FAKE_RUFF='ruff 0.16.4' _smoke)" "FAIL ruff-pin"
t_assert_contains "$(FAKE_TY='ty 0.0.114' _smoke)" "FAIL ty-pin"
t_assert_contains "$(FAKE_GERSEMI='gersemi 0.0.1' _smoke)" "FAIL gersemi-pin"
t_assert_contains "$(FAKE_ANSIBLE_COMMUNITY='Ansible community version 15.0.0' _smoke)" "FAIL ansible-pin"
t_assert_contains "$(FAKE_ANSIBLE_LINT='ansible-lint 26.11.0 using ansible-core:2.22.1' _smoke)" "FAIL ansible-lint-pin"

t_case "a pin the row cannot read fails it, even beside a tool that prints no version"
sed 's/\["gersemi/[\n"gersemi/' "${_gersemi_project}" > "${_work}/gates/quality/gersemi/pyproject.toml"
t_assert_contains "$(FAKE_GERSEMI=crashed _smoke)" "FAIL gersemi-pin"
cp "${_gersemi_project}" "${_work}/gates/quality/gersemi/pyproject.toml"

t_case "a tool missing from PATH fails its row"
mv "${_sbin}/actionlint" "${_work}/actionlint.off"
t_assert_contains "$(_smoke)" "FAIL actionlint-pin"
mv "${_work}/actionlint.off" "${_sbin}/actionlint"

t_case "the suites' ansible-playbook must be the one the image's environment names"
t_assert_contains "$(FAKE_PLAYBOOK_ENV='' _smoke)" "FAIL ansible-playbook"
t_assert_contains "$(FAKE_PLAYBOOK_ENV=/gone/ansible-playbook _smoke)" "FAIL ansible-playbook"

t_case "a collection the playbooks use must be found, and the smoke names every one of them"
t_assert_contains "$(FAKE_ANSIBLE_GALAXY='ansible.posix 2.1.0' _smoke)" "collection community.windows is not found"
t_assert_contains "$(FAKE_ANSIBLE_GALAXY='ansible.posix 2.1.0' _smoke)" "FAIL ansible-collections"
_used="$(cat "${ANSIBLE}"/playbooks/*.yml "${ANSIBLE}"/tasks/*.yml | grep -oE '(ansible|community)\.[a-z_]+\.[a-z]' | sed 's/\.[a-z]$//' | sort -u | grep -v '^ansible\.builtin$')"
t_assert_eq "$(sed -n 's/^  for name in \(ansible\.posix.*\); do$/\1/p' "${SMOKE}")" "$(tr '\n' ' ' <<< "${_used}" | sed 's/ $//')"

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
case "$*" in *check-playbooks.sh) printf '%s\n' "$*" >> "${STUB_ARGS%/*}/runs"; exit "${FAKE_ANSIBLE_RC:-0}" ;; esac
printf '%s\n' "$*" > "${STUB_ARGS%/*}/runs"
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

t_case "after preflight it runs the Ansible checks, in the same offline copy"
t_assert_grep "${_work}/runs" '--network none .*bash linux/scripts/preflight.sh$'
t_assert_grep "${_work}/runs" '--network none .*bash linux/ansible/scripts/check-playbooks.sh$'
t_assert_eq 5 "$(FAKE_ANSIBLE_RC=5 _check img:gates >/dev/null 2>&1; echo $?)"

t_case "a red gate inside the image fails the check"
t_assert_eq 3 "$(FAKE_RC=3 _check img:gates >/dev/null 2>&1; echo $?)"

# <env assignment...>: one of the suites over real playbooks, on a PATH without Ansible.
_playbook_suite() { env -u ANSIBLE_PLAYBOOK PATH="${_plain}" "$@" bash "${TESTS_DIR}/test-fleet-update.sh" 2>&1; }
_plain="${_work}/plain"
mkdir -p "${_plain}"
for _tool in bash dirname; do ln -s "$(command -v "${_tool}")" "${_plain}/${_tool}"; done
# A link would take the image's python3 out of its venv, and PyYAML with it.
printf '#!/usr/bin/env bash\nexec "%s" "$@"\n' "$(command -v python3)" > "${_plain}/python3"
chmod +x "${_plain}/python3"

t_case "a suite over real playbooks skips out loud on a plain host, and fails where the image promises Ansible"
t_assert_contains "$(_playbook_suite)" "SKIP [RecreateTimerTests] this host lacks ansible-playbook"
t_assert_eq 0 "$(_playbook_suite >/dev/null; echo $?)"
t_assert_contains "$(_playbook_suite ANSIBLE_PLAYBOOK=/gone/ansible-playbook)" "prerequisite missing: ansible-playbook"
t_assert_eq 1 "$(_playbook_suite ANSIBLE_PLAYBOOK=/gone/ansible-playbook >/dev/null; echo $?)"

# check-playbooks.sh over a copy with stub commands: what it runs, and what it does with an Ansible off the pins.
_fleet="${_work}/fleet/linux/ansible"
mkdir -p "${_fleet}/scripts" "${_fleet}/playbooks" "${_fleet}/../scripts/tests" "${_work}/abin"
cp "${ANSIBLE}/scripts/check-playbooks.sh" "${_fleet}/scripts/"
cp "${_work}/gates/ansible/"*.txt "${_fleet}/"
: > "${_fleet}/requirements.lock"
: > "${_fleet}/playbooks/a.yml"
: > "${_fleet}/playbooks/b.yml"
printf 'echo "suites ${RUN_TESTS_ONLY} with ${ANSIBLE_PLAYBOOK}"\n' > "${_fleet}/../scripts/tests/run-tests.sh"
for _tool in ansible-community ansible-lint ansible-playbook; do
  printf '#!/usr/bin/env bash\n[ "$1" != --version ] || exec "%s/%s"\necho "%s $*"\nexit "${FAKE_RUN_RC:-0}"\n' "${_sbin}" "${_tool}" "${_tool}" > "${_work}/abin/${_tool}"
done
# The venv python3 makes: its pip fails as it does offline, or leaves the stubs at FAKE_VENV_LINT.
cat > "${_work}/abin/python3" <<'STUB'
#!/usr/bin/env bash
[ "$1 $2" = "-m venv" ] || exit 9
mkdir -p "$3/bin"
printf '#!/usr/bin/env bash\necho "pip $*"\nexit "${FAKE_PIP_RC}"\n' > "$3/bin/python3"
printf '#!/usr/bin/env bash\n[ "$1" = --version ] && echo "ansible-lint ${FAKE_VENV_LINT}" || echo "new ansible-lint $*"\n' > "$3/bin/ansible-lint"
chmod +x "$3/bin/python3" "$3/bin/ansible-lint"
STUB
chmod +x "${_work}/abin/"*
_playbooks() { env -u ANSIBLE_PLAYBOOK FAKE_PIP_RC=0 PATH="${_work}/abin:${PATH}" "$@" bash "${_fleet}/scripts/check-playbooks.sh" 2>&1; }

t_case "check-playbooks.sh checks every playbook's syntax, lints, and runs the suites with the Ansible it checked"
_out="$(_playbooks)"
t_assert_contains "${_out}" "ansible-playbook --syntax-check playbooks/b.yml"
t_assert_contains "${_out}" "ansible-lint playbooks tasks"
t_assert_contains "${_out}" "with ${_work}/abin/ansible-playbook"
t_assert_eq "" "$(grep -e 'pip install' <<< "${_out}" || true)" "the pins are on PATH, so nothing is installed"
t_assert_eq 4 "$(_playbooks FAKE_RUN_RC=4 >/dev/null; echo $?)"

t_case "every suite that needs Ansible is in that run"
_needs="$(cd "${TESTS_DIR}" && grep -l 'from ansible_prerequisite import' ./*_tests.py | sed 's|^\./||')"
t_assert_eq 3 "$(wc -l <<< "${_needs}" | tr -d ' ')"
for _module in ${_needs}; do
  t_assert_contains "${_out}" "$(basename "$(grep -lF "/${_module}\"" "${TESTS_DIR}"/test-*.sh)")"
done

t_case "an Ansible off the pins is replaced by the lock's, and a lock behind the pins is refused"
_old='ansible-lint 26.10.0 using ansible-core:2.22.1'
_out="$(_playbooks FAKE_ANSIBLE_LINT="${_old}" FAKE_VENV_LINT=26.11.1)"
t_assert_contains "${_out}" "--require-hashes --only-binary :all: -r requirements.lock"
t_assert_contains "${_out}" "new ansible-lint playbooks tasks"
t_assert_contains "$(_playbooks FAKE_ANSIBLE_LINT="${_old}" FAKE_VENV_LINT=26.10.0)" "requirements.lock is behind"
t_assert_eq 1 "$(_playbooks FAKE_ANSIBLE_LINT="${_old}" FAKE_VENV_LINT=26.10.0 >/dev/null; echo $?)"
t_assert_eq 1 "$(_playbooks FAKE_ANSIBLE_LINT="${_old}" FAKE_VENV_LINT=26.11.1 FAKE_PIP_RC=1 >/dev/null; echo $?)"

t_case "the lock holds the two pins"
for _file in requirements.txt requirements-lint.txt; do
  t_assert_grep "${ANSIBLE}/requirements.lock" "^$(grep -v '^#' "${ANSIBLE}/${_file}") "
done

# pip_requirements is off for the two files, so a lock that pip-compile does not read would freeze them in silence.
t_case "Renovate moves the two pins through their lock, three days after a release"
t_assert_contains "$(sed -n 2p "${ANSIBLE}/requirements.lock")" "--output-file=requirements.lock requirements.txt requirements-lint.txt"
t_assert_eq "True ['3 days']" "$(python3 -I - "${TESTS_DIR}/../../../.github/renovate.json" <<'PY'
import json
import re
import sys

with open(sys.argv[1], encoding="utf-8") as source:
    config = json.load(source)
patterns = config.get("pip-compile", {}).get("managerFilePatterns", [])
pins = ["linux/ansible/requirements.txt", "linux/ansible/requirements-lint.txt"]
rules = [rule for rule in config["packageRules"] if rule.get("matchFileNames") == pins and "matchManagers" not in rule]
print(any(re.search(p.strip("/"), "linux/ansible/requirements.lock") for p in patterns), [rule.get("minimumReleaseAge") for rule in rules])
PY
)"

t_summary
