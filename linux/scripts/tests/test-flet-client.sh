#!/usr/bin/env bash
# CON102's Flet client: the source pin, the core-only trim, the committed pub lock per arch, the installer, its licence record and the image wiring; not covered: the real flutter build's NOTICES.Z, which a fake writes here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
PACKAGING="${SCRIPTS}/06-packaging"
FC="${PACKAGING}/install-flet-client.sh"
TRIM="${PACKAGING}/flet-client-trim.py"
VENV="${SCRIPTS}/01-core/versions.env"
PKGF="${SCRIPTS}/../Dockerfile.package"
PY="${PREFLIGHT_PYTHON:-python3}"

_W="$(t_mktemp -d)"
_pin() { sed -n "s/^$1=//p" "${VENV}" | head -1; }
_trim() { ${PY} -I "${TRIM}" --client "$1" 2>&1; echo "RC=$?"; }

t_case "the client source is pinned to FLET_BUILD_VERSION's archive by sha256"
t_assert_eq 1 "$(_pin FLET_CLIENT_SOURCE_SHA256 | grep -cxE '[0-9a-f]{64}')" "FLET_CLIENT_SOURCE_SHA256 is a sha256"
t_assert_contains "$(cat "${FC}")" 'archive/refs/tags/v${FLET_BUILD_VERSION}.tar.gz'

t_case "ANThology's source is pinned to a commit and that archive's sha256"
t_assert_eq 1 "$(_pin ANTHOLOGY_COMMIT | grep -cxE '[0-9a-f]{40}')" "ANTHOLOGY_COMMIT is a commit, not a branch"
t_assert_eq 1 "$(_pin ANTHOLOGY_SOURCE_SHA256 | grep -cxE '[0-9a-f]{64}')" "ANTHOLOGY_SOURCE_SHA256 is a sha256"

t_case "one Flet release for the SDK pin, the image's client and the Windows arm64 wheel store (CON108)"
_FV="$(sed -n 's/^FLET_VERSION=//p' "${SCRIPTS}/01-core/tool-pins.env")"
t_assert_eq "${_FV}" "$(_pin FLET_BUILD_VERSION)" "the client speaks the protocol of the SDK consumers pin"
t_assert_contains "$(_pin PYTEST_WINDOWS_ARM64_FLET_URL)" "/flet-${_FV}-py3-none-any.whl"
t_assert_contains "$(_pin PYTEST_WINDOWS_ARM64_FLET_DESKTOP_URL)" "/flet_desktop-${_FV}-py3-none-any.whl"

# _png <file> <width> <height>: a PNG's signature and size, all the trim reads of an icon.
_png() { ${PY} -I -c 'import struct, sys; open(sys.argv[1], "wb").write(b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR" + struct.pack(">II", int(sys.argv[2]), int(sys.argv[3])) + b"pixels")' "$@"; }

