#!/usr/bin/env bash
# A clone without git hooks: the hub's run-in-ci-image.sh and preflight.sh refuse with the fix, a consumer root warns, CI stays silent; not covered: a hook that exists but is broken.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/run-in-ci-image-fixture.sh"
SCRIPTS="${TESTS_DIR%/tests}"
source "${SCRIPTS}/lib/git-hooks-check.sh"

w="$(t_mktemp -d)"
ci_fake_engine "${w}"
# A developer's global or system git config must not decide what a fixture clone has.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset CI KATAGLYPHIS_IN_CONTAINER

# A hub copy: the runner finds its hub two levels above itself, so only a copy can be the hub without hooks.
HUB="${w}/hub"
for f in run-in-ci-image.sh preflight.sh lib/cli-value-options.sh lib/log-bootstrap.sh lib/git-hooks-check.sh lib/clone-eol.sh 01-core/disk-guard.sh \
  01-core/sccache-s3-level.sh 01-core/logging.sh; do
  mkdir -p "$(dirname "${HUB}/linux/scripts/${f}")"
  cp "${SCRIPTS}/${f}" "${HUB}/linux/scripts/${f}"
done
git init -q "${HUB}"
mkdir -p "${HUB}/linux/host-config/git-hooks"

# _hub_run [env...]: the copied runner on the copied hub; RC, its stderr in ${w}/err, the engine's argv in ${w}/run.args.
_hub_run() {
  rm -f "${w}/run.args"
  RC=0
  env "$@" bash "${HUB}/linux/scripts/run-in-ci-image.sh" "${HUB}" --engine "${w}/bin/nerdctl" --image example/ci:latest -- true \
    2>"${w}/err" || RC=$?
}

t_case "the hub's clone without hooks refuses before the engine runs, naming make hooks"
_hub_run
t_assert_eq 2 "${RC}"
t_assert_grep "${w}/err" "no git hooks in ${HUB}, so its commits and pushes run no gate; install them: make hooks"
t_assert_grep "${w}/err" "config core.hooksPath linux/host-config/git-hooks"
t_assert_fails test -e "${w}/run.args"

t_case "a CI runner has no hooks by design and runs"
_hub_run CI=true
t_assert_eq 0 "${RC}" "$(cat "${w}/err")"
t_assert_ok test -e "${w}/run.args"
t_assert_no_grep "${w}/err" "no git hooks"

t_case "with the hooks installed the hub's clone runs and says nothing"
printf '#!/usr/bin/env bash\nexit 0\n' > "${HUB}/linux/host-config/git-hooks/pre-commit"
chmod +x "${HUB}/linux/host-config/git-hooks/pre-commit"
# A name only the fixture has: git reads a relative core.hooksPath from the work tree, never the caller's directory.
mkdir -p "${HUB}/fixture-hooks"
cp "${HUB}/linux/host-config/git-hooks/pre-commit" "${HUB}/fixture-hooks/pre-commit"
git -C "${HUB}" config core.hooksPath fixture-hooks
_hub_run
t_assert_eq 0 "${RC}" "$(cat "${w}/err")"
t_assert_ok test -e "${w}/run.args"
t_assert_no_grep "${w}/err" "no git hooks"

t_case "preflight.sh in the hub's clone without hooks refuses before any gate"
git -C "${HUB}" config --unset core.hooksPath
RC=0; OUT="$(bash "${HUB}/linux/scripts/preflight.sh" 2>&1)" || RC=$?
t_assert_eq 1 "${RC}"
t_assert_contains "${OUT}" "install them: make hooks"
RC=0; OUT="$(CI=true bash "${HUB}/linux/scripts/preflight.sh" 2>&1)" || RC=$?
t_assert_eq 0 "$(printf '%s\n' "${OUT}" | grep -c -e 'no git hooks')" "CI goes on to the gates"

t_case "a consumer clone without hooks gets one warning and still runs"
CONSUMER="${w}/consumer"
mkdir -p "${CONSUMER}/third_party/ANTfrastructure/shared/linux/templates/git-hooks"
git init -q "${CONSUMER}"
RC=0; ci_fake_run "${w}" "${CONSUMER}" || RC=$?
t_assert_eq 0 "${RC}" "$(cat "${w}/err")"
t_assert_ok test -e "${w}/run.args"
t_assert_eq 1 "$(grep -c -e '^run-in-ci-image.sh: WARNING: no git hooks in' "${w}/err")"
t_assert_grep "${w}/err" "config core.hooksPath $(cd "${CONSUMER}" && pwd)/third_party/ANTfrastructure/shared/linux/templates/git-hooks"

t_case "the fix is empty wherever the hooks run or the check does not apply"
t_assert_eq "" "$(git_hooks_fix "${HUB}/linux" "${HUB}")" "a directory inside a checkout is not that checkout"
t_assert_eq "" "$(git_hooks_fix "${w}/repo" "${HUB}")" "a plain directory is no clone"
t_assert_eq "" "$(KATAGLYPHIS_IN_CONTAINER=1 git_hooks_fix "${CONSUMER}" "${HUB}")" "the host side already checked"
cp "${HUB}/linux/host-config/git-hooks/pre-commit" "${CONSUMER}/.git/hooks/pre-commit"
t_assert_eq "" "$(git_hooks_fix "${CONSUMER}" "${HUB}")" "a hook in .git/hooks counts"
rm "${CONSUMER}/.git/hooks/pre-commit"
git -C "${CONSUMER}" config core.hooksPath "${HUB}/linux/host-config/git-hooks"
t_assert_eq "" "$(git_hooks_fix "${CONSUMER}" "${HUB}")" "an absolute core.hooksPath counts"

t_case "a sample hook or a core.hooksPath naming a missing directory is no hook"
git -C "${CONSUMER}" config core.hooksPath third_party/ANTfrastructure/shared/linux/templates/git-hooks
t_assert_contains "$(git_hooks_fix "${CONSUMER}" "${HUB}")" "config core.hooksPath"
git -C "${CONSUMER}" config --unset core.hooksPath
printf '#!/bin/sh\n' > "${CONSUMER}/.git/hooks/pre-commit.sample"
chmod +x "${CONSUMER}/.git/hooks/pre-commit.sample"
t_assert_contains "$(git_hooks_fix "${CONSUMER}" "${HUB}")" "config core.hooksPath"
git init -q "${w}/plain"
t_assert_eq "install the repository's git hooks (docs/adopting-in-a-new-project.md#the-git-hooks-by-reference)" \
  "$(git_hooks_fix "${w}/plain" "${HUB}")" "a clone that is neither the hub nor a consumer gets the page"

t_summary
