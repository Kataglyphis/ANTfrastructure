#!/usr/bin/env bash
# setup-package-image.sh helpers with stubbed collaborators; the runtime uid: docs/artifact-copy-completeness.md#the-runtime-uid-is-a-contract
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
SUBJECT="${TESTS_DIR}/../06-packaging/setup-package-image.sh"
t_export_pins RUST_NIGHTLY_TOOLCHAIN JDK_PACKAGE

# ensure_native_rust_toolchain; see docs/linux-cross-failures.md#the-copied-rust-toolchain-is-the-builders-arch
_fn_src="$(t_fn_src "${SUBJECT}" ensure_native_rust_toolchain)" || exit 1

# _rust <dpkg arch> [toolchain dirs...]: prints the output, the installer call and what survived.
_rust() {
  local arch="$1"; shift
  local tmp; tmp="$(mktemp -d)"
  mkdir -p "${tmp}/rustup/toolchains" "${tmp}/cargo/bin" "${tmp}/cargo/registry/cache"
  : > "${tmp}/cargo/registry/cache/kept.crate"
  local d; for d in "$@"; do mkdir -p "${tmp}/rustup/toolchains/${d}"; done
  RUSTUP_HOME="${tmp}/rustup" CARGO_HOME="${tmp}/cargo" IMG_ARCH="${arch}" bash -c '
    set -eu
    dpkg() { printf "%s\n" "${IMG_ARCH}"; }
    rust_target_triple_for_arch() {
      case "$1" in amd64) echo x86_64-unknown-linux-gnu;; arm64) echo aarch64-unknown-linux-gnu;;
                   riscv64) echo riscv64gc-unknown-linux-gnu;; *) return 1;; esac; }
    bash() { printf "installer=%s cargo_c=%s mode=%s curl=%s\n" "$*" "${RUST_INSTALL_CARGO_C:-unset}" "${BUILD_MODE:-unset}" "${RUSTUP_USE_CURL:-unset}"; }
    '"${_fn_src}"'
    ensure_native_rust_toolchain
    printf "left=%s\n" "$(ls "${RUSTUP_HOME}/toolchains" 2>/dev/null | tr "\n" " ")"
    printf "cargo_left=%s\n" "$(ls "${CARGO_HOME}" 2>/dev/null | tr "\n" " ")"
    printf "crate_kept=%s\n" "$(ls "${CARGO_HOME}/registry/cache" 2>/dev/null | tr "\n" " ")"' 2>&1
  rm -rf "${tmp}"
}

t_case "an arm64 image holding the builder's x86_64 toolchain reinstalls natively"
_out="$(_rust arm64 1.98.0-x86_64-unknown-linux-gnu nightly-2026-06-28-x86_64-unknown-linux-gnu)"
t_assert_contains "${_out}" "is not aarch64-unknown-linux-gnu" "the mismatch must be named"
t_assert_contains "${_out}" "installer=/opt/scripts/toolchain/install-rust.sh cargo_c=0 mode=native" \
  "the toolchain stage's installer, without the QEMU-hostile cargo-c compile"
t_assert_contains "${_out}" "curl=1" "rustup downloads through curl: its default TLS backend aborts under qemu-user"
t_assert_contains "${_out}" "left=" "both trees are wiped before the install"
t_assert_eq "left=" "$(printf '%s\n' "${_out}" | grep '^left=')" "no x86_64 dir survives"

# ${CARGO_HOME}/registry is a BuildKit cache mount, and `rm -rf` over a live mountpoint fails EBUSY.
t_case 'the wipe spares CARGO_HOME/registry, which may be a live cache mount'
_out="$(_rust arm64 1.98.0-x86_64-unknown-linux-gnu)"
t_assert_eq "cargo_left=registry " "$(printf '%s\n' "${_out}" | grep '^cargo_left=')" \
  "bin/ goes with the foreign toolchain; registry is a download cache and a mountpoint"
t_assert_eq "crate_kept=kept.crate " "$(printf '%s\n' "${_out}" | grep '^crate_kept=')" \
  "and its contents survive, so the fresh toolchain reuses them"

t_case "an arm64 image with a native toolchain is left alone"
_out="$(_rust arm64 1.98.0-aarch64-unknown-linux-gnu)"
t_assert_contains "${_out}" "is native (aarch64-unknown-linux-gnu)" "native toolchain recognised"
t_assert_contains "${_out}" "left=1.98.0-aarch64-unknown-linux-gnu" "and kept"
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c '^installer=')" "no reinstall"

t_case "amd64 (host == target) is a no-op"
_out="$(_rust amd64 1.98.0-x86_64-unknown-linux-gnu)"
t_assert_contains "${_out}" "is native (x86_64-unknown-linux-gnu)" "the copied toolchain IS native there"
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c '^installer=')" "no reinstall on amd64"

t_case "an empty RUSTUP_HOME (the 2026-08-07 missing-COPY shape) installs natively"
_out="$(_rust riscv64)"
t_assert_contains "${_out}" "installer=/opt/scripts/toolchain/install-rust.sh cargo_c=0 mode=native" "self-heals instead of shipping apt's rustc"


# hand_root_created_paths_to_runtime_user: real find over a real tree, chown stubbed on PATH
_fn_src="$(t_fn_src "${SUBJECT}" hand_root_created_paths_to_runtime_user)" || exit 1

# _handover <RUNTIME_UID>: $(id -u) is the already-chowned shape; chown is a PATH stub because find -exec runs the binary.
_handover() {
  local tmp stub; tmp="$(mktemp -d)"; stub="${tmp}/stub"
  mkdir -p "${stub}" "${tmp}/rustup/toolchains/1.98.0" "${tmp}/rustup/tmp" "${tmp}/cargo/bin"
  : > "${tmp}/cargo/bin/cargo-cbuild"
  printf '#!/bin/sh\nprintf "chown %%s\\n" "$*"\n' > "${stub}/chown"
  chmod +x "${stub}/chown"
  RUSTUP_HOME="${tmp}/rustup" CARGO_HOME="${tmp}/cargo" RUNTIME_UID="$1" PATH="${stub}:${PATH}" bash -c '
    set -eu
    '"${_fn_src}"'
    hand_root_created_paths_to_runtime_user "${RUSTUP_HOME}" "${CARGO_HOME}"
    echo "rc=$?"' 2>&1 | sed "s#${tmp}#TMP#g"
  rm -rf "${tmp}"
}

t_case "a tree the COPY --chown already owns is not touched"
_out="$(_handover "$(id -u)")"
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c '^chown')" \
  "chowning it anyway copies the 2.2 GB rustup/cargo pair up into this layer"