# _client <dir>: Flet's client/ as v1.1.4 lays it out, one import split over two lines and one alias unlike its package; the runners name it.
_client() {
  mkdir -p "$1/lib" "$1/linux/icons/hicolor/512x512/apps" "$1/windows/runner/resources"
  printf 'gtk_header_bar_set_title(header_bar, "flet");\ngtk_window_set_title(window, "flet");\ng_set_prgname(APPLICATION_ID);\n' > "$1/linux/my_application.cc"
  printf "Flet's icon\n" | tee "$1/linux/app_icon.png" "$1/windows/runner/resources/app_icon.ico" > "$1/linux/icons/hicolor/512x512/apps/com.appveyor.flet.png"
  printf 'if (!window.Create(L"Flet", origin, size)) {\r\n' > "$1/windows/runner/main.cpp"
  printf 'VALUE "CompanyName", "Appveyor Systems Inc."\r\nVALUE "FileDescription", "Flet description" "\\0"\r\nVALUE "ProductName", "Flet" "\\0"\r\n' > "$1/windows/runner/Runner.rc"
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

t_case "the trim drops every extension of Flet, adds ANThology's and makes core flet a direct dependency (mutation)"
t_needs "a POSIX Python" t_posix_python
_client "${_W}/c"
_OUT="$(_trim "${_W}/c")"
t_assert_contains "${_OUT}" "dropped 3 extensions: flet_ads flet_audio flet_color_pickers"
t_assert_contains "${_OUT}" "RC=0"
_PS="$(cat "${_W}/c/pubspec.yaml")"
t_assert_contains "${_PS}" $'dependencies:\n  anthology_flet:\n    path: ../ANThology/packages/anthology_flet\n  flet:\n    path: ../packages/flet\n  flutter:'
t_assert_eq 0 "$(grep -c 'flet_ads\|flet_audio\|flet_color_pickers' "${_W}/c/pubspec.yaml")" "no extension path dep is left"
t_assert_contains "${_PS}" $'dev_dependencies:\n  flet_integration_test:' "dev_dependencies keep the integration-test driver"
t_assert_contains "${_PS}" $'  integration_test:\n    sdk: flutter'
_MD="$(cat "${_W}/c/lib/main.dart")"
t_assert_eq 0 "$(grep -v anthology_flet "${_W}/c/lib/main.dart" | grep -c 'flet_\|Extension()')" "no extension import or row of Flet's is left"
t_assert_contains "${_MD}" $'import \'package:anthology_flet/anthology_flet.dart\' as anthology_flet;\nimport \'package:flet/flet.dart\';\nimport \'package:flutter/widgets.dart\';'
t_assert_contains "${_MD}" $'List<FletExtension> extensions = [\n    anthology_flet.Extension(),\n  ];'
t_assert_contains "${_PS}" $'\nhooks:\n  user_defines:\n    sqlite3:\n      source: system' "the client bundles no SQLite of its own (mutation)"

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
_client "${_W}/list"
sed -i 's/List<FletExtension> extensions/final extensions/' "${_W}/list/lib/main.dart"
t_assert_contains "$(_trim "${_W}/list")" "no list of extensions" "a client that would come out without ANThology (mutation)"
_client "${_W}/hooks"
printf 'hooks:\n  user_defines: {}\n' >> "${_W}/hooks/pubspec.yaml"
t_assert_contains "$(_trim "${_W}/hooks")" "has hooks of its own"

# _app <key: value, ...>: an app.json beside its icon, in an app's checkout.
mkdir -p "${_W}/app/images" "${_W}/app/packaging"
_png "${_W}/app/images/logo.png" 256 256
_app() { printf '{%s}\n' "$1" > "${_W}/app/packaging/app.json"; }
_brand() { ${PY} -I "${TRIM}" --client "$1" --app "${_W}/app/packaging/app.json" --root "${_W}/app" 2>&1; echo "RC=$?"; }

t_case "an app's client carries the app's name, command and icon on Linux and Windows, and Flet stays its maker (mutation)"
t_needs "a POSIX Python" t_posix_python
_app '"name": "Demo App", "gui_script": "demo", "scripts": ["other"], "icon": "images/logo.png"'
_client "${_W}/named"
_OUT="$(_brand "${_W}/named")"
t_assert_contains "${_OUT}" "named Demo App, with its icon"
t_assert_contains "${_OUT}" "RC=0"
t_assert_eq 'gtk_header_bar_set_title(header_bar, "Demo App");
gtk_window_set_title(window, "Demo App");
g_set_prgname("demo");' "$(cat "${_W}/named/linux/my_application.cc")" "the window's title and class"
t_assert_ok cmp -s "${_W}/app/images/logo.png" "${_W}/named/linux/app_icon.png"
t_assert_eq "./hicolor/256x256/apps/demo.png" "$(cd "${_W}/named/linux/icons" && find . -type f)" "no icon of Flet's is left"
t_assert_eq $'if (!window.Create(L"Demo App", origin, size)) {\r' "$(cat "${_W}/named/windows/runner/main.cpp")" "a Windows source keeps its line ends"
_RC_FILE="$(cat "${_W}/named/windows/runner/Runner.rc")"
t_assert_contains "${_RC_FILE}" '"FileDescription", "Demo App"' "what the taskbar shows"
t_assert_contains "${_RC_FILE}" '"ProductName", "Demo App"'
t_assert_contains "${_RC_FILE}" '"CompanyName", "Appveyor Systems Inc."' "the program is still Flet's"
_ICO="${_W}/named/windows/runner/resources/app_icon.ico"
t_assert_eq "00 00 01 00 01 00 00 00 00 00 01 00 20 00 1e 00 00 00 16 00 00 00" "$(head -c 22 "${_ICO}" | od -An -v -tx1 | xargs)" "one 256-pixel image of 30 bytes, 22 bytes in"
t_assert_ok cmp -s "${_W}/app/images/logo.png" <(tail -c +23 "${_ICO}")
_app '"name": "Demo", "scripts": ["first", "second"], "icon": "images/logo.png"'
_client "${_W}/first"
t_assert_contains "$(_brand "${_W}/first")" "RC=0"
t_assert_contains "$(cat "${_W}/first/linux/my_application.cc")" 'g_set_prgname("first")' "the first script without a gui_script, as the packages take it"

t_case "a client without a usable name or icon, or of another layout, is refused (mutation)"
_png "${_W}/app/images/wide.png" 256 128
_png "${_W}/app/images/large.png" 512 512
printf 'no image\n' > "${_W}/app/images/text.png"
while IFS='|' read -r _json _want; do
  _app "${_json}"
  _client "${_W}/refused"
  _OUT="$(_brand "${_W}/refused")"
  t_assert_contains "${_OUT}" "${_want}" "${_json}"
  t_assert_contains "${_OUT}" "RC=1" "${_json}"
  t_assert_contains "$(cat "${_W}/refused/linux/my_application.cc")" "g_set_prgname(APPLICATION_ID)" "nothing is renamed"
done <<'EOF'
"name": "Demo", "gui_script": "demo"|names no icon
"name": "De\"mo", "gui_script": "demo", "icon": "images/logo.png"|names the app
"name": "Demo", "icon": "images/logo.png"|and its command ''
"name": "Demo", "gui_script": "demo", "icon": "images/wide.png"|is no square PNG of 1 to 256 pixels
"name": "Demo", "gui_script": "demo", "icon": "images/large.png"|is no square PNG of 1 to 256 pixels
"name": "Demo", "gui_script": "demo", "icon": "images/text.png"|is no square PNG of 1 to 256 pixels
EOF
_app '"name": "Demo", "gui_script": "demo", "icon": "images/logo.png"'
_client "${_W}/renamed"
printf 'g_set_prgname("own");\n' > "${_W}/renamed/linux/my_application.cc"
t_assert_contains "$(_brand "${_W}/renamed")" 'linux/my_application.cc holds "flet" 0 times, not 2'

# _lock_read <lock>: each package whose own block lacks a source, a version or, when hosted, a sha256; then how many packages the lock holds.
_lock_read() {
  ${PY} -I -c 'import re, sys
blocks = re.findall(r"^  (\w+):\n((?:    .*\n)+)", open(sys.argv[1], encoding="utf-8").read(), re.M)
for name, block in blocks:
    needs = [r"^    source: \w+$", r"^    version: \"[^\"]+\"$"]
    if "    source: hosted\n" in block:
        needs.append(r"^      sha256: \"?[0-9a-f]{64}\"?$")
    if not all(re.search(need, block, re.M) for need in needs):
        print("incomplete:", name)
print("packages:", len(blocks))' "$1"
}

for _lock in flet-client.pubspec.lock flet-client.riscv64.pubspec.lock; do
  t_case "${_lock} holds core flet at FLET_BUILD_VERSION, a sha256 in each hosted package's own block, and ANThology as the one extension (mutation)"
  t_needs "a POSIX Python" t_posix_python
  t_assert_contains "$(cat "${PACKAGING}/${_lock}")" "  flet:
    dependency: \"direct main\"
    description:
      path: \"../packages/flet\"
      relative: true
    source: path
    version: \"$(_pin FLET_BUILD_VERSION)\""
  t_assert_eq "packages: $(grep -cE '^  [a-z0-9_]+:$' "${PACKAGING}/${_lock}")" "$(_lock_read "${PACKAGING}/${_lock}")" "every package is complete"
  t_assert_eq "  flet:   flet_integration_test:" "$(grep -oE '^  flet[a-z0-9_]*:$' "${PACKAGING}/${_lock}" | paste -sd ' ')" "Flet's own packages, no extension"
  t_assert_contains "$(cat "${PACKAGING}/${_lock}")" '      path: "../ANThology/packages/anthology_flet"' "ANThology comes from its pinned source"
done

# --- install-flet-client.sh over a fixture archive behind a fake curl ---
_FIX="${_W}/fix"
mkdir -p "${_FIX}" "${_W}/src/flet-1.1.4/packages/flet" "${_W}/flutter/bin/cache"
_client "${_W}/src/flet-1.1.4/client"
printf 'Apache fixture\n' > "${_W}/src/flet-1.1.4/LICENSE"
tar -czf "${_FIX}/v1.1.4.tar.gz" -C "${_W}/src" flet-1.1.4
_AC="$(printf 'a%.0s' $(seq 40))"
mkdir -p "${_W}/src/ANThology-${_AC}/packages/anthology_flet"
printf 'name: anthology_flet\n' > "${_W}/src/ANThology-${_AC}/packages/anthology_flet/pubspec.yaml"
tar -czf "${_FIX}/${_AC}.tar.gz" -C "${_W}/src" "ANThology-${_AC}"
# _env <Flet's sha256> <ANThology's>: the pins the installer reads.
_env() { printf 'FLET_BUILD_VERSION=1.1.4\nFLET_CLIENT_SOURCE_SHA256=%s\nANTHOLOGY_COMMIT=%s\nANTHOLOGY_SOURCE_SHA256=%s\n' "$1" "${_AC}" "$2" > "${_W}/fc.env"; }
_FLET_SHA="$(sha256sum "${_FIX}/v1.1.4.tar.gz" | cut -d' ' -f1)"
_ANT_SHA="$(sha256sum "${_FIX}/${_AC}.tar.gz" | cut -d' ' -f1)"
t_fake_curl "${_W}/fakebin"
_REV="$(printf 'e%.0s' $(seq 40))"
printf '{"frameworkVersion": "3.50.2", "frameworkRevision": "%s"}\n' "${_REV}" > "${_W}/flutter/bin/cache/flutter.version.json"
# A flutter that logs its calls, leaves the outputs a real build would, and fails the one call FAKE_FLUTTER_FAIL names.
cat > "${_W}/flutter/bin/flutter" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_FLUTTER_LOG}"
printf 'TAR_OPTIONS=%s\n' "${TAR_OPTIONS:-unset}" >> "${FAKE_FLUTTER_LOG}.tar"
if [ "$2 $3" = "${FAKE_FLUTTER_FAIL}" ]; then exit 1; fi
[ -s ../ANThology/packages/anthology_flet/pubspec.yaml ] || { echo "no ANThology beside the client" >&2; exit 1; }
ls -A ../ANThology > "${FAKE_FLUTTER_LOG}.anthology"
case "$2 $3" in
  "pub get") if [ "${4:-}" != --enforce-lockfile ]; then if [ -n "${FAKE_RESOLVED:-}" ]; then cat "${FAKE_RESOLVED}" > pubspec.lock; else printf 'resolved afresh\n' > pubspec.lock; fi; fi ;;
  "build linux") mkdir -p build/linux/x64/release/bundle/lib build/linux/x64/release/bundle/data/flutter_assets && cp "${FAKE_FLET_ELF}" build/linux/x64/release/bundle/flet && printf 'notices\n' > build/linux/x64/release/bundle/data/flutter_assets/NOTICES.Z && cp linux/app_icon.png build/linux/x64/release/bundle/data/ ;;
  "build web") mkdir -p build/web && { [ -n "${FAKE_NO_WASM:-}" ] || printf wasm > build/web/main.dart.wasm; } && printf html > build/web/index.html ;;
