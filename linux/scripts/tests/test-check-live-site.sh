#!/usr/bin/env bash
# check-live-site.js against fixture sites in headless Chrome: CSP blocks, third-party hosts, 404s, console errors, the file sweep, mirrored models, version.json and isolation. See docs/ftp-deploys.md#the-live-site-check
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
t_skip_unless_chrome
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
CHECK="${SCRIPTS}/check-live-site.js"
w="$(mktemp -d)"
srv=""
iso=""
_cleanup_live_site() {
  t_stop_children "${srv}" "${iso}"
  rm -rf "${w}"
}
trap _cleanup_live_site EXIT
export CHECK_LIVE_SITE_VIEWPORTS="800x600"

# _page <name> <csp or ''> <script>: a site whose page carries the app's <flutter-view> and runs <script>.
_page() {
  local d="${w}/site/$1" meta=""
  mkdir -p "${d}/assets"
  [ -n "$2" ] && meta="<meta http-equiv=\"Content-Security-Policy\" content=\"$2\">"
  # An icon link, or Chrome asks for /favicon.ico and that 404 fails every case.
  printf '<!DOCTYPE html><html><head><link rel="icon" href="data:,">%s</head><body><flutter-view></flutter-view><script>%s</script></body></html>\n' "${meta}" "$3" > "${d}/index.html"
  printf '{"app_name":"fixture","version":"1.0.0","build_number":"3"}\n' > "${d}/version.json"
  printf 'x' > "${d}/assets/data.txt"
}
CSP="default-src 'self'; script-src 'self' 'unsafe-inline'; connect-src 'self'"
_page clean "${CSP}" ''
_page csp "${CSP}" "fetch('https://fonts.gstatic.com/s/notocoloremoji/v32/x.0.woff2').catch(() => {});"
_page scroll "${CSP}" "addEventListener('wheel', () => fetch('https://fonts.gstatic.com/s/after-scroll.woff2').catch(() => {}), { once: true });"
_page broken '' "console.error('boom'); setTimeout(() => { throw new Error('kaput'); });"
_page missing '' "document.body.appendChild(Object.assign(document.createElement('img'), { src: 'missing.png' }));"
mkdir -p "${w}/site/blank"
printf '<!DOCTYPE html><html><head><link rel="icon" href="data:,"></head><body>no app</body></html>\n' > "${w}/site/blank/index.html"

# _serve <port file> [js]: serves ${w}/site in the background, the js run on each request first (r is the response); waits for the port.
_serve() {
  node -e "require('${SCRIPTS}/check-docs-sidebars.js').serve('${w}/site').then((s) => {
    s.prependListener('request', (q, r) => { ${2:-} });
    require('fs').writeFileSync('$1', String(s.address().port));
  })" &
  for _ in $(seq 1 100); do [ -s "$1" ] && break; sleep 0.1; done
}
_serve "${w}/port"
srv=$!
PORT="$(cat "${w}/port" 2>/dev/null)"
t_skip_unless "the fixture server on a free port" test -n "${PORT}"
BASE="http://127.0.0.1:${PORT}"
# flaky fails on its first load only: the key is per page and the profile is fresh per run; always fails on every load.
_page flaky '' "const k = 'seen:' + location.pathname; if (!localStorage.getItem(k)) { localStorage.setItem(k, '1'); setTimeout(() => { throw new Error('once'); }); }"
_page always '' "setTimeout(() => { throw new Error('always'); });"
_page third '' "fetch('http://localhost:${PORT}/clean/version.json', { mode: 'no-cors' }).catch(() => {});"
_check() { node "${CHECK}" "$@" --scrolls 0 --settle-ms 300 --ready-ms 3000; }

