#!/usr/bin/env bash
# CON102's Flet client: the source pin, the core-only trim, the committed pub lock, the installer, its licence record and the image wiring; not covered: the real flutter build's NOTICES.Z, which a fake writes here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
FC="${SCRIPTS}/06-packaging/install-flet-client.sh"
TRIM="${SCRIPTS}/06-packaging/flet-client-trim.py"
LOCK="${SCRIPTS}/06-packaging/flet-client.pubspec.lock"
VENV="${SCRIPTS}/01-core/versions.env"
PKGF="${SCRIPTS}/../Dockerfile.package"
PY="${PREFLIGHT_PYTHON:-python3}"

_W="$(t_mktemp -d)"
_pin() { sed -n "s/^$1=//p" "${VENV}" | head -1; }
_trim() { ${PY} -I "${TRIM}" --client "$1" 2>&1; echo "RC=$?"; }

t_case "the client source is pinned to FLET_BUILD_VERSION's archive by sha256"
t_assert_eq 1 "$(_pin FLET_CLIENT_SOURCE_SHA256 | grep -cxE '[0-9a-f]{64}')" "FLET_CLIENT_SOURCE_SHA256 is a sha256"
t_assert_contains "$(cat "${FC}")" 'archive/refs/tags/v${FLET_BUILD_VERSION}.tar.gz'

t_case "one Flet release for the SDK pin, the image's client and the Windows arm64 wheel store (CON108)"
_FV="$(sed -n 's/^FLET_VERSION=//p' "${SCRIPTS}/01-core/tool-pins.env")"
t_assert_eq "${_FV}" "$(_pin FLET_BUILD_VERSION)" "the client speaks the protocol of the SDK consumers pin"
t_assert_contains "$(_pin PYTEST_WINDOWS_ARM64_FLET_URL)" "/flet-${_FV}-py3-none-any.whl"
t_assert_contains "$(_pin PYTEST_WINDOWS_ARM64_FLET_DESKTOP_URL)" "/flet_desktop-${_FV}-py3-none-any.whl"

# _client <dir>: Flet's client/ as v1.1.4 lays it out, one import split over two lines and one alias unlike its package.
_client() {
  mkdir -p "$1/lib"
  cat > "$1/pubspec.yaml" <<'EOF'
dependencies:
  flutter:
    sdk: flutter

  flet_ads:
    path: ../sdk/python/packages/flet-ads/src/flutter/flet_ads

# --FAT_CLIENT_START--
  flet_audio:
    path: ../sdk/python/packages/flet-audio/src/flutter/flet_audio
# --FAT_CLIENT_END--

  flet_color_pickers:
    path: ../sdk/python/packages/flet-color-pickers/src/flutter/flet_color_pickers

  integration_test:
    sdk: flutter

dependency_overrides:
  flet:
    path: ../packages/flet

dev_dependencies:
  flet_integration_test:
    path: ../packages/flet_integration_test
EOF
  cat > "$1/lib/main.dart" <<'EOF'
import 'package:flet/flet.dart';
import 'package:flet_ads/flet_ads.dart' as flet_ads;
import 'package:flet_audio/flet_audio.dart' as flet_audio;
import 'package:flet_color_pickers/flet_color_pickers.dart'
    as flet_color_picker;
import 'package:flutter/widgets.dart';

void main() {
  List<FletExtension> extensions = [
    flet_ads.Extension(),
    flet_color_picker.Extension(),
    flet_audio.Extension(),
  ];
}
EOF
}

