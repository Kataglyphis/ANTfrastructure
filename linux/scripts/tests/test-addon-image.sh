#!/usr/bin/env bash
# The add-on builder's plans and refusals on a dry run, the esp and android Dockerfiles' runtime user, and the package image's Android-free stage; see docs/addon-images.md#how-it-is-built
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/01-core/registry-digest.py linux/scripts/01-core/*.sh
BUILDER="${TESTS_DIR}/../build-addon-image.sh"
WRAPPER="${TESTS_DIR}/../build-slim-image.sh"
DOCKERFILE_ESP="${TESTS_DIR}/../../Dockerfile.esp"
DOCKERFILE_ANDROID="${TESTS_DIR}/../../Dockerfile.android-addon"
DOCKERFILE_PACKAGE="${TESTS_DIR}/../../Dockerfile.package"
# A dry run pins the source; the stub answers offline (test-registry-digest.sh covers the index path).
FIX="${TESTS_DIR}/fixtures/registry-digest"
export NERDCTL_BIN="${FIX}/nerdctl" STUB_VERBOSE="${FIX}/verbose-manifest.json" STUB_INDEX="${FIX}/index.json"

t_case "esp plans amd64 and arm64 by default, as :latest-esp"
t_assert_contains "$(bash "${BUILDER}" --addon esp --dry-run 2>&1)" "latest-esp for amd64,arm64"

t_case "esp refuses riscv64, which esp-rs does not build"
t_assert_contains "$(bash "${BUILDER}" --addon esp --arches riscv64 --dry-run 2>&1)" "esp-rs publishes no Linux build for riscv64"
t_assert_rc 1 bash "${BUILDER}" --addon esp --arches riscv64 --dry-run

t_case "android plans amd64 alone, as :latest-android"
t_assert_contains "$(bash "${BUILDER}" --addon android --dry-run 2>&1)" "latest-android for amd64"

t_case "android refuses arm64, which the Android SDK does not run on"
t_assert_contains "$(bash "${BUILDER}" --addon android --arches arm64 --dry-run 2>&1)" "run on linux-x86_64 only, not arm64"
t_assert_rc 1 bash "${BUILDER}" --addon android --arches arm64 --dry-run

t_case "an unknown add-on is refused"
t_assert_contains "$(bash "${BUILDER}" --addon bogus --dry-run 2>&1)" "unknown add-on: bogus"

t_case "a variant chain cannot derive an add-on"
t_assert_contains "$(CROSS_VARIANT=nvidia bash "${BUILDER}" --addon esp --dry-run 2>&1)" "derives from :latest only"

t_case "the android smoke runs as the runtime user, not root"
t_assert_contains "$(sed -n '/^FROM android AS android-smoke$/,$p' "${DOCKERFILE_ANDROID}")" "USER kataglyphis"

t_case "the package image carries no Android stack: no /opt/android in Dockerfile.package"
t_assert_no_grep "${DOCKERFILE_PACKAGE}" "/opt/android"

t_case "the slim wrapper still plans :latest-slim"
t_assert_contains "$(bash "${WRAPPER}" --dry-run --arches arm64 2>&1)" "latest-slim for arm64"

t_case "the esp install runs as root, since :latest ends as uid 1001, and the esp image ships the runtime user"
_ESP_STAGE="$(sed -n '/ AS esp$/,/^FROM esp AS esp-smoke$/p' "${DOCKERFILE_ESP}")"
t_assert_eq "USER root" "$(grep -E '^USER |install-esp32-toolchain.sh$' <<< "${_ESP_STAGE}" | head -1)" "USER root comes before the install RUN"
t_assert_eq "USER kataglyphis" "$(grep '^USER ' <<< "${_ESP_STAGE}" | tail -1)" "the pushed esp target runs as the runtime user"

t_case "the esp install overrides :latest's BUILD_MODE=cross, or the installer records no toolchain and the smoke asserts nothing"
t_assert_contains "$(grep -B1 'bash /esp-scripts/06-packaging/install-esp32-toolchain.sh' "${DOCKERFILE_ESP}")" "BUILD_MODE=native"

t_case "the esp smoke runs as the runtime user, not root"
t_assert_contains "$(sed -n '/^FROM esp AS esp-smoke$/,$p' "${DOCKERFILE_ESP}")" "USER kataglyphis"

t_summary
