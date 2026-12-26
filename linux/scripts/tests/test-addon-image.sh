#!/usr/bin/env bash
# The add-on builder's plans and refusals on a dry run, the esp and android Dockerfiles' runtime user, and the package image's Android-free stage; see docs/addon-images.md#how-it-is-built
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/01-core/registry-digest.py linux/scripts/01-core/registry_client.py linux/scripts/01-core/*.sh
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

# The consumer contract's esp32 row moved with the stack (CON342): the add-on's smoke judges it, from the files its smoke stage copies.
PKG="${TESTS_DIR}/../06-packaging"
ESP_SMOKE="${PKG}/smoke-esp-image.sh"
_ESP_SMOKE_STAGE="$(sed -n '/^FROM esp AS esp-smoke$/,$p' "${DOCKERFILE_ESP}")"
_esp_tree="$(mktemp -d)"
trap 'rm -rf "${_esp_tree}"' EXIT
mkdir -p "${_esp_tree}/06-packaging" "${_esp_tree}/01-core"
cp "${PKG}/runtime-consumer-contract.sh" "${PKG}/smoke-common.sh" "${_esp_tree}/06-packaging/"
cp "${TESTS_DIR}/../01-core/tool-pins.env" "${_esp_tree}/01-core/"
_ESP_ROW_FN="$(sed -n '/^esp_contract_row() {$/,/^}$/p' "${ESP_SMOKE}")"
_esp_row() {
  env -i PATH="${PATH}" bash -c 'source "$1/06-packaging/smoke-common.sh"; source "$1/06-packaging/runtime-consumer-contract.sh"
    _esp_ok=0; FAILURES=0; eval "$2"; esp_contract_row "$3"; echo "FAILURES=${FAILURES} OK=${_esp_ok}"' _ "${_esp_tree}" "${_ESP_ROW_FN}" "$1" 2>&1
}
_pin() { sed -n "s/^$1=//p" "${TESTS_DIR}/../01-core/tool-pins.env" | head -1; }
_ESP_GOOD="ENV esp32-env /opt/esp32/env.sh
FACT esp32-payload-off no
FACT esp32-present yes
FACT esp32 espup=$(_pin ESPUP_VERSION | sed 's/^v//') espflash=$(_pin ESPFLASH_VERSION | sed 's/^v//') rust=$(_pin ESP_RUST_TOOLCHAIN_VERSION) idf=$(_pin ESP_IDF_VERSION | sed 's/^v//') esp-who=$(_pin ESP_WHO_COMMIT | cut -c1-12) hello=yes"

t_case "the esp smoke stage copies the contract and its pins in a checkout's layout, and runs the smoke from there"
t_assert_contains "${_ESP_SMOKE_STAGE}" "linux/scripts/06-packaging/runtime-consumer-contract.sh /tmp/smoke/06-packaging/"
t_assert_contains "${_ESP_SMOKE_STAGE}" "COPY linux/scripts/01-core/tool-pins.env /tmp/smoke/01-core/"
t_assert_contains "${_ESP_SMOKE_STAGE}" "RUN bash /tmp/smoke/06-packaging/smoke-esp-image.sh"
t_assert_contains "$(cat "${ESP_SMOKE}")" 'esp_contract_row "$(bash -c "$(_consumer_esp32_probe)" 2>/dev/null)"' "the smoke runs the contract's own probe"

t_case "the add-on smoke holds the esp32 contract row at the pins"
t_assert_contains "$(_esp_row "${_ESP_GOOD}")" "FAILURES=0 OK=1"

t_case "the add-on smoke fails the row off its pin, without hello_world, or with no ESP payload (mutation)"
t_assert_contains "$(_esp_row "${_ESP_GOOD/hello=yes/hello=no}")" "FAILURES=1 OK=0"
t_assert_contains "$(_esp_row "${_ESP_GOOD/esp-who=/esp-who=0}")" "FAILURES=1 OK=0"
t_assert_contains "$(_esp_row "ENV esp32-env 
FACT esp32-payload-off yes
FACT esp32-present no
FACT esp32 none")" "FAIL consumer contract: SKIP esp32" "a payload-off add-on would ship no ESP stack"
t_assert_contains "$(_esp_row "")" "FAIL consumer contract: NOFACT esp32" "a probe that printed nothing proves nothing"

t_summary