t_case "the trim drops every extension and makes core flet a direct dependency (mutation)"
t_needs "a POSIX Python" t_posix_python
_client "${_W}/c"
_OUT="$(_trim "${_W}/c")"
t_assert_contains "${_OUT}" "dropped 3 extensions: flet_ads flet_audio flet_color_pickers"
t_assert_contains "${_OUT}" "RC=0"
_PS="$(cat "${_W}/c/pubspec.yaml")"
t_assert_contains "${_PS}" $'dependencies:\n  flet:\n    path: ../packages/flet\n  flutter:'
t_assert_eq 0 "$(grep -c 'flet_ads\|flet_audio\|flet_color_pickers' "${_W}/c/pubspec.yaml")" "no extension path dep is left"
t_assert_contains "${_PS}" $'dev_dependencies:\n  flet_integration_test:' "dev_dependencies keep the integration-test driver"
t_assert_contains "${_PS}" $'  integration_test:\n    sdk: flutter'
_MD="$(cat "${_W}/c/lib/main.dart")"
t_assert_eq 0 "$(grep -c 'flet_\|Extension()' "${_W}/c/lib/main.dart")" "no extension import or row is left"
t_assert_contains "${_MD}" $'import \'package:flet/flet.dart\';\nimport \'package:flutter/widgets.dart\';'
t_assert_contains "${_MD}" $'List<FletExtension> extensions = [\n  ];'

t_case "the trim refuses a client whose layout moved"
_client "${_W}/moved"
printf 'dependencies:\n  flutter:\n    sdk: flutter\n\ndev_dependencies:\n' > "${_W}/moved/pubspec.yaml"
t_assert_contains "$(_trim "${_W}/moved")" "names no flet_* extension"
_client "${_W}/skew"
printf "import 'package:flet_map/flet_map.dart' as flet_map;\n" >> "${_W}/skew/lib/main.dart"
_OUT="$(_trim "${_W}/skew")"
t_assert_contains "${_OUT}" "main.dart imports ['flet_ads', 'flet_audio', 'flet_color_pickers', 'flet_map']"
t_assert_contains "${_OUT}" "RC=1"
t_assert_contains "$(cat "${_W}/skew/pubspec.yaml")" "flet_ads:" "a refused trim writes nothing"

t_case "the committed lock holds core flet at FLET_BUILD_VERSION, every hosted package hashed, no extension"
_LK="$(cat "${LOCK}")"
t_assert_contains "${_LK}" $'  flet:\n    dependency: "direct main"\n    description:\n      path: "../packages/flet"'
t_assert_contains "${_LK}" "    version: \"$(_pin FLET_BUILD_VERSION)\""
t_assert_eq "$(grep -c '^    source: hosted$' "${LOCK}")" "$(grep -cE '^      sha256: "?[0-9a-f]{64}"?$' "${LOCK}")" "a sha256 per hosted package"
t_assert_eq 0 "$(grep -cE '^  flet_(ads|audio|charts|map|video|webview|secure_storage):' "${LOCK}")" "no extension package"

# --- install-flet-client.sh over a fixture archive behind a fake curl ---
_FIX="${_W}/fix"
mkdir -p "${_FIX}" "${_W}/src/flet-1.1.4/packages/flet" "${_W}/flutter/bin/cache"
_client "${_W}/src/flet-1.1.4/client"
printf 'Apache fixture\n' > "${_W}/src/flet-1.1.4/LICENSE"
tar -czf "${_FIX}/v1.1.4.tar.gz" -C "${_W}/src" flet-1.1.4
t_fake_curl "${_W}/fakebin"
printf '{"frameworkVersion": "3.50.2"}\n' > "${_W}/flutter/bin/cache/flutter.version.json"
# A flutter that logs its calls and leaves the outputs a real build would; with a storage mirror set, it also asks that mirror for the Dart SDK.
cat > "${_W}/flutter/bin/flutter" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_FLUTTER_LOG}"
printf 'TAR_OPTIONS=%s\n' "${TAR_OPTIONS:-unset}" >> "${FAKE_FLUTTER_LOG}.tar"
if [ -n "${FLUTTER_STORAGE_BASE_URL:-}" ]; then
  printf 'storage=%s engine=%s\n' "${FLUTTER_STORAGE_BASE_URL:-unset}" "${FLUTTER_PREBUILT_ENGINE_VERSION:-unset}" >> "${FAKE_FLUTTER_LOG}"
  if python3 -I -c 'import sys, urllib.request; urllib.request.urlopen(sys.argv[1], timeout=5).read()' \
    "${FLUTTER_STORAGE_BASE_URL:-}/flutter_infra_release/flutter/${FLUTTER_PREBUILT_ENGINE_VERSION:-}/dart-sdk-linux-riscv64.zip" 2>/dev/null; then
    printf 'served dart-sdk=ok\n' >> "${FAKE_FLUTTER_LOG}"
  else
    printf 'served dart-sdk=FAIL\n' >> "${FAKE_FLUTTER_LOG}"
  fi