esac
EOF
chmod +x "${_W}/flutter/bin/flutter"
_env "${_FLET_SHA}" "${_ANT_SHA}"
# One client ELF per image arch, by e_machine.
for _elf in amd64:62 arm64:183 riscv64:243; do
  t_fake_elf "${_W}/${_elf%:*}.elf" "${_elf#*:}"
  chmod +x "${_W}/${_elf%:*}.elf"
done

# _fc_run <arch> [VAR=value...]: the installer into a throwaway prefix, with each extra assignment in its environment; RELOCK=<out> runs its relock, APP_TREE=<checkout> its build for one app.
_fc_run() {
  local _arch="$1"
  shift
  cd "${_W}/app" || return 1
  rm -rf "${_W:?}/out" "${_W}/flutter.log" "${_W}/flutter.log.tar"
  env -i PATH="${_W}/fakebin:/usr/bin:/bin" HOME="${_W}" FAKE_CURL_ROOT="${_FIX}" FAKE_CURL_KEY=basename \
    FAKE_FLUTTER_LOG="${_W}/flutter.log" FAKE_FLET_ELF="${_W}/${_arch}.elf" FAKE_FLUTTER_FAIL="${FAKE_FLUTTER_FAIL:-}" FAKE_NO_WASM="${FAKE_NO_WASM:-}" \
    FC_ARCH="${_arch}" RUNTIME_UID="$(id -u)" VERSIONS_ENV="${_W}/fc.env" FLUTTER_ROOT="${_W}/flutter" FLET_CLIENT_DIR="${_W}/out" \
    "$@" bash "${FC}" ${RELOCK:+relock "${RELOCK}"} ${APP_TREE:+app "${_W}/out" "${APP_TREE}" "${_W}/app/packaging/app.json"} 2>&1
  echo "RC=$?"
}