t_assert_contains "${_out}" "owned by uid $(id -u)" "and it still reports the ownership it guarantees"
t_assert_contains "${_out}" "rc=0" "success"

t_case "the root-owned tree the foreign-arch reinstall leaves is handed to the runtime uid"
_out="$(_handover 12345)"
t_assert_contains "${_out}" "chown -h 12345:12345" "-h so a root-owned symlink is retargeted, not its target"
t_assert_contains "${_out}" "TMP/rustup/tmp" "rustup writes its temp files here on every toolchain install"
t_assert_contains "${_out}" "TMP/rustup/toolchains" "and a new toolchain dir here -- 'rustup toolchain install nightly' must work"
t_assert_contains "${_out}" "TMP/cargo/bin/cargo-cbuild" "the apt fallback links wire_cargo_symlinks makes as root"
t_assert_contains "${_out}" "rc=0" "success"

t_case "main hands the toolchain over after BOTH of the writers that run as root"
_main="$(t_fn_src "${SUBJECT}" main)" || exit 1
_at() { printf '%s\n' "${_main}" | grep -n -e "$1" | head -1 | cut -d: -f1; }
_handover_at="$(_at hand_root_created_paths_to_runtime_user)"
t_assert_ok test "$(_at ensure_native_rust_toolchain)" -lt "${_handover_at}"
t_assert_ok test "$(_at wire_cargo_symlinks)" -lt "${_handover_at}"
t_assert_contains "${_main}" 'hand_root_created_paths_to_runtime_user "${RUSTUP_HOME:?}" "${CARGO_HOME:?}"' \
  "both trees, or the half root re-installed stays unwritable at uid 1001"

# drop_opencv_ort_links: the real loader over a real tree; see docs/onnxruntime-single-source.md#the-rules-on-linux
_fn_src="$(t_fn_src "${SUBJECT}" drop_opencv_ort_links)" || exit 1

# _ort_links <shell line that shapes the tree>: OpenCV's folder with links into a chain, then the step.
_ort_links() {
  local tmp; tmp="$(mktemp -d)"
  mkdir -p "${tmp}/chain" "${tmp}/cv/lib"
  : > "${tmp}/chain/libonnxruntime.so.1.31.1"; : > "${tmp}/cv/lib/libopencv_dnn.so.501"
  (cd "${tmp}" && eval "$1")
  OPENCV_PREFIX="${tmp}/cv" bash -c "set -eu; ${_fn_src}"$'\n''drop_opencv_ort_links; echo rc=0' 2>&1 | sed "s#${tmp}#TMP#g"
  printf 'left=%s\n' "$(cd "${tmp}" && find cv chain ! -type d | LC_ALL=C sort | tr '\n' ' ')"
  rm -rf "${tmp}"
}

t_case "OpenCV's folder names no ONNX Runtime, or a C++ program finds no provider library beside it"
_out="$(_ort_links 'for n in libonnxruntime.so libonnxruntime.so.1 libonnxruntime.so.1.31.1; do ln -s "$PWD/chain/$n" cv/lib/; done')"
t_assert_contains "${_out}" "rc=0" "links into the chain are what the media stage leaves"
t_assert_eq "left=chain/libonnxruntime.so.1.31.1 cv/lib/libopencv_dnn.so.501 " "$(printf '%s\n' "${_out}" | grep '^left=')" \
  "every link goes, dangling ones too; the chain's file and OpenCV's own stay"

t_case "a real ONNX Runtime file in OpenCV's folder stops the stage"
_out="$(_ort_links ': > cv/lib/libonnxruntime.so.1.25.1')"
t_assert_contains "${_out}" "ERROR: TMP/cv/lib/libonnxruntime.so.1.25.1 is a second ONNX Runtime" "named, not removed"
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c '^rc=0')" "and the step fails"

t_case "an OpenCV without any ONNX Runtime name is left alone"
t_assert_contains "$(_ort_links ':')" "rc=0"

t_case "main drops the links before the loader's folders are read"
t_assert_ok test "$(_at drop_opencv_ort_links)" -lt "$(_at 03-media/final/configure-runtime.sh)"

# bootstrap_flutter_sdk, with the real handover helper; see docs/artifact-copy-completeness.md#bootstrapping-flutter-in-the-package-stage
_fn_src="$(t_fn_src "${SUBJECT}" bootstrap_flutter_sdk)" || exit 1
_handover_src="$(t_fn_src "${SUBJECT}" hand_root_created_paths_to_runtime_user)" || exit 1
_MIRROR="$(cd "${TESTS_DIR}/../06-packaging" && pwd)/flutter-storage-mirror.py"

# A uid this test does NOT run as, so every fixture path reads as root-created.
_UID_FOREIGN=1001; [ "$(id -u)" != 1001 ] || _UID_FOREIGN=1002

# _flutter <bin/flutter present yes|no> <flutter rc> <flutter output> <RUNTIME_UID>: prints the output, rc=<n> and how flutter was started; FAKE_ARCH is the image's arch, FAKE_STORE a file in its engine store.
_flutter() {
  local present="$1" flutter_rc="$2" flutter_out="$3" uid="$4"
  local tmp; tmp="$(mktemp -d)"
  mkdir -p "${tmp}/bin" "${tmp}/opt/flutter-engine"
  [ -z "${FAKE_STORE:-}" ] || : > "${tmp}/opt/flutter-engine/${FAKE_STORE}"
  printf '#!/bin/sh\nprintf "chown %%s\\n" "$*"\n' > "${tmp}/bin/chown"
  chmod +x "${tmp}/bin/chown"
  if [ "${present}" = yes ]; then
    mkdir -p "${tmp}/opt/flutter/bin" \
             "${tmp}/opt/flutter/bin/cache/dart-sdk/bin" \
             "${tmp}/opt/flutter/.git/refs/remotes/origin" \
             "${tmp}/opt/flutter/packages/flutter_tools/.dart_tool" \
             "${tmp}/opt/flutter/packages/flutter/lib"
    : > "${tmp}/opt/flutter/.git/FETCH_HEAD"
    : > "${tmp}/opt/flutter/bin/cache/dart-sdk/bin/dart"
    : > "${tmp}/opt/flutter/packages/flutter_tools/.dart_tool/package_config.json"
    : > "${tmp}/opt/flutter/packages/flutter/lib/material.dart"
    printf '#!/bin/sh\necho "flutter $* from $(printenv FLUTTER_STORAGE_BASE_URL || echo Google)" > "%s"; printf "%%s\\n" "${FLUTTER_OUT}"; exit "${FLUTTER_RC}"\n' \
      "${tmp}/started" > "${tmp}/opt/flutter/bin/flutter"
    chmod +x "${tmp}/opt/flutter/bin/flutter"
  fi
  env -u FLUTTER_STORAGE_BASE_URL PATH="${tmp}/bin:${PATH}" IMG_ARCH="${FAKE_ARCH:-arm64}" \
    FLUTTER_RC="${flutter_rc}" FLUTTER_OUT="${flutter_out}" RUNTIME_UID="${uid}" bash -c '
    set -eu
    dpkg() { printf "%s\n" "${IMG_ARCH}"; }
    git() { printf "git %s\n" "$*"; }
    assert_elf_arch() { printf "assert_elf_arch %s\n" "$*"; }
    '"${_handover_src}"'
    '"$(printf '%s\n' "${_fn_src}" | sed -e "s#/opt/flutter#${tmp}/opt/flutter#g" -e "s#/tmp/flutter-storage-mirror.py#${_MIRROR}#g")"'
    bootstrap_flutter_sdk
    echo "rc=$?"' 2>&1 || echo "rc=$?"
  if [ -f "${tmp}/started" ]; then cat "${tmp}/started"; fi
  rm -rf "${tmp}"
}