fi
case "$2 $3" in
  "build linux") mkdir -p build/linux/x64/release/bundle/lib build/linux/x64/release/bundle/data/flutter_assets && cp "${FAKE_FLET_ELF}" build/linux/x64/release/bundle/flet && printf 'notices\n' > build/linux/x64/release/bundle/data/flutter_assets/NOTICES.Z ;;
  "build web") mkdir -p build/web && { [ -n "${FAKE_NO_WASM:-}" ] || printf wasm > build/web/main.dart.wasm; } && printf html > build/web/index.html ;;
esac
EOF
chmod +x "${_W}/flutter/bin/flutter"
printf 'FLET_BUILD_VERSION=1.1.4\nFLET_CLIENT_SOURCE_SHA256=%s\nFLUTTER_RISCV64_MAIN_COMMIT=%s\n' \
  "$(sha256sum "${_FIX}/v1.1.4.tar.gz" | cut -d' ' -f1)" "$(_pin FLUTTER_RISCV64_MAIN_COMMIT)" > "${_W}/fc.env"
t_fake_elf "${_W}/x86.elf" 62
chmod +x "${_W}/x86.elf"

# _fc_run <arch> [VAR=value...]: the installer into a throwaway prefix, with each extra assignment in its environment.
_fc_run() {
  local _arch="$1"
  shift
  rm -rf "${_W:?}/out" "${_W}/flutter.log" "${_W}/flutter.log.tar"
  env -i PATH="${_W}/fakebin:/usr/bin:/bin" HOME="${_W}" FAKE_CURL_ROOT="${_FIX}" FAKE_CURL_KEY=basename \
    FAKE_FLUTTER_LOG="${_W}/flutter.log" FAKE_FLET_ELF="${_W}/x86.elf" FAKE_NO_WASM="${FAKE_NO_WASM:-}" FC_ARCH="${_arch}" RUNTIME_UID="$(id -u)" \
    VERSIONS_ENV="${_W}/fc.env" FLUTTER_ROOT="${_W}/flutter" FLET_CLIENT_DIR="${_W}/out" "$@" bash "${FC}" 2>&1
  echo "RC=$?"
}

t_case "an amd64 install builds both clients against the committed lock and stamps the Flutter it used"
t_needs "a POSIX Python and tar" t_posix_python
_OUT="$(_fc_run amd64)"
t_assert_contains "${_OUT}" "RC=0"
t_assert_contains "${_OUT}" "OK: Flet client flet=1.1.4 flutter=3.50.2 extensions=none on amd64"
t_assert_eq "flet=1.1.4 flutter=3.50.2 extensions=none" "$(cat "${_W}/out/BUILD")"
t_assert_ok test -x "${_W}/out/linux/flet"
t_assert_eq "Apache fixture" "$(cat "${_W}/out/linux/licenses/flet-LICENSE")" "the install records Flet's LICENSE beside the client"
t_assert_eq "notices" "$(cat "${_W}/out/linux/licenses/flutter-NOTICES.Z")" "the install records Flutter's NOTICES.Z beside it"
t_assert_eq 2 "$(tail -n +2 "${_W}/out/linux/licenses/notices.tsv" | grep -c .)" "the manifest holds one row per text"
t_assert_eq "$(sha256sum < "${_W}/out/linux/licenses/flet-LICENSE" | cut -d' ' -f1)" "$(head -n 2 "${_W}/out/linux/licenses/notices.tsv" | tail -n 1 | cut -f1)" "the manifest's first row is the LICENSE's sha256"
t_assert_ok test -s "${_W}/out/web/main.dart.wasm"
t_assert_ok cmp -s "${LOCK}" "${_W}/out/pubspec.lock"
t_assert_eq "--suppress-analytics pub get --enforce-lockfile
--suppress-analytics build linux --release
--suppress-analytics build web --wasm --release" "$(cat "${_W}/flutter.log")" "pub may not re-resolve past the lock (mutation)"
t_assert_eq "3 TAR_OPTIONS=--no-same-owner" "$(sort "${_W}/flutter.log.tar" | uniq -c | sed 's/^ *//')" "every flutter call extracts without restoring owners, which rootless BuildKit cannot map (mutation)"

