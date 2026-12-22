#!/usr/bin/env bash
# The riscv64 Flutter engine functions, the static smoke, and the relock and the builder over fake hosts and a fake ninja; no network, no engine build, no riscv64 execution (CON70).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
FLUTTER_DIR="${TESTS_DIR}/../05-frameworks/flutter"
LIB="${FLUTTER_DIR}/riscv64-engine-lib.sh"
SMOKE="${FLUTTER_DIR}/smoke-riscv64-flutter.sh"
GOOD="d2ed487e5b1552fb14459160f83229151411779a"
DEPOT_PIN="580b4ff3f5cd0dcaa2eacda28cefe0f45320e8f7"
# Every program the smoke asks an engine archive for, in one stand-in archive.
ENGINE_PROGRAMS="flutter_tester font-subset lib/libimpeller.so libflutter_engine.so libflutter_linux_gtk.so"
LOCK="${FLUTTER_DIR}/riscv64-engine.lock"
VERSION="3.51.0-1.0.pre"
# The fixture SDK's engine content hash and Dart revision, and the files on Google's host it then needs, each with its place in the store.
ENGINE="$(printf 'a%.0s' $(seq 40))"
DART="$(printf 'c%.0s' $(seq 40))"
DART_ON_HOST="dart-archive/channels/dev/raw/hash/${DART}/sdk/dartsdk-linux-riscv64-release.zip"
HOSTED="${DART_ON_HOST} flutter_infra_release/flutter/${ENGINE}/dart-sdk-linux-riscv64.zip
$(for name in "flutter/${ENGINE}/engine_stamp.json" "flutter/${ENGINE}/sky_engine.zip" "flutter/${ENGINE}/flutter_gpu.zip" \
  "flutter/${ENGINE}/flutter-web-sdk.zip" flutter/fonts/f1/fonts.zip gradle-wrapper/g1/gradle-wrapper.tgz; do
  printf 'flutter_infra_release/%s flutter_infra_release/%s\n' "${name}" "${name}"
done)"

# The archives the static smoke checks, from its own table.
engine_archives() { sed -n '/^ENGINE_ARCHIVES="/,/"$/p' "${SMOKE}" | sed 's/^ENGINE_ARCHIVES="//; s/"$//; s/ .*//'; }

# Each call runs in its own bash, so a die exits that process and the library's options never reach this suite.
re_lib() { bash -c 'source "$1"; shift; "$@"' _ "${LIB}" "$@"; }

# <path> <e_machine> <member>...: a zip of one text file and those programs, each a 64-bit little-endian ELF header for that machine.
elf_zip() {
  mkdir -p "$(dirname "$1")"
  python3 - "$@" <<'PY'
import struct
import sys
import zipfile

elf = b"\x7fELF" + bytes([2, 1, 1]) + bytes(9) + struct.pack("<HH", 2, int(sys.argv[2])) + bytes(44)
with zipfile.ZipFile(sys.argv[1], "w") as z:
    z.writestr("LICENSE", "text")
    for member in sys.argv[3:]:
        z.writestr(member, elf)
PY
}

# <file> <path on Google's host> <e_machine>: that hosted file's stand-in, the Dart SDK with a dart for that machine, any other holding its own path.
hosted_file() {
  mkdir -p "$(dirname "$1")"
  if [ "$2" = "${DART_ON_HOST}" ]; then elf_zip "$1" "$3" dart-sdk/bin/dart; else printf '%s\n' "$2" > "$1"; fi
}

# <root> [zip]: a fake engine build tree with one file per archive the flutter tool requests, each holding its own path or a copy of that zip.
fake_out_tree() {
  local root="$1" rel
  for rel in linux_debug_riscv64/zip_archives/linux-riscv64/artifacts.zip \
    linux_debug_riscv64/zip_archives/linux-riscv64/font-subset.zip \
    linux_debug_riscv64/zip_archives/linux-riscv64/impeller_sdk.zip \
    linux_debug_riscv64/zip_archives/linux-riscv64/linux-riscv64-embedder.zip \
    linux_debug_riscv64/zip_archives/linux-riscv64-debug/linux-riscv64-flutter-gtk.zip \
    linux_debug_riscv64/zip_archives/flutter_patched_sdk.zip \
    linux_profile_riscv64/zip_archives/linux-riscv64-profile/linux-riscv64-flutter-gtk.zip \
    linux_release_riscv64/zip_archives/linux-riscv64-release/linux-riscv64-flutter-gtk.zip \
    linux_release_riscv64/zip_archives/flutter_patched_sdk_product/flutter_patched_sdk_product.zip; do
    mkdir -p "${root}/engine/src/out/ci/$(dirname "${rel}")"
    if [ -n "${2:-}" ]; then cp "$2" "${root}/engine/src/out/ci/${rel}"; else printf '%s\n' "${rel}" > "${root}/engine/src/out/ci/${rel}"; fi
  done
}

