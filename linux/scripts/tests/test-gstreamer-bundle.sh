#!/usr/bin/env bash
# gstreamer-bundle.sh: copy, scanner and nss take what a package needs and fail on what is missing; env's lines keep the host's GStreamer out; check fails on an element the package cannot load.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# shellcheck source=linux/scripts/tests/gst-inspect-fixture.sh
source "${TESTS_DIR}/gst-inspect-fixture.sh"

GSB="${TESTS_DIR}/../06-packaging/gstreamer-bundle.sh"
_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

mkdir -p "${_work}/image" "${_work}/camera"
for p in coreelements videoconvertscale autodetect; do printf '%s' "${p}" > "${_work}/image/libgst${p}.so"; done
printf 'camera' > "${_work}/camera/libgstlibcamera.so"
ln -s libgstcoreelements.so "${_work}/image/libgstlink.so"
_copy() { bash "${GSB}" copy --dest "${_work}/$1" --plugin-dir "${_work}/image" --plugin-dir "${_work}/camera" "${@:2}"; }

t_case "copy: the named plugins from every plugin dir, symlinks resolved, nothing else"
t_assert_ok _copy out1 --plugin coreelements --plugin libcamera --plugin link
t_assert_eq "coreelements" "$(cat "${_work}/out1/libgstcoreelements.so")" "a plugin from the image dir"
t_assert_eq "camera" "$(cat "${_work}/out1/libgstlibcamera.so")" "one from the second dir"
t_assert_fails test -L "${_work}/out1/libgstlink.so"
t_assert_fails test -e "${_work}/out1/libgstautodetect.so"

t_case "copy: a missing required plugin fails, a missing optional one does not"
t_assert_fails _copy out2 --plugin coreelements --plugin videotestsrc
t_assert_ok _copy out3 --plugin coreelements --optional videotestsrc
t_assert_fails test -e "${_work}/out3/libgstvideotestsrc.so"

t_write_gst_inspect_stub "${_work}/gst-inspect"
_check() { env GST_INSPECT="${_work}/gst-inspect" "$@" bash "${GSB}" check --plugins "${_work}/out1" videoconvert fdsink; }

t_case "check: every element from the package passes, whatever plugin paths the caller had"
t_assert_ok _check STUB_ELEMENTS="videoconvert fdsink" GST_PLUGIN_SYSTEM_PATH=/usr/lib GST_PLUGIN_PATH_1_0=/usr/lib \
  GST_PLUGIN_SCANNER_1_0=/usr/scan GST_REGISTRY_1_0=/host.bin

t_case "check: an element no bundled plugin provides fails, and is named"
t_assert_fails _check STUB_ELEMENTS="videoconvert"
t_assert_contains "$(_check STUB_ELEMENTS="videoconvert" 2>&1)" "FAIL fdsink" "the missing element is named"

t_case "check: an element loaded from outside the package fails"
t_assert_fails _check STUB_ELEMENTS="videoconvert fdsink" STUB_DIR=/usr/lib/gstreamer-1.0

t_case "check: no plugin directory, or no element, is a usage error"
t_assert_fails bash "${GSB}" check --plugins "${_work}/none" fdsink
t_assert_fails bash "${GSB}" check --plugins "${_work}/out1"

mkdir -p "${_work}/bin" "${_work}/scan" "${_work}/my app/lib"
printf '#!/bin/sh\necho scanning\n' > "${_work}/scan/gst-plugin-scanner"
cat > "${_work}/bin/pkg-config" <<'STUB'
#!/usr/bin/env bash
[ "$*" = "--variable=pluginscannerdir gstreamer-1.0" ] && printf '%s\n' "${STUB_SCANNER_DIR}"
STUB
# One plugin whose libsrtp2 links NSS; STUB_NSS is what ldd finds for it.
cat > "${_work}/bin/ldd" <<'STUB'
#!/usr/bin/env bash
[ "${STUB_LDD:-ok}" = ok ] || exit 1
printf '\tlibc.so.6 => /lib/libc.so.6 (0x0)\n'
case "$1" in *srtp*) printf '\tlibnss3.so => %s\n' "${STUB_NSS}" ;; esac
STUB
chmod +x "${_work}/bin/pkg-config" "${_work}/bin/ldd"
_gsb() { PATH="${_work}/bin:${PATH}" bash "${GSB}" "$@"; }

