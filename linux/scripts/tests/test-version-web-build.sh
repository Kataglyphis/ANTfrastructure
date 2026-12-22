#!/usr/bin/env bash
# version-web-build.py over a fixture build/web: hashed addresses, the engine's folder, the revalidate rule, a second run. See linux/webserver/README.md#versioned-addresses-for-a-web-build
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
TOOL="${TESTS_DIR}/../05-frameworks/flutter/version-web-build.py"
PY="${PREFLIGHT_PYTHON:-python3}"

t_skip_unless "a POSIX python3" t_posix_python

w="$(mktemp -d)"
trap 'rm -rf "${w}"' EXIT

# _build <dir>: what flutter build web leaves, reduced to the lines the tool reads.
_build() {
  mkdir -p "$1/canvaskit" "$1/css"
  printf 'wasm one' > "$1/main.dart.wasm"
  printf 'mjs' > "$1/main.dart.mjs"
  printf 'js' > "$1/main.dart.js"
  printf 'body {}' > "$1/css/cookie.css"
  printf 'engine' > "$1/canvaskit/skwasm.wasm"
  printf 'symbols' > "$1/canvaskit/skwasm.js.symbols"
  printf '# Begin .htaccess\n' > "$1/.htaccess"
  cat > "$1/flutter_bootstrap.js" <<'JS'
_flutter.buildConfig = {"engineRevision":"4d35714800b9266b6693","builds":[{"mainWasmPath":"main.dart.wasm","jsSupportRuntimePath":"main.dart.mjs"},{"mainJsPath":"main.dart.js"}]};
_flutter.loader.load({
  config: {
    fontFallbackBaseUrl: "fallback-fonts/",
  },
});
JS
  cat > "$1/index.html" <<'HTML'
<link rel="canonical" href="https://example.org/site.css">
<link rel="stylesheet" href="css/cookie.css">
<script src="flutter_bootstrap.js" async></script>
HTML
}
_hash() { sha256sum "$1" | cut -c1-12; }
_sums() { (cd "$1" && find . -type f | LC_ALL=C sort | xargs sha256sum); }

_build "${w}/web"
t_case "every entry file is named with its own hash, in the bootstrap and in index.html"
t_assert_ok "${PY}" -I "${TOOL}" "${w}/web"
boot="$(cat "${w}/web/flutter_bootstrap.js")"
for f in main.dart.wasm main.dart.mjs main.dart.js; do
  t_assert_contains "${boot}" "\"${f}?v=$(_hash "${w}/web/${f}")\""
done
page="$(cat "${w}/web/index.html")"
t_assert_contains "${page}" "href=\"css/cookie.css?v=$(_hash "${w}/web/css/cookie.css")\""
t_assert_contains "${page}" "src=\"flutter_bootstrap.js?v=$(_hash "${w}/web/flutter_bootstrap.js")\""
t_assert_contains "${page}" 'href="https://example.org/site.css"' "another site's file keeps its address"

t_case "the engine loads from a folder named after its revision; canvaskit/ stays"
t_assert_contains "${boot}" 'canvasKitBaseUrl: "canvaskit-4d35714800b9/"'
t_assert_eq engine "$(cat "${w}/web/canvaskit-4d35714800b9/skwasm.wasm" 2>&1)"
t_assert_eq engine "$(cat "${w}/web/canvaskit/skwasm.wasm" 2>&1)"
t_assert_ok test ! -e "${w}/web/canvaskit-4d35714800b9/skwasm.js.symbols"

t_case "the built .htaccess keeps its rules and has the browser ask again for what carries no version"
rules="$(cat "${w}/web/.htaccess")"
t_assert_contains "${rules}" "# Begin .htaccess"
t_assert_contains "${rules}" 'Header set Cache-Control "no-cache"'
pattern="$(sed -nE 's/.*<FilesMatch "(.*)">.*/\1/p' "${w}/web/.htaccess")"
_asks() { printf '%s\n%s\n' "${pattern}" "$1" | "${PY}" -c 'import re, sys; r, s = sys.stdin.read().split("\n")[:2]; print(1 if re.search(r, s) else 0)'; }
for f in index.html sqlite3.wasm AssetManifest.bin.json favicon.png NOTICES; do t_assert_eq 1 "$(_asks "${f}")" "${f}"; done
for f in main.dart.wasm main.dart.mjs skwasm.js cookie.css; do t_assert_eq 0 "$(_asks "${f}")" "${f}"; done

t_case "fonts and the text the app fetches are compressed, the extensionless NOTICES too"
t_assert_contains "${rules}" "AddOutputFilter DEFLATE ttf otf mjs json md csv txt"
t_assert_contains "${rules}" $'<Files "NOTICES">\n        SetOutputFilter DEFLATE'

t_case "a second run over the same folder changes nothing"
before="$(_sums "${w}/web")"
t_assert_ok "${PY}" -I "${TOOL}" "${w}/web"
t_assert_eq "${before}" "$(_sums "${w}/web")"

t_case "a changed file gets a new address"
printf 'wasm two' > "${w}/web/main.dart.wasm"
t_assert_ok "${PY}" -I "${TOOL}" "${w}/web"
t_assert_contains "$(cat "${w}/web/flutter_bootstrap.js")" "\"main.dart.wasm?v=$(_hash "${w}/web/main.dart.wasm")\""

t_case "a bootstrap without the font line fails and says what it misses"
_build "${w}/bare"
sed -i '/fontFallbackBaseUrl/d' "${w}/bare/flutter_bootstrap.js"
t_assert_rc 1 "${PY}" -I "${TOOL}" "${w}/bare"
t_assert_contains "$(t_out "${PY}" -I "${TOOL}" "${w}/bare")" "fontFallbackBaseUrl"

t_summary
