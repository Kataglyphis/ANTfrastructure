#!/usr/bin/env bash
# Local curl fixtures cover HTTP, sizes, CSP and assets; no live webserver or browser runs.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SMOKE="${1:-$(cd "${TESTS_DIR}/../.." && pwd)/webserver/scripts/flutter_integration_smoke_test.sh}"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

# The stub serves ${work}/site/<path>: a missing file is a 404; -I prints the headers a wasm file needs.
mkdir -p "${work}/site/javascript" "${work}/site/css" "${work}/site/canvaskit"
t_fake_curl_args "${work}/bin"
cat > "${work}/bin/curl" <<'STUB'
#!/usr/bin/env bash
source "${BASH_SOURCE[0]%/*}/fake-curl-args.sh" "$@"
path="${url#http://site}"; path="${path#/}"; file="${SITE}/${path:-index.html}"
if [ -n "${CURL_FAIL_PATH:-}" ] && [ "${path:-/}" = "$CURL_FAIL_PATH" ]; then
  printf '%s' "${CURL_PARTIAL:-}"
  exit 7
fi
if [ "${head}" -eq 1 ]; then
  [ -f "${file}" ] || exit 0
  case "${path}" in *.wasm) printf 'Content-Type: application/wasm\r\n' ;; *) printf 'Content-Type: text/html\r\n' ;; esac
  exit 0
fi
case "${fmt}" in
  '%{http_code}') if [ -f "${file}" ]; then printf 200; else printf 404; fi ;;
  '%{size_download}') if [ -f "${file}" ]; then wc -c < "${file}" | tr -d ' '; else printf 0; fi ;;
  *) [ -f "${file}" ] && cat "${file}" ;;
esac
exit 0
STUB
chmod +x "${work}/bin/curl"
head -c 20000 /dev/zero > "${work}/site/main.dart.js"
{ printf '_flutter.buildConfig = {"engineRevision":"abc","useLocalCanvasKit":true};\n'; head -c 200 /dev/zero; } > "${work}/site/flutter_bootstrap.js"
: > "${work}/site/main.dart.wasm"
: > "${work}/site/canvaskit/canvaskit.wasm"
: > "${work}/site/canvaskit/skwasm.wasm"
printf '{"name": "Fixture"}\n' > "${work}/site/manifest.json"
for f in javascript/utils.js javascript/cookies.js javascript/init.js css/cookie.css css/loading_animation.css; do : > "${work}/site/${f}"; done
SHELL_MARKUP='<section id="cookie-notice"></section><div id="background-animation"></div><div class="loading"></div><link href="css/loading_animation.css"><script src="javascript/init.js"></script>'
printf '<html>%s</html>\n' "${SHELL_MARKUP}" > "${work}/site/index.html"

