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
# The installer runs on a bare PATH, which lacks a python3.15 that CI unpacked elsewhere.
_PY_PATH="$(${PY} -c 'import sys; print(sys.executable)')"

_W="$(t_mktemp -d)"
_pin() { sed -n "s/^$1=//p" "${VENV}" | head -1; }
_sha() { sha256sum "$1" | cut -d' ' -f1; }
_tool() { ${PY} -I "${TOOL}" "$@" 2>&1; echo "RC=$?"; }

t_case "every Flet pin is in versions.env, each checksum a sha256"
for _k in FLET_BUILD_VERSION FLET_PYTHON_BUILD_DATE PYTHON_VERSION FLET_DART_BRIDGE_VERSION; do
  t_assert_eq 1 "$(_pin "${_k}" | grep -c .)" "${_k} is pinned"
done
_LIBS="BZIP2 LIBFFI OPENSSL SQLITE XZ ZSTD"
for _k in FLET_BUILD_TEMPLATE_SHA256 FLET_PYTHON_BUILD_MANIFEST_SHA256 FLET_PYTHON_BUILD_SOURCE_SHA256 FLET_DART_BRIDGE_SOURCE_SHA256 \
          PYTHON_TGZ_SHA256 $(for _l in ${_LIBS}; do printf 'CPYTHON_ANDROID_DEP_%s_%s_SHA256 ' "${_l}" ARM64_V8A "${_l}" X86_64; done); do
  t_assert_eq 1 "$(_pin "${_k}" | grep -cxE '[0-9a-f]{64}')" "${_k} is a sha256"
done

t_case "the flet-cli lock pins the FLET_BUILD_VERSION flet-cli and flet, every entry hashed"
_LOCK="${SCRIPTS}/06-packaging/flet-build.requirements.txt"
t_assert_contains "$(cat "${_LOCK}")" "flet-cli==$(_pin FLET_BUILD_VERSION) \\"
t_assert_contains "$(cat "${_LOCK}")" "flet==$(_pin FLET_BUILD_VERSION) \\"
t_assert_eq 0 "$(grep -E '^[a-z]' "${_LOCK}" | grep -cv ' \\$')" "no requirement line without a --hash continuation"
t_assert_contains "$(cat "${SCRIPTS}/06-packaging/flet-build-android-wheels.requirements.txt")" "flet==$(_pin FLET_BUILD_VERSION) \\"
t_assert_eq "" "$(grep '^msgpack' "${SCRIPTS}/06-packaging/flet-build-android-wheels.requirements.txt")" "no index has msgpack's Android wheel for our Python"
t_assert_eq 1 "$(grep -c '^msgpack==.* \\$' "${SCRIPTS}/06-packaging/flet-build-msgpack.requirements.txt")"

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
  printf 'dependencies:\n  cupertino_ui: 1.1.2\n  material_ui: 1.7.0\n  serious_python: 6.2.0\nflutter:\n  uses-material-design: true\n' > "${_TPL}/build/{{cookiecutter.out_dir}}/pubspec.yaml"
  printf "const templateDefaultGradleVersion = '9.5.0';\nconst templateAndroidGradlePluginVersion = '9.3.1';\nconst String templateKotlinGradlePluginVersion = '2.4.20';\n" \
    > "${_W}/flutter/packages/flutter_tools/lib/src/android/gradle_utils.dart"
  _zip_tpl
}
_patch() {
  _tool patch-template --src "${_W}/tpl.zip" --dst "${_W}/out.zip" --flutter-root "${_W}/flutter" --ndk 30.0.1 \
    --build-tools 36.0.0 --compile-sdk 36 --cmake 4.1.2 --lock "${1:-${_LOCK}}"
}
_LOCK="${SCRIPTS}/06-packaging/flet-client.pubspec.lock"
_locked() { grep -A7 "^  $1:" "${_LOCK}" | sed -n 's/^    version: "\(.*\)"/\1/p'; }
_member() { ${PY} -c 'import posixpath, sys, zipfile; print(zipfile.ZipFile(sys.argv[1]).read(posixpath.normpath(sys.argv[2])).decode())' "${_W}/out.zip" "build/{{cookiecutter.out_dir}}/android/$1"; }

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
_PIN_AT="$(grep -n 'android.ndkVersion' <<< "${_ROOT_GRADLE}" | cut -d: -f1)"
_DEP_AT="$(grep -n 'evaluationDependsOn' <<< "${_ROOT_GRADLE}" | cut -d: -f1)"
t_assert_ok test "${_PIN_AT:-99}" -lt "${_DEP_AT:-0}"