t_case "an amd64 install builds both clients against the committed lock and stamps the Flutter it used"
t_needs "a POSIX Python and tar" t_posix_python
_OUT="$(_fc_run amd64)"
t_assert_contains "${_OUT}" "RC=0"
t_assert_contains "${_OUT}" "OK: Flet client flet=1.1.4 flutter=3.50.2 extensions=anthology_flet@aaaaaaaaaaaa on amd64"
t_assert_eq "flet=1.1.4 flutter=3.50.2 extensions=anthology_flet@aaaaaaaaaaaa" "$(cat "${_W}/out/BUILD")"
t_assert_ok test -x "${_W}/out/linux/flet"
t_assert_eq "Apache fixture" "$(cat "${_W}/out/linux/licenses/flet-LICENSE")" "the install records Flet's LICENSE beside the client"
t_assert_eq "notices" "$(cat "${_W}/out/linux/licenses/flutter-NOTICES.Z")" "the install records Flutter's NOTICES.Z beside it"
t_assert_eq 2 "$(tail -n +2 "${_W}/out/linux/licenses/notices.tsv" | grep -c .)" "the manifest holds one row per text"
t_assert_eq "$(sha256sum < "${_W}/out/linux/licenses/flet-LICENSE" | cut -d' ' -f1)" "$(head -n 2 "${_W}/out/linux/licenses/notices.tsv" | tail -n 1 | cut -f1)" "the manifest's first row is the LICENSE's sha256"
t_assert_ok test -s "${_W}/out/web/main.dart.wasm"
t_assert_eq "--suppress-analytics pub get --enforce-lockfile
--suppress-analytics build linux --release
--suppress-analytics build web --wasm --release" "$(cat "${_W}/flutter.log")" "pub may not re-resolve past the lock (mutation)"
t_assert_eq "3 TAR_OPTIONS=--no-same-owner" "$(sort "${_W}/flutter.log.tar" | uniq -c | sed 's/^ *//')" "every flutter call extracts without restoring owners, which rootless BuildKit cannot map (mutation)"