t_case "a clean site passes: its routes, every file of the build and its version.json"
t_assert_rc 0 _check "${BASE}/clean/" / /#/about --files "${w}/site/clean"
t_assert_contains "$(t_out _check "${BASE}/clean/" /#/about --files "${w}/site/clean")" "ok   /#/about 800x600"
t_assert_contains "$(t_out _check "${BASE}/clean/" --files "${w}/site/clean")" "ok   3 files of ${w}/site/clean, 0 not served with 200"

t_case "a fetch the CSP blocks fails, with its full URL"
t_assert_rc 1 _check "${BASE}/csp/"
t_assert_contains "$(t_out _check "${BASE}/csp/")" "csp-blocked: connect-src https://fonts.gstatic.com/s/notocoloremoji/v32/x.0.woff2"

t_case "a request a scroll triggers is seen only with --scrolls"
t_assert_rc 0 _check "${BASE}/scroll/"
t_assert_contains "$(t_out node "${CHECK}" "${BASE}/scroll/" --scrolls 1 --settle-ms 300 --ready-ms 3000)" "csp-blocked: connect-src https://fonts.gstatic.com/s/after-scroll.woff2"

t_case "a host other than the site's fails unless --allow-host admits it"
t_assert_contains "$(t_out _check "${BASE}/third/")" "third-party host: localhost:${PORT}"
t_assert_rc 0 _check "${BASE}/third/" --allow-host "localhost:${PORT}"

t_case "a console error and an uncaught exception fail, on every route: each one boots the app afresh"
t_assert_contains "$(t_out _check "${BASE}/broken/")" "console.error: boom"
t_assert_contains "$(t_out _check "${BASE}/broken/")" "exception: Error: kaput"
t_assert_contains "$(t_out _check "${BASE}/broken/" / /#/other)" "FAIL /#/other 800x600"

t_case "a resource that answers 404 fails, naming it, and so does the console line it logs"
t_assert_contains "$(t_out _check "${BASE}/missing/")" "HTTP 404: ${BASE}/missing/missing.png"
t_assert_contains "$(t_out _check "${BASE}/missing/")" "console: Failed to load resource: the server responded with a status of 404"

t_case "a page without the app's view fails"
t_assert_contains "$(t_out _check "${BASE}/blank/")" "the app never started"

t_case "a built file the site does not serve fails; dotfiles are not swept"
cp -r "${w}/site/clean" "${w}/build"
printf 'x' > "${w}/build/only-here.png"
printf 'x' > "${w}/build/.htaccess"
t_assert_rc 1 _check "${BASE}/clean/" --files "${w}/build"
t_assert_contains "$(t_out _check "${BASE}/clean/" --files "${w}/build")" "404 only-here.png"
t_assert_contains "$(t_out _check "${BASE}/clean/" --files "${w}/build")" "FAIL 4 files of ${w}/build, 1 not served with 200"

t_case "version.json must be the build's, or --version's"
printf '{"version":"1.0.1","build_number":"3"}\n' > "${w}/build/version.json"
rm "${w}/build/only-here.png"
t_assert_contains "$(t_out _check "${BASE}/clean/" --files "${w}/build")" "FAIL version.json: 1.0.0+3, want 1.0.1+3"
t_assert_contains "$(t_out _check "${BASE}/clean/" --version 2.0.0)" "FAIL version.json: 1.0.0+3, want 2.0.0"
t_assert_rc 0 _check "${BASE}/clean/" --version 1.0.0+3

t_case "a route that fails once and passes on the retry passes, its first failure logged as flaky"
t_assert_rc 0 _check "${BASE}/" flaky/
t_assert_contains "$(t_out _check "${BASE}/" flaky/)" "flaky: flaky/ 800x600: exception: Error: once"
t_assert_contains "$(t_out _check "${BASE}/" flaky/)" "ok   (after a retry) flaky/ 800x600"

t_case "a route that fails on the retry too fails, with the retry's failure"
t_assert_rc 1 _check "${BASE}/" always/
t_assert_contains "$(t_out _check "${BASE}/" always/)" "FAIL always/ 800x600"
t_assert_contains "$(t_out _check "${BASE}/" always/)" "flaky: always/ 800x600: exception: Error: always"