t_case "the licence record names the archive's LICENSE and the build's NOTICES.Z, and refuses either missing"
_LR="${_W}/licrec"
rm -rf "${_LR}"
mkdir -p "${_LR}/work" "${_LR}/client/data/flutter_assets"
printf 'notices\n' > "${_LR}/client/data/flutter_assets/NOTICES.Z"
_OUT="$(bash -c 'source "$1" && fc_record_licenses "$2" "$3"' _ "${FC}" "${_LR}/work" "${_LR}/client" 2>&1)"; _RC=$?
t_assert_eq 1 "${_RC}" "no LICENSE in the archive is refused"
t_assert_contains "${_OUT}" "the Flet source archive has no LICENSE"
t_assert_ok test ! -e "${_LR}/client/licenses/notices.tsv"
printf 'Apache fixture\n' > "${_LR}/work/LICENSE"
rm "${_LR}/client/data/flutter_assets/NOTICES.Z"
_OUT="$(bash -c 'source "$1" && fc_record_licenses "$2" "$3"' _ "${FC}" "${_LR}/work" "${_LR}/client" 2>&1)"; _RC=$?
t_assert_eq 1 "${_RC}" "no NOTICES.Z in the build is refused"
t_assert_contains "${_OUT}" "flutter build linux left no flutter_assets/NOTICES.Z"
: > "${_LR}/client/data/flutter_assets/NOTICES.Z"
_OUT="$(bash -c 'source "$1" && fc_record_licenses "$2" "$3"' _ "${FC}" "${_LR}/work" "${_LR}/client" 2>&1)"; _RC=$?
t_assert_eq 1 "${_RC}" "an empty NOTICES.Z is refused too"
t_assert_contains "${_OUT}" "flutter build linux left no flutter_assets/NOTICES.Z"
printf 'notices\n' > "${_LR}/client/data/flutter_assets/NOTICES.Z"
_OUT="$(bash -c 'source "$1" && fc_record_licenses "$2" "$3"' _ "${FC}" "${_LR}/work" "${_LR}/client" 2>&1)"; _RC=$?
t_assert_eq 0 "${_RC}" "both present: the record is written"
t_assert_eq "Apache fixture" "$(cat "${_LR}/client/licenses/flet-LICENSE")" "Flet's LICENSE is copied beside the client"
t_assert_eq 3 "$(grep -c . "${_LR}/client/licenses/notices.tsv")" "the manifest has a header and one row per text"

t_case "a web build that leaves no main.dart.wasm fails the install before anything is recorded"
_OUT="$(FAKE_NO_WASM=1 _fc_run amd64)"
t_assert_contains "${_OUT}" "flutter build web left no main.dart.wasm"
t_assert_contains "${_OUT}" "RC=1"
t_assert_ok test ! -e "${_W}/out/BUILD"

t_case "a desktop client of another arch fails the install (mutation)"
_OUT="$(_fc_run arm64)"
t_assert_contains "${_OUT}" "ELF arch MISMATCH"
t_assert_ok test ! -e "${_W}/out/BUILD"

# _ft_root <name> <the Dart SDK's snapshot> <the engine archive's>: a Flutter tree with an arm64 engine; "-" leaves the file out.
_ft_root() {
  local root="${_W}/ft-$1" name=frontend_server_aot.dart.snapshot
  mkdir -p "${root}/bin/cache/dart-sdk/bin/snapshots" "${root}/bin/cache/artifacts/engine/linux-arm64"
  cp "${_W}/flutter/bin/flutter" "${root}/bin/flutter"
  cp "${_W}/flutter/bin/cache/flutter.version.json" "${root}/bin/cache/"
  [ "$2" = - ] || cp "$2" "${root}/bin/cache/dart-sdk/bin/snapshots/${name}"
  [ "$3" = - ] || cp "$3" "${root}/bin/cache/artifacts/engine/linux-arm64/${name}"
  printf '%s' "${root}"
}
_fc_arm64() { _fc_run arm64 FAKE_FLET_ELF="${_W}/arm.elf" FLUTTER_ROOT="$(_ft_root "$@")"; }
t_fake_elf "${_W}/arm.elf" 183
chmod +x "${_W}/arm.elf"