t_case "the template takes the desktop client's design packages, which ANThology's controls need (mutation)"
_PUBSPEC="$(_member ../pubspec.yaml)"
t_assert_contains "${_PUBSPEC}" $'\n'"  material_ui: $(_locked material_ui)"$'\n'
t_assert_contains "${_PUBSPEC}" $'\n'"  cupertino_ui: $(_locked cupertino_ui)"$'\n'
t_assert_contains "${_PUBSPEC}" "  serious_python: 6.2.0"
t_assert_contains "${_PUBSPEC}" $'    sqlite3:\n      source:\n        android: system\n      name_android: sqlite3_python\nflutter:\n  uses-material-design: true' "Dart's sqlite3 takes Python's library (mutation)"
printf 'packages:\n  cupertino_ui:\n    version: "1.1.8"\n' > "${_W}/short.lock"
t_assert_contains "$(_patch "${_W}/short.lock")" "locks no material_ui"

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
: > "${_W}/py/lib/libpython3.15.so"
_OUT="$(_tool pyo3-config --lib-dir "${_W}/py/lib" --python 3.15 --out "${_W}/py/pyo3-config.txt")"
t_assert_contains "${_OUT}" "RC=0"
_CFG="$(cat "${_W}/py/pyo3-config.txt")"
t_assert_contains "${_CFG}" "lib_name=python3.15"
t_assert_contains "${_CFG}" "lib_dir=${_W}/py/lib"
t_assert_contains "${_CFG}" "shared=true"
rm "${_W}/py/lib/libpython3.15.so" "${_W}/py/pyo3-config.txt"
t_assert_contains "$(_tool pyo3-config --lib-dir "${_W}/py/lib" --python 3.15 --out "${_W}/py/pyo3-config.txt")" "PyO3 would have nothing to link"
t_assert_fails test -e "${_W}/py/pyo3-config.txt"

_apk() {
  ${PY} -c 'import sys, zipfile
z = zipfile.ZipFile(sys.argv[1], "w")
for n in sys.argv[2:]: z.writestr(n, b"x")' "${_W}/app.apk" "$@"
}
t_case "the warm APK must carry Flutter, libpython and the bridge for every ABI (mutation)"
_apk lib/arm64-v8a/libflutter.so lib/arm64-v8a/libpython3.15.so lib/arm64-v8a/libdart_bridge.so \
     lib/x86_64/libflutter.so lib/x86_64/libpython3.15.so lib/x86_64/libdart_bridge.so
t_assert_contains "$(_tool apk-abis --apk "${_W}/app.apk" --python 3.15 --abi arm64-v8a --abi x86_64)" "RC=0"
_apk lib/arm64-v8a/libflutter.so lib/arm64-v8a/libpython3.15.so lib/arm64-v8a/libdart_bridge.so lib/x86_64/libflutter.so
_OUT="$(_tool apk-abis --apk "${_W}/app.apk" --python 3.15 --abi arm64-v8a --abi x86_64)"
t_assert_contains "${_OUT}" "lacks lib/x86_64/libpython3.15.so, lib/x86_64/libdart_bridge.so"
t_assert_contains "${_OUT}" "RC=1"
_apk lib/x86_64/libflutter.so lib/x86_64/libpython3.15.so lib/x86_64/libdart_bridge.so assets/flutter_assets/packages/anthology/a
_abis() { _tool apk-abis --apk "${_W}/app.apk" --python 3.15 --abi x86_64 --package "$1"; }
t_assert_contains "$(_abis anthology)" "RC=0"
t_assert_contains "$(_abis antholog)" "lacks the Flutter package antholog"

