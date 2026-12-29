#!/usr/bin/env bash
# /opt/android/litert holds what an app links: LiteRT's own install puts only four command-line tools there.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
ANDROID_DIR="${TESTS_DIR}/../03-media/build/litert/android"
SMOKE="${TESTS_DIR}/../06-packaging/smoke-android-image.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
_src="${_work}/src" _build="${_work}/src/litert/build-android" _ndk="${_work}/ndk"
_config=litert/build_common/build_config.h
mkdir -p "${_build}/c" "${_build}/include/litert/build_common"
for _h in litert/c/litert_environment.h litert/c/options/litert_cpu_options.h litert/cc/litert_model.h \
  tflite/c/common.h tflite/core/c/common.h tflite/core/async/c/types.h tflite/kernels/op.h; do
  mkdir -p "${_src}/${_h%/*}"
  printf '// %s\n' "${_h}" > "${_src}/${_h}"
done
: > "${_src}/litert/c/litert_environment.cc"
printf 'library' > "${_build}/c/libLiteRt.so"
printf '// generated\n' > "${_build}/include/${_config}"

# Stands in for llvm-strip: says how it was called and writes the output it was asked for.
_strip="${_work}/strip"
printf '%s\n' '#!/usr/bin/env bash' 'echo "$1 $2" >> "$0.log"; { cat "$4"; printf " stripped"; } > "$3"' > "${_strip}"
chmod +x "${_strip}"

# shellcheck source=../03-media/build/litert/android/litert-app-files.sh
_install() { ( source "${ANDROID_DIR}/litert-app-files.sh"; litert_install_app_files "${_src}" "${_build}" "$1" "${_strip}" ) 2>&1; }

t_case "the prefix gets the stripped library, the C API's headers and the generated config, and nothing else"
t_assert_ok _install "${_work}/out"
t_assert_eq "library stripped" "$(cat "${_work}/out/lib/libLiteRt.so")"
t_assert_eq "--strip-unneeded -o" "$(cat "${_strip}.log")"
t_assert_eq "${_config}
litert/c/litert_environment.h
litert/c/options/litert_cpu_options.h
tflite/c/common.h
tflite/core/async/c/types.h
tflite/core/c/common.h" "$(cd "${_work}/out/include" && find . -type f | sed 's|^\./||' | LC_ALL=C sort)"

t_case "each missing input fails and is named"
for _gone in "${_build}/c/libLiteRt.so" "${_build}/include/${_config}" "${_src}/litert/c/litert_environment.h"; do
  mv "${_gone}" "${_gone}.away"
  t_assert_fails _install "${_work}/none"
  t_assert_contains "$(_install "${_work}/none")" "${_gone} is missing"
  mv "${_gone}.away" "${_gone}"
done

t_case "a header tree that upstream moved fails instead of shipping a partial SDK"
mv "${_src}/tflite/core/async" "${_src}/tflite/core/moved"
t_assert_fails _install "${_work}/partial"
mv "${_src}/tflite/core/moved" "${_src}/tflite/core/async"

t_case "the Android build asks ninja for the library and installs it before the tree goes"
_calls="$(grep -E '^(ninja|  \|\| cmake|litert_install_app_files|rm -rf litert-android)' "${ANDROID_DIR}/build-android.sh")"
t_assert_eq 'ninja -j"${PARALLEL_JOBS}" install "${LITERT_APP_LIB_TARGET}" \
  || cmake --build . --target install "${LITERT_APP_LIB_TARGET}" -j1
litert_install_app_files "${litert_tree}" "${PWD}" "${INSTALL_DIR}" \
rm -rf litert-android' "${_calls}"

# An NDK compiler that links only when the header and the library are where its flags point.
_clang="${_ndk}/toolchains/llvm/prebuilt/linux-x86_64/bin/aarch64-linux-android34-clang"
mkdir -p "${_clang%/*}"
cat > "${_clang}" <<'CLANG'
#!/usr/bin/env bash
grep -q 'LiteRtCreateEnvironment(0, 0, &e)' || exit 1
for a in "$@"; do case "${a}" in -I*) inc="${a#-I}" ;; -L*) lib="${a#-L}" ;; -lLiteRt) name=libLiteRt.so ;; esac; done
[ -f "${inc}/litert/c/litert_environment.h" ] && [ -f "${lib}/${name}" ]
CLANG
chmod +x "${_clang}"
# <root> [abi]
_links() {
  LITERT_ROOT_ANDROID="$1" ANDROID_TARGET_ABI="${2:-arm64-v8a}" ANDROID_NDK_HOME="${_ndk}" ANDROID_API_LEVEL=34 \
    bash -c "$(t_fn_src "${SMOKE}" android_litert_links)"$'\nandroid_litert_links'
}

t_case "the image smoke links a program against the tree, and the tools alone do not pass"
t_assert_ok _links "${_work}/out"
mkdir -p "${_work}/tools/bin"
t_assert_fails _links "${_work}/tools"
t_assert_fails _links "${_work}/out" mips64
t_assert_contains "$(cat "${SMOKE}")" $'\n_android_row "an app compiles and links LiteRT from the shipped tree" android_litert_links\n'

t_summary