t_case "an x86-64 frontend server in the arm64 engine archive gives way to the Dart SDK's own (mutation)"
t_assert_contains "$(_fc_arm64 google "${_W}/arm.elf" "${_W}/x86.elf")" "RC=0"
t_assert_ok cmp -s "${_W}/arm.elf" "${_W}/ft-google/bin/cache/artifacts/engine/linux-arm64/frontend_server_aot.dart.snapshot"
t_assert_contains "$(_fc_arm64 right "${_W}/arm.elf" "${_W}/arm.elf")" "RC=0" "an archive that is right stays as it is"
t_assert_contains "$(_fc_arm64 no-file "${_W}/arm.elf" -)" "RC=0" "an engine without the file needs nothing"
_OUT="$(_fc_arm64 wrong-sdk "${_W}/x86.elf" "${_W}/x86.elf")"
t_assert_contains "${_OUT}" "ELF arch MISMATCH" "a Dart SDK of another arch repairs nothing (mutation)"
t_assert_contains "${_OUT}" "RC=1"
t_assert_contains "$(_fc_arm64 no-sdk - "${_W}/x86.elf")" "RC=1" "a missing Dart SDK snapshot fails the install"

t_case "a source archive off its sha256 is refused before anything is built"
printf 'FLET_BUILD_VERSION=1.1.4\nFLET_CLIENT_SOURCE_SHA256=%064d\nFLUTTER_RISCV64_MAIN_COMMIT=%s\n' 0 "$(_pin FLUTTER_RISCV64_MAIN_COMMIT)" > "${_W}/fc.env"
_OUT="$(_fc_run amd64)"
t_assert_contains "${_OUT}" "RC=1"
t_assert_ok test ! -e "${_W}/flutter.log"
printf 'FLET_BUILD_VERSION=1.1.4\nFLET_CLIENT_SOURCE_SHA256=%s\nFLUTTER_RISCV64_MAIN_COMMIT=%s\n' \
  "$(sha256sum "${_FIX}/v1.1.4.tar.gz" | cut -d' ' -f1)" "$(_pin FLUTTER_RISCV64_MAIN_COMMIT)" > "${_W}/fc.env"

# The riscv64 engine store as the flutter stage publishes it: the pinned commit's directory with its Dart SDK.
_RV_PIN="$(_pin FLUTTER_RISCV64_MAIN_COMMIT)"
_RV_STORE="${_W}/store"
mkdir -p "${_RV_STORE}/flutter_infra_release/flutter/${_RV_PIN}"
printf 'dart\n' > "${_RV_STORE}/flutter_infra_release/flutter/${_RV_PIN}/dart-sdk-linux-riscv64.zip"
t_fake_elf "${_W}/rv.elf" 243
chmod +x "${_W}/rv.elf"

t_case "riscv64 records why it has no client when the pinned engine is not in the image, and both ENV trees still exist"
_OUT="$(_fc_run riscv64 FLET_ENGINE_STORE_ROOT="${_W}/no-store")"
t_assert_contains "${_OUT}" "NOTE: no Flet client on riscv64: no riscv64 Flutter engine at ${_W}/no-store/flutter_infra_release/flutter/${_RV_PIN} (CON70)"
t_assert_ok test -d "${_W}/out/linux"
t_assert_ok test -d "${_W}/out/web"
t_assert_contains "$(cat "${_W}/out/.flet-client-off")" "arch=riscv64"

