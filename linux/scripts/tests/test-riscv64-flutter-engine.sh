#!/usr/bin/env bash
# Unit checks for the riscv64 Flutter engine functions and the static smoke; no network, no engine build, no riscv64 execution (CON70).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
FLUTTER_DIR="${TESTS_DIR}/../05-frameworks/flutter"
LIB="${FLUTTER_DIR}/riscv64-engine-lib.sh"
SMOKE="${FLUTTER_DIR}/smoke-riscv64-flutter.sh"
GOOD="d2ed487e5b1552fb14459160f83229151411779a"
DEPOT_PIN="580b4ff3f5cd0dcaa2eacda28cefe0f45320e8f7"
STORE_FILES="linux-riscv64/artifacts.zip linux-riscv64/font-subset.zip linux-riscv64/impeller_sdk.zip
linux-riscv64/linux-riscv64-embedder.zip linux-riscv64-debug/linux-riscv64-flutter-gtk.zip
linux-riscv64-profile/linux-riscv64-flutter-gtk.zip linux-riscv64-release/linux-riscv64-flutter-gtk.zip
dart-sdk-linux-riscv64.zip flutter-web-sdk.zip common/flutter_patched_sdk.zip common/flutter_patched_sdk_product.zip"

# Each call runs in its own bash, so a die exits that process and the library's options never reach this suite.
re_lib() { bash -c 'source "$1"; shift; "$@"' _ "${LIB}" "$@"; }

# <path> <e_machine>: a zip holding bin/dart with a 64-bit little-endian ELF header for that machine.
dart_zip() {
  mkdir -p "$(dirname "$1")"
  python3 - "$1" "$2" <<'PY'
import struct
import sys
import zipfile

elf = b"\x7fELF" + bytes([2, 1, 1]) + bytes(9) + struct.pack("<HH", 2, int(sys.argv[2])) + bytes(44)
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("dart-sdk/bin/dart", elf)
PY
}

# <root>: a fake engine build tree with one file per archive the flutter tool requests, each holding its own path.
fake_out_tree() {
  local root="$1" rel
  for rel in linux_debug_riscv64/zip_archives/linux-riscv64/artifacts.zip \
    linux_debug_riscv64/zip_archives/linux-riscv64/font-subset.zip \
    linux_debug_riscv64/zip_archives/linux-riscv64/impeller_sdk.zip \
    linux_debug_riscv64/zip_archives/linux-riscv64/linux-riscv64-embedder.zip \
    linux_debug_riscv64/zip_archives/linux-riscv64-debug/linux-riscv64-flutter-gtk.zip \
    linux_debug_riscv64/zip_archives/dart-sdk-linux-riscv64.zip \
    linux_debug_riscv64/zip_archives/flutter_patched_sdk.zip \
    linux_debug_riscv64/zip_archives/flutter-web-sdk.zip \
    linux_profile_riscv64/zip_archives/linux-riscv64-profile/linux-riscv64-flutter-gtk.zip \
    linux_release_riscv64/zip_archives/linux-riscv64-release/linux-riscv64-flutter-gtk.zip \
    linux_release_riscv64/zip_archives/flutter_patched_sdk_product/flutter_patched_sdk_product.zip; do
    mkdir -p "${root}/engine/src/out/ci/$(dirname "${rel}")"
    printf '%s\n' "${rel}" > "${root}/engine/src/out/ci/${rel}"
  done
}