# <dir> [depot_tools commit]: a checkout with what the library and the builder read from Flutter's, plus an x86-64 tool that gclient, not git, put there.
fake_checkout() {
  local dir="$1"
  mkdir -p "${dir}/bin/internal" "${dir}/engine/src/flutter/tools" "${dir}/third_party/ninja"
  printf '#!/bin/sh\n' > "${dir}/bin/flutter"
  chmod +x "${dir}/bin/flutter"
  printf 'echo %s\n' "${ENGINE}" > "${dir}/bin/internal/content_aware_hash.sh"
  printf 'flutter_infra_release/flutter/fonts/f1/fonts.zip\n' > "${dir}/bin/internal/material_fonts.version"
  printf 'flutter_infra_release/gradle-wrapper/g1/gradle-wrapper.tgz' > "${dir}/bin/internal/gradle_wrapper.version"
  # An empty gn is a Python program that succeeds.
  : > "${dir}/engine/src/flutter/tools/gn"
  printf "vars = {\n  'dart_revision': '%s',\n  'other': Var('dart_revision'),\n}\n" "${DART}" > "${dir}/DEPS"
  printf "  'engine/src/flutter/third_party/depot_tools':\n    Var('chromium_git') + '/chromium/tools/depot_tools.git' + '@' + '%s',\n" "${2:-${DEPOT_PIN}}" >> "${dir}/DEPS"
  git -C "${dir}" init -q
  git -C "${dir}" add .
  git -C "${dir}" -c user.name=fixture -c user.email=fixture@example.invalid commit -q -m fixture
  t_fake_elf "${dir}/third_party/ninja/ninja" 62
}