t_case "an image without the Flutter SDK is an error on every arch, not a silent skip (mutation)"
for _a in amd64 arm64 riscv64; do
  _out="$(FAKE_ARCH="${_a}" _flutter no 0 "" "${_UID_FOREIGN}")"
  t_assert_contains "${_out}" "ERROR: no Flutter SDK at "
  t_assert_contains "${_out}" "/opt/flutter on ${_a}; Dockerfile.sdk brings it, on riscv64 Dockerfile.flutter"$'\nrc=1' "the stage stops there and names who brings the SDK"
done

t_case "flutter's first start takes its downloads from the image's engine store, or from Google where that is empty (mutation)"
t_needs "a POSIX Python" t_posix_python
_out="$(FAKE_STORE=engine _flutter yes 0 "Flutter 3.51.0-1.0.pre" "${_UID_FOREIGN}")"
t_assert_contains "${_out}" "flutter --suppress-analytics --version from http://127.0.0.1:" "riscv64's engine is on no public host"
t_assert_contains "${_out}" "rc=0"
_out="$(_flutter yes 0 "Flutter 3.51.0-1.0.pre" "${_UID_FOREIGN}")"
t_assert_contains "${_out}" "flutter --suppress-analytics --version from Google" "amd64 and arm64 mount an empty store"

t_case "a flutter that fails to bootstrap fails the stage and shows why"
t_needs "a POSIX Python" t_posix_python
_out="$(_flutter yes 1 "Downloading Dart SDK from Flutter engine ...
curl: (6) Could not resolve host: storage.googleapis.com" "${_UID_FOREIGN}")"
t_assert_contains "${_out}" "Could not resolve host" "flutter's own output is the diagnosis"
t_assert_contains "${_out}" "ERROR: flutter --version failed while bootstrapping the arm64 Dart SDK" "and it is named as this stage's failure"
t_assert_contains "${_out}" "rc=1" "hard failure"
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c '^chown')" "no handover of a broken cache"

t_case "a bootstrap that succeeds proves the Dart SDK's arch and hands EVERY root-created path over"
t_needs "a POSIX Python" t_posix_python
_out="$(_flutter yes 0 "Flutter 3.47.1 • channel stable • https://github.com/flutter/flutter.git
Tools • Dart 3.13.1 • DevTools 2.60.0" "${_UID_FOREIGN}")"
t_assert_contains "${_out}" "git config --system --add safe.directory" "root needs the safe.directory to read the uid-1001 checkout"
t_assert_contains "${_out}" "Flutter 3.47.1 • channel stable" "the version line is reported"
t_assert_contains "${_out}" "assert_elf_arch /" "the cached dart is checked against the image arch"
t_assert_contains "${_out}" "/bin/cache/dart-sdk/bin/dart arm64" "for the arch dpkg reports"
t_assert_contains "${_out}" "chown -h ${_UID_FOREIGN}:${_UID_FOREIGN} " "-h, so a symlink is retargeted and not its target"
t_assert_contains "${_out}" "/bin/cache/dart-sdk/bin/dart" "the cache root wrote"
t_assert_contains "${_out}" "/packages/flutter_tools/.dart_tool/package_config.json" \
  "the file that made 'flutter pub get' fail for every consumer of the 2026-09-04 image"
t_assert_contains "${_out}" "/.git/FETCH_HEAD" "and the git internals the root-run flutter fetch left behind"
t_assert_contains "${_out}" "/opt/flutter owned by uid ${_UID_FOREIGN}" "the shared handover names the tree it took over"
t_assert_contains "${_out}" "OK: Flutter bootstrapped for arm64" "and the stage says so"
t_assert_contains "${_out}" "rc=0" "success"

t_case "the flutter bootstrap delegates the handover instead of copying the idiom"
t_assert_contains "${_fn_src}" "hand_root_created_paths_to_runtime_user /opt/flutter" \
  "one owner for 'chown exactly what root created', called by both the rust and the flutter site"
t_assert_eq 0 "$(printf '%s\n' "${_fn_src}" | grep -c -e '-exec chown')" \
  "a second copy of the find/chown drifts from the helper the size rule is proven against"

t_case "a tree the runtime user already owns is not chowned at all"
t_needs "a POSIX Python" t_posix_python
_out="$(_flutter yes 0 "Flutter 3.47.1 • channel stable" "$(id -u)")"
t_assert_eq 0 "$(printf '%s\n' "${_out}" | grep -c '^chown')" \
  "a blanket chown -R would rewrite 716 MB of COPY --chown'd metadata into this layer on every arch"
t_assert_contains "${_out}" "rc=0" "and it still succeeds"


# The chown target (Dockerfile.package) and the user (Dockerfile.torch)
_DF_DIR="${TESTS_DIR}/../.."
_uid_arg() { grep -oP '(?<=^ARG RUNTIME_UID=)\d+' "${_DF_DIR}/$1" | head -1; }

t_case "both Dockerfiles default RUNTIME_UID to the same uid"
t_assert_eq "$(_uid_arg Dockerfile.package)" "$(_uid_arg Dockerfile.torch)" \
  "package chowns /opt/flutter to it, torch creates the user with it"
t_assert_eq "1001" "$(_uid_arg Dockerfile.package)" "and it is the uid the smokes assert"

t_case "Dockerfile.torch pins useradd to that uid and proves it"
_useradd="$(grep -m1 'useradd' "${_DF_DIR}/Dockerfile.torch")"
t_assert_contains "${_useradd}" 'useradd -m -l -u ${RUNTIME_UID}' \
  "without -u the first free uid wins, which is 1001 only by luck"