# <dir> <e_machine> [corrupt]: a complete SDK, store and profile file that the static smoke should accept.
smoke_fixture() {
  local dir="$1" machine="$2" name commit
  mkdir -p "${dir}/sdk/bin" "${dir}/store"
  printf '#!/bin/sh\n' > "${dir}/sdk/bin/flutter"
  chmod +x "${dir}/sdk/bin/flutter"
  git -C "${dir}/sdk" init -q
  git -C "${dir}/sdk" add bin/flutter
  git -C "${dir}/sdk" -c user.name=fixture -c user.email=fixture@example.invalid commit -q -m fixture
  commit="$(git -C "${dir}/sdk" rev-parse HEAD)"
  for name in ${STORE_FILES}; do
    if [ "${name}" = dart-sdk-linux-riscv64.zip ]; then
      dart_zip "${dir}/store/${name}" "${machine}"
    else
      t_zip "${dir}/store/${name}" placeholder
    fi
  done
  if [ "${3:-}" = corrupt ]; then
    printf 'not a zip' > "${dir}/store/linux-riscv64/artifacts.zip"
  fi
  printf 'export FLUTTER_PREBUILT_ENGINE_VERSION=%s\n' "${commit}" > "${dir}/flutter-engine.sh"
  printf '%s\n' "${commit}"
}

t_case "re_valid_commit accepts only a full lowercase hash"
t_assert_ok re_lib re_valid_commit "${GOOD}"
t_assert_fails re_lib re_valid_commit "d2ed487e"
t_assert_fails re_lib re_valid_commit "D2ED487E5B1552FB14459160F83229151411779A"
t_assert_fails re_lib re_valid_commit "main"
t_assert_fails re_lib re_valid_commit ""

t_case "re_depot_tools_pin reads the one depot_tools commit the DEPS file pins"
deps_dir="$(t_mktemp -d)"
cat > "${deps_dir}/DEPS" <<EOF
  'engine/src/flutter/third_party/depot_tools':
    Var('chromium_git') + '/chromium/tools/depot_tools.git' + '@' + '${DEPOT_PIN}',
EOF
t_assert_eq "${DEPOT_PIN}" "$(re_lib re_depot_tools_pin "${deps_dir}/DEPS")" "depot_tools pin"
cat > "${deps_dir}/two.DEPS" <<EOF
  'engine/src/flutter/third_party/depot_tools':
    Var('chromium_git') + '/chromium/tools/depot_tools.git' + '@' + '${DEPOT_PIN}',
  'engine/src/flutter/third_party/depot_tools':
    Var('chromium_git') + '/chromium/tools/depot_tools.git' + '@' + '${GOOD}',
EOF
t_assert_fails re_lib re_depot_tools_pin "${deps_dir}/two.DEPS"
printf 'deps = {}\n' > "${deps_dir}/none.DEPS"
t_assert_fails re_lib re_depot_tools_pin "${deps_dir}/none.DEPS"
t_assert_fails re_lib re_depot_tools_pin "${deps_dir}/missing.DEPS"

t_case "re_gn_args gives each build the upstream flags and never --rbe"
debug_args="$(re_lib re_gn_args linux_debug_riscv64 debug --no-lto)"
t_assert_contains "${debug_args}" "ci/linux_debug_riscv64" "debug target dir"
t_assert_contains "${debug_args}" "--linux-cpu=riscv64" "riscv64 cpu"
t_assert_contains "${debug_args}" "--no-prebuilt-dart-sdk" "Dart SDK built from source"
t_assert_contains "${debug_args}" "--no-lto" "debug has no LTO"
t_assert_contains "${debug_args}" "--full-dart-sdk" "debug step makes the web SDK archive"
t_assert_eq "no" "$(case "${debug_args}" in *--rbe*) echo yes ;; *) echo no ;; esac)" "no RBE in debug"
release_args="$(re_lib re_gn_args linux_release_riscv64 release --thin-lto)"
t_assert_contains "${release_args}" "--thin-lto" "release uses thin LTO"
t_assert_eq "no" "$(case "${release_args}" in *--full-dart-sdk*) echo yes ;; *) echo no ;; esac)" "release skips the full SDK"
t_assert_eq "no" "$(case "${release_args}" in *--rbe*) echo yes ;; *) echo no ;; esac)" "no RBE in release"
t_assert_fails re_lib re_gn_args linux_debug_riscv64 debug --rbe