# --- the shim, over stand-in flet modules ---
_FAKE="${_W}/fake"
mkdir -p "${_FAKE}/flet" "${_FAKE}/flet_cli/utils" "${_FAKE}/flet_cli/commands"
: > "${_FAKE}/flet/__init__.py"; : > "${_FAKE}/flet_cli/__init__.py"; : > "${_FAKE}/flet_cli/utils/__init__.py"
: > "${_FAKE}/flet_cli/commands/__init__.py"
printf 'flutter_version = "3.47.9"\n' > "${_FAKE}/flet/version.py"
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
import flet.version, flet_cli.utils.android_sdk as sdk
from flet_cli.commands import build_base
def main():
    cmd = build_base.BaseBuildCommand()
    cmd.run(["dart", "run", "--suppress-analytics", "serious_python:main", "package"], ".")
    cmd.run(["flutter", "build", "apk"], ".")
    cmd.run(["flutter", "doctor"], ".")
    print(flet.version.flutter_version, sdk.MINIMAL_PACKAGES, os.environ.get("PIP_FIND_LINKS"))
    print(build_base.CALLS)
    print("dist", os.environ.get("SERIOUS_PYTHON_BUILD_DIST"), os.environ.get("SERIOUS_PYTHON_DART_BRIDGE_DIST"))
    print("python", os.environ.get("FLET_PYTHON_BUILD_MANIFEST"), os.environ.get("SERIOUS_PYTHON_HOST_PYTHON"))
EOF
mkdir -p "${_W}/wheels" "${_W}/pydist"
: > "${_W}/pydist/manifest.json"
printf '{"flutter_version": "3.50.1", "compile_sdk": "36", "build_tools": "36.0.0", "wheelhouse": "%s", "python_dist": "%s", "bridge_dist": "%s", "python_manifest": "%s", "host_python": "%s"}\n' \
  "${_W}/wheels" "${_W}/pydist" "${_W}/no-such" "${_W}/pydist/manifest.json" "${_W}/no-such/python" > "${_W}/flet-build.json"
_shim() { env -u PIP_FIND_LINKS -u SERIOUS_PYTHON_BUILD_DIST -u SERIOUS_PYTHON_DART_BRIDGE_DIST -u FLET_PYTHON_BUILD_MANIFEST -u SERIOUS_PYTHON_HOST_PYTHON PYTHONPATH="${_FAKE}" FLET_BUILD_CONFIG="${_W}/flet-build.json" ${PY} "${SHIM}" 2>&1; }

t_case "the shim hands Flet the image's Flutter and SDK packages (mutation)"
_OUT="$(_shim)"
t_assert_contains "${_OUT}" "3.50.1 ['platform-tools', 'platforms;android-36', 'build-tools;36.0.0']"

t_case "the shim resolves pub from the cache before serious_python and before the build, and points pip at the wheelhouse (mutation)"
t_needs "a POSIX Python" t_posix_python
t_assert_contains "${_OUT}" "[['flutter', 'pub', 'get', '--offline'], ['dart', 'run', '--suppress-analytics', 'serious_python:main', 'package'], ['flutter', 'pub', 'get', '--offline'], ['flutter', 'build', 'apk'], ['flutter', 'doctor']]"
t_assert_contains "${_OUT}" "${_W}/wheels"
t_assert_contains "${_OUT}" "dist ${_W}/pydist None"
t_assert_contains "${_OUT}" "python ${_W}/pydist/manifest.json None"
rm -rf "${_W:?}/wheels"
t_assert_contains "$(_shim)" "build-tools;36.0.0'] None"

# --- our own Python: its manifest row, serious_python's tables and the packed archive ---
t_case "the manifest gets a default row for our Python, and says when Flet publishes that minor itself"
t_needs "a POSIX Python" t_posix_python
printf '{"default_python_version": "3.14", "dart_bridge_version": "1.12.0", "release": "20261027", "pythons": {"3.14": {"full_version": "3.14.10", "standalone_release_date": "20261026", "pyodide_version": "314.0.8", "pyodide_platform_tag": "pyemscripten-2026.0-wasm32", "android_abis": ["arm64-v8a", "x86_64", "armeabi-v7a"], "prerelease": false}}}' > "${_W}/upstream.json"
_manifest() { _tool python-manifest --src "$1" --dst "${_W}/manifest.json" --python 3.15.9 --abi arm64-v8a --abi x86_64; }
_OUT="$(_manifest "${_W}/upstream.json")"
t_assert_contains "${_OUT}" "RC=0"
t_assert_eq 0 "$(grep -c NOTE <<< "${_OUT}")"
t_assert_eq "3.15 3.15.9 arm64-v8a,x86_64 3.14.10" "$(${PY} -c 'import json, sys
m = json.load(open(sys.argv[1])); p = m["pythons"]
print(m["default_python_version"], p["3.15"]["full_version"], ",".join(p["3.15"]["android_abis"]), p["3.14"]["full_version"])' "${_W}/manifest.json")"
cp "${_W}/manifest.json" "${_W}/again.json"
t_assert_contains "$(_manifest "${_W}/again.json")" "NOTE: Flet publishes Python 3.15 for Android now"