t_case "each arch builds against its own committed lock and stamps the Flutter it pins; relock resolves afresh and names that lock (mutation)"
# riscv64 pins a commit of main, the others a release.
for _row in amd64:flet-client.pubspec.lock:3.50.2 arm64:flet-client.pubspec.lock:3.50.2 "riscv64:flet-client.riscv64.pubspec.lock:${_REV}"; do
  IFS=: read -r _arch _lock _stamp <<< "${_row}"
  t_assert_contains "$(_fc_run "${_arch}")" "RC=0" "${_arch}"
  t_assert_eq "flet=1.1.4 flutter=${_stamp} extensions=anthology_flet@aaaaaaaaaaaa" "$(cat "${_W}/out/BUILD")" "${_arch}'s stamp"
  t_assert_ok cmp -s "${PACKAGING}/${_lock}" "${_W}/out/pubspec.lock"
  t_assert_contains "$(RELOCK="${_W}/${_arch}.lock" _fc_run "${_arch}")" \
    "OK: wrote ${_W}/${_arch}.lock for Flet 1.1.4 on Flutter ${_stamp}; commit it as ${_lock}"$'\nRC=0'
  t_assert_eq "resolved afresh" "$(cat "${_W}/${_arch}.lock")"
  t_assert_eq "--suppress-analytics pub get" "$(cat "${_W}/flutter.log")" "a relock enforces no lock and builds nothing"
