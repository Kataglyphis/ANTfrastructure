#!/usr/bin/env bash
# prune-host-payload.sh, its HOST_PAYLOAD resolver and wiring; see docs/artifact-copy-completeness.md#the-host-payload-stays-with-the-host-that-runs-it
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/runtime-flow-fixtures.sh"
SCRIPTS="${TESTS_DIR}/.."
PRUNE="${SCRIPTS}/06-packaging/prune-host-payload.sh"
DF="${SCRIPTS}/../Dockerfile.package"
RBF="${SCRIPTS}/01-core/runtime-build-fns.sh"
MARKER=.android-payload-off

ROOT="$(mktemp -d)"
trap 'rm -rf "${ROOT}"' EXIT

# _fixture [rustup host triple]: the artifact-source trees, with an x86_64 toolchain unless told otherwise.
_fixture() {
  local triple="${1:-x86_64-unknown-linux-gnu}"
  rm -rf "${ROOT:?}"/*
  mkdir -p "${ROOT}/usr/local/rustup/toolchains/1.99.0-${triple}/bin" "${ROOT}/usr/local/cargo/bin" \
           "${ROOT}/usr/local/cargo/registry/cache" "${ROOT}/opt/android-sdk/platform-tools" \
           "${ROOT}/opt/android/onnxruntime/lib"
  : > "${ROOT}/usr/local/rustup/settings.toml"
  : > "${ROOT}/usr/local/cargo/bin/cargo"
  : > "${ROOT}/usr/local/cargo/registry/cache/crate.crate"
  : > "${ROOT}/opt/android-sdk/platform-tools/adb"
  : > "${ROOT}/opt/android-sdk/.knownPackages"
  : > "${ROOT}/opt/android/onnxruntime/lib/libonnxruntime.so"
}
_run() { HOST_PAYLOAD="$2" bash "${PRUNE}" "$1" "${ROOT}" 2>&1; }
_n() { find "$1" -mindepth 1 | wc -l | tr -d ' '; }

t_case "HOST_PAYLOAD=on copies everything as built -- the old path, on every arch"
_fixture
_out="$(_run arm64 on)"
t_assert_ok test -f "${ROOT}/usr/local/rustup/settings.toml"
t_assert_ok test -f "${ROOT}/opt/android-sdk/platform-tools/adb"
t_assert_ok test -f "${ROOT}/opt/android/onnxruntime/lib/libonnxruntime.so"
t_assert_fails test -e "${ROOT}/opt/android/${MARKER}"
t_assert_contains "${_out}" "HOST_PAYLOAD=on for arm64"

t_case "off on arm64 empties the x86_64 toolchain and the SDK, and removes /opt/android"
_fixture
_out="$(_run arm64 off)"
for _d in usr/local/rustup usr/local/cargo opt/android-sdk; do
  t_assert_ok test -d "${ROOT}/${_d}"
done
t_assert_fails test -e "${ROOT}/opt/android"
t_assert_eq 0 "$(_n "${ROOT}/usr/local/rustup")" "the toolchain the package stage would delete anyway"
t_assert_eq 0 "$(_n "${ROOT}/opt/android-sdk")" "dotfiles too"
t_assert_contains "${_out}" "arm64 runs aarch64-unknown-linux-gnu" \
  "the line must name what the image runs instead, or a reader cannot audit the drop"

t_case "cargo keeps its registry, as ensure_native_rust_toolchain does"
t_assert_ok test -f "${ROOT}/usr/local/cargo/registry/cache/crate.crate"
t_assert_fails test -e "${ROOT}/usr/local/cargo/bin"

t_case "off on arm64 and riscv64 removes /opt/android and writes no payload-off marker"
_fixture
_run arm64 off >/dev/null
t_assert_fails test -e "${ROOT}/opt/android"
_fixture
_run riscv64 off >/dev/null
t_assert_fails test -e "${ROOT}/opt/android"

t_case "off on amd64 still records the dropped payload where every reader looks"
_fixture
_run amd64 off >/dev/null
t_assert_eq "${MARKER}" "$(ls -A "${ROOT}/opt/android")" "the marker and nothing else"
t_assert_contains "$(cat "${ROOT}/opt/android/${MARKER}")" "target_arch=amd64"
t_assert_contains "$(cat "${ROOT}/opt/android/${MARKER}")" "skipped=sdk,ndk"
for _reader in 06-packaging/smoke-android.sh 06-packaging/install-android-emulator.sh 06-packaging/smoke-runtime-image.sh; do
  t_assert_contains "$(cat "${SCRIPTS}/${_reader}")" "${MARKER}" "${_reader} must read the file the prune writes"
done

t_case "a native toolchain stays: a native artifact keeps its own rustup"
_fixture aarch64-unknown-linux-gnu
_out="$(_run arm64 off)"
t_assert_ok test -f "${ROOT}/usr/local/rustup/settings.toml"
t_assert_ok test -f "${ROOT}/usr/local/cargo/bin/cargo"
t_assert_contains "${_out}" "keeping ${ROOT}/usr/local/rustup (it holds a aarch64-unknown-linux-gnu toolchain)"
_fixture
_run amd64 off >/dev/null
# amd64's x86_64 toolchain is its own.
t_assert_ok test -f "${ROOT}/usr/local/rustup/settings.toml"

t_case "riscv64 maps to its own triple"
_fixture
t_assert_contains "$(_run riscv64 off)" "riscv64 runs riscv64gc-unknown-linux-gnu"
t_assert_eq 0 "$(_n "${ROOT}/usr/local/rustup")"

t_case "on amd64 a marker the android stage already wrote is kept, not overwritten"
_fixture
printf 'reason=Android NDK ships as prebuilt/linux-x86_64 only\nbuild_host=arm64\n' > "${ROOT}/opt/android/${MARKER}"
_run amd64 off >/dev/null
t_assert_contains "$(cat "${ROOT}/opt/android/${MARKER}")" "build_host=arm64"
t_assert_eq "${MARKER}" "$(ls -A "${ROOT}/opt/android")"

t_case "on arm64 a marker the android stage wrote goes with the directory"
_fixture
printf 'reason=Android NDK ships as prebuilt/linux-x86_64 only\nbuild_host=arm64\n' > "${ROOT}/opt/android/${MARKER}"
_run arm64 off >/dev/null
t_assert_fails test -e "${ROOT}/opt/android"

t_case "running twice changes nothing and still exits 0"
_fixture
_run arm64 off >/dev/null
t_assert_eq 0 "$(t_rc env HOST_PAYLOAD=off bash "${PRUNE}" arm64 "${ROOT}")"
t_assert_fails test -e "${ROOT}/opt/android"

t_case "an unknown mode or arch is a hard error, never a guess"
_fixture
t_assert_eq 1 "$(t_rc env HOST_PAYLOAD=maybe bash "${PRUNE}" arm64 "${ROOT}")"
t_assert_contains "$(_run arm64 maybe)" "HOST_PAYLOAD='maybe' (want on or off)"
t_assert_contains "$(_run arm64 '')" "HOST_PAYLOAD='' (want on or off)"
t_assert_eq 1 "$(t_rc env HOST_PAYLOAD=off bash "${PRUNE}" not-an-arch "${ROOT}")"
# A refused run removed nothing.
t_assert_ok test -f "${ROOT}/opt/android-sdk/platform-tools/adb"

t_case "Dockerfile.package runs it in artifact-source, ahead of every COPY it prunes for"
# After the COPY the bytes are already a layer, so only a prune before it saves anything.
_RUN_LINE="$(grep -n -e 'prune-host-payload.sh "${TARGET_ARCH' "${DF}" | cut -d: -f1)"
t_assert_ok test -n "${_RUN_LINE}"
t_assert_contains "$(sed -n "1,${_RUN_LINE}p" "${DF}" | grep -E '^FROM ' | tail -1)" "AS artifact-source"
for _src in /usr/local/rustup /usr/local/cargo; do
  _copy="$(grep -n -e "--from=artifact-source ${_src} ${_src}\$" "${DF}" | cut -d: -f1)"
  t_assert_ok test -n "${_copy}"
  t_assert_ok test "${_RUN_LINE}" -lt "${_copy:-0}"
done
t_assert_ok grep -qx 'ARG HOST_PAYLOAD=on' "${DF}"

# CON342: the Android payload left :latest. The add-on copies it from the chain's amd64 artifact, unconditionally.
t_case "the package stage copies no Android tree and names no Android variable"
t_assert_no_grep "${DF}" '^COPY .*--from=artifact-source /opt/android'
t_assert_fails grep -q 'ANDROID_' "${DF}"

# The resolver as the runtime lane runs it, with the real platform helpers.
_RES="$(t_fn_src "${RBF}" runtime_host_payload_arches)
$(t_fn_src "${RBF}" runtime_host_payload)
$(t_fn_src "${SCRIPTS}/01-core/tag-naming.sh" _runtime_reject_artifact_mode)
$(t_fn_src "${SCRIPTS}/01-core/tag-naming.sh" runtime_artifact_platform)" || exit 1
_payload() { bash -c "source '${SCRIPTS}/01-core/platform.sh'; ${_RES}"$'\n'"runtime_host_payload \"\$1\"" _ "$1" 2>&1; }
_payload_rc() { _payload "$1" >/dev/null; echo $?; }

t_case "by default amd64 alone keeps the host payload"
_unset_knobs() { unset HOST_PAYLOAD_ARCHES ARTIFACT_BUILD_MODE CROSS_BUILD_PLATFORM; }
_unset_knobs
t_assert_eq on "$(_payload amd64)"
t_assert_eq off "$(_payload arm64)"
t_assert_eq off "$(_payload riscv64)"

t_case "HOST_PAYLOAD_ARCHES brings it back on any arch, or drops it everywhere"
t_assert_eq on "$(HOST_PAYLOAD_ARCHES=amd64,arm64,riscv64 _payload arm64)" "the pre-2026-10-13 images, one switch away"
t_assert_eq on "$(HOST_PAYLOAD_ARCHES=amd64,arm64,riscv64 _payload riscv64)"
t_assert_eq off "$(HOST_PAYLOAD_ARCHES=none _payload amd64)"
t_assert_eq off "$(HOST_PAYLOAD_ARCHES=arm64 _payload amd64)"

t_case "a bad HOST_PAYLOAD_ARCHES fails instead of picking a shape"
t_assert_eq 2 "$(HOST_PAYLOAD_ARCHES=amd64,x86 _payload_rc arm64)"
t_assert_eq 2 "$(HOST_PAYLOAD_ARCHES=amd64,x86 _payload_rc amd64)" "the typo fails every arch, not only the one it names"
t_assert_contains "$(HOST_PAYLOAD_ARCHES=amd64,x86 _payload arm64)" "HOST_PAYLOAD_ARCHES=amd64,x86: expected a comma list"

t_case "an artifact no amd64 host built has no SDK to keep, whatever the list says"
t_assert_eq off "$(ARTIFACT_BUILD_MODE=native HOST_PAYLOAD_ARCHES=amd64,arm64 _payload arm64)" \
  "a native arm64 artifact: android-sdk.sh skipped the SDK"
t_assert_eq on "$(ARTIFACT_BUILD_MODE=native _payload amd64)"
t_assert_eq off "$(CROSS_BUILD_PLATFORM=linux/arm64 _payload amd64)" "a cross chain hosted on arm64"

t_case "an unsupported artifact mode retains the extracted resolver refusal"
t_assert_eq 1 "$(ARTIFACT_BUILD_MODE=broken _payload_rc arm64)"
t_assert_eq '[ERROR] Unsupported artifact build mode: broken' "$(ARTIFACT_BUILD_MODE=broken _payload arm64)"

t_case "the package build passes it, and every orchestrator checks the knob before it builds"
t_assert_contains "$(t_fn_src "${RBF}" append_package_build_args)" '--build-arg "HOST_PAYLOAD=${_apba_payload}"'
t_assert_ok grep -q '^  runtime_host_payload_arches >/dev/null || exit 2$' "${SCRIPTS}/build-cross-chain.sh"
runtime_test_preparation_step "${SCRIPTS}" 'hailo_validate_knobs || exit 2' '  runtime_host_payload_arches >/dev/null || exit 2'

# _package <arch> [VAR=value...]: the real package build up to the engine; prints ASKED per registry lookup, BUILD and each build arg, then RC. FLU is the digest flutter's tag names.
_package() {
  local arch="$1"
  shift
  env -i PATH="${PATH}" IMAGE_REPO=repo RUNTIME_IMAGE_PREFIX=repo:runtime ARTIFACT_IMAGE_PREFIX=repo:cross-android ARTIFACT_BUILD_MODE=cross \
    RUNTIME_ANDROID_PIN_amd64=repo@sha256:a RUNTIME_ANDROID_PIN_arm64=repo@sha256:a RUNTIME_ANDROID_PIN_riscv64=repo@sha256:a \
    RUNTIME_CONTEXT_WORKDIR="${ROOT}" PACKAGE_DOCKERFILE_PATH="${DF}" FLU="" "$@" bash -c '
      source "$1/01-core/artifact-common.sh" || exit 9
      # The full table forks twice per pin, seconds a call.
      _VERSION_BUILD_ARG_VARS=(GCC_VERSION)
      log() { :; }
      retry() { shift 3; "$@"; }
      registry_pin_ref() { echo "ASKED $2" >&2; [ -n "${FLU}" ] || return 1; printf "%s@%s" "${2%:*}" "${FLU}"; }
      run_nerdctl_build() { echo BUILD; printf "%s\n" "$@"; }
      _runtime_finish_stage() { :; }
      runtime_build_package_image "$2"; echo "RC=$?"' _ "${SCRIPTS}" "${arch}" 2>&1
}
_flutter_arg() { printf '%s\n' "$1" | sed -n 's/^FLUTTER_ENGINE_FROM=//p'; }

t_case "riscv64's package takes its Flutter SDK and engine from its flutter image, by digest"
_out="$(_package riscv64 FLU=sha256:f1)"
t_assert_contains "${_out}" "RC=0"
t_assert_contains "${_out}" "ASKED repo:cross-flutter-riscv64"
t_assert_eq "repo@sha256:f1" "$(_flutter_arg "${_out}")" "a tag could move between the reuse key and this build"
_out="$(_package riscv64 FLU=sha256:f1 RUNTIME_FLUTTER_PIN_riscv64=repo@sha256:f2)"
t_assert_eq "repo@sha256:f2" "$(_flutter_arg "${_out}")" "the digest this run pinned wins over what the tag names now"
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c '^ASKED' || true)" "and no registry is asked"

t_case "amd64 and arm64 pass no flutter image and look none up"
for _a in amd64 arm64; do
  _out="$(_package "${_a}" FLU=sha256:f1)"
  t_assert_contains "${_out}" "BUILD"
  t_assert_contains "${_out}" "TARGET_ARCH=${_a}"
  t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -ci flutter_engine || true)" "${_a}: Dockerfile.package's default is the artifact's own SDK"
  t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c '^ASKED' || true)" "${_a}"
done

t_case "a flutter tag that names no image stops riscv64's package before the engine starts"
_out="$(_package riscv64)"
t_assert_contains "${_out}" "RC=1"
t_assert_contains "${_out}" "Failed to resolve registry digest for repo:cross-flutter-riscv64"
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c '^BUILD' || true)" "the default would ship an image without Flutter"

# _step <Dockerfile> <step label>: the shell text of that RUN, its /opt and /var paths under ${CHAIN}.
_step() {
  "${PREFLIGHT_PYTHON:-python3}" - "${SCRIPTS}" "$1" "$2" <<'PY'
import re
import sys
from pathlib import Path

sys.path.insert(0, sys.argv[1])
from verify_dockerfile_context_paths import logical_lines
from verify_run_and_lists import run_body

dockerfile = Path(sys.argv[1], "..", sys.argv[2])
lines = [text.strip() for _line, text in logical_lines(dockerfile.read_text(encoding="utf-8"))]
body = next(filter(None, map(run_body, lines[lines.index(f"LABEL kataglyphis.step={sys.argv[3]}"):])))
print(re.sub(r"(?<![\w.}/-])(?=/(?:opt|var)\b)", "${CHAIN}", body))
PY
}
# _run_step <arch> <arch of the build platform> <shell text>: the RUN with no command on PATH: an installer leaves its tool, any other call does nothing.
_run_step() {
  STEP="$3" CHAIN="${CHAIN}" TOOLS="${PATH}" TARGET_ARCH="$1" TARGETARCH="$2" \
    FLUTTER_VERSION=1.2.3 FLUTTER_RISCV64_MAIN_COMMIT=c0 RUNTIME_UID=1001 bash -c '
    command_not_found_handle() {
      local tool
      case "$* " in
        */setup-flutter.sh\ *|*/build-riscv64-engine.sh\ *) tool=flutter/bin/flutter ;;
        */install-flet-client.sh\ *) tool=flet-client/linux/flet ;;
        *) return 0 ;;
      esac
      PATH="${TOOLS}" install -D -m 755 /dev/null "${CHAIN}/opt/${tool}"
    }
    PATH="${CHAIN}/no-command"
    eval "${STEP}"'
}
# _engine_from <arch>: the FLUTTER_ENGINE_FROM the runtime lane passes the package build, a registry pin being the tag itself.
_engine_from() {
  env -u CROSS_VARIANT -u "RUNTIME_FLUTTER_PIN_$1" ARTIFACT_BUILD_MODE=cross bash -c '
    REPO_ROOT="$1/../.."; source "$1/lib-orchestrator.sh" >/dev/null 2>&1
    resolve_pin() { printf "%s" "${1:-$2}"; }
    declare -a args=(); append_package_build_args args "$2" base artifact package-image >/dev/null || exit 1
    printf "%s\n" "${args[@]}" | sed -n "s/^FLUTTER_ENGINE_FROM=//p"' _ "${SCRIPTS}" "$1"
}
# _sdk_image <FLUTTER_ENGINE_FROM or empty>: the image behind the package's /opt/flutter, its stage followed through the FROM lines.
_sdk_image() {
  local at from _hop
  at="$(sed -nE 's#^COPY .*--from=([^ ]+) /opt/flutter /opt/flutter$#\1#p' "${DF}")"
  for _hop in 1 2 3 4; do
    from="$(awk -v at="${at}" '$1 == "FROM" && $(NF - 1) == "AS" && $NF == at { print $(NF - 2) }' "${DF}")"
    [ -n "${from}" ] || break
    at="${from/'${FLUTTER_ENGINE_FROM}'/${1:-$(sed -n 's/^ARG FLUTTER_ENGINE_FROM=//p' "${DF}")}}"
  done
  printf '%s' "${at}"
}