_pub_fixture() {
  local dart="$1/hosted/pub.dev/serious_python-6.2.0/lib/src" android="$1/hosted/pub.dev/serious_python_android-6.2.0/android"
  mkdir -p "${dart}" "${android}"
  printf 'const defaultPythonVersion = "3.14";\nconst pythonReleases = <String, PythonRelease>{\n  "3.14": PythonRelease(\n    standaloneVersion: "3.14.10",\n  ),\n};\n' > "${dart}/python_versions.dart"
  printf 'default_python_version=3.14\n3.14.full_version=3.14.10\n3.14.android_abis=arm64-v8a,x86_64,armeabi-v7a\n' > "${android}/python_versions.properties"
}
_tables() { _tool python-tables --manifest "${_W}/manifest.json" --pub-cache "$1" --version 6.2.0; }
t_case "both tables of the cached serious_python name our Python beside upstream's, once however often it runs"
_pub_fixture "${_W}/pub"
t_assert_contains "$(_tables "${_W}/pub")" "RC=0"
t_assert_contains "$(_tables "${_W}/pub")" "RC=0"
_DART="$(cat "${_W}/pub/hosted/pub.dev/serious_python-6.2.0/lib/src/python_versions.dart")"
t_assert_contains "${_DART}" 'const defaultPythonVersion = "3.15";'
t_assert_contains "${_DART}" $'  "3.15": PythonRelease(\n    standaloneVersion: "3.15.9",'
t_assert_contains "${_DART}" $'    androidAbis: ["arm64-v8a", "x86_64"],\n    prerelease: false,\n  ),\n};'
t_assert_eq 2 "$(grep -c ': PythonRelease($' <<< "${_DART}")"
t_assert_eq $'default_python_version=3.15\n3.14.full_version=3.14.10\n3.14.android_abis=arm64-v8a,x86_64,armeabi-v7a\n3.15.full_version=3.15.9\n3.15.android_abis=arm64-v8a,x86_64' \
  "$(cat "${_W}/pub/hosted/pub.dev/serious_python_android-6.2.0/android/python_versions.properties")"

t_case "a serious_python whose table reads differently is refused (mutation)"
_pub_fixture "${_W}/pub"
sed -i 's/defaultPythonVersion/standardPython/' "${_W}/pub/hosted/pub.dev/serious_python-6.2.0/lib/src/python_versions.dart"
t_assert_contains "$(_tables "${_W}/pub")" "0 times, want 1"
t_assert_contains "$(_tables "${_W}/none")" "ERROR: no ${_W}/none/hosted/pub.dev/serious_python-6.2.0"

# _pack <tarball> <libpython minor> <module...>: an archive as package-for-dart.sh writes it.
cat > "${_W}/pack.py" <<'EOF'
import io, sys, tarfile, zipfile
out, abi, *modules = sys.argv[1:]
bundle = io.BytesIO()
with zipfile.ZipFile(bundle, "w") as z:
    for m in modules:
        z.writestr(f"modules/{m}.cpython-315-android.so", b"x")
files = {f"libpython3.15.so": f"elf-{abi}".encode(), "libpythonbundle.so": bundle.getvalue()}
files.update({f"lib{n}_python.so": b"x" for n in ("crypto", "ssl", "sqlite3")})
# Many members after libpython, as upstream's: a grep -m1 pipe closed on tar mid-listing, and pipefail called it missing.
files.update({f"stdlib/module-{i:04d}-with-a-long-enough-name.py": b"" for i in range(3000)})
with tarfile.open(out, "w:gz") as tar:
    for name, data in files.items():
        info = tarfile.TarInfo("./" + name)
        info.size = len(data)
        tar.addfile(info, io.BytesIO(data))