done

t_case "a flutter call that fails, fails the install: no image goes on without its client (mutation)"
for _call in "pub get" "build linux" "build web"; do
  t_assert_contains "$(FAKE_FLUTTER_FAIL="${_call}" _fc_run riscv64)" "RC=1" "flutter ${_call}"
  t_assert_ok test ! -e "${_W}/out"
done

t_case "a Flutter that does not say which one it is fails the install before the long builds (mutation)"
mv "${_W}/flutter/bin/cache/flutter.version.json" "${_W}/version.json"
printf '{}\n' > "${_W}/flutter/bin/cache/flutter.version.json"
t_assert_contains "$(_fc_run riscv64)" "RC=1"
t_assert_eq "--suppress-analytics pub get --enforce-lockfile" "$(cat "${_W}/flutter.log")" "nothing is built for an unknown Flutter"
mv "${_W}/version.json" "${_W}/flutter/bin/cache/flutter.version.json"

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
for _arch in arm64 riscv64; do
  t_assert_contains "$(_fc_run "${_arch}" FAKE_FLET_ELF="${_W}/amd64.elf")" "ELF arch MISMATCH" "${_arch}"
  t_assert_ok test ! -e "${_W}/out/BUILD"
done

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
_fc_arm64() { _fc_run arm64 FLUTTER_ROOT="$(_ft_root "$@")"; }

t_case "an x86-64 frontend server in the arm64 engine archive gives way to the Dart SDK's own (mutation)"
t_assert_contains "$(_fc_arm64 google "${_W}/arm64.elf" "${_W}/amd64.elf")" "RC=0"
t_assert_ok cmp -s "${_W}/arm64.elf" "${_W}/ft-google/bin/cache/artifacts/engine/linux-arm64/frontend_server_aot.dart.snapshot"
t_assert_contains "$(_fc_arm64 right "${_W}/arm64.elf" "${_W}/arm64.elf")" "RC=0" "an archive that is right stays as it is"
t_assert_contains "$(_fc_arm64 no-file "${_W}/arm64.elf" -)" "RC=0" "an engine without the file needs nothing"
_OUT="$(_fc_arm64 wrong-sdk "${_W}/amd64.elf" "${_W}/amd64.elf")"
t_assert_contains "${_OUT}" "ELF arch MISMATCH" "a Dart SDK of another arch repairs nothing (mutation)"
t_assert_contains "${_OUT}" "RC=1"
t_assert_contains "$(_fc_arm64 no-sdk - "${_W}/amd64.elf")" "RC=1" "a missing Dart SDK snapshot fails the install"