t_case "riscv64 refuses an engine store at another pin (mutation)"
_OTHER="${_W}/other/flutter_infra_release/flutter/$(printf '%040d' 0)"
mkdir -p "${_OTHER}"
printf 'x\n' > "${_OTHER}/dart-sdk-linux-riscv64.zip"
_OUT="$(_fc_run riscv64 FLET_ENGINE_STORE_ROOT="${_W}/other")"
t_assert_contains "${_OUT}" "NOTE: no Flet client on riscv64: no riscv64 Flutter engine at ${_W}/other/flutter_infra_release/flutter/${_RV_PIN} (CON70)"
t_assert_ok test ! -e "${_W}/flutter.log"

t_case "riscv64 builds its client on the pinned engine, served on loopback, and the mirror stops after"
t_needs "a POSIX Python and tar" t_posix_python
_OUT="$(_fc_run riscv64 FLET_ENGINE_STORE_ROOT="${_RV_STORE}" FAKE_FLET_ELF="${_W}/rv.elf")"
t_assert_contains "${_OUT}" "RC=0"
t_assert_contains "${_OUT}" "OK: Flet client flet=1.1.4 flutter=3.50.2 extensions=none on riscv64"
t_assert_eq "flet=1.1.4 flutter=3.50.2 extensions=none" "$(cat "${_W}/out/BUILD")"
t_assert_eq 3 "$(grep -c " engine=${_RV_PIN}\$" "${_W}/flutter.log")" "every flutter call names the pinned engine"
t_assert_eq 3 "$(grep -c '^served dart-sdk=ok$' "${_W}/flutter.log")" "the mirror serves the Dart SDK at the path the tool requests"
_URL="$(sed -n 's/^storage=\([^ ]*\) .*/\1/p' "${_W}/flutter.log" | head -1)"
t_assert_contains "${_URL}" "http://127.0.0.1:"
t_assert_fails python3 -I -c 'import sys, urllib.request; urllib.request.urlopen(sys.argv[1], timeout=2)' "${_URL}"

t_case "a riscv64 client built as another arch fails the install (mutation)"
_OUT="$(_fc_run riscv64 FLET_ENGINE_STORE_ROOT="${_RV_STORE}")"
t_assert_contains "${_OUT}" "ELF arch MISMATCH"
t_assert_ok test ! -e "${_W}/out/BUILD"

t_case "the package stage builds it after flet-build, its closure the four files, and names both trees"
_PKG="$(cat "${PKGF}")"
t_assert_contains "${_PKG}" $'ENV FLET_VIEW_PATH=/opt/flet-client/linux\nENV FLET_WEB_PATH=/opt/flet-client/web\nLABEL kataglyphis.step=flet-client'
for _f in install-flet-client.sh flet-client-trim.py flet-client.pubspec.lock flet-engine-mirror.py; do
  t_assert_contains "${_PKG}" "source=linux/scripts/06-packaging/${_f},target=/tmp/fc/${_f},ro" "${_f} is bind-mounted"
done
t_assert_eq 1 "$(grep -c 'id=flet-client-pub-${TARGETARCH}' "${PKGF}")" "pub's downloads stay in a cache mount, out of the layer"
# riscv64's engine store comes from its flutter stage; no stage brings it an SDK yet (CON70).
t_assert_contains "${_PKG}" 'COPY --link --chown=${RUNTIME_UID}:${RUNTIME_UID} --from=artifact-source /opt/flutter /opt/flutter'
t_assert_contains "${_PKG}" 'FROM ${FLUTTER_ENGINE_FROM} AS flutter-engine-src'
t_assert_contains "${_PKG}" 'COPY --link --from=flutter-engine-src /opt/flutter-engine /opt/flutter-engine'
# BuildKit refuses a variable in COPY --from, so the selector ARG must be global (before the first FROM).
t_assert_eq 1 "$(sed -n '1,/^FROM /p' "${PKGF}" | grep -c '^ARG FLUTTER_ENGINE_FROM=flutter-engine-none$')" "FLUTTER_ENGINE_FROM is a global ARG"
t_assert_eq 0 "$(cat "${SCRIPTS}"/../Dockerfile* | grep -cE -e '--from=\$' || true)" "no Linux Dockerfile expands a variable in --from"
t_assert_contains "${_PKG}" 'FROM artifact-source AS flutter-engine-none'

t_summary