EOF
_MODULES="$(sed -n 's/^FB_PYTHON_MODULES=(\(.*\))$/\1/p' "${SCRIPTS}/06-packaging/flet-build-python.sh")"
t_case "a packed Python without a module its build dropped is refused (mutation)"
_dist() { _tool python-dist --python 3.15 --tarball "${_W}/dist.tar.gz" --module _ssl --module _decimal; }
${PY} "${_W}/pack.py" "${_W}/dist.tar.gz" x _ssl _decimal
t_assert_contains "$(_dist)" "RC=0"
${PY} "${_W}/pack.py" "${_W}/dist.tar.gz" x _ssl _decimal2
t_assert_contains "$(_dist)" "dist.tar.gz lacks _decimal"
t_assert_contains "${_MODULES}" "_decimal"

# --- install-flet-build.sh over fixtures behind a fake curl ---
_FIX="${_W}/fixtures"
mkdir -p "${_FIX}"
t_fake_curl "${_W}/fakebin"
# _src_tar <file> <dir>: <dir> as the only top directory of a source archive.
_src_tar() { tar -czf "${_FIX}/$1" -C "${_W}/src" "$2"; }
_fb_fixture() {
  local lib tag abi cp="${_W}/src/Python-3.15.9/Platforms/Android"
  _tpl_fixture
  cp "${_W}/tpl.zip" "${_FIX}/flet-build-template.zip"
  cp "${_W}/upstream.json" "${_FIX}/manifest.json"
  rm -rf "${_W:?}/src"; mkdir -p "${cp}" "${_W}/src/python-build-20261027/android" "${_W}/src/dart-bridge-1.12.0/android" "${_W}/ndk"
  printf 'ndk_version=27.3.1\n' > "${cp}/android-env.sh"
  {
    printf 'import os, sys\nfrom pathlib import Path\nDEPS = [\n'
    for lib in ${_LIBS}; do printf '    "%s-1.0-1",\n' "${lib,,}"; done
    cat <<'EOF'
]
command, *rest = sys.argv[1:]
assert (Path(os.environ["ANDROID_HOME"]) / "ndk/27.3.1").is_dir()
with open(os.environ["FAKE_CALLS"], "a") as calls:
    print(*sys.argv[1:], "api", os.environ["ANDROID_API_LEVEL"], "arch", os.environ.get("TARGET_ARCH", "unset"), file=calls)
if command == "make-build":
    Path("cross-build/build").mkdir(parents=True)
    Path("cross-build/build/python").touch()
if command == "make-host":
    assert len(list(Path(os.environ["CACHE_DIR"]).glob(f"*-1.0-1-{rest[0]}.tar.gz"))) == 6
    Path("cross-build", rest[0], "prefix/lib").mkdir(parents=True)
EOF
  } > "${cp}/__main__.py"
  _src_tar Python-3.15.9.tgz Python-3.15.9
  printf '#!/bin/bash\nset -eu\n[ -d "$1/android/$3/python-$2/lib" ] && command -v python3.15 >/dev/null\nmkdir -p dist\n%s "%s" "dist/python-android-dart-$2-$3.tar.gz" "$3" %s\n' \
    "${_PY_PATH}" "${_W}/pack.py" "${1:-${_MODULES}}" > "${_W}/src/python-build-20261027/android/package-for-dart.sh"
  _src_tar 20261027.tar.gz python-build-20261027
  printf '#!/bin/bash\nprintf "bridge-%%s" "$2" > "$3/libdart_bridge-android-$2-py3.15.so"\n' > "${_W}/src/dart-bridge-1.12.0/android/build.sh"
  _src_tar v1.12.0.tar.gz dart-bridge-1.12.0
  {
    printf 'FLET_BUILD_VERSION=1.1.4\nFLET_PYTHON_BUILD_DATE=20261027\nPYTHON_VERSION=3.15.9\nFLET_DART_BRIDGE_VERSION=1.12.0\nFLUTTER_VERSION=3.50.1\n'
    printf 'ANDROID_NDK_VERSION=30.0.1\nANDROID_BUILD_TOOLS=36.0.0\nANDROID_COMPILE_SDK=36\nANDROID_CMAKE_VERSION=4.1.2\n'
    printf 'FLET_BUILD_TEMPLATE_SHA256=%s\n' "$(_sha "${_FIX}/flet-build-template.zip")"
    printf 'FLET_PYTHON_BUILD_MANIFEST_SHA256=%s\n' "$(_sha "${_FIX}/manifest.json")"
    printf 'PYTHON_TGZ_SHA256=%s\n' "$(_sha "${_FIX}/Python-3.15.9.tgz")"
    printf 'FLET_PYTHON_BUILD_SOURCE_SHA256=%s\n' "$(_sha "${_FIX}/20261027.tar.gz")"
    printf 'FLET_DART_BRIDGE_SOURCE_SHA256=%s\n' "$(_sha "${_FIX}/v1.12.0.tar.gz")"
    for lib in ${_LIBS}; do
      tag="${lib,,}-1.0-1"
      printf 'CPYTHON_ANDROID_DEP_%s_TAG=%s\n' "${lib}" "${tag}"
      for abi in ARM64_V8A:aarch64 X86_64:x86_64; do
        printf '%s %s' "${lib}" "${abi}" > "${_FIX}/${tag}-${abi#*:}-linux-android.tar.gz"
        printf 'CPYTHON_ANDROID_DEP_%s_%s_SHA256=%s\n' "${lib}" "${abi%%:*}" "$(_sha "${_FIX}/${tag}-${abi#*:}-linux-android.tar.gz")"
      done
    done
  } > "${_W}/fb.env"
}
# _fb_run <arch>: the installer into a throwaway root, venv and wheelhouse stubbed, no warm build.
_fb_run() {
  local rc=0 out
  rm -rf "${_W:?}/root"; mkdir -p "${_W}/root/android" "${_W}/root/jdk/bin"
  printf '#!/bin/sh\necho "javac 21.0.13" >&2\n' > "${_W}/root/jdk/bin/javac"; chmod +x "${_W}/root/jdk/bin/javac"
  [ -z "${2:-}" ] || : > "${_W}/root/android/$2"
  # The image's Python: a venv is one empty file here, and anything else runs on the host's.
  printf '#!/bin/sh\nif [ "$1" = -m ]; then mkdir -p "$3/bin" && : > "$3/bin/python"; else exec %s "$@"; fi\n' "${_PY_PATH}" > "${_W}/root/python3"
  chmod +x "${_W}/root/python3"
  : > "${_W}/calls"
  out="$(env -i PATH="${_W}/fakebin:/usr/bin:/bin" HOME="${_W}" FAKE_CURL_ROOT="${_FIX}" FAKE_CURL_KEY=basename \
    TARGET_ARCH=amd64 ANDROID_API_LEVEL=34 ANDROID_NDK_HOME="${_W}/ndk" FAKE_CALLS="${_W}/calls" FB_PYTHON="${_W}/root/python3" \
    FB_ARCH="$1" FB_SKIP_WARM=1 RUNTIME_UID="$(id -u)" VERSIONS_ENV="${_W}/fb.env" JAVA_HOME="${_W}/root/jdk" \
    ANDROID_PAYLOAD_DIR="${_W}/root/android" FLUTTER_ROOT="${_W}/flutter" FLET_HOME="${_W}/root/flet" \
    FLET_BIN_DIR="${_W}/root/bin" GRADLE_USER_HOME="${_W}/root/gradle" PUB_CACHE="${_W}/root/pub" \
    bash -c 'source "$1"; fb_install_cli() { mkdir -p "${FLET_HOME}"; echo stub-cli; }; fb_wheelhouse() { :; }; main' _ "${FB}" 2>&1)" || rc=$?
  printf '%s\nRC=%s\n' "${out}" "${rc}"
}