t_case "--isolated fails a page served without COOP and COEP, naming both headers"
t_assert_rc 1 _check "${BASE}/clean/" --isolated
out="$(t_out _check "${BASE}/clean/" --isolated)"
t_assert_contains "${out}" "not cross-origin isolated: crossOriginIsolated is false"
t_assert_contains "${out}" "cross-origin-opener-policy: missing, want same-origin"
t_assert_contains "${out}" "cross-origin-embedder-policy: missing, want require-corp"

# The isolated-app headers; credentialless/ isolates but is not the template's, and fallback/ answers any path with a page and 200.
_page credentialless '' ''
_serve "${w}/iso-port" "r.setHeader('Cross-Origin-Opener-Policy', 'same-origin');
    r.setHeader('Cross-Origin-Embedder-Policy', q.url.startsWith('/credentialless/') ? 'credentialless' : 'require-corp');
    if (q.url.startsWith('/fallback/')) q.url = '/models/index.html';"
iso=$!
ISO="http://127.0.0.1:$(cat "${w}/iso-port" 2>/dev/null)"

t_case "--isolated passes a page with COOP same-origin and COEP require-corp"
t_assert_rc 0 _check "${ISO}/clean/" --isolated
t_assert_contains "$(t_out _check "${ISO}/clean/" --isolated)" "ok   isolation headers of ${ISO}/clean/"

t_case "--isolated fails COEP credentialless, which isolates Chrome but not Safari"
out="$(t_out _check "${ISO}/credentialless/" --isolated)"
t_assert_rc 1 _check "${ISO}/credentialless/" --isolated
t_assert_contains "${out}" "cross-origin-embedder-policy: credentialless, want require-corp"
t_assert_eq 0 "$(grep -c "not cross-origin isolated" <<< "${out}")" "credentialless isolates in Chrome; only the header check tells it apart"

# A mirrored tree as mirror-app-models.py writes it: each file at models/<sha256 of its bytes>/<name>.
_page models '' ''
M="${w}/site/models"
_sha() { printf '%s' "$1" | sha256sum | cut -d' ' -f1; }
# _put <name> <text>: the text at models/<its sha256>/<name> below the models site; prints its manifest entry.
_put() {
  mkdir -p "${M}/models/$(_sha "$2")"
  printf '%s' "$2" > "${M}/models/$(_sha "$2")/$1"
  printf '{"file": "%s", "path": "models/%s/%s", "sha256": "%s", "size": %d}' "$1" "$(_sha "$2")" "$1" "$(_sha "$2")" "${#2}"
}
_manifest() { printf '{"schema_version": 1, "models": [%s]}\n' "$1"; }
model="$(_put m.onnx onnx-bytes)"
_manifest "${model%\}}, \"licenses\": [$(_put m.LICENSE license), $(_put m.NOTICE notice)]}" > "${w}/ok.json"
_manifest "$(_put t.onnx original)" > "${w}/wrong.json"
printf 'tampered' > "${M}/models/$(_sha original)/t.onnx"
_manifest "{\"file\": \"gone.onnx\", \"path\": \"models/$(_sha gone)/gone.onnx\", \"sha256\": \"$(_sha gone)\", \"size\": 4}" > "${w}/missing.json"
_manifest '{"file": "m.onnx", "path": "models/m.onnx", "sha256": "x", "size": 1}' > "${w}/odd.json"
# A GenAI directory as the mirror unpacks it: each file below models/<the archive's sha256>/<directory>/.
A="$(_sha archive)"
_putg() {
  mkdir -p "${M}/models/${A}/chat-web"
  printf '%s' "$2" > "${M}/models/${A}/chat-web/$1"
  printf '{"file": "%s", "path": "models/%s/chat-web/%s", "sha256": "%s", "size": %d}' "$1" "${A}" "$1" "$(_sha "$2")" "${#2}"
}
_genai() { printf '{"name": "chat", "kind": "genai", "file": "chat-web.tar.xz", "directory": "chat-web", "sha256": "%s", "size": 7, "files": [%s], "licenses": [%s]}' "$1" "$2" "$(_put chat.LICENSE chat-license)"; }
_manifest "$(_genai "${A}" "$(_putg genai_config.json '{}'), $(_putg model.onnx.data weights)")" > "${w}/genai.json"
_manifest "$(_genai "$(_sha other)" "$(_putg model.onnx graph)")" > "${w}/genai-odd.json"
_manifest "$(_genai "${A}" '')" > "${w}/genai-empty.json"
# _verdict <args...>: one run of _check, its output in out and its exit code in rc, so each case starts Chrome once.
_verdict() { out="$(_check "$@" 2>&1)"; rc=$?; }