t_assert_contains "$(grep -A1 'useradd' "${_DF_DIR}/Dockerfile.torch")" 'id -u kataglyphis' \
  "a base image that already owns the uid must fail the build, not ship a mismatch"

t_case "the rustup and cargo COPYs carry --chown, like /opt/flutter's"
for _tree in rustup cargo; do
  _line="$(grep -m1 -e "artifact-source /usr/local/${_tree} " "${_DF_DIR}/Dockerfile.package")"
  t_assert_contains "${_line}" 'COPY --link --chown=${RUNTIME_UID}:${RUNTIME_UID}' \
    "/usr/local/${_tree} root-owned = rustup dies on '\$RUSTUP_HOME/tmp: Permission denied' at uid 1001"
done

# The JDK the Android SDK arrives without
t_case "the runtime image asks for a JDK by name, not best-effort"
_sdp="$(t_fn_src "${SUBJECT}" select_dev_packages)"
t_assert_contains "${_sdp}" 'JDK_PACKAGE:?' \
  "append_available_packages SKIPS what apt lacks; a silently skipped JDK ships an SDK that cannot build"
t_assert_eq "openjdk-21-jdk-headless" \
  "$(grep -oP '(?<=^JDK_PACKAGE=).*' "${TESTS_DIR}/../01-core/versions.env")" \
  "the pin lives in versions.env, next to the android keys"

t_case "CON239: amd64 asks for mingw by name, and no other arch carries it"
# _sdp_run [skip-available]: the argument is apt lacking every optional package, so only by-name ones survive.
_sdp_run() {
  local skip_available="${1-}"
  (
    apt_package_exists() { return 1; }
    append_optional_available_packages() { :; }
    append_available_packages() { [ -z "${skip_available}" ] || return 0; local -n _aap="$1"; shift; _aap+=("$@"); }
    gtk4_dev_packages() { :; }
    dpkg() { printf '%s\n' "${FAKE_ARCH}"; }
    eval "${_sdp}"
    local -a picked=()
    LLVM_RELEASE=23.1.5 JDK_PACKAGE=openjdk-21-jdk-headless select_dev_packages picked 3.15 16
    printf '%s\n' "${picked[@]}"
  )
}
t_assert_contains "$(FAKE_ARCH=amd64 _sdp_run)" "gcc-mingw-w64-x86-64"
for _a in arm64 riscv64; do
  t_assert_eq "0" "$(FAKE_ARCH="${_a}" _sdp_run | grep -c mingw || true)" "${_a} carries no mingw"
  t_assert_eq "0" "$(FAKE_ARCH="${_a}" _sdp_run | grep -c -e '^intel-' || true)" "${_a}: ports' apt-cache shows intel-media-va-driver, apt has no candidate"
done
t_assert_contains "$(FAKE_ARCH=amd64 _sdp_run)" "intel-media-va-driver" "amd64 keeps Intel's GPU user space"

t_case "every arch asks for GNU time by name, so /usr/bin/time -v can report peak RSS"
for _a in amd64 arm64 riscv64; do
  t_assert_eq "1" "$(FAKE_ARCH="${_a}" _sdp_run skip-available | grep -cx time || true)" \
    "${_a}: a best-effort append would ship an image without it, and uid 1001 cannot apt-get it"
  for _p in squashfs-tools libsecret-1-0; do
    t_assert_eq "1" "$(FAKE_ARCH="${_a}" _sdp_run skip-available | grep -cx "${_p}" || true)" "${_a} asks for ${_p} by name (CON214, CON105)"
  done
done

t_case "every arch builds cargo-expand and cxxbridge at their pins through the gated web-lane path"
_rct="$(t_fn_src "${SUBJECT}" install_rust_codegen_tools)"
t_assert_contains "${_rct}" 'cargo-expand:CARGO_EXPAND_VERSION'
t_assert_contains "${_rct}" 'cxxbridge:CXXBRIDGE_CMD_VERSION'
t_assert_contains "${_rct}" 'wlt_install_from_source'
# [VAR=value...]: install_rust_codegen_tools with the web-lane build recorded, not run.
_rct_run() {
  env "$@" bash -c 'eval "$1"; load_raw_pin_if_empty() { :; }
    wlt_install_from_source() { printf "BUILD %s %s %s\n" "$1" "$2" "${WEB_LANE_TOOLS_SOURCE}"; }
    install_rust_codegen_tools; echo "rc=$?"' _ "${_rct}" 2>&1
}
t_assert_eq $'BUILD cargo-expand 1.0.129 native\nBUILD cxxbridge 1.0.205 native\nrc=0' \
  "$(_rct_run CARGO_EXPAND_VERSION=1.0.129 CXXBRIDGE_CMD_VERSION=1.0.205)" "auto becomes native: no upstream binary exists"
t_assert_contains "$(_rct_run CARGO_EXPAND_VERSION=1.0.129 CXXBRIDGE_CMD_VERSION=1.0.205 WEB_LANE_TOOLS_SOURCE=legacy)" \
  "BUILD cxxbridge 1.0.205 legacy" "legacy stays the old build"
_out="$(_rct_run CARGO_EXPAND_VERSION=1.0.129 CXXBRIDGE_CMD_VERSION=)"
t_assert_contains "${_out}" "ERROR: CXXBRIDGE_CMD_VERSION is not pinned" "an unpinned tool stops the stage (mutation)"
t_assert_contains "${_out}" "rc=1"
t_assert_eq 0 "$(grep -c '^BUILD cxxbridge' <<< "${_out}" || true)" "and nothing unpinned is built"

t_case "JAVA_HOME is anchored to a symlink, so a JDK bump does not silently break the ENV"
t_needs "real symlinks (ln -s copies under Git Bash)" t_posix_symlinks
_anchor="$(t_fn_src "${SUBJECT}" anchor_java_home)"
_tmp="$(mktemp -d)"; mkdir -p "${_tmp}/jvm/java-21-openjdk-riscv64/bin" "${_tmp}/bin"
: > "${_tmp}/jvm/java-21-openjdk-riscv64/bin/javac"; chmod +x "${_tmp}/jvm/java-21-openjdk-riscv64/bin/javac"
ln -sfn "${_tmp}/jvm/java-21-openjdk-riscv64/bin/javac" "${_tmp}/bin/javac"
_out="$(PATH="${_tmp}/bin:${PATH}" bash -c '
  mkdir() { command mkdir "$@"; }
  ln() { printf "LN %s\n" "$*"; }
  '"${_anchor}"'
  anchor_java_home' 2>&1)"