t_case "an amd64 install builds Python and the bridge per ABI where Flet reads them, and stages libpython"
t_needs "a POSIX Python and tar" t_posix_python
_fb_fixture
mkdir -p "${_W}/flutter/bin"; t_write_exec_stub "${_W}/flutter/bin/flutter"
_pub_fixture "${_W}/pub-upstream"
printf '#!/bin/sh\n[ "$*" = "pub cache add $4 --version 6.2.0" ] && mkdir -p "$PUB_CACHE" && cp -r "%s/hosted" "$PUB_CACHE/"\n' "${_W}/pub-upstream" > "${_W}/flutter/bin/dart"
chmod +x "${_W}/flutter/bin/dart"
_OUT="$(_fb_run amd64)"
t_assert_contains "${_OUT}" "RC=0"
t_assert_contains "${_OUT}" "OK: flet-build 1.1.4, Python 3.15.9 on Flutter 3.50.1, JDK 21, ABIs arm64-v8a x86_64"
_C="${_W}/root/flet/cache"
for _f in python-build/manifest.json build-template/v1.1.4/flet-build-template.zip \
          python-build/v3.15.9/python-android-dart-3.15.9-arm64-v8a.tar.gz python-build/v3.15.9/python-android-dart-3.15.9-x86_64.tar.gz; do
  t_assert_ok test -s "${_C}/${_f}"