# An app's own ANThology: a checkout whose commit is not the pin, with a folder no build reads.
_TREE="${_W}/checkout"
mkdir -p "${_TREE}/packages/anthology_flet" "${_TREE}/third_party" "${_TREE}/lib"
printf 'name: anthology_flet\n' > "${_TREE}/packages/anthology_flet/pubspec.yaml"
printf 'widgets\n' > "${_TREE}/lib/anthology.dart"
printf 'submodule\n' > "${_TREE}/third_party/README"
_git() { git -C "${_TREE}" -c user.name=t -c user.email=t@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
_git init -q && _git add -A && _git commit -qm fixture
_TREE_COMMIT="$(_git rev-parse HEAD)"
# What pub writes for it: the committed lock with ANThology's own version moved on.
_RESOLVED="${_W}/resolved.lock"
sed '/^  anthology:$/,/^    version:/s/^    version: .*/    version: "99.0.0"/' "${PACKAGING}/flet-client.pubspec.lock" > "${_RESOLVED}"

t_case "an app's build takes ANThology from its checkout, builds the desktop client alone and stamps that commit (mutation)"
_env "${_FLET_SHA}" "$(printf '%064d' 0)"
_OUT="$(APP_TREE="${_TREE}" _fc_run amd64 FAKE_RESOLVED="${_RESOLVED}")"
_env "${_FLET_SHA}" "${_ANT_SHA}"
t_assert_fails cmp -s "${_RESOLVED}" "${PACKAGING}/flet-client.pubspec.lock"
t_assert_contains "${_OUT}" "RC=0" "no archive of ANThology is fetched, so its pin does not matter"
t_assert_eq "flet=1.1.4 flutter=3.50.2 extensions=anthology_flet@${_TREE_COMMIT:0:12}" "$(cat "${_W}/out/BUILD")"
t_assert_eq "--suppress-analytics pub get
--suppress-analytics build linux --release" "$(cat "${_W}/flutter.log")" "no web client, and ANThology's version may differ from the lock's"
t_assert_eq "lib packages" "$(paste -sd ' ' "${_W}/flutter.log.anthology")" "neither git's data nor a submodule is copied"
t_assert_ok test -x "${_W}/out/linux/flet"
t_assert_ok test -s "${_W}/out/linux/licenses/notices.tsv"
t_assert_ok test ! -e "${_W}/out/web"
t_assert_ok cmp -s "${_W}/app/images/logo.png" "${_W}/out/linux/data/app_icon.png"
t_assert_contains "${_OUT}" "named Demo, with its icon" "the app.json reaches the trim (mutation)"

t_case "an app's build refuses a pub.dev package the committed lock does not hold, before the long build (mutation)"
_MOVED="${_W}/moved.lock"
sed '0,/^      sha256: .*/s//      sha256: "0000"/' "${_RESOLVED}" > "${_MOVED}"
_ADDED="${_W}/added.lock"
{
  sed '/^sdks:/,$d' "${_RESOLVED}"
  printf '  zz_new:\n    dependency: transitive\n    description:\n      name: zz_new\n      sha256: "1111"\n      url: "https://pub.dev"\n    source: hosted\n    version: "1.0.0"\n'
} > "${_ADDED}"
for _row in "${_MOVED}:does not hold " "${_ADDED}:does not hold zz_new " "/dev/null:names no hosted package"; do
  _OUT="$(APP_TREE="${_TREE}" _fc_run amd64 FAKE_RESOLVED="${_row%%:*}")"
  t_assert_contains "${_OUT}" "${_row#*:}" "${_row%%:*}"
  t_assert_contains "${_OUT}" "RC=1" "${_row%%:*}"
  t_assert_eq "--suppress-analytics pub get" "$(cat "${_W}/flutter.log")" "nothing is built"
done

t_case "an app's build without a checkout says so before anything is fetched (mutation)"
mkdir -p "${_W}/no-checkout"
_OUT="$(APP_TREE="${_W}/no-checkout" _fc_run amd64)"
t_assert_contains "${_OUT}" "no packages/anthology_flet in ${_W}/no-checkout; is ANThology checked out there?"
t_assert_contains "${_OUT}" "RC=1"
t_assert_ok test ! -e "${_W}/flutter.log"

t_case "a source archive off its sha256 is refused before anything is built, Flet's and ANThology's (mutation)"
_NONE="$(printf '%064d' 0)"
for _pins in "${_NONE} ${_ANT_SHA}" "${_FLET_SHA} ${_NONE}"; do
  _env ${_pins}
  t_assert_contains "$(_fc_run amd64)" "RC=1" "${_pins}"
  t_assert_ok test ! -e "${_W}/flutter.log"
done

# _run_of <step>: the RUN under that label in Dockerfile.package, its mounts included.
_run_of() { awk -v label="LABEL kataglyphis.step=$1" '$0 == label {on = 1; next} on {print} on && !/\\$/ {exit}' "${PKGF}"; }
_PKG="$(cat "${PKGF}")"
_CLIENT_RUN="$(_run_of flet-client)"

t_case "the package stage builds the client with every file the installer reads beside itself, and names both trees (mutation)"
t_assert_contains "${_PKG}" $'ENV FLET_VIEW_PATH=/opt/flet-client/linux\nENV FLET_WEB_PATH=/opt/flet-client/web\nLABEL kataglyphis.step=flet-client'
_BESIDE="$(grep -oE '\$\{FC_HERE\}/[A-Za-z0-9._-]+' "${FC}" | cut -d/ -f2 | LC_ALL=C sort -u)"
t_assert_eq "flet-client-trim.py flet-client.pubspec.lock flet-client.riscv64.pubspec.lock" "$(paste -sd ' ' <<< "${_BESIDE}")" "the trim and a lock per Flutter"
for _f in install-flet-client.sh ${_BESIDE}; do
  t_assert_contains "${_CLIENT_RUN}" "source=linux/scripts/06-packaging/${_f},target=/tmp/fc/${_f},ro" "${_f} is bind-mounted"
done
t_assert_contains "${_CLIENT_RUN}" 'id=flet-client-pub-${TARGETARCH}' "pub's downloads stay in a cache mount, out of the layer"

t_case "both RUNs that start flutter see the flutter stage's engine store and the mirror that serves it (mutation)"
for _step in package-image flet-client; do
  t_assert_contains "$(_run_of "${_step}")" "--mount=type=bind,from=flutter-engine-src,source=/opt/flutter-engine,target=/opt/flutter-engine,ro " "${_step}: the store"
  t_assert_contains "$(_run_of "${_step}")" "--mount=type=bind,source=linux/scripts/06-packaging/flutter-storage-mirror.py,target=/tmp/flutter-storage-mirror.py,ro " "${_step}: the mirror"
done
t_assert_contains "${_CLIENT_RUN}" "python3 -I /tmp/flutter-storage-mirror.py /opt/flutter-engine -- bash /tmp/fc/install-flet-client.sh" "the client is built through the mirror"

t_case "the image takes its SDK from the flutter stage, owned by the runtime uid, and leaves the engine store out (mutation)"
t_assert_eq 'COPY --link --chown=${RUNTIME_UID}:${RUNTIME_UID} --from=flutter-engine-src /opt/flutter /opt/flutter' "$(grep -E '^(COPY|ADD) .*/opt/flutter$' "${PKGF}")" "the one COPY of the SDK"
t_assert_eq 0 "$(grep -cE '^(COPY|ADD) .*/opt/flutter-engine' "${PKGF}" || true)" "the store would ship as dead weight"

t_case "FLUTTER_ENGINE_FROM names the flutter stage, by default the artifact's SDK beside an empty store (mutation)"
# BuildKit refuses a variable in COPY --from and in a mount's from, so a global ARG names the stage they read.
t_assert_eq 1 "$(sed -n '1,/^FROM /p' "${PKGF}" | grep -c '^ARG FLUTTER_ENGINE_FROM=flutter-engine-none$')" "FLUTTER_ENGINE_FROM is a global ARG"
t_assert_contains "${_PKG}" $'\nFROM ${FLUTTER_ENGINE_FROM} AS flutter-engine-src\n'
t_assert_contains "${_PKG}" $'\nFROM artifact-source AS flutter-engine-none\nLABEL kataglyphis.step=flutter-engine-none-dir\nRUN mkdir -p /opt/flutter-engine\n'
t_assert_eq 0 "$(cat "${SCRIPTS}"/../Dockerfile* | grep -cE -e '(--|,)from=\$' || true)" "no Linux Dockerfile expands a variable in a from"

t_summary