# <dir> <e_machine>: a complete SDK, storage tree and lock that the static smoke should accept; prints the SDK's commit.
smoke_fixture() {
  local dir="$1" machine="$2" name from to commit store="$1/storage/flutter_infra_release/flutter/${ENGINE}"
  fake_checkout "${dir}/checkout"
  re_lib re_install "${dir}/checkout" "${dir}/sdk" "${VERSION}"
  commit="$(git -C "${dir}/sdk" rev-parse HEAD)"
  printf 'commit %s\nversion %s\n' "${commit}" "${VERSION}" > "${dir}/lock"
  while read -r from to; do
    hosted_file "${dir}/storage/${to}" "${from}" "${machine}"
    printf '%s %s\n' "$(sha256sum < "${dir}/storage/${to}" | cut -d' ' -f1)" "${from}" >> "${dir}/lock"
  done <<< "${HOSTED}"
  # shellcheck disable=SC2086 # one argument per program
  elf_zip "${dir}/any.zip" 243 ${ENGINE_PROGRAMS}
  while read -r name; do
    install -D "${dir}/any.zip" "${store}/${name}"
  done < <(engine_archives)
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
t_assert_contains "${debug_args}" "--no-prebuilt-dart-sdk" "no prebuilt SDK, which upstream's hooks fetch for x86-64"
t_assert_contains "${debug_args}" "--no-lto" "debug has no LTO"
t_assert_eq "no" "$(case "${debug_args}" in *--rbe*) echo yes ;; *) echo no ;; esac)" "no RBE in debug"
release_args="$(re_lib re_gn_args linux_release_riscv64 release --thin-lto)"
t_assert_contains "${release_args}" "--thin-lto" "release uses thin LTO"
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

t_case "a run after a killed one gets past Git's locks in the cached checkout"
touch "${hook_root}/.git/index.lock" "${hook_root}/.git/shallow.lock"
t_assert_ok checkout_with_upstream "${hook_src}" "${hook_commit}" "${hook_root}"

t_case "a checkout without a commit is dropped before gclient sees it, a finished one stays"
half="$(t_mktemp -d)"
git init -q "${half}/engine/src/broken"; echo partial > "${half}/engine/src/broken/file"
git clone -q "${hook_src}" "${half}/third_party/finished"
t_assert_contains "$(re_lib re_drop_unborn_checkouts "${half}/engine" "${half}/third_party" "${half}/absent" 2>&1)" "${half}/engine/src/broken/.git has no commit"
t_assert_eq "no yes yes" "$(for p in engine/src/broken/.git engine/src/broken/file third_party/finished/.git; do [ -e "${half}/${p}" ] && echo yes || echo no; done | tr '\n' ' ' | sed 's/ $//')"

t_case "a depot_tools clone that was killed half-way is made again"
tools="$(t_mktemp -d)"
printf "  'engine/src/flutter/third_party/depot_tools':\n    Var('chromium_git') + '/chromium/tools/depot_tools.git' + '@' + '%s',\n" "${hook_commit}" > "${tools}/DEPS"
depot_tools_from() { bash -c 'set -euo pipefail; source "$1"; RE_DEPOT_TOOLS="$2"; re_depot_tools "$3" "$3/work"' _ "${LIB}" "file://${hook_src}" "${tools}"; }
git init -q "${tools}/work/depot_tools"; echo partial > "${tools}/work/depot_tools/file"
t_assert_ok depot_tools_from
t_assert_eq "${hook_commit}" "$(git -C "${tools}/work/depot_tools" rev-parse HEAD)" "the clone is the pinned commit"
touch "${tools}/work/depot_tools/.git/index.lock"
t_assert_ok depot_tools_from

t_case "re_ninja_targets lists the upstream targets for each config and refuses an unknown one"
t_assert_eq "flutter/build/archives:artifacts flutter/tools/font_subset flutter/shell/platform/linux:flutter_gtk flutter/impeller/toolkit/interop:sdk flutter/build/archives:embedder flutter/build/archives:flutter_patched_sdk" \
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
t_assert_eq "$(engine_archives | sort)" "$(cd "${store}" && find . -name '*.zip' | sed 's|^\./||' | sort)" "every archive the smoke checks is published, and no other"
t_assert_eq 9 "$(engine_archives | wc -l)" "archives the flutter tool asks for"
t_assert_eq "linux_debug_riscv64/zip_archives/flutter_patched_sdk.zip" "$(cat "${store}/flutter_patched_sdk.zip")" "debug patched SDK at the store's root"
t_assert_eq "linux_release_riscv64/zip_archives/flutter_patched_sdk_product/flutter_patched_sdk_product.zip" \
  "$(cat "${store}/flutter_patched_sdk_product.zip")" "release patched SDK is the product one"

t_case "re_publish fails loudly on a missing archive and on an ambiguous one"
missing_root="$(t_mktemp -d)"
fake_out_tree "${missing_root}"
rm -f "${missing_root}/engine/src/out/ci/linux_debug_riscv64/zip_archives/linux-riscv64/font-subset.zip"
t_assert_fails re_lib re_publish "${missing_root}" "$(t_mktemp -d)/store"
dup_root="$(t_mktemp -d)"
fake_out_tree "${dup_root}"
mkdir -p "${dup_root}/engine/src/out/ci/linux_debug_riscv64/zip_archives/copy"
printf 'second\n' > "${dup_root}/engine/src/out/ci/linux_debug_riscv64/zip_archives/copy/flutter_patched_sdk.zip"
t_assert_fails re_lib re_publish "${dup_root}" "$(t_mktemp -d)/store"

t_case "the committed lock is for the pinned commit, with a version the tool accepts and a sha256 per file"
t_assert_eq "$(sed -n 's/^FLUTTER_RISCV64_MAIN_COMMIT=//p' "${TESTS_DIR}/../01-core/versions.env")" "$(re_lib re_lock_value "${LOCK}" commit)" "one commit in both files"
t_assert_eq 1 "$(re_lib re_lock_value "${LOCK}" version | grep -cxE '[0-9]+\.[0-9]+\.[0-9]+(-[0-9]+\.[0-9]+\.pre)?')" "a version the tool reads from a tag"
t_assert_eq "$(sed 's| .*||; s|.*/||' <<< "${HOSTED}")" "$(sed -nE 's#^[0-9a-f]{64} (flutter_infra_release|dart-archive)/([^ ]+/)?([^ /]+)$#\3#p' "${LOCK}")" "one row per hosted file, no other (mutation)"

t_case "re_lock_value refuses a key that is missing, empty or there twice"
bad_lock="$(t_mktemp)"
printf 'commit %s\ncommit %s\nversion\n' "${GOOD}" "${GOOD}" > "${bad_lock}"
t_assert_fails re_lib re_lock_value "${bad_lock}" commit
t_assert_fails re_lib re_lock_value "${bad_lock}" version
t_assert_fails re_lib re_lock_value "${bad_lock}" engine

t_case "re_hosted_files names what Google hosts for the engine and the Dart revision the checkout names"
sdk_root="$(t_mktemp -d)/flutter"
fake_checkout "${sdk_root}"
t_assert_eq "${HOSTED}" "$(re_lib re_hosted_files "${sdk_root}")" "seven files, each with its place in the store"
printf 'echo main\n' > "${sdk_root}/bin/internal/content_aware_hash.sh"
t_assert_fails re_lib re_hosted_files "${sdk_root}"
git -C "${sdk_root}" checkout -q -- bin/internal/content_aware_hash.sh
printf 'vars = {}\n' > "${sdk_root}/DEPS"
t_assert_fails re_lib re_hosted_files "${sdk_root}"
git -C "${sdk_root}" checkout -q -- DEPS

# <lock> <storage>: re_publish_hosted over the fixture checkout, its verified download replaced by a recorder.
publish_hosted() {
  bash -c 'source "$1"; download_verified_file() { printf "%s %s\n" "$1" "$2"; : > "$3"; }; re_publish_hosted "$2" "$3" "$4"' _ "${LIB}" "${sdk_root}" "$@" 2>&1
}
t_case "re_publish_hosted fetches each file against the lock's sha256 and refuses a lock without one"
hosted_lock="$(t_mktemp)"
hosted_sha="$(printf 'b%.0s' $(seq 64))"
sed "s/^\([^ ]*\) .*/${hosted_sha} \1/" <<< "${HOSTED}" > "${hosted_lock}"
hosted_store="$(t_mktemp -d)"
t_assert_eq "$(sed "s|^\([^ ]*\) .*|https://storage.googleapis.com/\1 ${hosted_sha}|" <<< "${HOSTED}")" "$(publish_hosted "${hosted_lock}" "${hosted_store}")" "each URL with its sha256"
t_assert_ok test -f "${hosted_store}/flutter_infra_release/flutter/${ENGINE}/sky_engine.zip"
t_assert_ok test -f "${hosted_store}/flutter_infra_release/flutter/${ENGINE}/dart-sdk-linux-riscv64.zip"
t_assert_contains "$(publish_hosted "${bad_lock}" "${hosted_store}")" "has no sha256 for ${DART_ON_HOST}"
t_assert_fails publish_hosted "${bad_lock}" "${hosted_store}"

t_case "re_install ships the tracked files and .git, tagged, without the engine, a gclient tool or the githooks"
git -C "${sdk_root}" config core.hooksPath "${sdk_root}/engine/hooks"
dest="$(t_mktemp -d)/opt-flutter"
t_assert_ok re_lib re_install "${sdk_root}" "${dest}" "${VERSION}"
t_assert_ok test -x "${dest}/bin/flutter"
t_assert_fails test -e "${dest}/engine"
t_assert_fails test -e "${dest}/third_party"
t_assert_eq "${VERSION}" "$(git -C "${dest}" tag --points-at HEAD)" "the tool reads its version from this tag"
t_assert_eq "" "$(git -C "${dest}" config --get core.hooksPath)" "no hooksPath into a tree the image does not have"
t_assert_fails re_lib re_install "${sdk_root}" "" "${VERSION}"
# rm, tar and mkdir are stubbed: if the guard for "/" were gone, the real calls would delete and write under /.
dangerous_log="$(t_mktemp)"
t_assert_fails env DANGER_LOG="${dangerous_log}" bash -s "${LIB}" "${sdk_root}" "/" "${VERSION}" <<'SH'
source "$1"; shift
  rm() { printf "rm %s\n" "$*" >> "$DANGER_LOG"; }; tar() { printf "tar %s\n" "$*" >> "$DANGER_LOG"; return 0; }
  mkdir() { printf "mkdir %s\n" "$*" >> "$DANGER_LOG"; return 0; }
re_install "$@"
SH
t_assert_eq "" "$(cat "${dangerous_log}")" "no rm, tar or mkdir for /"
git -C "${sdk_root}" rm -q --cached bin/flutter
t_assert_fails re_lib re_install "${sdk_root}" "$(t_mktemp -d)/opt-flutter" "${VERSION}"

# <dir> <commit>: the static smoke over a fixture.
smoke() { bash "${SMOKE}" --commit "$2" --sdk "$1/sdk" --storage "$1/storage" --lock "$1/lock" 2>&1; }
t_case "the static smoke passes a complete riscv64 SDK and store"
good_dir="$(t_mktemp -d)"
good_commit="$(smoke_fixture "${good_dir}" 243)"
t_assert_rc 0 smoke "${good_dir}" "${good_commit}"
t_assert_contains "$(smoke "${good_dir}" "${good_commit}")" "riscv64 Flutter static smoke: 21 of 21 checks passed" "all checks"
t_assert_contains "$(smoke "${good_dir}" "${GOOD}")" "FAIL SDK checkout is the pinned commit" "a different pin is refused"

# <needle> <e_machine> [shell text over $1, the fixture]: a fixture the smoke must refuse, with the needle as its only failure.
smoke_refuses() {
  local dir commit out rc=0
  dir="$(t_mktemp -d)"
  commit="$(smoke_fixture "${dir}" "$2")"
  bash -c "${3:-:}" _ "${dir}"
  out="$(smoke "${dir}" "${commit}")" || rc=$?
  t_assert_eq "FAIL $1" "$(grep -e '^FAIL ' <<< "${out}")" "$1"
  t_assert_eq 1 "${rc}" "$1 exits 1"
}
t_case "the static smoke refuses each defect that stopped the image lane hours later"
smoke_refuses "dart in the Dart SDK is riscv64" 62
smoke_refuses "store has a valid linux-riscv64/artifacts.zip" 243 "printf 'not a zip' > \"\$1/storage/flutter_infra_release/flutter/${ENGINE}/linux-riscv64/artifacts.zip\""
_archive="flutter_infra_release/flutter/${ENGINE}/linux-riscv64/artifacts.zip"
elf_zip "${good_dir}/x86.zip" 62 gen_snapshot flutter_tester
smoke_refuses "store has a valid linux-riscv64/artifacts.zip" 243 "cp ${good_dir}/x86.zip \"\$1/storage/${_archive}\""
elf_zip "${good_dir}/tool-missing.zip" 243 gen_snapshot
smoke_refuses "store has a valid linux-riscv64/artifacts.zip" 243 "cp ${good_dir}/tool-missing.zip \"\$1/storage/${_archive}\""
t_zip "${good_dir}/empty.zip"
smoke_refuses "store has a valid flutter_patched_sdk.zip" 243 "cp ${good_dir}/empty.zip \"\$1/storage/${_archive%/*/*}/flutter_patched_sdk.zip\""
smoke_refuses "store has the locked sky_engine.zip" 243 "printf x >> \"\$1/storage/flutter_infra_release/flutter/${ENGINE}/sky_engine.zip\""
smoke_refuses "SDK carries its version as a tag" 243 "git -C \"\$1/sdk\" tag -d ${VERSION} > /dev/null"
smoke_refuses "SDK holds source only, no program" 243 'mkdir "$1/sdk/third_party"; cp "$1/checkout/third_party/ninja/ninja" "$1/sdk/third_party/"'

DF="${TESTS_DIR}/../../Dockerfile.flutter"
t_case "the riscv64 stage hands /opt/flutter to the runtime uid in its own RUN"
t_assert_grep "${DF}" '^ARG RUNTIME_UID=1001$'
t_assert_grep "${DF}" 'chown -R .*RUNTIME_UID.* /opt/flutter'
t_assert_grep "${DF}" 'mkdir -p /opt/flutter/packages/flutter_tools/.dart_tool'

BUILDER="${FLUTTER_DIR}/build-riscv64-engine.sh"
CORE_MOUNTS="common.sh compiler-cache-utils.sh compiler-cache.sh cross-active-fallback.sh load-versions-env.sh platform.sh sccache-launcher.sh sccache-server-address.sh sccache-s3-level.sh versions.env"
CORE_FILES="${CORE_MOUNTS} downloads.sh"
t_case "the riscv64 engine RUN binds its scripts, their lock and each core file they source, both compiler caches, and the builder asks the resolver (mutation)"
for engine_file in riscv64-engine-lib.sh riscv64-engine.lock build-riscv64-engine.sh smoke-riscv64-flutter.sh; do
  t_assert_eq 1 "$(grep -c -F -e "source=linux/scripts/05-frameworks/flutter/${engine_file},target=/opt/scripts/frameworks/flutter/${engine_file},ro" "${DF}")" "${engine_file} is bound beside the others"
done
t_assert_eq 0 "$(grep -c -F -e 'source=linux/scripts/01-core,target=/opt/scripts/core,ro' "${DF}")" "no whole-directory core bind"
for core_file in ${CORE_MOUNTS}; do
  t_assert_eq 1 "$(grep -c -F -e "source=linux/scripts/01-core/${core_file},target=/opt/scripts/core/${core_file},ro" "${DF}")" "${core_file} is bound on its own"
done
t_assert_eq 1 "$(grep -c -E -e '^COPY --chmod=755 linux/scripts/01-core/downloads.sh .* /opt/scripts/core/$' "${DF}")" "downloads.sh is copied in"
t_assert_grep "${DF}" 'target=/var/cache/sccache,id=sccache-'
t_assert_grep "${DF}" 'id=sccache_s3,required=false'
t_assert_grep "${DF}" 'sccache-s3-level.sh drain'
t_assert_eq 1 "$(grep -c -F -e 'if re_compile_cache "${root}"; then cached=1; fi' "${BUILDER}")" "the builder asks the resolver once"
t_assert_eq 1 "$(grep -c -F -e 'linux_debug_riscv64 debug --no-lto "${jobs}" "${cached}"' "${BUILDER}")" "the debug build passes the cache flag"

CORE_SRC="${TESTS_DIR}/../01-core"
t_case "the flutter core closure loads under nounset from its bound files alone"
closure_dir="$(t_mktemp -d)/core"
mkdir -p "${closure_dir}"
for core_file in ${CORE_FILES}; do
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

# Stand-ins for GitHub, Google's git and Google's storage, each found at the URL the scripts name; ran logs the tools of the long part.
net="$(t_mktemp -d)"
t_fake_curl "${net}/bin"
while read -r from _; do hosted_file "${net}/storage.googleapis.com/${from}" "${from}" 243; done <<< "${HOSTED}"
t_fake_elf "${net}/x86.elf" 62
# shellcheck disable=SC2086 # one argument per program
elf_zip "${net}/any.zip" 243 ${ENGINE_PROGRAMS}
fake_out_tree "${net}" "${net}/any.zip"
cat > "${net}/ninja" <<'SH'
#!/usr/bin/env bash
echo "ninja ${2##*/}" >> "${NET}/ran"
mkdir -p "$2" && cp -R "${NET}/engine/src/out/ci/${2##*/}/." "$2"
SH
mkdir "${net}/depot_tools"
cat > "${net}/depot_tools/gclient" <<'SH'
#!/usr/bin/env bash
echo "gclient $*" >> "${NET}/ran"
[ ! -e third_party/unborn/.git ] || exit 3
mkdir -p third_party/ninja && cp "${NET}/ninja" "${NET}/x86.elf" third_party/ninja/
SH
chmod +x "${net}/ninja" "${net}/depot_tools/gclient"
git init -q "${net}/depot_tools"
t_git_commit "${net}/depot_tools"
fake_checkout "${net}/flutter" "$(git -C "${net}/depot_tools" rev-parse HEAD)"
git -C "${net}/flutter" config uploadpack.allowAnySHA1InWant true
net_commit="$(git -C "${net}/flutter" rev-parse HEAD)"

# <script> <args...>: an engine script over those hosts, with the core files its RUN binds.
over_net() {
  env NET="${net}" PATH="${net}/bin:${PATH}" FAKE_CURL_ROOT="${net}" KATAGLYPHIS_ASSET_MIRROR=off USE_SCCACHE=0 \
    RE_CORE_DIR="${closure_dir}" RE_PARALLELISM_SH="${CORE_SRC}/parallelism.sh" GIT_CONFIG_COUNT=2 \
    GIT_CONFIG_KEY_0="url.file://${net}/flutter.insteadOf" GIT_CONFIG_VALUE_0=https://github.com/flutter/flutter.git \
    GIT_CONFIG_KEY_1="url.file://${net}/depot_tools.insteadOf" GIT_CONFIG_VALUE_1=https://chromium.googlesource.com/chromium/tools/depot_tools.git \
    bash "${FLUTTER_DIR}/$1" "${@:2}"
}
# <commit> <lock> <work>: the builder into net's SDK and storage.
build_engine() { over_net build-riscv64-engine.sh --commit "$1" --lock "$2" --work "$3" --sdk "${net}/sdk" --storage "${net}/storage" 2>&1; }

t_case "relock-riscv64-engine.sh prints a whole lock, also straight onto the old one: header, commit, version and the sha256 of each file Google's host serves for it (mutation)"
mkdir -p "${net}/tree/05-frameworks"
ln -s "${CORE_SRC}" "${net}/tree/01-core"
cp -R "${FLUTTER_DIR}" "${net}/tree/05-frameworks/flutter"
FLUTTER_DIR="${net}/tree/05-frameworks/flutter" over_net relock-riscv64-engine.sh "${net_commit}" "${VERSION}" > "${net}/tree/05-frameworks/flutter/riscv64-engine.lock"
mv "${net}/tree/05-frameworks/flutter/riscv64-engine.lock" "${net}/lock"
t_assert_eq "$(grep '^#' "${FLUTTER_DIR}/riscv64-engine.lock")
commit ${net_commit}
version ${VERSION}
$(while read -r from _; do printf '%s %s\n' "$(sha256sum < "${net}/storage.googleapis.com/${from}" | cut -d' ' -f1)" "${from}"; done <<< "${HOSTED}")" "$(cat "${net}/lock")"

t_case "the builder refuses a lock for another commit before it fetches anything (mutation)"
out="$(build_engine "${GOOD}" "${net}/lock" "${net}/refused")"; rc=$?
t_assert_eq 1 "${rc}" "a stale lock names other bytes and another version"
t_assert_contains "${out}" "${net}/lock is not for ${GOOD}; print a new one with relock-riscv64-engine.sh"
t_assert_ok test ! -e "${net}/refused"

t_case "a lock without one hosted file stops the builder before gclient and ninja run (mutation)"
grep -v 'sky_engine' "${net}/lock" > "${net}/short.lock"
out="$(build_engine "${net_commit}" "${net}/short.lock" "${net}/work")"; rc=$?
t_assert_eq 1 "${rc}" "the builder stops"
t_assert_contains "${out}" "has no sha256 for flutter_infra_release/flutter/${ENGINE}/sky_engine.zip"
t_assert_eq "" "$(cat "${net}/ran" 2>/dev/null)" "it costs seconds, not the engine build"

t_case "the builder turns that lock into an SDK and a store the static smoke accepts (mutation)"
git init -q "${net}/work/flutter/third_party/unborn"
t_assert_rc 0 build_engine "${net_commit}" "${net}/lock" "${net}/work"
t_assert_eq "gclient sync --no-history --break_repo_locks --jobs JOBS
ninja linux_debug_riscv64
ninja linux_profile_riscv64
ninja linux_release_riscv64" "$(sed 's/ --jobs [0-9]*$/ --jobs JOBS/' "${net}/ran")" "one sync, then the three engine builds"
t_assert_contains "$(smoke "${net}" "${net_commit}")" "riscv64 Flutter static smoke: 21 of 21 checks passed" "store and SDK as the flutter tool asks for them"

t_summary