t_assert_contains "${_out}" "LN -sfn ${_tmp}/jvm/java-21-openjdk-riscv64 /usr/lib/jvm/default-java" \
  "the anchor is resolved from the installed javac, so the arch-and-version path never reaches the ENV"
t_assert_contains "${_out}" "OK: JAVA_HOME anchor" "and it says what it pointed at"

t_case "a JDK that installed no javac fails the stage instead of shipping a JRE"
_out="$(PATH="${_tmp}/empty:${PATH}" bash -c '
  command() { return 1; }
  '"${_anchor}"'
  anchor_java_home; echo "rc=$?"' 2>&1)"
t_assert_contains "${_out}" "installed no javac" "Gradle needs a compiler, not a runtime"
t_assert_contains "${_out}" "rc=1" "and the stage must stop"
rm -rf "${_tmp}"

# install_web_lane_toolchain; see docs/consumer-image-contract.md#the-web-lane-toolchain

_web="$(t_fn_src "${SUBJECT}" install_web_lane_toolchain)" || exit 1
_web="${_web}
$(t_fn_src "${SUBJECT}" install_web_lane_prebuilt)" || exit 1
_web="${_web}
$(t_fn_src "${SUBJECT}" _web_lane_asset_url)" || exit 1
_web="${_web}
$(t_fn_src "${SUBJECT}" _web_lane_asset_sha)" || exit 1
_web="${_web}
$(t_fn_src "${SUBJECT}" _versions_env_value)" || exit 1
# The from-source leg is the real web-lane-tools.sh, driven through the shared fixtures.
_web="${_web}
source $(printf '%q' "${TESTS_DIR}/../01-core/platform.sh")
source $(printf '%q' "${TESTS_DIR}/web-lane-fixtures.sh")
source $(printf '%q' "${TESTS_DIR}/../06-packaging/web-lane-tools.sh")"

# Clears operator switches and the CI image's *_SHA256 pins, which would turn every from-source case prebuilt.
_web_sandbox() {
  wlt_fx_home "$1"
  # shellcheck disable=SC2034  # read by the eval'd web-lane-tools.sh
  CARGO_HOME="$1" WLT_CACHE_DIR="$1/cache" WLT_ARTIFACT_DIR="$1/artifact" WLT_PROVENANCE="$1/provenance"
  case "${FAKE_MACHINE:-x86_64}" in x86_64) TARGET_ARCH=amd64 ;; aarch64) TARGET_ARCH=arm64 ;; *) TARGET_ARCH=riscv64 ;; esac
  export TARGET_ARCH CARGO_HOME VERSIONS_ENV=/nonexistent
  unset WEB_LANE_TOOLS_SOURCE WEB_LANE_TOOLS_CACHE WEB_LANE_TOOLS_CROSS_ARCHES \
    WASM_PACK_LINUX_X86_64_SHA256 WASM_PACK_LINUX_AARCH64_SHA256 \
    FLUTTER_RUST_BRIDGE_LINUX_X86_64_SHA256 FLUTTER_RUST_BRIDGE_LINUX_AARCH64_SHA256 \
    CARGO_AUDIT_VERSION CARGO_DENY_VERSION CARGO_TARPAULIN_VERSION \
    CARGO_AUDIT_LINUX_X86_64_SHA256 CARGO_AUDIT_LINUX_AARCH64_SHA256 CARGO_DENY_LINUX_X86_64_SHA256 \
    CARGO_DENY_LINUX_AARCH64_SHA256 CARGO_TARPAULIN_LINUX_X86_64_SHA256 CARGO_TARPAULIN_LINUX_AARCH64_SHA256
}

# uname and the verified download are the function's only ways to the network.
_WEB_STUBS='
uname() { printf "%s\n" "${FAKE_MACHINE:-x86_64}"; }
download_verified_file() {
  printf "DL %s %s\n" "$1" "$2"
  [ "${FAKE_DL_RC:-0}" = "0" ] || return "${FAKE_DL_RC}"
  _d="$(mktemp -d)"
  case "$1" in
    *wasm-pack*)   _b=wasm-pack; mkdir -p "${_d}/pkg/inner" ;;
    *cargo-audit*) _b=cargo-audit; mkdir -p "${_d}/pkg/inner" ;;
    *cargo-deny*)  _b=cargo-deny; mkdir -p "${_d}/pkg/inner" ;;
    *tarpaulin*)   _b=cargo-tarpaulin; mkdir -p "${_d}/pkg" ;;
    *cargo-mutants*) _b=cargo-mutants; mkdir -p "${_d}/pkg" ;;
    *)             _b=flutter_rust_bridge_codegen; mkdir -p "${_d}/pkg" ;;
  esac
  _p="$(find "${_d}/pkg" -type d | tail -1)"
  printf "#!/bin/sh\n" > "${_p}/${_b}"
  chmod +x "${_p}/${_b}"
  tar -czf "$3" -C "${_d}/pkg" .
  rm -rf "${_d}"
}
'

# _web_run <rustup rc> <cargo rc>
_web_run() {
  local home
  home="$(mktemp -d)"
  # shellcheck disable=SC2034  # both are read by the eval'd function body
  (
    set -uo pipefail
    eval "${_WEB_STUBS}"
    eval "${_web}"
    _web_sandbox "${home}"
    WASM_PACK_VERSION="0.15.0"
    FLUTTER_RUST_BRIDGE_VERSION="2.13.0"
    FAKE_RUSTUP_RC="$1" FAKE_CARGO_RC="$2" install_web_lane_toolchain
    printf 'EXIT %s\n' "$?"
  ) 2>&1
  rm -rf "${home}"
}

# Prebuilt route; _web_env_run [VAR=VALUE...] overrides the healthy defaults
_web_env_run() {
  local home ve kv
  home="$(mktemp -d)"
  ve="${home}/versions.env"
  cat > "${ve}" <<'VE'
WASM_PACK_LINUX_X86_64_SHA256=aaaa
WASM_PACK_LINUX_AARCH64_SHA256=bbbb
FLUTTER_RUST_BRIDGE_LINUX_X86_64_SHA256=cccc
FLUTTER_RUST_BRIDGE_LINUX_AARCH64_SHA256=dddd
VE
  (
    set -uo pipefail
    eval "${_WEB_STUBS}"
    eval "${_web}"
    _web_sandbox "${home}"
    export VERSIONS_ENV="${ve}"
    export WASM_PACK_VERSION="0.15.0" FLUTTER_RUST_BRIDGE_VERSION="2.13.0"
    for kv in "$@"; do export "${kv?}"; done
    install_web_lane_toolchain
    printf 'EXIT %s\n' "$?"
  ) 2>&1
  rm -rf "${home}"
}

