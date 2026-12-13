#!/usr/bin/env bash
# Covers the commit check and the clone wrapper on local repos; no ComputeLibrary download, no scons build.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "${TESTS_DIR}/../../.." || exit 1
source "${TESTS_DIR}/test-harness.sh"
source linux/scripts/03-media/build/armnn/acl-commit.sh

# The shared clone helpers come from common.sh; the suite stands in with the same arguments.
retry() { shift 3; "$@"; }
clone_or_update_repo() { git clone -q --branch "$3" "$1" "$2" 2>/dev/null; }

W="$(mktemp -d)"
trap 'rm -rf "${W}"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
R="${W}/acl"
git init -q "${R}"
EMPTY="$(git -C "${R}" mktree </dev/null)"
C1="$(git -C "${R}" commit-tree "${EMPTY}" -m one)"
C2="$(git -C "${R}" commit-tree "${EMPTY}" -p "${C1}" -m two)"
git -C "${R}" update-ref refs/tags/v1 "${C1}"

t_case "the clone wrapper passes for a tag at the pin"
t_assert_eq 0 "$(acl_clone_pinned "${R}" "${W}/at-pin" v1 "${C1}" >/dev/null 2>&1; echo $?)" "a tag at the pin is accepted"

t_case "the clone wrapper fails when the tag moved off the pin, and names the commit it resolves to"
git -C "${R}" update-ref refs/tags/v1 "${C2}"
t_assert_eq 1 "$(acl_clone_pinned "${R}" "${W}/moved" v1 "${C1}" >/dev/null 2>&1; echo $?)" "a tag that moved off the pin is rejected"
t_assert_contains "$(acl_clone_pinned "${R}" "${W}/moved2" v1 "${C1}" 2>&1 >/dev/null)" "${C2}" "the message names the commit the tag resolves to"

t_case "the check run as a program accepts the pinned checkout and rejects one off the pin"
git clone -q --branch v1 "${R}" "${W}/at-pin-cli" 2>/dev/null
t_assert_eq 0 "$(bash linux/scripts/03-media/build/armnn/acl-commit.sh "${W}/at-pin-cli" "${C2}" >/dev/null 2>&1; echo $?)" "a checkout at the pin passes"
t_assert_eq 1 "$(bash linux/scripts/03-media/build/armnn/acl-commit.sh "${W}/at-pin-cli" "${C1}" >/dev/null 2>&1; echo $?)" "a checkout off the pin fails"
t_assert_eq 1 "$(bash linux/scripts/03-media/build/armnn/acl-commit.sh "${W}/absent" "${C1}" >/dev/null 2>&1; echo $?)" "a directory that is no checkout fails"

t_case "the build calls the clone wrapper with the pinned commit, and the pin agrees with the Dockerfile"
BUILD=linux/scripts/03-media/build/armnn/build-arm-compute-library.sh
t_assert_eq 1 "$(grep -cF 'acl_clone_pinned "${ACL_REPO}" "${ACL_SRC_DIR}" "${ACL_VERSION}" "${ACL_COMMIT}"' "${BUILD}")" "clone_acl calls the wrapper"
PIN="$(sed -n 's/^ACL_COMMIT=\([0-9a-f]*\)$/\1/p' linux/scripts/01-core/versions.env)"
ARG="$(sed -n 's/^ARG .*ACL_COMMIT=\([0-9a-f]*\).*/\1/p' linux/Dockerfile.media)"
t_assert_eq 40 "${#PIN}" "versions.env pins a full commit"
t_assert_eq "${PIN}" "${ARG}" "the Dockerfile ARG carries the same commit"

t_summary