done
t_assert_eq "bridge-arm64-v8a" "$(cat "${_C}/dart-bridge/v1.12.0/libdart_bridge-android-arm64-v8a-py3.15.so")"
t_assert_eq "elf-x86_64" "$(cat "${_W}/root/android/python/x86_64/lib/libpython3.15.so")" "the x86_64 libpython is that ABI's"
t_assert_contains "$(cat "${_W}/root/android/python/arm64-v8a/pyo3-config.txt")" "lib_dir=${_W}/root/android/python/arm64-v8a/lib"
t_assert_contains "$(cat "${_W}/root/pub/hosted/pub.dev/serious_python_android-6.2.0/android/python_versions.properties")" "3.15.full_version=3.15.9"
t_assert_ok test -e "${_W}/root/flet/host-python/bin/python"
t_assert_ok test -d "${_W}/root/gradle"
t_assert_ok test -d "${_W}/root/pub"

t_case "CPython's tooling runs for API 24 without the image's TARGET_ARCH, and builds _decimal (mutation)"
t_assert_eq $'configure-build api 24 arch unset\nmake-build api 24 arch unset
configure-host aarch64-linux-android -- --with-system-libmpdec=no api 24 arch unset\nmake-host aarch64-linux-android api 24 arch unset
configure-host x86_64-linux-android -- --with-system-libmpdec=no api 24 arch unset\nmake-host x86_64-linux-android api 24 arch unset' "$(cat "${_W}/calls")"

t_case "a library that CPython asks for and versions.env does not pin stops the build before it compiles (mutation)"
sed -i 's/^CPYTHON_ANDROID_DEP_ZSTD_TAG=.*/CPYTHON_ANDROID_DEP_ZSTD_TAG=zstd-0.9-1/' "${_W}/fb.env"
for _a in aarch64 x86_64; do cp "${_FIX}/zstd-1.0-1-${_a}-linux-android.tar.gz" "${_FIX}/zstd-0.9-1-${_a}-linux-android.tar.gz"; done
_OUT="$(_fb_run amd64)"
t_assert_contains "${_OUT}" "ERROR: CPython 3.15.9 asks for 'bzip2-1.0-1 libffi-1.0-1 openssl-1.0-1 sqlite-1.0-1 xz-1.0-1 zstd-1.0-1', versions.env pins"
t_assert_eq "" "$(cat "${_W}/calls")"

t_case "a packed Python that lost a module stops the install, and a CPython off its checksum is refused (mutation)"
_fb_fixture "_ssl _ctypes"
t_assert_contains "$(_fb_run amd64)" "lacks _bz2, _decimal"
_fb_fixture
printf 'tampered' >> "${_FIX}/Python-3.15.9.tgz"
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

# --- ANThology's controls ---
_ANT="${_W}/ANThology"
mkdir -p "${_ANT}/lib/src" "${_ANT}/assets/fonts" "${_ANT}/packages/anthology_flet/lib"
printf 'name: anthology\n' > "${_ANT}/pubspec.yaml"
printf 'class A {}\n' > "${_ANT}/lib/src/a.dart"
printf 'font' > "${_ANT}/assets/fonts/F.ttf"
printf 'name: anthology_flet\ndependencies:\n  anthology:\n    path: ../..\n' > "${_ANT}/packages/anthology_flet/pubspec.yaml"
printf 'class Extension {}\n' > "${_ANT}/packages/anthology_flet/lib/anthology_flet.dart"
_wheel() { _tool anthology-wheel --anthology "${_ANT}" --out "${_W}/wheels" --version 0.1.0; }