t_case "re_checkout lands on the commit when a cached checkout carries a hooksPath"
hook_src="$(t_mktemp -d)/src"
hook_root="$(t_mktemp -d)/flutter"
hook_dir="$(t_mktemp -d)"
git init -q "${hook_src}"
git -C "${hook_src}" -c core.hooksPath=/dev/null -c user.name=test -c user.email=test@example.invalid commit -q --allow-empty -m base
git -C "${hook_src}" config uploadpack.allowAnySHA1InWant true
hook_commit="$(git -C "${hook_src}" rev-parse HEAD)"
printf '#!/usr/bin/env vpython3-not-installed\n' > "${hook_dir}/post-checkout"
chmod +x "${hook_dir}/post-checkout"
git init -q "${hook_root}"
git -C "${hook_root}" config core.hooksPath "${hook_dir}"
# Entry points run set -e, so a failing checkout must abort here too.
checkout_with_upstream() { bash -c 'set -euo pipefail; source "$1"; RE_UPSTREAM="$2"; re_checkout "$3" "$4"' _ "${LIB}" "file://$1" "$2" "$3"; }
t_assert_ok checkout_with_upstream "${hook_src}" "${hook_commit}" "${hook_root}"
t_assert_eq "${hook_commit}" "$(git -C "${hook_root}" rev-parse HEAD)" "checkout is the commit"

t_case "re_ninja_targets lists the upstream targets for each config and refuses an unknown one"
t_assert_eq "flutter/build/archives:artifacts flutter/build/archives:dart_sdk_archive flutter/tools/font_subset flutter/shell/platform/linux:flutter_gtk flutter/impeller/toolkit/interop:sdk flutter/build/archives:embedder flutter/build/archives:flutter_patched_sdk flutter/web_sdk:flutter_web_sdk_archive" \
  "$(re_lib re_ninja_targets linux_debug_riscv64 | tr '\n' ' ' | sed 's/ $//')" "debug targets"
t_assert_eq "flutter/shell/platform/linux:flutter_gtk" "$(re_lib re_ninja_targets linux_profile_riscv64 | tr '\n' ' ' | sed 's/ $//')" "profile targets"
t_assert_eq "flutter/shell/platform/linux:flutter_gtk flutter/build/archives:flutter_patched_sdk" \
  "$(re_lib re_ninja_targets linux_release_riscv64 | tr '\n' ' ' | sed 's/ $//')" "release targets"
t_assert_fails re_lib re_ninja_targets linux_everything_riscv64

t_case "re_gclient_spec turns off the Android, JDK and RBE downloads the local build cannot use"
gclient_dir="$(t_mktemp -d)"
re_lib re_gclient_spec "${gclient_dir}"
t_assert_grep "${gclient_dir}/.gclient" '"download_android_deps": False'
t_assert_grep "${gclient_dir}/.gclient" '"download_jdk": False'
t_assert_grep "${gclient_dir}/.gclient" '"use_rbe": False'
t_assert_no_grep "${gclient_dir}/.gclient" 'True'

t_case "re_publish copies each archive to the path the flutter tool requests it from"
out_root="$(t_mktemp -d)"
fake_out_tree "${out_root}"
store="$(t_mktemp -d)/store"
t_assert_ok re_lib re_publish "${out_root}" "${store}"
published=0
for name in ${STORE_FILES}; do
  if [ -f "${store}/${name}" ]; then published=$((published + 1)); fi
done
t_assert_eq "11" "${published}" "archives published"
t_assert_eq "linux_debug_riscv64/zip_archives/flutter_patched_sdk.zip" "$(cat "${store}/common/flutter_patched_sdk.zip")" "debug patched SDK under common/"
t_assert_eq "linux_release_riscv64/zip_archives/flutter_patched_sdk_product/flutter_patched_sdk_product.zip" \
  "$(cat "${store}/common/flutter_patched_sdk_product.zip")" "release patched SDK is the product one"