t_case "the DATED nightly pin is installed with what wasm-pack -Z build-std needs"
_out="$(_web_run 0 0)"
t_assert_contains "${_out}" "RUSTUP toolchain install ${RUST_NIGHTLY_TOOLCHAIN} --profile minimal --component rust-src --target wasm32-unknown-unknown" \
  "a floating channel is UPDATED (and dies on EXDEV out of the read-only layer); the dated pin is immutable"
t_assert_contains "${_out}" "OK: ${RUST_NIGHTLY_TOOLCHAIN} installed with rust-src + wasm32-unknown-unknown"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c -e 'install nightly --profile' || true)" \
  "the floating channel must not be installed beside the pin"

t_case "the dated pin is read from the env, not a second literal"
_out="$(RUST_NIGHTLY_TOOLCHAIN=nightly-2099-01-01 _web_run 0 0)"
t_assert_contains "${_out}" "RUSTUP toolchain install nightly-2099-01-01 --profile minimal" \
  "versions.env owns the date; a literal here would drift from it silently"

t_case "both web-lane crates are installed at their pinned versions, --locked"
t_assert_contains "${_out}" "CARGO install --locked wasm-pack --version 0.15.0" \
  "258 crates from source in every consumer run otherwise"
t_assert_contains "${_out}" "CARGO install --locked flutter_rust_bridge_codegen --version 2.13.0" \
  "and 174 more"
t_assert_contains "${_out}" "EXIT 0"

t_case "an unpinned version is skipped loudly, never installed as 'latest'"
_out="$( _web_env_run WASM_PACK_VERSION= VERSIONS_ENV=/nonexistent )"
t_assert_contains "${_out}" "WARN: no version pinned for wasm-pack"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c 'install --locked wasm-pack')" \
  "an unpinned crate must not be installed at whatever the index resolves to today"
t_assert_contains "${_out}" "install --locked flutter_rust_bridge_codegen" \
  "and its sibling must still be installed"

t_case "every arm is non-fatal: a slow consumer beats an image that will not build"
_out="$(_web_run 1 1)"
t_assert_contains "${_out}" "WARN: ${RUST_NIGHTLY_TOOLCHAIN} is unavailable"
t_assert_contains "${_out}" "WARN: cargo install wasm-pack 0.15.0 failed"
t_assert_contains "${_out}" "EXIT 0" "a failed cargo install must not stop the package stage"

t_case "an arch upstream publishes for downloads the binary instead of building it"
_out="$(_web_env_run)"
t_assert_contains "${_out}" "DL https://github.com/rustwasm/wasm-pack/releases/download/v0.15.0/wasm-pack-v0.15.0-x86_64-unknown-linux-musl.tar.gz aaaa" \
  "the URL and the versions.env pin for THIS machine, not a generic one"
t_assert_contains "${_out}" "DL https://github.com/fzyzcjy/flutter_rust_bridge/releases/download/v2.13.0/flutter_rust_bridge_codegen-x86_64-unknown-linux-musl-v2.13.0.tgz cccc"
t_assert_contains "${_out}" "OK: wasm-pack 0.15.0 installed from the upstream x86_64-unknown-linux-musl release binary"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c 'CARGO install')" \
  "768 s and ~1170 s of QEMU on arm64 is what the download replaces"
t_assert_contains "${_out}" "EXIT 0"

t_case "the tarball layout is taken as it arrives, not assumed"
# wasm-pack nests its binary in a versioned dir, frb does not.
t_assert_contains "${_out}" "OK: flutter_rust_bridge_codegen 2.13.0 installed from the upstream"

t_case "aarch64 reads its OWN pin, not the x86_64 one"
t_assert_contains "$( FAKE_MACHINE=aarch64 _web_env_run )" \
  "wasm-pack-v0.15.0-aarch64-unknown-linux-musl.tar.gz bbbb"

t_case "riscv64 has no published asset and says so before building from source"
_out="$( FAKE_MACHINE=riscv64 _web_env_run )"
t_assert_contains "${_out}" "NOTE: no wasm-pack release binary for riscv64; building it from source"
t_assert_contains "${_out}" "CARGO install --locked wasm-pack --version 0.15.0" \
  "the one arch with no prebuilt must keep the route it had"

t_case "WEB_LANE_TOOLS_SOURCE=legacy is the from-source leg this function had before 2026-09-23"
_out="$( FAKE_MACHINE=riscv64 _web_env_run WEB_LANE_TOOLS_SOURCE=legacy )"
t_assert_eq "1" "$(printf '%s\n' "${_out}" | grep -c '^CARGO install --locked wasm-pack --version 0.15.0$')" \
  "cargo's own install into CARGO_HOME: no scratch --root, no --target"
t_assert_contains "${_out}" "OK: wasm-pack 0.15.0 installed"
t_assert_contains "${_out}" "OK: flutter_rust_bridge_codegen 2.13.0 installed"
t_assert_contains "${_out}" "EXIT 0"

t_case "a bad knob stops the stage even on an arch whose prebuilt would have succeeded"
for _kv in WEB_LANE_TOOLS_SOURCE=qemu WEB_LANE_TOOLS_CACHE=yes; do
  _out="$( _web_env_run "${_kv}" )"
  t_assert_contains "${_out}" "ERROR: ${_kv%%=*}='${_kv#*=}'" "a typo'd switch must not pass silently on amd64/arm64"
  t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c '^DL ')" "checked before anything is fetched"
  t_assert_contains "${_out}" "EXIT 1"
done

t_case "a download that fails or mismatches falls back, it does not fail the stage"
_out="$( FAKE_DL_RC=1 _web_env_run )"
t_assert_contains "${_out}" "WARN: wasm-pack 0.15.0 prebuilt did not download/verify; building from source"
t_assert_contains "${_out}" "CARGO install --locked wasm-pack --version 0.15.0"
t_assert_contains "${_out}" "EXIT 0"

t_case "no pinned hash means the from-source build, never an unverified download"
_out="$( _web_env_run VERSIONS_ENV=/nonexistent )"
t_assert_contains "${_out}" "WARN: no SHA256 pinned for wasm-pack/x86_64-unknown-linux-musl"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c '^DL ')" "nothing may be fetched without a pin"
t_assert_contains "${_out}" "CARGO install --locked wasm-pack"

# install_cargo_qa_tools (CON65); see docs/consumer-image-contract.md#the-cargo-qa-tools
_qa="$(t_fn_src "${SUBJECT}" install_cargo_qa_tools)" || exit 1

