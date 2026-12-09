#!/usr/bin/env bash
# The add-on builder's plans and refusals on a dry run, and the esp Dockerfile's runtime user; see docs/addon-images.md#how-it-is-built
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
BUILDER="${TESTS_DIR}/../build-addon-image.sh"
WRAPPER="${TESTS_DIR}/../build-slim-image.sh"
DOCKERFILE_ESP="${TESTS_DIR}/../../Dockerfile.esp"

t_case "esp plans amd64 and arm64 by default, as :latest-esp"
t_assert_contains "$(bash "${BUILDER}" --addon esp --dry-run 2>&1)" "latest-esp for amd64,arm64"

t_case "esp refuses riscv64, which esp-rs does not build"
t_assert_contains "$(bash "${BUILDER}" --addon esp --arches riscv64 --dry-run 2>&1)" "esp-rs publishes no Linux build for riscv64"
t_assert_rc 1 bash "${BUILDER}" --addon esp --arches riscv64 --dry-run

t_case "an unknown add-on is refused"
t_assert_contains "$(bash "${BUILDER}" --addon bogus --dry-run 2>&1)" "unknown add-on: bogus"

t_case "a variant chain cannot derive an add-on"
t_assert_contains "$(CROSS_VARIANT=nvidia bash "${BUILDER}" --addon esp --dry-run 2>&1)" "derives from :latest only"

t_case "the slim wrapper still plans :latest-slim"
t_assert_contains "$(bash "${WRAPPER}" --dry-run --arches arm64 2>&1)" "latest-slim for arm64"

t_case "the esp smoke runs as the runtime user, not root"
t_assert_contains "$(cat "${DOCKERFILE_ESP}")" "USER kataglyphis"

t_summary
