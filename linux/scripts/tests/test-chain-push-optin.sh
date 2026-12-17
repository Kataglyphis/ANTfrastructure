#!/usr/bin/env bash
# build-cross-chain.sh pushes only on --push, through the real entry point in dry runs; not covered: a real build or a real registry push.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/Dockerfile.toolchain linux/scripts/01-core/*.sh
CHAIN="${TESTS_DIR}/../build-cross-chain.sh"
W="$(t_mktemp -d)"
mkdir -p "${W}/bin"
# Recording engines: a mutant that reaches a real build logs it here instead of running it.
printf '#!/bin/sh\necho "$0 $*" >> "%s"\n' "${W}/calls" > "${W}/bin/nerdctl"
cp "${W}/bin/nerdctl" "${W}/bin/buildctl"
chmod +x "${W}/bin/nerdctl" "${W}/bin/buildctl"
: > "${W}/calls"

# <args...>: a dry run of the compiler stage alone; sets RC and OUT.
_chain() {
  RC=0
  OUT="$(env -u CROSS_NO_PUSH -u CROSS_VARIANT -u ENABLE_NVIDIA -u ENABLE_AMD -u CROSS_BUILD_PLATFORM -u IMAGE_REPO \
    BUILDARCH=amd64 PATH="${W}/bin:${PATH}" NERDCTL_BIN="${W}/bin/nerdctl" RESOURCE_MONITOR=0 DISK_PREFLIGHT=0 \
    CROSS_CHAIN_PIDFILE="${W}/pid" CROSS_CHAIN_STATUS_FILE="${W}/status.json" CROSS_CONTEXT_ROOT="${W}/ctx" \
    "${_EXTRA_ENV[@]}" timeout 120 bash "${CHAIN}" --only compiler --target-arches amd64 --log-dir '' "$@" 2>&1)" || RC=$?
}
_EXTRA_ENV=()
# Counts OUT's dry-run build lines, or only the pushing ones.
_builds() { printf '%s\n' "${OUT}" | awk '/^\[DRY RUN\] .*nerdctl build / {n++} END {print n+0}'; }
_pushes() { printf '%s\n' "${OUT}" | awk '/^\[DRY RUN\] .*nerdctl build / && /push=true/ {n++} END {print n+0}'; }

t_case "a run with neither --push nor --no-push is refused before it builds anything"
_chain --dry-run
t_assert_eq "1" "${RC}" "$(printf '%s\n' "${OUT}" | tail -3)"
t_assert_contains "${OUT}" "pass --push to publish the stage tags, wrappers and manifest, or --no-push to build locally"
t_assert_eq "0" "$(_builds)" "no build command is printed"
t_assert_eq "" "$(cat "${W}/calls")" "no engine is called"

t_case "--push keeps today's pushing build"
_chain --push --dry-run
t_assert_eq "0" "${RC}" "$(printf '%s\n' "${OUT}" | tail -3)"
t_assert_eq "1" "$(_pushes)" "the compiler build pushes"
t_assert_eq "0" "$(printf '%s\n' "${OUT}" | awk '/has no effect/ {n++} END {print n+0}')" "--push is no longer an inert flag"

t_case "--no-push builds without a push"
_chain --no-push --dry-run
t_assert_eq "0" "${RC}" "$(printf '%s\n' "${OUT}" | tail -3)"
t_assert_eq "1" "$(_builds)" "the compiler still builds"
t_assert_eq "0" "$(_pushes)" "and pushes nothing"

t_case "CROSS_NO_PUSH=1 in the environment is a choice too"
_EXTRA_ENV=(CROSS_NO_PUSH=1)
_chain --dry-run
_EXTRA_ENV=()
t_assert_eq "0" "${RC}" "$(printf '%s\n' "${OUT}" | tail -3)"
t_assert_eq "0" "$(_pushes)"

t_case "--push with --no-push is a contradiction, refused"
_chain --push --no-push --dry-run
t_assert_eq "1" "${RC}"
t_assert_contains "${OUT}" "contradict each other"
t_assert_eq "0" "$(_builds)"

t_case "the opt-in is the flag, never a leaked shell variable"
_EXTRA_ENV=(_chain_push_enabled=1)
_chain --dry-run
_EXTRA_ENV=()
t_assert_eq "1" "${RC}"
t_assert_eq "0" "$(_pushes)"

t_case "read-only modes need no choice"
_chain --describe-chain
t_assert_eq "0" "${RC}" "$(printf '%s\n' "${OUT}" | tail -3)"
t_assert_contains "${OUT}" "stages=compiler..compiler"

t_case "the autopilot's local chain stays --no-push"
t_assert_eq "2" "$(grep -c -e 'build-cross-chain.sh --target-arches .* --to-stage runtime --no-push' "${TESTS_DIR}/../chain-autopilot.sh")"

t_summary