t_case "scanner: the image's own, where pkg-config says it is, or it fails"
export STUB_SCANNER_DIR="${_work}/scan"
t_assert_ok _gsb scanner --dest "${_work}/plain/libexec"
t_assert_eq "scanning" "$("${_work}/plain/libexec/gst-plugin-scanner")" "it runs, whatever mode the image's file has"
t_assert_fails test -e "${_work}/plain/libexec/gst-plugin-scanner-wrapper"
t_assert_contains "$(STUB_SCANNER_DIR="${_work}/none" _gsb scanner --dest "${_work}/lost" 2>&1)" "gst-plugin-scanner is not in '${_work}/none'"
t_assert_fails _gsb scanner --dest "${_work}/lost" --scanner-dir "${_work}/none"

t_case "scanner: a link in the image becomes a file, which still runs on a host without the image"
cat > "${_work}/bin/cp" <<'STUB'
#!/usr/bin/env bash
# Git Bash makes a copy where a link is asked for, so the option itself is asked for too.
[ "$1" != -L ] || printf 'resolved\n' >> "${STUB_CP_LOG:-/dev/null}"
exec "${REAL_CP}" "$@"
STUB
chmod +x "${_work}/bin/cp"
REAL_CP="$(command -v cp)"
export REAL_CP
mkdir -p "${_work}/linked"
ln -s ../scan/gst-plugin-scanner "${_work}/linked/gst-plugin-scanner"
STUB_CP_LOG="${_work}/cp.log" t_assert_ok _gsb scanner --dest "${_work}/file/libexec" --scanner-dir "${_work}/linked"
t_assert_fails test -L "${_work}/file/libexec/gst-plugin-scanner"
t_assert_eq "scanning" "$("${_work}/file/libexec/gst-plugin-scanner")"
t_assert_eq "resolved" "$(cat "${_work}/cp.log")"

t_case "scanner, nss and env: an unknown option and a missing required one are usage errors that write nothing"
for _line in "scanner --dest ${_work}/usage --scaner-dir x" "nss --dest ${_work}/usage --plugins ${_work}/image --app x" "env --root root --plugins lib --app demo --scaner x" \
  "scanner --scanner-dir ${_work}/scan" "nss --dest ${_work}/usage" "nss --plugins ${_work}/image" "env --plugins lib --app demo" "env --root root --app demo"; do
  read -r -a _args <<< "${_line}"
  t_assert_rc 2 _gsb "${_args[@]}"
  t_assert_contains "$(_gsb "${_args[@]}" 2>&1)" "usage:" "${_line}"
done
t_assert_fails test -e "${_work}/usage"

t_case "scanner --loader: the wrapper starts it with the bundle's loader and libraries, from any directory"
t_assert_ok _gsb scanner --dest "${_work}/my app/libexec" --loader lib/ld-linux-x86-64.so.2
printf '#!/bin/sh\nprintf "<%%s>" "$@"\n' > "${_work}/my app/lib/ld-linux-x86-64.so.2"
chmod +x "${_work}/my app/lib/ld-linux-x86-64.so.2"
_app="$(cd "${_work}/my app" && pwd)"
t_assert_eq "<--library-path><${_app}/lib><${_app}/libexec/gst-plugin-scanner><-l><two words>" \
  "$(cd / && "${_work}/my app/libexec/gst-plugin-scanner-wrapper" -l "two words")"
for _bad in '/lib/ld.so' 'lib/$(id)' 'lib/a b' 'lib/`id`' 'lib/"x'; do
  t_assert_fails _gsb scanner --dest "${_work}/refused/libexec" --loader "${_bad}"
done
t_assert_contains "$(_gsb scanner --dest "${_work}/refused/lib \$(id)" --loader lib/ld.so 2>&1)" "--dest with --loader needs"
t_assert_fails test -e "${_work}/refused"

mkdir -p "${_work}/webrtc" "${_work}/nss"
for _file in webrtc/libgst{app,srtp,vpx}.so nss/libnss3.so nss/libsoftokn3.so nss/libfreeblpriv3.so nss/libfreebl3.so nss/libnssckbi.so; do
  printf '%s' "${_file}" > "${_work}/${_file}"
done
export STUB_NSS="${_work}/nss/libnss3.so (0x0)"

t_case "nss: the modules NSS opens at run time come from beside the libnss3 of a bundled plugin, wherever it stands in the folder"
t_assert_ok _gsb nss --plugins "${_work}/webrtc" --dest "${_work}/nss1"
t_assert_eq "libfreebl3.so libfreeblpriv3.so libsoftokn3.so" "$(cd "${_work}/nss1" && printf '%s\n' * | paste -sd' ' -)"
t_assert_ok _gsb nss --plugins "${_work}/out1" --dest "${_work}/nss2"
t_assert_fails test -e "${_work}/nss2"

