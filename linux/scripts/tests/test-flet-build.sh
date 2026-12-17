#!/usr/bin/env bash
# CON321's Flet Android build: pins, the template patch, the PyO3 config, the APK check, the shim and the image wiring.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: fixtures
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
FB="${SCRIPTS}/06-packaging/install-flet-build.sh"
TOOL="${SCRIPTS}/06-packaging/flet-build-toolchain.py"
SHIM="${SCRIPTS}/06-packaging/flet-build-shim.py"
VENV="${SCRIPTS}/01-core/versions.env"
ADDONF="${SCRIPTS}/../Dockerfile.android-addon"
PY="${PREFLIGHT_PYTHON:-python3}"

_W="$(t_mktemp -d)"
_pin() { sed -n "s/^$1=//p" "${VENV}" | head -1; }
_sha() { sha256sum "$1" | cut -d' ' -f1; }
_tool() { ${PY} -I "${TOOL}" "$@" 2>&1; echo "RC=$?"; }

t_case "every Flet pin is in versions.env, each checksum a sha256"
for _k in FLET_BUILD_VERSION FLET_PYTHON_BUILD_DATE FLET_PYTHON_VERSION FLET_DART_BRIDGE_VERSION FLET_HOST_PYTHON_BUILD_DATE; do
  t_assert_eq 1 "$(_pin "${_k}" | grep -c .)" "${_k} is pinned"
done
for _k in FLET_BUILD_TEMPLATE_SHA256 FLET_PYTHON_BUILD_MANIFEST_SHA256 FLET_PYTHON_ANDROID_ARM64_V8A_SHA256 \
          FLET_PYTHON_ANDROID_X86_64_SHA256 FLET_DART_BRIDGE_ARM64_V8A_SHA256 FLET_DART_BRIDGE_X86_64_SHA256 FLET_HOST_PYTHON_SHA256 \
          FLET_PYTHON_ANDROID_ARMEABI_V7A_SHA256 FLET_DART_BRIDGE_ARMEABI_V7A_SHA256; do
  t_assert_eq 1 "$(_pin "${_k}" | grep -cxE '[0-9a-f]{64}')" "${_k} is a sha256"
done

t_case "the flet-cli lock pins the FLET_BUILD_VERSION flet-cli and flet, every entry hashed"
_LOCK="${SCRIPTS}/06-packaging/flet-build.requirements.txt"
t_assert_contains "$(cat "${_LOCK}")" "flet-cli==$(_pin FLET_BUILD_VERSION) \\"
t_assert_contains "$(cat "${_LOCK}")" "flet==$(_pin FLET_BUILD_VERSION) \\"
t_assert_eq 0 "$(grep -E '^[a-z]' "${_LOCK}" | grep -cv ' \\$')" "no requirement line without a --hash continuation"
t_assert_contains "$(cat "${SCRIPTS}/06-packaging/flet-build-android-wheels.requirements.txt")" "flet==$(_pin FLET_BUILD_VERSION) \\"