_smoke() { PATH="${work}/bin:${PATH}" SITE="${work}/site" bash "${SMOKE}" http://site; }

t_case "an app without a CSP passes: no host is required by default"
t_assert_rc 0 env -u REQUIRED_CSP_HOSTS bash -c "$(declare -f _smoke); work='${work}'; SMOKE='${SMOKE}'; _smoke"

t_case "a named host must be in the CSP"
t_assert_contains "$(REQUIRED_CSP_HOSTS='cdn.example' t_out _smoke)" "FAIL: cdn.example missing from CSP"

t_case "a build that loads its engine from Google's CDN fails"
cp "${work}/site/flutter_bootstrap.js" "${work}/local-bootstrap.js"
{ printf '_flutter.buildConfig = {"engineRevision":"abc"};\n'; head -c 200 /dev/zero; } > "${work}/site/flutter_bootstrap.js"
t_assert_contains "$(t_out _smoke)" "FAIL: flutter_bootstrap.js loads the engine from Google's CDN"
mv "${work}/local-bootstrap.js" "${work}/site/flutter_bootstrap.js"

t_case "and so does one without its engine files"
mv "${work}/site/canvaskit/skwasm.wasm" "${work}/skwasm.wasm"
t_assert_contains "$(t_out _smoke)" "FAIL: canvaskit/skwasm.wasm not served as application/wasm"
mv "${work}/skwasm.wasm" "${work}/site/canvaskit/skwasm.wasm"

t_case "the shared shell's markup is required"
printf '<html><div class="loading"></div></html>\n' > "${work}/site/index.html"
t_assert_contains "$(t_out _smoke)" "FAIL: index.html lacks id=\"background-animation\""

t_case "and each of its files must be served"
printf '<html>%s</html>\n' "${SHELL_MARKUP}" > "${work}/site/index.html"
mv "${work}/site/javascript/init.js" "${work}/init.js"
t_assert_contains "$(t_out _smoke)" "FAIL: javascript/init.js returned HTTP 404"
mv "${work}/init.js" "${work}/site/javascript/init.js"

LOCK="$(cd "${TESTS_DIR}/.." && pwd)/05-frameworks/flutter/fallback-fonts.lock"
FIRST_FONT="$(awk '!/^#/ && NF == 3 { sub("https://fonts.gstatic.com/s/", "", $3); print $3; exit }' "${LOCK}")"
FONT_ROWS="$(awk '!/^#/ && NF == 3' "${LOCK}" | wc -l | tr -d ' ')"
# _bootstrap <load call>: the local-engine bootstrap, ending in that _flutter.loader.load call.
_bootstrap() { { printf '_flutter.buildConfig = {"engineRevision":"abc","useLocalCanvasKit":true};\n'; head -c 200 /dev/zero; printf '\n%s\n' "$1"; } > "${work}/site/flutter_bootstrap.js"; }

t_case "CHECK_FALLBACK_FONTS: a bootstrap that names no fontFallbackBaseUrl fails"
_bootstrap '_flutter.loader.load();'
t_assert_contains "$(CHECK_FALLBACK_FONTS=1 t_out _smoke)" "FAIL: flutter_bootstrap.js sets no fontFallbackBaseUrl on this site (got '')"

t_case "and so does one that names Google's"
_bootstrap '_flutter.loader.load({config: {fontFallbackBaseUrl: "https://fonts.gstatic.com/s/"}});'
t_assert_contains "$(CHECK_FALLBACK_FONTS=1 t_out _smoke)" "(got 'https://fonts.gstatic.com/s/')"

t_case "a font of the lock the site does not serve fails, naming it"
_bootstrap '_flutter.loader.load({config: {fontFallbackBaseUrl: "fallback-fonts/"}});'
t_assert_contains "$(CHECK_FALLBACK_FONTS=1 t_out _smoke)" "FAIL: fallback-fonts/${FIRST_FONT} returned HTTP 404"

t_case "every font of the lock under the base passes"
for font in $(awk '!/^#/ && NF == 3 { sub("https://fonts.gstatic.com/s/", "", $3); print $3 }' "${LOCK}"); do
  mkdir -p "$(dirname "${work}/site/fallback-fonts/${font}")" && : > "${work}/site/fallback-fonts/${font}"
done
t_assert_contains "$(CHECK_FALLBACK_FONTS=1 t_out _smoke)" "PASS: all ${FONT_ROWS} locked fallback fonts of fallback-fonts.lock served under fallback-fonts/"
t_assert_rc 0 env CHECK_FALLBACK_FONTS=1 PATH="${work}/bin:${PATH}" SITE="${work}/site" bash "${SMOKE}" http://site

_assert_smoke_outcome() {
  local expected="$1" message="$2" output status=0
  output="$(_smoke 2>&1)" || status=$?
  t_assert_eq "$expected" "$status"
  t_assert_contains "$output" "$message"
}

# A two-row fixture lock, as fetch-fallback-fonts.py reads it, under a base of its own.
_row() { printf '%064d  %s  https://fonts.gstatic.com/s/%s\n' 0 "${1##*/}" "$1"; }
{ printf '# sha256 file url\n'; _row emoji/v2/a.woff2; _row emoji/v2/b.woff2; } > "${work}/fixture.lock"
_serve_only() { rm -rf "${work}/site/fx"; mkdir -p "${work}/site/fx"; for font in "$@"; do mkdir -p "${work}/site/fx/${font%/*}" && : > "${work}/site/fx/${font}"; done; }
_bootstrap '_flutter.loader.load({config: {fontFallbackBaseUrl: "fx/"}});'

t_case "FALLBACK_FONTS_LOCK names the lock: a site without its fonts fails, naming each missing one"
_serve_only
FALLBACK_FONTS_LOCK="${work}/fixture.lock" CHECK_FALLBACK_FONTS=1 _assert_smoke_outcome 1 "FAIL: the site lacks locked fallback fonts of fixture.lock"
missing="$(FALLBACK_FONTS_LOCK="${work}/fixture.lock" CHECK_FALLBACK_FONTS=1 t_out _smoke)"
t_assert_contains "${missing}" "FAIL: fx/emoji/v2/a.woff2 returned HTTP 404"
t_assert_contains "${missing}" "FAIL: fx/emoji/v2/b.woff2 returned HTTP 404"

t_case "a site that serves part of the lock's set fails, and the whole set passes"
_serve_only emoji/v2/a.woff2
FALLBACK_FONTS_LOCK="${work}/fixture.lock" CHECK_FALLBACK_FONTS=1 _assert_smoke_outcome 1 "FAIL: fx/emoji/v2/b.woff2 returned HTTP 404"
_serve_only emoji/v2/a.woff2 emoji/v2/b.woff2
FALLBACK_FONTS_LOCK="${work}/fixture.lock" CHECK_FALLBACK_FONTS=1 _assert_smoke_outcome 0 "PASS: all 2 locked fallback fonts of fixture.lock served under fx/"

# _assert_lock_refused <lock> <message> <must-not regex>: the check exits 1 on that lock, saying that and nothing else.
_assert_lock_refused() {
  local lock="$1" out="${work}/refused.out"
  t_assert_rc 1 env FALLBACK_FONTS_LOCK="${lock}" CHECK_FALLBACK_FONTS=1 PATH="${work}/bin:${PATH}" SITE="${work}/site" bash "${SMOKE}" http://site
  FALLBACK_FONTS_LOCK="${lock}" CHECK_FALLBACK_FONTS=1 t_out _smoke > "${out}" || true
  t_assert_grep "${out}" "$2"
  t_assert_no_grep "${out}" "$3"
}

t_case "a lock the fetcher cannot read fails the check before any font is requested"
_assert_lock_refused "${work}/none.lock" "No such file or directory: '${work}/none.lock'" "returned HTTP|site lacks|lists no fallback fonts"

t_case "a lock without rows fails instead of testing the bare font base"
_serve_only emoji/v2/a.woff2
printf '# sha256 file url\n' > "${work}/empty.lock"
_assert_lock_refused "${work}/empty.lock" "FAIL: empty.lock lists no fallback fonts" "PASS: all|returned HTTP"

t_case "JavaScript sizes remain strictly above their distinct thresholds"
for spec in 'main.dart.js:10000:too small or missing (10000 bytes)' 'flutter_bootstrap.js:100:missing'; do
  IFS=: read -r asset limit failure <<< "$spec"
  cp "${work}/site/$asset" "${work}/saved-asset"
  head -c "$limit" /dev/zero > "${work}/site/$asset"
  _assert_smoke_outcome 1 "FAIL: $asset $failure"
  mv "${work}/saved-asset" "${work}/site/$asset"
done
_assert_smoke_outcome 0 '=== All critical checks passed ==='

t_case "index status failures retain their diagnostic"
mv "${work}/site/index.html" "${work}/saved-index"
_assert_smoke_outcome 1 'FAIL: index.html returned HTTP 404'
mv "${work}/saved-index" "${work}/site/index.html"

t_case "failed downloads remain fatal even when curl writes a plausible size"
CURL_FAIL_PATH=main.dart.js CURL_PARTIAL='' _assert_smoke_outcome 7 '--- Testing: main.dart.js exists ---'
CURL_FAIL_PATH=main.dart.js CURL_PARTIAL=20000 _assert_smoke_outcome 7 '--- Testing: main.dart.js exists ---'
CURL_FAIL_PATH=/ CURL_PARTIAL='' _assert_smoke_outcome 1 'FAIL: index.html returned HTTP '

t_summary