t_case "nss: a missing module, a missing libnss3 and an unreadable plugin fail"
t_assert_contains "$(STUB_NSS="not found" _gsb nss --plugins "${_work}/webrtc" --dest "${_work}/nss3" 2>&1)" "libgstsrtp.so links libnss3.so, which this image does not have"
t_assert_fails env STUB_LDD=broken PATH="${_work}/bin:${PATH}" bash "${GSB}" nss --plugins "${_work}/webrtc" --dest "${_work}/nss3"
rm "${_work}/nss/libfreeblpriv3.so"
t_assert_contains "$(_gsb nss --plugins "${_work}/webrtc" --dest "${_work}/nss3" 2>&1)" "NSS module libfreeblpriv3.so is not beside"
t_assert_fails _gsb nss --plugins "${_work}/webrtc" --dest "${_work}/nss3"

# What a host's own GStreamer setup may hold; the program must see none of it.
_host=(GST_PLUGIN_SYSTEM_PATH=/usr/lib GST_PLUGIN_SYSTEM_PATH_1_0=/usr/lib GST_PLUGIN_PATH=/usr/lib GST_PLUGIN_PATH_1_0=/usr/lib
  GST_PLUGIN_SCANNER_1_0=/usr/scan GST_REGISTRY_1_0=/host.bin GST_REGISTRY_FORK=no)
# _launched <env options> -- [VAR=value]...: what a program sees that such a launcher starts from "/opt/my app".
_launched() {
  local -a options=()
  while [ "$1" != -- ]; do options+=("$1"); shift; done
  shift
  { printf '#!/bin/sh\nroot="/opt/my app"\n'; bash "${GSB}" env --root root "${options[@]}"; printf 'env\n'; } > "${_work}/launcher"
  env -i PATH="${PATH}" "${_host[@]}" "$@" sh "${_work}/launcher" | grep '^GST_' | LC_ALL=C sort
}

t_case "env --app: only the package's plugins, scanned in process, one registry per installed copy"
_want="GST_PLUGIN_PATH=/opt/my app/lib/gstreamer-1.0
GST_PLUGIN_SYSTEM_PATH=
GST_PLUGIN_SYSTEM_PATH_1_0=
GST_REGISTRY=/cache/demo/gstreamer-$(printf %s '/opt/my app' | cksum | cut -d' ' -f1).bin
GST_REGISTRY_FORK=no"
t_assert_eq "${_want}" "$(_launched --plugins lib/gstreamer-1.0 --app demo -- XDG_CACHE_HOME=/cache)"
t_assert_contains "$(_launched --plugins lib/gstreamer-1.0 --app demo --)" "GST_REGISTRY=/tmp/.cache/demo/gstreamer-"

t_case "env --scanner: the scanner is named and the fork stays on; --registry yields to the caller's own"
_want="GST_PLUGIN_PATH=/opt/my app/lib/gstreamer-1.0
GST_PLUGIN_SCANNER=/opt/my app/libexec/scan
GST_PLUGIN_SYSTEM_PATH=
GST_PLUGIN_SYSTEM_PATH_1_0=
GST_REGISTRY=/home/me/.cache/demo/registry.bin"
_scan=(--plugins lib/gstreamer-1.0 --registry demo/registry.bin --scanner libexec/scan)
t_assert_eq "${_want}" "$(_launched "${_scan[@]}" -- HOME=/home/me)"
t_assert_contains "$(_launched "${_scan[@]}" -- HOME=/home/me GST_REGISTRY=/var/lib/r.bin)" "GST_REGISTRY=/var/lib/r.bin"

t_case "env: one registry form, a variable name and plain relative paths, or nothing is written"
t_assert_rc 2 bash "${GSB}" env --root root --plugins lib
t_assert_rc 2 bash "${GSB}" env --root root --plugins lib --app demo --registry demo/r.bin
for _bad in '/lib' '$(id)' 'a b' '`id`' 'x"y' ''; do
  t_assert_fails bash "${GSB}" env --root root --app demo --plugins "${_bad}"
  t_assert_fails bash "${GSB}" env --root root --plugins lib --app "${_bad}"
  t_assert_fails bash "${GSB}" env --root root --plugins lib --app demo --scanner "${_bad}"
done
t_assert_fails bash "${GSB}" env --root 'a b' --plugins lib --app demo

t_summary