# --- the template patch ---
_TPL="${_W}/tpl"
# _zip_tpl: zips the fixture tree the way Flet's release lays it out.
_zip_tpl() {
  rm -f "${_W}/tpl.zip"
  (cd "${_TPL}" && ${PY} -c 'import os, zipfile
z = zipfile.ZipFile("../tpl.zip", "w")
for r, _, fs in os.walk("build"):
    for f in fs: z.write(os.path.join(r, f))')
}
_tpl_fixture() {
  local root="${_TPL}/build/{{cookiecutter.out_dir}}/android"
  rm -rf "${_TPL}"; mkdir -p "${root}/gradle/wrapper" "${root}/app" "${_W}/flutter/packages/flutter_tools/lib/src/android"
  printf 'plugins {\n    id("com.android.application") version "8.13.2" apply false\n    id("org.jetbrains.kotlin.android") version "2.3.21" apply false\n}\n' \
    > "${root}/settings.gradle.kts"
  printf 'subprojects {\n    project.evaluationDependsOn(":app")\n}\n' > "${root}/build.gradle.kts"
  printf 'android {\n    ndkVersion = flutter.ndkVersion\n}\n' > "${root}/app/build.gradle.kts"
  printf 'distributionUrl=https\\://services.gradle.org/distributions/gradle-9.3.1-all.zip\n' > "${root}/gradle/wrapper/gradle-wrapper.properties"
  printf "const templateDefaultGradleVersion = '9.5.0';\nconst templateAndroidGradlePluginVersion = '9.3.1';\nconst String templateKotlinGradlePluginVersion = '2.4.20';\n" \
    > "${_W}/flutter/packages/flutter_tools/lib/src/android/gradle_utils.dart"
  _zip_tpl
}
_patch() {
  _tool patch-template --src "${_W}/tpl.zip" --dst "${_W}/out.zip" --flutter-root "${_W}/flutter" --ndk 30.0.1 \
    --build-tools 36.0.0 --compile-sdk 36 --cmake 4.1.2
}
_member() { ${PY} -c 'import sys, zipfile; print(zipfile.ZipFile(sys.argv[1]).read(sys.argv[2]).decode())' "${_W}/out.zip" "build/{{cookiecutter.out_dir}}/android/$1"; }

t_case "the template takes this Flutter's own AGP, KGP and Gradle, and pins every subproject to the image's SDK"
_tpl_fixture
_OUT="$(_patch)"
t_assert_contains "${_OUT}" "RC=0"
t_assert_contains "${_OUT}" "template on AGP 9.3.1, KGP 2.4.20, Gradle 9.5.0, NDK 30.0.1"
t_assert_contains "$(_member settings.gradle.kts)" 'id("com.android.application") version "9.3.1" apply false'
t_assert_contains "$(_member settings.gradle.kts)" 'id("org.jetbrains.kotlin.android") version "2.4.20" apply false'
t_assert_contains "$(_member gradle/wrapper/gradle-wrapper.properties)" "gradle-9.5.0-all.zip"
_ROOT_GRADLE="$(_member build.gradle.kts)"
t_assert_contains "${_ROOT_GRADLE}" 'android.ndkVersion = "30.0.1"'
t_assert_contains "${_ROOT_GRADLE}" 'android.buildToolsVersion = "36.0.0"'
t_assert_contains "${_ROOT_GRADLE}" "android.compileSdkVersion(36)"
t_assert_contains "${_ROOT_GRADLE}" 'android.externalNativeBuild.cmake.version = "4.1.2"'
t_assert_contains "${_ROOT_GRADLE}" 'name.startsWith("downloadDistArchive_") || name.startsWith("downloadDartBridge_")'
t_assert_contains "${_ROOT_GRADLE}" 'onlyIf { outputs.files.files.any { f -> !f.exists() } }'
_PIN_AT="$(grep -n 'android.ndkVersion' <<< "${_ROOT_GRADLE}" | cut -d: -f1)"
_DEP_AT="$(grep -n 'evaluationDependsOn' <<< "${_ROOT_GRADLE}" | cut -d: -f1)"
t_assert_ok test "${_PIN_AT:-99}" -lt "${_DEP_AT:-0}"

t_case "a template the patch no longer fits is refused, never shipped half-patched (mutation)"
_tpl_fixture
sed -i 's/8.13.2/latest/; s/version "latest"/version libs.versions.agp/' "${_TPL}/build/{{cookiecutter.out_dir}}/android/settings.gradle.kts"
_zip_tpl
rm -f "${_W}/out.zip"
_OUT="$(_patch)"
t_assert_contains "${_OUT}" "matched"
t_assert_contains "${_OUT}" "0 times, want 1"
t_assert_fails test -e "${_W}/out.zip"
_tpl_fixture
rm "${_TPL}/build/{{cookiecutter.out_dir}}/android/gradle/wrapper/gradle-wrapper.properties"
_zip_tpl
t_assert_contains "$(_patch)" "the template has no /android/gradle/wrapper/gradle-wrapper.properties"
t_assert_fails test -e "${_W}/out.zip"

t_case "a Flutter whose gradle_utils.dart names no template AGP is an error"
_tpl_fixture
sed -i '/templateAndroidGradlePluginVersion/d' "${_W}/flutter/packages/flutter_tools/lib/src/android/gradle_utils.dart"
t_assert_contains "$(_patch)" "defines no templateAndroidGradlePluginVersion"

# --- PyO3 and the APK ---
t_case "the PyO3 config names the staged libpython, and none is written without it (mutation)"
t_needs "a POSIX Python" t_posix_python
mkdir -p "${_W}/py/lib"
: > "${_W}/py/lib/libpython3.14.so"
_OUT="$(_tool pyo3-config --lib-dir "${_W}/py/lib" --python 3.14 --out "${_W}/py/pyo3-config.txt")"
t_assert_contains "${_OUT}" "RC=0"
_CFG="$(cat "${_W}/py/pyo3-config.txt")"
t_assert_contains "${_CFG}" "lib_name=python3.14"
t_assert_contains "${_CFG}" "lib_dir=${_W}/py/lib"
t_assert_contains "${_CFG}" "shared=true"
rm "${_W}/py/lib/libpython3.14.so" "${_W}/py/pyo3-config.txt"
t_assert_contains "$(_tool pyo3-config --lib-dir "${_W}/py/lib" --python 3.14 --out "${_W}/py/pyo3-config.txt")" "PyO3 would have nothing to link"
t_assert_fails test -e "${_W}/py/pyo3-config.txt"

_apk() {
  ${PY} -c 'import sys, zipfile
z = zipfile.ZipFile(sys.argv[1], "w")
for n in sys.argv[2:]: z.writestr(n, b"x")' "${_W}/app.apk" "$@"
}
t_case "the warm APK must carry Flutter, libpython and the bridge for every ABI (mutation)"
_apk lib/arm64-v8a/libflutter.so lib/arm64-v8a/libpython3.14.so lib/arm64-v8a/libdart_bridge.so \
     lib/x86_64/libflutter.so lib/x86_64/libpython3.14.so lib/x86_64/libdart_bridge.so
t_assert_contains "$(_tool apk-abis --apk "${_W}/app.apk" --python 3.14 --abi arm64-v8a --abi x86_64)" "RC=0"
_apk lib/arm64-v8a/libflutter.so lib/arm64-v8a/libpython3.14.so lib/arm64-v8a/libdart_bridge.so lib/x86_64/libflutter.so
_OUT="$(_tool apk-abis --apk "${_W}/app.apk" --python 3.14 --abi arm64-v8a --abi x86_64)"
t_assert_contains "${_OUT}" "lacks lib/x86_64/libpython3.14.so, lib/x86_64/libdart_bridge.so"
t_assert_contains "${_OUT}" "RC=1"

# --- the shim, over stand-in flet modules ---
_FAKE="${_W}/fake"
mkdir -p "${_FAKE}/flet" "${_FAKE}/flet_cli/utils" "${_FAKE}/flet_cli/commands"
: > "${_FAKE}/flet/__init__.py"; : > "${_FAKE}/flet_cli/__init__.py"; : > "${_FAKE}/flet_cli/utils/__init__.py"
: > "${_FAKE}/flet_cli/commands/__init__.py"
printf 'flutter_version = "3.47.9"\n' > "${_FAKE}/flet/version.py"
printf 'JDK_MAJOR_VER = 17\n' > "${_FAKE}/flet_cli/utils/jdk.py"
printf 'MINIMAL_PACKAGES = ["platform-tools", "platforms;android-35", "build-tools;34.0.0"]\n' > "${_FAKE}/flet_cli/utils/android_sdk.py"
cat > "${_FAKE}/flet_cli/commands/build_base.py" <<'EOF'
CALLS = []
class BaseBuildCommand:
    flutter_exe = "flutter"
    def run(self, args, cwd, env=None, capture_output=True):
        CALLS.append(list(args))
EOF
cat > "${_FAKE}/flet_cli/cli.py" <<'EOF'
import os
import flet.version, flet_cli.utils.jdk as jdk, flet_cli.utils.android_sdk as sdk
from flet_cli.commands import build_base
def main():
    cmd = build_base.BaseBuildCommand()
    cmd.run(["dart", "run", "--suppress-analytics", "serious_python:main", "package"], ".")
    cmd.run(["flutter", "build", "apk"], ".")
    print(flet.version.flutter_version, jdk.JDK_MAJOR_VER, sdk.MINIMAL_PACKAGES, os.environ.get("PIP_FIND_LINKS"))
    print(build_base.CALLS)
EOF
mkdir -p "${_W}/wheels"
printf '{"flutter_version": "3.50.1", "jdk_major": "21", "compile_sdk": "36", "build_tools": "36.0.0", "wheelhouse": "%s"}\n' \
  "${_W}/wheels" > "${_W}/flet-build.json"
_shim() { env -u PIP_FIND_LINKS PYTHONPATH="${_FAKE}" FLET_BUILD_CONFIG="${_W}/flet-build.json" ${PY} "${SHIM}" 2>&1; }

t_case "the shim hands Flet the image's Flutter, JDK and SDK packages (mutation)"
_OUT="$(_shim)"
t_assert_contains "${_OUT}" "3.50.1 21 ['platform-tools', 'platforms;android-36', 'build-tools;36.0.0']"

t_case "the shim resolves pub from the cache before serious_python, and points pip at the wheelhouse (mutation)"
t_needs "a POSIX Python" t_posix_python
t_assert_contains "${_OUT}" "[['flutter', 'pub', 'get', '--offline'], ['dart', 'run', '--suppress-analytics', 'serious_python:main', 'package'], ['flutter', 'build', 'apk']]"
t_assert_contains "${_OUT}" "${_W}/wheels"
rm -rf "${_W:?}/wheels"
t_assert_contains "$(_shim)" "build-tools;36.0.0'] None"

# --- install-flet-build.sh over fixtures behind a fake curl ---
_FIX="${_W}/fixtures"
mkdir -p "${_FIX}"
t_fake_curl "${_W}/fakebin"
_fb_fixture() {
  local f abi
  _tpl_fixture
  cp "${_W}/tpl.zip" "${_FIX}/flet-build-template.zip"
  printf '{}' > "${_FIX}/manifest.json"
  printf 'host' > "${_FIX}/cpython-3.14.10+20261026-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz"
  for abi in arm64-v8a x86_64 armeabi-v7a; do
    mkdir -p "${_W}/pyt-${abi}/stdlib"; printf 'elf-%s' "${abi}" > "${_W}/pyt-${abi}/libpython3.14.so"
    # A stdlib after libpython, as upstream's: a grep -m1 pipe closed on tar mid-listing, and pipefail called it missing.
    seq -f 'module-%04g-with-a-long-enough-name.py' 1 3000 | (cd "${_W}/pyt-${abi}/stdlib" && xargs touch)
    tar -czf "${_FIX}/python-android-dart-3.14.10-${abi}.tar.gz" -C "${_W}/pyt-${abi}" ./libpython3.14.so ./stdlib
    printf 'bridge-%s' "${abi}" > "${_FIX}/libdart_bridge-android-${abi}-py3.14.so"
  done
  {
    printf 'FLET_BUILD_VERSION=1.1.4\nFLET_PYTHON_BUILD_DATE=20261027\nFLET_PYTHON_VERSION=3.14.10\n'
    printf 'FLET_DART_BRIDGE_VERSION=1.11.0\nFLET_HOST_PYTHON_BUILD_DATE=20261026\nFLUTTER_VERSION=3.50.1\n'
    printf 'ANDROID_NDK_VERSION=30.0.1\nANDROID_BUILD_TOOLS=36.0.0\nANDROID_COMPILE_SDK=36\nANDROID_CMAKE_VERSION=4.1.2\n'
    printf 'FLET_BUILD_TEMPLATE_SHA256=%s\n' "$(_sha "${_FIX}/flet-build-template.zip")"
    printf 'FLET_PYTHON_BUILD_MANIFEST_SHA256=%s\n' "$(_sha "${_FIX}/manifest.json")"
    printf 'FLET_HOST_PYTHON_SHA256=%s\n' "$(_sha "${_FIX}/cpython-3.14.10+20261026-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz")"
    for f in ARM64_V8A:arm64-v8a X86_64:x86_64 ARMEABI_V7A:armeabi-v7a; do
      printf 'FLET_PYTHON_ANDROID_%s_SHA256=%s\n' "${f%%:*}" "$(_sha "${_FIX}/python-android-dart-3.14.10-${f#*:}.tar.gz")"
      printf 'FLET_DART_BRIDGE_%s_SHA256=%s\n' "${f%%:*}" "$(_sha "${_FIX}/libdart_bridge-android-${f#*:}-py3.14.so")"
    done
  } > "${_W}/fb.env"
}
# _fb_run <arch>: the installer into a throwaway root, venv and wheelhouse stubbed, no warm build.
_fb_run() {
  local rc=0 out
  rm -rf "${_W:?}/root"; mkdir -p "${_W}/root/android" "${_W}/root/jdk/bin"
  printf '#!/bin/sh\necho "javac 21.0.13" >&2\n' > "${_W}/root/jdk/bin/javac"; chmod +x "${_W}/root/jdk/bin/javac"
  [ -z "${2:-}" ] || : > "${_W}/root/android/$2"
  out="$(env -i PATH="${_W}/fakebin:/usr/bin:/bin" HOME="${_W}" FAKE_CURL_ROOT="${_FIX}" FAKE_CURL_KEY=basename \
    FB_ARCH="$1" FB_SKIP_WARM=1 RUNTIME_UID="$(id -u)" VERSIONS_ENV="${_W}/fb.env" JAVA_HOME="${_W}/root/jdk" \
    ANDROID_PAYLOAD_DIR="${_W}/root/android" FLUTTER_ROOT="${_W}/flutter" FLET_HOME="${_W}/root/flet" \
    FLET_BIN_DIR="${_W}/root/bin" GRADLE_USER_HOME="${_W}/root/gradle" PUB_CACHE="${_W}/root/pub" \
    bash -c 'source "$1"; fb_install_cli() { mkdir -p "${FLET_HOME}"; echo stub-cli; }; fb_wheelhouse() { :; }; main' _ "${FB}" 2>&1)" || rc=$?
  printf '%s\nRC=%s\n' "${out}" "${rc}"
}

t_case "an amd64 install seeds every download at the path Flet reads and stages libpython per ABI"
t_needs "a POSIX Python and tar" t_posix_python
_fb_fixture
mkdir -p "${_W}/flutter/bin"; t_write_exec_stub "${_W}/flutter/bin/flutter"
_OUT="$(_fb_run amd64)"
t_assert_contains "${_OUT}" "RC=0"
t_assert_contains "${_OUT}" "OK: flet-build 1.1.4 on Flutter 3.50.1, JDK 21, ABIs arm64-v8a x86_64"
_C="${_W}/root/flet/cache"
for _f in python-build/manifest-20261027.json build-template/v1.1.4/flet-build-template.zip \
          python-build-standalone/20261026/cpython-3.14.10+20261026-x86_64-unknown-linux-gnu-install_only_stripped.tar.gz \
          python-build/v3.14.10/python-android-dart-3.14.10-x86_64.tar.gz dart-bridge/v1.11.0/libdart_bridge-android-arm64-v8a-py3.14.so \
          python-build/v3.14.10/python-android-dart-3.14.10-armeabi-v7a.tar.gz dart-bridge/v1.11.0/libdart_bridge-android-armeabi-v7a-py3.14.so; do
  t_assert_ok test -s "${_C}/${_f}"
done
t_assert_eq "elf-x86_64" "$(cat "${_W}/root/android/python/x86_64/lib/libpython3.14.so")" "the x86_64 libpython is that ABI's"
t_assert_contains "$(cat "${_W}/root/android/python/arm64-v8a/pyo3-config.txt")" "lib_dir=${_W}/root/android/python/arm64-v8a/lib"
t_assert_ok test -d "${_W}/root/gradle"
t_assert_ok test -d "${_W}/root/pub"

t_case "a CPython tarball off its checksum is refused (mutation)"
_fb_fixture
printf 'tampered' >> "${_FIX}/python-android-dart-3.14.10-x86_64.tar.gz"
t_assert_contains "$(_fb_run amd64)" "Checksum verification FAILED"

t_case "arm64, and an image without an SDK, record why there is no Flet build but still own the ENV trees"
_fb_fixture
_OUT="$(_fb_run arm64)"
t_assert_contains "${_OUT}" "RC=0"
t_assert_contains "$(cat "${_W}/root/android/.flet-build-off")" "Android SDK on amd64 only"
t_assert_ok test -d "${_W}/root/gradle"
t_assert_fails test -e "${_W}/root/flet/cache/python-build"
t_assert_contains "$(_fb_run amd64 .android-payload-off)" "no Flet Android build on amd64: this image ships no Android SDK"
t_assert_contains "$(cat "${_W}/root/android/.flet-build-off")" ".android-payload-off"

# --- image wiring ---
_ADDON_STAGE="$(sed -n '/^FROM \${SOURCE_IMAGE} AS android$/,/^FROM /p' "${ADDONF}")"

t_case "the add-on runs the installer before the emulator, with every file it reads in its script closure"
_FB_AT="$(grep -n 'bash /android-scripts/06-packaging/install-flet-build.sh' <<< "${_ADDON_STAGE}" | head -1 | cut -d: -f1)"
_EMU_AT="$(grep -n 'bash /android-scripts/06-packaging/install-android-emulator.sh' <<< "${_ADDON_STAGE}" | head -1 | cut -d: -f1)"
t_assert_ok test "${_FB_AT:-99999}" -lt "${_EMU_AT:-0}"
for _f in install-flet-build.sh flet-build-toolchain.py flet-build-shim.py flet-build.requirements.txt flet-build-android-wheels.requirements.txt; do
  t_assert_contains "$(cat "${TESTS_DIR}/../script-closures/android-addon.txt")" "06-packaging/${_f}|06-packaging/${_f}"
done

t_case "the image names the caches the warm build filled"
t_assert_contains "${_ADDON_STAGE}" $'ENV FLET_CACHE_DIR=/opt/flet/cache \\\n    GRADLE_USER_HOME=/opt/gradle \\\n    PUB_CACHE=/opt/pub-cache'

t_summary