t_case "re_publish fails loudly on a missing archive and on an ambiguous one"
missing_root="$(t_mktemp -d)"
fake_out_tree "${missing_root}"
rm -f "${missing_root}/engine/src/out/ci/linux_debug_riscv64/zip_archives/dart-sdk-linux-riscv64.zip"
t_assert_fails re_lib re_publish "${missing_root}" "$(t_mktemp -d)/store"
dup_root="$(t_mktemp -d)"
fake_out_tree "${dup_root}"
mkdir -p "${dup_root}/engine/src/out/ci/linux_debug_riscv64/zip_archives/copy"
printf 'second\n' > "${dup_root}/engine/src/out/ci/linux_debug_riscv64/zip_archives/copy/flutter_patched_sdk.zip"
t_assert_fails re_lib re_publish "${dup_root}" "$(t_mktemp -d)/store"

t_case "re_install puts the SDK in place with its .git and no engine tree, and writes the profile lines"
sdk_root="$(t_mktemp -d)"
mkdir -p "${sdk_root}/bin" "${sdk_root}/.git" "${sdk_root}/engine/src" "${sdk_root}/third_party/ninja"
printf '#!/bin/sh\n' > "${sdk_root}/bin/flutter"
chmod +x "${sdk_root}/bin/flutter"
printf 'ref\n' > "${sdk_root}/.git/HEAD"
printf 'x\n' > "${sdk_root}/engine/src/file"
printf 'solutions = []\n' > "${sdk_root}/.gclient"
dest="$(t_mktemp -d)/opt-flutter"
profile_dir="$(t_mktemp -d)"
t_assert_ok re_lib re_install "${sdk_root}" "${dest}" "${profile_dir}" "${GOOD}"
t_assert_ok test -x "${dest}/bin/flutter"
t_assert_ok test -f "${dest}/.git/HEAD"
t_assert_fails test -e "${dest}/engine"
t_assert_fails test -e "${dest}/.gclient"
t_assert_grep "${profile_dir}/flutter-engine.sh" "^export FLUTTER_PREBUILT_ENGINE_VERSION=${GOOD}\$"
t_assert_grep "${profile_dir}/flutter.sh" "^export FLUTTER_ROOT=/opt/flutter\$"
t_assert_grep "${profile_dir}/flutter.sh" '^export PATH="/opt/flutter/bin:\$\{PATH\}"$'
t_assert_fails re_lib re_install "${sdk_root}" "" "${profile_dir}" "${GOOD}"
# rm, tar and mkdir are stubbed: if the guard for "/" were gone, the real calls would delete and write under /.
dangerous_log="$(t_mktemp)"
t_assert_fails env DANGER_LOG="${dangerous_log}" bash -s "${LIB}" "${sdk_root}" "/" "${profile_dir}" "${GOOD}" <<'SH'
source "$1"; shift
  rm() { printf "rm %s\n" "$*" >> "$DANGER_LOG"; }; tar() { printf "tar %s\n" "$*" >> "$DANGER_LOG"; return 0; }
  mkdir() { printf "mkdir %s\n" "$*" >> "$DANGER_LOG"; return 0; }
re_install "$@"
SH
t_assert_eq "" "$(cat "${dangerous_log}")" "no rm, tar or mkdir for /"
t_assert_fails re_lib re_install "$(t_mktemp -d)" "$(t_mktemp -d)/opt-flutter" "${profile_dir}" "${GOOD}"

t_case "the static smoke passes a riscv64 SDK and store and fails a wrong machine, a wrong pin and a corrupt archive"
good_dir="$(t_mktemp -d)"
good_commit="$(smoke_fixture "${good_dir}" 243)"
smoke_args=(--commit "${good_commit}" --sdk "${good_dir}/sdk" --store "${good_dir}/store" --profile-file "${good_dir}/flutter-engine.sh")
t_assert_rc 0 bash "${SMOKE}" "${smoke_args[@]}"
t_assert_contains "$(bash "${SMOKE}" "${smoke_args[@]}" 2>&1)" "riscv64 Flutter static smoke: 15 of 15 checks passed" "all checks"

