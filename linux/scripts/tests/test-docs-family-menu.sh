#!/usr/bin/env bash
# docs-family-menu.py: the theme's menu on dartdoc and rustdoc pages only, with paths from each page. See docs/docs-family-menu.md#how-an-api-page-gets-it
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
LIB="$(cd "${TESTS_DIR}/../lib" && pwd)"
PY="${PREFLIGHT_PYTHON:-python3}"
w="$(mktemp -d)"
trap 'rm -rf "${w}"' EXIT

# A hub with a small theme: the suite must not need the submodule, and the runner's python3 may lack Jinja.
PKG="${w}/hub/third_party/DocumANTation/sphinx-kataglyphis-theme/sphinx_kataglyphis"
mkdir -p "${w}/hub/linux/scripts/lib" "${PKG}/_static/css" "${PKG}/_static/js" "${PKG}/_static/kataglyphis-family" "${PKG}/templates" "${w}/stub"
cp "${LIB}/docs-family-menu.py" "${w}/hub/linux/scripts/lib/"
cat > "${w}/stub/jinja2.py" <<'PY'
class FileSystemLoader:
    def __init__(self, path):
        pass


class Environment:
    def __init__(self, loader, autoescape):
        assert autoescape

    def get_template(self, name):
        assert name == "kataglyphis-family-bar.html"
        return self

    def render(self, kataglyphis_family):
        sites = kataglyphis_family["sites"]
        return "<nav>" + "".join(f'<a href="{s["href"]}"><img src="{s["logo_src"]}"></a>' for s in sites) + "</nav>"
PY
: > "${PKG}/__init__.py"
echo '{}' > "${PKG}/family.json"
cat > "${PKG}/family.py" <<'PY'
LOGO_DIR = "kataglyphis-family"
TEMPLATES_DIR = "templates"


def menu(repository_url, project):
    sites = [{"name": n, "url": f"https://{n}.example/", "logo": n, "current": repository_url.endswith(n)} for n in ("one", "two")]
    return {"logo": "family", "sites": sites}
PY
for logo in family one two; do echo "<svg/>" > "${PKG}/_static/kataglyphis-family/${logo}.svg"; done
echo "theme_script();" > "${PKG}/_static/js/kataglyphis-family.js"
_css() {
  printf ':root {\n  --brand: green;\n}\n/* generated:brand-tokens:end */\n.unrelated { color: red; }\n/* -- The family menu --- */\nhtml[data-theme="dark"] .kg-family { color: white; }\n%s\n.kg-family-footer { margin: 0; }\n' "$1"
}
_css '/* -- The family line in the footer --- */' > "${PKG}/_static/css/custom.css"

# _site <dir>: one page of each kind.
_site() {
  mkdir -p "$1/crate/deep" "$1/app"
  printf '<html><head></head><body class="rustdoc mod"><main></main></body></html>' > "$1/crate/deep/index.html"
  printf '<html><head></head><body data-base-href="" class="light-theme"><script src="static-assets/docs.dart.js"></script></body></html>' > "$1/index.html"
  printf '<html><head></head><body><script src="flutter_bootstrap.js"></script></body></html>' > "$1/app/index.html"
}
_menu() { PYTHONPATH="${w}/stub" "${PY}" "${w}/hub/linux/scripts/lib/docs-family-menu.py" "$@"; }

_site "${w}/site"
app_before="$(cat "${w}/site/app/index.html")"
t_case "each generated page loads the menu from the site's root, right after <body>"
t_assert_contains "$(_menu "${w}/site" https://github.com/K/two)" "docs-family-menu: 2 page(s)"
t_assert_contains "$(cat "${w}/site/index.html")" 'class="light-theme"><script src="kataglyphis-family/menu.js" data-root="" data-generator="dartdoc"></script>'
deep="$(cat "${w}/site/crate/deep/index.html")"
t_assert_contains "${deep}" '<body class="rustdoc mod"><script src="../../kataglyphis-family/menu.js" data-root="../../" data-generator="rustdoc"></script>'
t_assert_contains "${deep}" '<link rel="stylesheet" href="../../kataglyphis-family/menu.css"></head>'
t_assert_eq "${app_before}" "$(cat "${w}/site/app/index.html")" "a web app in the site is no docs page"

t_case "the menu holds every site; the current one links to this site's own start page"
js="$(cat "${w}/site/kataglyphis-family/menu.js")"
t_assert_contains "${js}" 'https://one.example/'
t_assert_contains "${js}" '%ROOT%index.html'
t_assert_no_grep "${w}/site/kataglyphis-family/menu.js" 'https://two\.example/'
t_assert_contains "${js}" 'theme_script();' "the theme's own behaviour: Escape and a click elsewhere close it"
for logo in family one two; do t_assert_ok test -s "${w}/site/kataglyphis-family/${logo}.svg"; done

t_case "the styles are the theme's tokens and menu rules alone, dark in both generators"
css="$(cat "${w}/site/kataglyphis-family/menu.css")"
t_assert_contains "${css}" '--brand: green'
t_assert_contains "${css}" ':is(html[data-theme="dark"], html[data-theme="ayu"], body.dark-theme) .kg-family'
t_assert_no_grep "${w}/site/kataglyphis-family/menu.css" '\.unrelated'
t_assert_no_grep "${w}/site/kataglyphis-family/menu.css" '\.kg-family-footer'

t_case "the theme's font lies beside the menu, so no page asks a font host"
mkdir -p "${PKG}/_static/fonts"
echo "font" > "${PKG}/_static/fonts/brand.woff2"
echo "@font-face { src: url('../fonts/brand.woff2'); }" > "${PKG}/_static/css/fonts.css"
_site "${w}/font"
_menu "${w}/font" https://github.com/K/two >/dev/null
t_assert_contains "$(cat "${w}/font/kataglyphis-family/menu.css")" "url('brand.woff2')"
t_assert_ok test -s "${w}/font/kataglyphis-family/brand.woff2"

t_case "a second run adds no second bar"
t_assert_contains "$(_menu "${w}/site" https://github.com/K/two)" "docs-family-menu: 0 page(s)"
t_assert_eq "${deep}" "$(cat "${w}/site/crate/deep/index.html")"

t_case "a site without generated pages gets no folder"
mkdir -p "${w}/plain"
echo '<html><head></head><body></body></html>' > "${w}/plain/index.html"
_menu "${w}/plain" "" >/dev/null
t_assert_ok test ! -e "${w}/plain/kataglyphis-family"

t_case "a theme without the menu's section or family.json fails the build"
_css '/* renamed */' > "${PKG}/_static/css/custom.css"
_site "${w}/broken"
t_assert_contains "$(t_out _menu "${w}/broken" "")" "the theme's custom.css has no"
rm "${PKG}/family.json"
_site "${w}/no-theme"
t_assert_contains "$(t_out _menu "${w}/no-theme" "")" "check out the DocumANTation submodule"

t_summary