t_case "--models passes when every model and license text answers with its manifest's bytes"
_verdict "${ISO}/models/" --models "${w}/ok.json"
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "ok   3 model files of ${w}/ok.json, 0 not their manifest's bytes"

t_case "--models checks each file of a GenAI directory below its archive's hash, and its license text"
_verdict "${ISO}/models/" --models "${w}/genai.json"
t_assert_eq 0 "${rc}"
t_assert_contains "${out}" "ok   3 model files of ${w}/genai.json, 0 not their manifest's bytes"
printf 'swapped' > "${M}/models/${A}/chat-web/model.onnx.data"
_verdict "${ISO}/models/" --models "${w}/genai.json"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "models/${A}/chat-web/model.onnx.data: 7 bytes, sha256 $(_sha swapped); want 7 bytes, sha256 $(_sha weights)"

t_case "a GenAI file outside its archive's models/<sha256>/<directory>/, or a GenAI entry without files, is a usage error"
for odd in genai-odd genai-empty; do
  t_assert_eq 2 "$(t_rc node "${CHECK}" "${ISO}/models/" --models "${w}/${odd}.json")" "${odd}"
done

t_case "--models fails a model whose served bytes differ, naming what came and what the manifest wants"
_verdict "${ISO}/models/" --models "${w}/wrong.json"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "models/$(_sha original)/t.onnx: 8 bytes, sha256 $(_sha tampered); want 8 bytes, sha256 $(_sha original)"

t_case "--models fails a host that answers a model with a page and 200, and says so"
_verdict "${ISO}/fallback/" --models "${w}/ok.json"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "FAIL 3 model files of ${w}/ok.json, 3 not their manifest's bytes"
t_assert_contains "${out}" "an HTML page in its place"

t_case "--models fails a model the host does not serve, by its status"
_verdict "${ISO}/models/" --models "${w}/missing.json"
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "HTTP 404 models/$(_sha gone)/gone.onnx"

t_case "a manifest whose path is not models/<its sha256>/, or no manifest, is a usage error"
t_assert_rc 2 node "${CHECK}" "${ISO}/models/" --models "${w}/odd.json"
t_assert_contains "$(t_out node "${CHECK}" "${ISO}/models/" --models "${w}/odd.json")" "is no model manifest of schema 1"
t_assert_rc 2 node "${CHECK}" "${ISO}/models/" --models "${w}/no-such.json"

t_case "a site that does not answer names each file's network error, not a status"
# Chrome rejects port 9 before the request can report ECONNREFUSED.
t_stop_children "${srv}"
srv=""
t_assert_contains "$(t_out node "${CHECK}" "${BASE}/" --files "${w}/site/clean" --scrolls 0 --settle-ms 0 --ready-ms 500)" "ECONNREFUSED index.html"

t_case "no base URL is a usage error"
t_assert_rc 2 node "${CHECK}"
t_assert_rc 2 node "${CHECK}" "${BASE}/clean/" --scrolls many

t_summary