t_case "ANThology's controls become a wheel that Flet reads as one extension, ANThology beside them (mutation)"
t_assert_contains "$(_wheel)" "anthology_flet-0.1.0-py3-none-any.whl holds 5 files"
rm -rf "${_W}/site"; ${PY} -m zipfile -e "${_W}/wheels/anthology_flet-0.1.0-py3-none-any.whl" "${_W}/site"
_EXT="${_W}/site/flutter/anthology_flet"
t_assert_contains "$(cat "${_EXT}/pubspec.yaml")" "path: anthology"
t_assert_ok test -s "${_EXT}/lib/anthology_flet.dart"
for _f in pubspec.yaml lib/src/a.dart assets/fonts/F.ttf; do t_assert_ok test -s "${_EXT}/anthology/${_f}"; done
t_assert_eq "" "$(find "${_W}/site/flutter" -mindepth 1 -maxdepth 1 ! -name anthology_flet)" "Flet takes every folder here for an extension"
t_assert_eq 8 "$(wc -l < "${_W}/site/anthology_flet-0.1.0.dist-info/RECORD")"

t_case "an ANThology whose controls name it another way is refused (mutation)"
sed -i 's#path: ../..#path: ../../core#' "${_ANT}/packages/anthology_flet/pubspec.yaml"
t_assert_contains "$(_wheel)" "no longer names ANThology by path: ../.."

t_case "the warm build takes ANThology's controls from the client's pinned commit, and its APK must hold them"
_WARM="$(bash -c 'source "$1"; declare -f fb_anthology_wheel fb_warm fc_anthology' _ "${FB}")"
t_assert_contains "${_WARM}" 'anthology_flet==0.1.0'
t_assert_contains "${_WARM}" 'fb_anthology_wheel "${work}"'
t_assert_contains "${_WARM}" 'ANThology/archive/${ANTHOLOGY_COMMIT}.tar.gz'
t_assert_contains "${_WARM}" '--package anthology'

# --- image wiring ---
_ADDON_STAGE="$(sed -n '/^FROM \${SOURCE_IMAGE} AS android$/,/^FROM /p' "${ADDONF}")"

t_case "the add-on runs the installer before the emulator, with every file it reads in its script closure"
_FB_AT="$(grep -n 'bash /android-scripts/06-packaging/install-flet-build.sh' <<< "${_ADDON_STAGE}" | head -1 | cut -d: -f1)"
_EMU_AT="$(grep -n 'bash /android-scripts/06-packaging/install-android-emulator.sh' <<< "${_ADDON_STAGE}" | head -1 | cut -d: -f1)"
t_assert_ok test "${_FB_AT:-99999}" -lt "${_EMU_AT:-0}"
for _f in install-flet-build.sh flet-build-python.sh flet-build-toolchain.py flet-build-shim.py flet-build.requirements.txt \
          flet-build-android-wheels.requirements.txt flet-build-msgpack.requirements.txt \
          install-flet-client.sh flet-client.pubspec.lock; do
  t_assert_contains "$(cat "${TESTS_DIR}/../script-closures/android-addon.txt")" "06-packaging/${_f}|06-packaging/${_f}"
done

t_case "the step installs rsync first, which Flet's packing script calls and the image lacks"
_RSYNC_AT="$(grep -n 'apt-get install .* rsync;' <<< "${_ADDON_STAGE}" | head -1 | cut -d: -f1)"
t_assert_ok test "${_RSYNC_AT:-99999}" -lt "${_FB_AT:-0}"

t_case "the image names the caches the warm build filled"
t_assert_contains "${_ADDON_STAGE}" $'ENV FLET_CACHE_DIR=/opt/flet/cache \\\n    GRADLE_USER_HOME=/opt/gradle \\\n    PUB_CACHE=/opt/pub-cache'

t_summary