# _qa_run [VAR=VALUE...]: the healthy pins in a versions.env, then the overrides; prints the run and what landed.
_qa_run() {
  local home ve kv
  home="$(mktemp -d)"
  ve="${home}/versions.env"
  cat > "${ve}" <<'VE'
CARGO_AUDIT_VERSION=0.22.2
CARGO_DENY_VERSION=0.20.2
CARGO_TARPAULIN_VERSION=0.37.2
CARGO_AUDIT_LINUX_X86_64_SHA256=a1
CARGO_AUDIT_LINUX_AARCH64_SHA256=a2
CARGO_DENY_LINUX_X86_64_SHA256=d1
CARGO_DENY_LINUX_AARCH64_SHA256=d2
CARGO_TARPAULIN_LINUX_X86_64_SHA256=t1
CARGO_TARPAULIN_LINUX_AARCH64_SHA256=t2
CARGO_MUTANTS_VERSION=27.1.0
CARGO_MUTANTS_LINUX_X86_64_SHA256=m1
VE
  (
    set -uo pipefail
    eval "${_WEB_STUBS}"
    eval "${_web}"
    eval "${_qa}"
    _web_sandbox "${home}"
    export VERSIONS_ENV="${ve}"
    for kv in "$@"; do export "${kv?}"; done
    install_cargo_qa_tools
    printf 'EXIT %s\n' "$?"
    for kv in cargo-audit cargo-deny cargo-tarpaulin cargo-mutants; do [ -x "${CARGO_HOME}/bin/${kv}" ] && printf 'LANDED %s\n' "${kv}"; done
  ) 2>&1
  rm -rf "${home}"
}

t_case "CON65: x86_64 installs all three from their pinned release binaries"
_out="$(_qa_run)"
t_assert_contains "${_out}" "DL https://github.com/rustsec/rustsec/releases/download/cargo-audit%2Fv0.22.2/cargo-audit-x86_64-unknown-linux-musl-v0.22.2.tgz a1"
t_assert_contains "${_out}" "DL https://github.com/EmbarkStudios/cargo-deny/releases/download/0.20.2/cargo-deny-0.20.2-x86_64-unknown-linux-musl.tar.gz d1"
t_assert_contains "${_out}" "DL https://github.com/xd009642/tarpaulin/releases/download/0.37.2/cargo-tarpaulin-x86_64-unknown-linux-musl.tar.gz t1"
for _b in cargo-audit cargo-deny cargo-tarpaulin; do t_assert_contains "${_out}" "LANDED ${_b}"; done
t_assert_contains "${_out}" "EXIT 0"

t_case "CON238: x86_64 adds cargo-mutants from its pinned glibc release binary"
t_assert_contains "${_out}" "DL https://github.com/sourcefrog/cargo-mutants/releases/download/v27.1.0/cargo-mutants-x86_64-unknown-linux-gnu.tar.gz m1"
t_assert_contains "${_out}" "LANDED cargo-mutants"

t_case "CON65: aarch64 reads its own pins, and cargo-audit's aarch64 build is the glibc one"
_out="$( FAKE_MACHINE=aarch64 _qa_run )"
t_assert_contains "${_out}" "cargo-audit-aarch64-unknown-linux-gnu-v0.22.2.tgz a2" "upstream publishes no aarch64 musl cargo-audit"
t_assert_contains "${_out}" "cargo-deny-0.20.2-aarch64-unknown-linux-musl.tar.gz d2"
t_assert_contains "${_out}" "cargo-tarpaulin-aarch64-unknown-linux-musl.tar.gz t2"
t_assert_contains "${_out}" "EXIT 0"
t_assert_contains "${_out}" "NOTE: no upstream cargo-mutants binary for aarch64; not shipping it"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c 'LANDED cargo-mutants' || true)" "aarch64 ships no cargo-mutants"

t_case "CON65: riscv64 has no upstream binary and ships none, without a QEMU source build"
_out="$( FAKE_MACHINE=riscv64 _qa_run )"
t_assert_contains "${_out}" "NOTE: no upstream cargo-audit/cargo-deny/cargo-tarpaulin binary for riscv64"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c -e '^DL ' -e 'CARGO install' || true)" "nothing fetched or built"
t_assert_contains "${_out}" "EXIT 0"

t_case "CON65: a missing pin, a missing hash or a failed download stops the stage (mutation)"
_out="$( _qa_run VERSIONS_ENV=/nonexistent )"
t_assert_contains "${_out}" "ERROR: no cargo-audit version in versions.env"
t_assert_contains "${_out}" "EXIT 1"
_out="$( _qa_run VERSIONS_ENV=/nonexistent CARGO_AUDIT_VERSION=0.22.2 )"
t_assert_contains "${_out}" "ERROR: cargo-audit 0.22.2 did not install from its pinned release binary"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c '^DL ' || true)" "nothing may be fetched without a pin"
t_assert_contains "${_out}" "EXIT 1"
_out="$( FAKE_DL_RC=1 _qa_run )"
t_assert_contains "${_out}" "ERROR: cargo-audit 0.22.2 did not install from its pinned release binary"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c 'CARGO install' || true)" "no source fallback"
t_assert_contains "${_out}" "EXIT 1"

# install_free_threaded_python (CON66); see docs/consumer-image-contract.md#the-free-threaded-python
_ftp="$(t_fn_src "${SUBJECT}" install_free_threaded_python)" || exit 1

# _ftp_run <what the interpreter reports, or "absent"> [VAR=VALUE...]: the COPY'd tree is a stub under a temp root, uv and ln are stubs; prints the run.
_ftp_run() {
  local home kv report="$1"; shift
  home="$(mktemp -d)"
  (
    set -uo pipefail
    eval "${_web}"
    eval "${_ftp}"
    export VERSIONS_ENV="${home}/versions.env"
    printf 'PYTHON_VERSION=3.14.7\n' > "${VERSIONS_ENV}"
    unset PYTHON_VERSION
    for kv in "$@"; do export "${kv?}"; done
    if [ "${report}" != absent ]; then
      mkdir -p "${home}/ft/bin"
      # The stub records what it was asked to import, so the case can tell the stdlib is checked.
      printf '#!/bin/sh\nprintf "%%s\\n" "$2" > "%s/asked"\necho "%s"\n' "${home}" "${report}" > "${home}/ft/bin/python3.14t"
      chmod +x "${home}/ft/bin/python3.14t"
    fi
    uv() { printf 'UV %s\n' "$*"; }
    ln() { printf 'LN %s\n' "$*"; }
    install_free_threaded_python "${home}/ft"
    printf 'EXIT %s\n' "$?"
    printf 'ASKED %s\n' "$(cat "${home}/asked" 2>/dev/null)"
  ) 2>&1
  rm -rf "${home}"
}

