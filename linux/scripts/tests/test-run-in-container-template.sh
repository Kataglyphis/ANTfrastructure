#!/usr/bin/env bash
# The copied wrapper over a stub runner; the real image run is run-in-ci-image.sh's own suite.
set -u
# shellcheck source=linux/scripts/tests/test-harness.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test-harness.sh"
{ read -r HUB; read -r WORK; } < <(t_suite_init)
TEMPLATES="${HUB}/shared/linux/templates"

# make_consumer <name> [knob line]: a consumer with the copied wrapper and a runner stub that records its arguments.
make_consumer() {
  local repo="${WORK}/$1" knob="${2:-}"
  mkdir -p "${repo}/scripts/linux/lib" "${repo}/third_party/ANTfrastructure/linux/scripts"
  cp "${TEMPLATES}/antfrastructure.sh" "${TEMPLATES}/renovate-git-mode.sh" "${repo}/scripts/linux/lib/"
  cp "${TEMPLATES}/run-in-container.sh" "${repo}/scripts/linux/run-in-container.sh"
  if [ -n "${knob}" ]; then
    sed -i "s|^RUN_IN_CONTAINER_ARGS=(.*|${knob}|" "${repo}/scripts/linux/run-in-container.sh"
  fi
  printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$@" > "%s/args"\nprintf "%%s\\n" "${WORKSPACE_ROOT}" > "%s/workspace"\n' \
    "${repo}" "${repo}" > "${repo}/third_party/ANTfrastructure/linux/scripts/run-in-ci-image.sh"
  printf '%s\n' "${repo}"
}

t_case "a run hands the repo root, the template's volume and the command to the hub runner"
repo="$(make_consumer plain)"
t_assert_ok bash "${repo}/scripts/linux/run-in-container.sh" bash -c 'echo hi'
t_assert_eq "$(printf '%s\n' "${repo}" --volume repo-sccache:/var/cache/sccache -- bash -c 'echo hi')" "$(cat "${repo}/args")"
t_assert_eq "${repo}" "$(cat "${repo}/workspace")" "the runner sees the consumer as its workspace root"

t_case "every option of the knob line reaches the runner in order, before the command"
repo="$(make_consumer knob 'RUN_IN_CONTAINER_ARGS=(--user 0:0 --env HOME=/tmp/home --volume aa-cargo:/cargo)')"
t_assert_ok bash "${repo}/scripts/linux/run-in-container.sh" make test
t_assert_eq "$(printf '%s\n' "${repo}" --user 0:0 --env HOME=/tmp/home --volume aa-cargo:/cargo -- make test)" "$(cat "${repo}/args")"

t_case "no command, -h and --help print the usage and exit 2 without starting the runner"
repo="$(make_consumer usage)"
for args in "" "-h" "--help"; do
  # shellcheck disable=SC2086
  t_assert_rc 2 bash "${repo}/scripts/linux/run-in-container.sh" ${args}
done
t_assert_contains "$(bash "${repo}/scripts/linux/run-in-container.sh" 2>&1)" "usage: run-in-container.sh <command...>"
t_assert_fails test -e "${repo}/args"

t_case "the drift gate takes another header and knob value, and refuses a changed body line"
repo="$(make_consumer drift 'RUN_IN_CONTAINER_ARGS=(--volume bb-build:/build --volume bb-sccache:/var/cache/sccache)')"
sed -i '2s|.*|# This repo'"'"'s own header prose.|' "${repo}/scripts/linux/run-in-container.sh"
printf 'run-in-container-sh\n' > "${repo}/.antfrastructure-shared.manifest"
t_assert_ok bash "${HUB}/shared/config/sync-shared-config.sh" --repo-root "${repo}" --check
sed -i 's|^\[\[ \$# -gt 0 |[[ $# -ge 0 |' "${repo}/scripts/linux/run-in-container.sh"
t_assert_fails bash "${HUB}/shared/config/sync-shared-config.sh" --repo-root "${repo}" --check

t_summary