# The final gate asks every arch for Flutter and Flet's client (check_flutter, dart-tool, flutter-owner, flet-client), so an arch nobody builds them for must go red here.
t_case "every arch of the chain gets its Flutter from an image that holds one, and Flet's client in the package"
_SDK_STEP="$(_step Dockerfile.sdk flutter)"
_ENGINE_STEP="$(_step Dockerfile.flutter riscv64-flutter-engine)"
_CLIENT_STEP="$(_step Dockerfile.package flet-client)"
for _arch in $(sed -n 's/^CROSS_DEFAULT_ARCHES=//p' "${SCRIPTS}/01-core/versions.env" | tr , ' '); do
  CHAIN="${ROOT}/chain-${_arch}"
  _engine="$(_engine_from "${_arch}")"
  _image="$(_sdk_image "${_engine}")"
  t_assert_ok _run_step "${_arch}" amd64 "${_SDK_STEP}"
  # The flutter image is the sdk stage plus its own RUN; as far as /opt/flutter goes, the artifact is the sdk stage.
  if [ "${_image}" = "${_engine}" ]; then t_assert_ok _run_step "${_arch}" amd64 "${_ENGINE_STEP}"; else t_assert_eq '${ARTIFACT_IMAGE}' "${_image}" "${_arch}"; fi
  t_assert_ok _run_step "${_arch}" "${_arch}" "${_CLIENT_STEP}"
  t_assert_eq "flet-client/linux/flet flutter/bin/flutter " "$(find "${CHAIN}/opt" -type f -perm -u+x -printf '%P\n' | LC_ALL=C sort | tr '\n' ' ')" \
    "${_arch}: its package takes /opt/flutter from ${_image}"
done

t_case "the engine store the package's flutter runs ask comes from the image that gave the SDK"
t_assert_eq flutter-engine-src "$(grep -oE 'from=[^ ,]+[ ,](source=)?/opt/flutter(-engine)?[ ,]' "${DF}" | sed -E 's/^from=([^ ,]+).*/\1/' | sort -u)"

t_summary