t_case "CON66: the toolchain's free-threaded build, COPY'd in, is on PATH as python3.14t and nothing is downloaded"
_out="$(_ftp_run '3.14.7 False')"
t_assert_contains "${_out}" "/ft/bin/python3.14t /usr/local/bin/python3.14t" "the link the 3.14t legs find on PATH"
t_assert_contains "${_out}" "OK: free-threaded CPython 3.14.7"
t_assert_contains "${_out}" "EXIT 0"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c '^UV ' || true)" "uv installs no interpreter any more"
t_assert_contains "${_out}" "import ssl, sqlite3, ctypes, zlib, lzma, bz2, sys" "the stdlib the smoke imports is checked at build time"

t_case "CON66: a missing tree, a GIL build, another patch or no pin stops the stage (mutation)"
_out="$(_ftp_run absent)"
t_assert_contains "${_out}" "/ft/bin/python3.14t: the artifact's toolchain stage did not build the free-threaded CPython"
t_assert_contains "${_out}" "EXIT 1"
t_assert_eq "0" "$(printf '%s\n' "${_out}" | grep -c -e '^UV ' -e '^LN ' || true)" "no download and no dangling link in its place"
t_assert_contains "$(_ftp_run '3.14.7 True')" "ERROR: python3.14t reports '3.14.7 True', expected '3.14.7 False'"
t_assert_contains "$(_ftp_run '3.14.4 False')" "EXIT 1"
t_assert_contains "$(_ftp_run "ModuleNotFoundError: No module named '_ctypes'")" \
  "ERROR: python3.14t reports 'ModuleNotFoundError: No module named '_ctypes'', expected '3.14.7 False'"
t_assert_contains "$(_ftp_run '3.14.7 False' VERSIONS_ENV=/nonexistent)" "ERROR: no PYTHON_VERSION in versions.env"

t_case "no rustup or cargo under CARGO_HOME skips the whole step"
_out="$( bash -c '
  set -uo pipefail
  '"${_web}"'
  CARGO_HOME="$(mktemp -d)"
  install_web_lane_toolchain
  echo "EXIT $?"' 2>&1)"
t_assert_contains "${_out}" "WARN: no rustup/cargo under"
t_assert_contains "${_out}" "EXIT 0"

# rustup_required; see docs/linux-cross-failures.md#rustup-component-add-aborts-under-qemu-user
_RR="${TESTS_DIR}/../02-toolchain/install-rust.sh"
_rr_src="$(t_fn_src "${_RR}" rustup_required)" || exit 1
# _rr <failures before success>: prints "rc=<n> calls=<n>" with the retry sleep stubbed out.
_rr() {
  local tmp; tmp="$(t_mktemp -d)"; : > "${tmp}/calls"
  bash -c 'eval "$1"; sleep() { :; }; fake() { echo x >> "$3"; [ "$(wc -l < "$3")" -gt "$2" ]; }; rustup_required fake _ "$2" "$3" 2>/dev/null; echo "rc=$? calls=$(wc -l < "$3")"' _ "${_rr_src}" "$1" "${tmp}/calls"
}
t_case "a required rustup add that aborts once (the 2026-11-06 qemu SIGABRT) is retried and succeeds"
t_assert_eq "rc=0 calls=2" "$(_rr 1)" "second attempt succeeds"
t_case "a required rustup add that keeps failing fails the installer after three attempts"
t_assert_eq "rc=1 calls=3" "$(_rr 9)" "three attempts, then the failure propagates"
t_assert_eq "4" "$(grep -c '^rustup_required rustup ' "${_RR}")" "the four required adds go through the retry, the optional ones through try_rustup"

# CON239: the GNU target is one more required add, under the amd64 host gate; the gate's own lines run here with rustup_required stubbed.
t_case "CON239: the windows-gnu Rust target is added on amd64 only, through the retry"
_win_gate="$(sed -n '/^# Required on amd64 (CON239)/,/^fi$/p' "${_RR}")"
# _win <host rust target>: the rustup_required calls the gate makes, one per line.
_win() { bash -c 'rustup_required() { printf "%s\n" "$*"; }; host_rust_target="$1"; eval "$2"' _ "$1" "${_win_gate}"; }
t_assert_contains "$(_win x86_64-unknown-linux-gnu)" "rustup target add x86_64-pc-windows-gnu" "amd64 adds the GNU target through rustup_required"
t_assert_eq "" "$(_win aarch64-unknown-linux-gnu)" "arm64 adds no windows target"
t_assert_eq "" "$(_win riscv64gc-unknown-linux-gnu)" "riscv64 adds no windows target"

# append_cross_gcc_packages; CON329: :latest's cross GCCs ran the x86 `as` because their binutils were absent.
_acg_src="$(t_fn_src "${SUBJECT}" append_cross_gcc_packages)" || exit 1
_plat_src="$(t_fn_src "${TESTS_DIR}/../01-core/platform.sh" arch_from_target_triple)" || exit 1
# _acg <dpkg arch> <shipped gcc names...>: the packages it appends, one per line.
_acg() {
  local own="$1" prefix n; shift
  prefix="$(t_mktemp -d)"; mkdir -p "${prefix}/bin"
  for n in "$@"; do t_write_exec_stub "${prefix}/bin/${n}"; done
  bash -c 'eval "$1"; eval "$2"; IMG_ARCH="$3"; dpkg() { printf "%s\n" "${IMG_ARCH}"; }; out=(kept); append_cross_gcc_packages out "$4"; printf "%s\n" "${out[@]}"' \
    _ "${_acg_src}" "${_plat_src}" "${own}" "${prefix}" 2>&1
}
t_case "CON329: an amd64 image's riscv64 and aarch64 cross GCCs get their binutils and target libc by name"
_out="$(_acg amd64 gcc x86_64-linux-gnu-gcc aarch64-linux-gnu-gcc riscv64-linux-gnu-gcc)"
t_assert_eq "kept
binutils-aarch64-linux-gnu
libc6-dev-arm64-cross
linux-libc-dev-arm64-cross
binutils-riscv64-linux-gnu
libc6-dev-riscv64-cross
linux-libc-dev-riscv64-cross" "${_out}" "the caller's list is kept and only the foreign triplets add packages"
t_case "CON329: a native-only prefix (arm64's swapped GCC) or none at all adds nothing"
t_assert_eq "kept" "$(_acg arm64 gcc aarch64-linux-gnu-gcc)"
t_assert_eq "kept" "$(_acg amd64)"
t_assert_contains "$(t_fn_src "${SUBJECT}" select_dev_packages)" 'append_cross_gcc_packages _sdp_out "${GCC_PREFIX' \
  "the strict apt set must carry the cross packages"

t_summary