# <machine> <corrupt-or-empty> <needle> <label>: a smoke fixture the check must refuse, with the needle in its output.
smoke_refuses() {
  local dir commit out rc=0
  dir="$(t_mktemp -d)"
  commit="$(smoke_fixture "${dir}" "$1" ${2:+"$2"})"
  out="$(bash "${SMOKE}" --commit "${commit}" --sdk "${dir}/sdk" --store "${dir}/store" \
    --profile-file "${dir}/flutter-engine.sh" 2>&1)" || rc=$?
  t_assert_contains "${out}" "$3" "$4"
  t_assert_eq 1 "${rc}" "$4 exits 1"
}
smoke_refuses 62 "" "FAIL dart in the Dart SDK is riscv64" "x86-64 dart is refused"

pin_args=("${smoke_args[@]}")
pin_args[1]="${GOOD}"
t_assert_contains "$(bash "${SMOKE}" "${pin_args[@]}" 2>&1)" "FAIL SDK checkout is the pinned commit" "a different pin is refused"

smoke_refuses 243 corrupt "FAIL store has a valid linux-riscv64/artifacts.zip" "a corrupt archive is refused"

DF="${TESTS_DIR}/../../Dockerfile.flutter"
t_case "the riscv64 stage hands /opt/flutter to the runtime uid in its own RUN"
t_assert_grep "${DF}" '^ARG RUNTIME_UID=1001$'
t_assert_grep "${DF}" 'chown -R .*RUNTIME_UID.* /opt/flutter'
t_assert_grep "${DF}" 'mkdir -p /opt/flutter/packages/flutter_tools/.dart_tool'

BUILDER="${FLUTTER_DIR}/build-riscv64-engine.sh"
t_case "the riscv64 engine RUN binds each core file it sources, both compiler caches, and the builder asks the resolver"
t_assert_eq 0 "$(grep -c -F -e 'source=linux/scripts/01-core,target=/opt/scripts/core,ro' "${DF}")" "no whole-directory core bind"
for core_file in common.sh compiler-cache-utils.sh compiler-cache.sh cross-active-fallback.sh load-versions-env.sh platform.sh sccache-launcher.sh sccache-server-address.sh sccache-s3-level.sh versions.env; do
  t_assert_eq 1 "$(grep -c -F -e "source=linux/scripts/01-core/${core_file},target=/opt/scripts/core/${core_file},ro" "${DF}")" "${core_file} is bound on its own"
done
t_assert_grep "${DF}" 'target=/var/cache/sccache,id=sccache-'
t_assert_grep "${DF}" 'id=sccache_s3,required=false'
t_assert_grep "${DF}" 'sccache-s3-level.sh drain'
t_assert_eq 1 "$(grep -c -F -e 'if re_compile_cache "${root}"; then cached=1; fi' "${BUILDER}")" "the builder asks the resolver once"
t_assert_eq 1 "$(grep -c -F -e 'linux_debug_riscv64 debug --no-lto "${jobs}" "${cached}"' "${BUILDER}")" "the debug build passes the cache flag"

CORE_SRC="${TESTS_DIR}/../01-core"
t_case "the flutter core closure loads under nounset from its bound files alone"
closure_dir="$(t_mktemp -d)/core"
mkdir -p "${closure_dir}"
for core_file in common.sh compiler-cache-utils.sh compiler-cache.sh cross-active-fallback.sh load-versions-env.sh platform.sh sccache-launcher.sh sccache-server-address.sh sccache-s3-level.sh versions.env; do
  cp "${CORE_SRC}/${core_file}" "${closure_dir}/${core_file}"
done
t_assert_ok bash -c 'set -euo pipefail; . "$1/common.sh"; . "$1/compiler-cache.sh"; declare -F compiler_cache_launcher >/dev/null' _ "${closure_dir}"

