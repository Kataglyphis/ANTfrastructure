#!/usr/bin/env bash
# A dartdoc site opens in the visitor's colour scheme, like the family's Sphinx and rustdoc sites.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
LIB="$(cd "${TESTS_DIR}/../lib" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
API="$WORK/api"
mkdir -p "$API/sub"
printf '<html><body data-base-href="" class="light-theme">\n<p>a</p></body></html>\n' >"$API/index.html"
printf '<html><body class="dark-theme">\n</body></html>\n' >"$API/sub/page.html"
printf 'not html <body class="dark-theme">\n' >"$API/notes.txt"

# pipefail, as the docs builds run it: a stage's failure must fail the step.
_run() { DARTDOC_BUILD_API_DIR="$API" bash -c 'set -o pipefail; source "$1/dartdoc-build.sh"; dartdoc_build_follow_browser_theme' _ "$LIB"; }

t_case "every page gets the script right after <body>, and keeps the light class dartdoc defaults to"
t_assert_rc 0 _run
for f in index.html sub/page.html; do
  t_assert_eq 1 "$(grep -c 'class="light-theme"><script data-kataglyphis-theme>' "$API/$f")" "$f: script after <body>"
  t_assert_eq 0 "$(grep -c 'class="dark-theme"' "$API/$f")" "$f: no forced dark class"
done
t_assert_contains "$(cat "$API/index.html")" 'getItem("colorTheme")===null&&matchMedia("(prefers-color-scheme: dark)")' \
  "a saved button choice wins; otherwise the browser decides"
t_assert_eq 'not html <body class="dark-theme">' "$(cat "$API/notes.txt")" "only HTML is touched"

t_case "a rebuild adds no second copy"
t_assert_rc 0 _run
t_assert_eq 1 "$(grep -o 'data-kataglyphis-theme' "$API/index.html" | wc -l)" "one script after two runs"

t_case "a tree where some pages already carry the script themes only the rest"
printf '<html><body class="dark-theme">\n</body></html>\n' >"$API/sub/new.html"
t_assert_rc 0 _run
t_assert_eq 1 "$(grep -o 'data-kataglyphis-theme' "$API/sub/new.html" | wc -l)" "the new page is themed"
t_assert_eq 1 "$(grep -o 'data-kataglyphis-theme' "$API/index.html" | wc -l)" "the old page keeps one script"

t_case "no generated tree is a failure, not a pass"
_missing() { DARTDOC_BUILD_API_DIR="$WORK/none" bash -c 'source "$1/dartdoc-build.sh"; dartdoc_build_follow_browser_theme' _ "$LIB"; }
t_assert_rc 1 _missing

t_summary