gn_fixture() {
  local f
  f="$(t_mktemp -d)/BUILD.gn"
  printf '%s\n' '  if (use_ccache) {' '    compiler_prefix = "ccache "' '  }' > "${f}"
  printf '%s' "${f}"
}
t_case "the compile prefix takes the launcher once and refuses drifted or unsafe input"
gn_file="$(gn_fixture)"
t_assert_ok re_lib re_point_compile_prefix "${gn_file}" /opt/scripts/core/sccache-launcher.sh
t_assert_contains "$(cat "${gn_file}")" 'compiler_prefix = "/opt/scripts/core/sccache-launcher.sh "' "the launcher replaces ccache"
gn_file="$(gn_fixture)"
t_assert_fails re_lib re_point_compile_prefix "${gn_file}" "/opt/x y"
t_assert_contains "$(cat "${gn_file}")" 'compiler_prefix = "ccache "' "a launcher with a space leaves the file alone"
t_assert_fails re_lib re_point_compile_prefix "${gn_file}" ccache
t_assert_contains "$(cat "${gn_file}")" 'compiler_prefix = "ccache "' "a relative launcher name leaves the file alone"
drift_file="$(t_mktemp -d)/BUILD.gn"
printf '%s\n' '  link_prefix = ""' > "${drift_file}"
t_assert_fails re_lib re_point_compile_prefix "${drift_file}" /opt/scripts/core/sccache-launcher.sh
twice_file="$(t_mktemp -d)/BUILD.gn"
printf '%s\n' '  compiler_prefix = "ccache "' '  compiler_prefix = "ccache "' > "${twice_file}"
t_assert_fails re_lib re_point_compile_prefix "${twice_file}" /opt/scripts/core/sccache-launcher.sh

cache_root() {
  local r
  r="$(t_mktemp -d)"
  mkdir -p "${r}/engine/src/build/toolchain/linux"
  printf '%s\n' '  compiler_prefix = "ccache "' > "${r}/engine/src/build/toolchain/linux/BUILD.gn"
  printf '%s' "${r}"
}
resolver_stub='compiler_cache_launcher_env() { :; }; compiler_cache_launcher() { printf "%s" "${STUB_LAUNCHER}"; }'
t_case "the engine build takes its compile cache from the resolver; anything but sccache stops it"
root="$(cache_root)"
t_assert_rc 0 env STUB_LAUNCHER=/opt/scripts/core/sccache-launcher.sh bash -c "source \"${LIB}\"; ${resolver_stub}; re_compile_cache \"${root}\""
t_assert_contains "$(cat "${root}/engine/src/build/toolchain/linux/BUILD.gn")" 'compiler_prefix = "/opt/scripts/core/sccache-launcher.sh "' "the resolver's launcher is patched in"
root="$(cache_root)"
t_assert_rc 1 env STUB_LAUNCHER= bash -c "source \"${LIB}\"; ${resolver_stub}; re_compile_cache \"${root}\""
t_assert_contains "$(cat "${root}/engine/src/build/toolchain/linux/BUILD.gn")" 'compiler_prefix = "ccache "' "no launcher leaves the file untouched"
root="$(cache_root)"
t_assert_fails env STUB_LAUNCHER=ccache bash -c "source \"${LIB}\"; ${resolver_stub}; re_compile_cache \"${root}\""
t_assert_contains "$(cat "${root}/engine/src/build/toolchain/linux/BUILD.gn")" 'compiler_prefix = "ccache "' "a ccache answer is refused, never patched in"
root="$(cache_root)"
t_assert_fails bash -c "source \"${LIB}\"; compiler_cache_launcher_env() { :; }; compiler_cache_launcher() { return 1; }; re_compile_cache \"${root}\""
t_assert_contains "$(cat "${root}/engine/src/build/toolchain/linux/BUILD.gn")" 'compiler_prefix = "ccache "' "a dead sccache stops the engine build before it patches anything"

build_args() {
  bash -c 'source "$1"; re_run_logged() { printf "%s\n" "$@"; }; re_build /r linux_debug_riscv64 debug --no-lto 4 "$2"' _ "${LIB}" "$1"
}
t_case "gn gets --ccache only for a cached build"
t_assert_contains "$(build_args 1)" "--ccache" "a cached build passes --ccache"
t_assert_eq 0 "$(build_args 0 | grep -c -e '^--ccache$')" "an uncached build passes no --ccache"

t_summary
