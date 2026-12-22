#!/usr/bin/env bash
# docs-site.sh plan|build|check|stage|live: the steps of build-docs.yml, one place to test them. See docs/docs-sites.md#the-reusable-workflow
set -euo pipefail

DOCS_SITE_HUB="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Owned at the reader, not in lint-env-knobs.allow: empty is no API reference, as build-docs.yml's api input left unset.
: "${DOCS_API:=}"

die() { printf '::error title=docs-site: %s::%s\n' "$1" "$2" >&2; exit 1; }

# _docs_site_default_dir <builder>: where that hub driver writes its site.
_docs_site_default_dir() {
  case "$1" in
    rustdoc) printf 'target/doc\n' ;;
    python) printf 'docs/build/html\n' ;;
    dartdoc) printf 'doc/api\n' ;;
    markdown) printf '.docs-markdown/html\n' ;;
    *) die "unknown builder" "builder must be rustdoc, python, dartdoc or markdown, got '$1'." ;;
  esac
}

# _docs_site_relative <name> <path>: a path inside the checkout, one line, no '..', nothing a shell would read.
_docs_site_relative() {
  case "$2" in
    /* | *..* | *[!A-Za-z0-9._/-]*) die "bad $1" "$1 must be a plain path inside the repository, got '$2'." ;;
  esac
}

# _docs_site_guides: DOCS_GUIDES, one <source>|<slug>|<nav title> per line, into DOCS_SITE_GUIDES with absolute sources.
_docs_site_guides() {
  local line src slug title
  DOCS_SITE_GUIDES=()
  while IFS= read -r line; do
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [ -n "${line}" ] || continue
    IFS='|' read -r src slug title <<<"${line}"
    [ -n "${src}" ] && [ -n "${slug}" ] && [ -n "${title}" ] || die "bad guide" "a guide is '<source>|<slug>|<nav title>', got '${line}'."
    _docs_site_relative "guide source" "${src}"
    case "${slug}" in
      *[!A-Za-z0-9_-]*) die "bad guide slug" "a slug names guide-<slug>.html, so letters, digits, - and _ only; got '${slug}'." ;;
    esac
    DOCS_SITE_GUIDES+=("$(pwd)/${src}|${slug}|${title}")
  done <<<"${DOCS_GUIDES:-}"
}

# _docs_site_api_input: DOCS_API is the markdown builder's, and names a driver it can run.
_docs_site_api_input() {
  [ "${DOCS_BUILDER:-}" = markdown ] || die "api without the markdown builder" "api adds an API reference to a markdown site; a rustdoc or dartdoc site is one already."
  case "${DOCS_API}" in
    rustdoc | dartdoc) ;;
    *) die "bad api" "api must be rustdoc or dartdoc, got '${DOCS_API}'." ;;
  esac
}

# plan: DOCS_COMMAND, DOCS_BUILDER, DOCS_API, DOCS_ARTIFACT, DOCS_SITE_DIR, DOCS_GUIDES and DOCS_HUB in; site-dir= and hub= lines out.
docs_site_plan() {
  local modes=0 site="${DOCS_SITE_DIR:-}"
  [ -z "${DOCS_COMMAND:-}" ] || modes=$((modes + 1))
  [ -z "${DOCS_BUILDER:-}" ] || modes=$((modes + 1))
  [ -z "${DOCS_ARTIFACT:-}" ] || modes=$((modes + 1))
  [ "${modes}" -eq 1 ] || die "one source" "set exactly one of command, builder and artifact; ${modes} are set."
  if [ -n "${DOCS_GUIDES:-}" ]; then
    case "${DOCS_BUILDER:-}" in
      dartdoc | rustdoc) ;;
      *) die "guides without a guide builder" "guides is the dartdoc and rustdoc builders' guide list; a command sets its own." ;;
    esac
    _docs_site_guides
  fi
  [ -z "${DOCS_API}" ] || _docs_site_api_input
  if [ -n "${DOCS_ARTIFACT:-}" ]; then
    [ -z "${site}" ] || die "site-dir with artifact" "the artifact's root is the site; leave site-dir empty."
    site=.docs-site
  elif [ -n "${DOCS_BUILDER:-}" ]; then
    _docs_site_default_dir "${DOCS_BUILDER}" >/dev/null
    site="${site:-$(_docs_site_default_dir "${DOCS_BUILDER}")}"
  fi
  [ -n "${site}" ] || die "no site-dir" "a command needs site-dir: the directory it builds the site into."
  _docs_site_relative site-dir "${site}"
  _docs_site_relative hub-path "${DOCS_HUB:-.}"
  printf 'site-dir=%s\nhub=%s\n' "${site%/}" "${DOCS_HUB:-.}"
}

# _docs_site_dartdoc: dartdoc_build_main with the hub's theme and the DOCS_GUIDES guide list.
_docs_site_dartdoc() {
  # shellcheck source=lib/dartdoc-build.sh
  source "${DOCS_SITE_HUB}/linux/scripts/lib/dartdoc-build.sh"
  # dart doc writes over doc/api, so a rebuild would keep the staged .htaccess, which stage then refuses.
  rm -rf doc/api
  _docs_site_guides
  # shellcheck disable=SC2034 # read by dartdoc_build_stage_guides and dartdoc_build_render_guides
  DARTDOC_BUILD_GUIDES=(${DOCS_SITE_GUIDES[@]+"${DOCS_SITE_GUIDES[@]}"})
  DARTDOC_BUILD_THEME_CSS="${DOCS_SITE_HUB}/third_party/DocumANTation/style/dartdoc.css"
  export DARTDOC_BUILD_THEME_CSS
  # shellcheck disable=SC2034 # read by dartdoc_build_generate
  DARTDOC_BUILD_CLEAN_CMD=(flutter pub get)
  # The README dart doc renders as index.html links images/ as the repository does.
  if [ -d images ]; then
    DARTDOC_BUILD_IMAGES_DIR="$(pwd)/images"
    export DARTDOC_BUILD_IMAGES_DIR
  fi
  dartdoc_build_main
}

# _docs_site_rustdoc: cargo_build_doc.sh, then the DOCS_GUIDES guides beside the root package's crate page, by dartdoc's renderer.
_docs_site_rustdoc() {
  local crate
  bash "${DOCS_SITE_HUB}/linux/scripts/02-toolchain/rust/cargo_build_doc.sh"
  [ -n "${DOCS_GUIDES:-}" ] || return 0
  # cargo_build_doc.sh's rule for the root package's doc directory.
  crate="$(grep -E '^name\s*=' Cargo.toml | head -n 1 | awk -F'"' '{print $2}')"
  # shellcheck source=lib/dartdoc-build.sh
  source "${DOCS_SITE_HUB}/linux/scripts/lib/dartdoc-build.sh"
  _docs_site_guides
  # shellcheck disable=SC2034 # read by dartdoc_build_stage_guides and dartdoc_build_render_guides
  DARTDOC_BUILD_GUIDES=("${DOCS_SITE_GUIDES[@]}")
  # shellcheck disable=SC2034 # read by the same two steps
  DARTDOC_BUILD_API_DIR="$(pwd)/target/doc" DARTDOC_BUILD_FLAVOR=rustdoc DARTDOC_BUILD_SHELL="${crate//-/_}/index.html"
  dartdoc_build_stage_guides
  dartdoc_build_prepare_python_env
  dartdoc_build_render_guides
}

# _docs_site_api <rustdoc|dartdoc>: that hub driver's reference into the markdown site's api/, over the stager's stub page.
_docs_site_api() {
  local site=.docs-markdown/html src crate first
  case "$1" in
    rustdoc) DOCS_GUIDES='' _docs_site_rustdoc; src=target/doc ;;
    dartdoc) DOCS_GUIDES='' _docs_site_dartdoc; src=doc/api ;;
  esac
  [ -d "${src}" ] || die "no API reference" "the $1 driver wrote nothing to ${src}."
  rm -f "${site}/api/index.html"
  mkdir -p "${site}/api"
  cp -R "${src}/." "${site}/api/"
  [ ! -e "${site}/api/index.html" ] || return 0
  # cargo doc writes no index.html: send /api/ to the root package's crate page, else to the first crate.
  crate="$( { grep -E '^name\s*=' Cargo.toml 2>/dev/null || true; } | head -n 1 | awk -F'"' '{print $2}')"
  crate="${crate//-/_}"
  if [ -z "${crate}" ] || [ ! -f "${site}/api/${crate}/index.html" ]; then
    first="$( { grep -o '"[A-Za-z0-9_]*"' "${site}/api/crates.js" 2>/dev/null || true; } | head -n 1)"
    crate="${first//\"/}"
  fi
  [ -n "${crate}" ] && [ -f "${site}/api/${crate}/index.html" ] || die "no crate page" "the $1 reference has no index.html and no crate page to send /api/ to."
  printf '<!DOCTYPE html>\n<html><head><meta charset="utf-8"><meta http-equiv="refresh" content="0; url=%s/index.html"><title>API reference</title></head>\n<body><a href="%s/index.html">API reference</a></body></html>\n' \
    "${crate}" "${crate}" > "${site}/api/index.html"
}

# _docs_site_family_menu <site>: the theme's family menu on the site's dartdoc and rustdoc pages; a Sphinx page has it already.
_docs_site_family_menu() {
  local url
  # The file, not the checkout: the container's user does not own it, and git would refuse to read it.
  url="$(git config --file .git/config --get remote.origin.url 2>/dev/null || true)"
  python3 "${DOCS_SITE_HUB}/linux/scripts/lib/docs-family-menu.py" "$1" "${url}"
}

# build [<site>]: inside the image, at the repository root; the command or the hub driver the builder names, then the family menu and check <site>.
docs_site_build() {
  case "${DOCS_BUILDER:-}" in
    '') bash -lc "${DOCS_COMMAND:?no command and no builder}" ;;
    rustdoc) _docs_site_rustdoc ;;
    python) bash "${DOCS_SITE_HUB}/linux/scripts/02-toolchain/python/ci_build_docs.sh" ;;
    dartdoc) _docs_site_dartdoc ;;
    markdown)
      bash "${DOCS_SITE_HUB}/linux/scripts/build-markdown-site.sh"
      [ -z "${DOCS_API}" ] || _docs_site_api "${DOCS_API}"
      ;;
    *) die "unknown builder" "builder must be rustdoc, python, dartdoc or markdown, got '${DOCS_BUILDER}'." ;;
  esac
  [ -n "${1:-}" ] || return 0
  _docs_site_family_menu "$1"
  docs_site_check "$1"
}

# _docs_site_isolated_app <site> <dir>: the isolated-app .htaccess into a web app's directory below the site's root.
_docs_site_isolated_app() {
  _docs_site_relative "isolated app" "$2"
  [ -f "$1/$2/index.html" ] || die "no isolated app" "'$2' has no index.html in the site: the app's build wrote nothing there."
  [ ! -e "$1/$2/.htaccess" ] || die "the app ships a .htaccess" "the hub owns an isolated app's .htaccess; '$2' brought its own."
  cp "${DOCS_SITE_HUB}/linux/webserver/templates/flutter-web-isolated.htaccess" "$1/$2/.htaccess"
}

# _docs_site_404 <site>: the 404 page with the brand's sheet and script inside, since it is served at any depth of any generator's site.
_docs_site_404() {
  local page web="${DOCS_SITE_HUB}/shared/web"
  page="$(< "${DOCS_SITE_HUB}/linux/webserver/templates/docs-site-404.html")"
  page="${page/"/* brand.css */"/"$(< "${web}/css/brand.css")"}"
  page="${page/"/* sky-compass.js */"/"$(< "${web}/javascript/sky-compass.js")"}"
  printf '%s\n' "${page}" > "$1/404.html"
}

# stage <site> [--allow FILE] [--no-htaccess] [--isolated-app DIR]...: the hub's .htaccess files and 404 page in, then the link gate over the result.
docs_site_stage() {
  local site="${1:?usage: docs-site.sh stage <site dir> [--allow FILE] [--no-htaccess] [--isolated-app DIR]...}" htaccess=1 templates app
  local -a gate=() apps=()
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --allow) gate+=(--allow "${2:?--allow needs a file}"); shift 2 ;;
      --no-htaccess) htaccess=0; shift ;;
      --isolated-app) apps+=("${2:?--isolated-app needs a directory}"); shift 2 ;;
      *) die "bad argument" "stage takes --allow FILE, --no-htaccess and --isolated-app DIR, got '$1'." ;;
    esac
  done
  [ -d "${site}" ] || die "no site" "'${site}' is not a directory: the build wrote its site somewhere else, or nothing."
  templates="${DOCS_SITE_HUB}/linux/webserver/templates"
  if [ "${htaccess}" -eq 1 ]; then
    [ ! -e "${site}/.htaccess" ] || die "the site ships a .htaccess" "the hub owns a docs site's .htaccess; pass htaccess: false to publish your own."
    cp "${templates}/docs-site.htaccess" "${site}/.htaccess"
    [ -e "${site}/404.html" ] || _docs_site_404 "${site}"
  fi
  for app in ${apps[@]+"${apps[@]}"}; do _docs_site_isolated_app "${site}" "${app%/}"; done
  "${PYTHON:-python3}" "${DOCS_SITE_HUB}/linux/scripts/verify_site_links.py" "${site}" ${gate[@]+"${gate[@]}"}
}

# check <site> [--if-chrome]: every sidebar toggle clicked in headless Chrome; --if-chrome skips where the image has no Chrome.
docs_site_check() {
  local site="${1:?usage: docs-site.sh check <site dir> [--if-chrome]}"
  case "${2:-}" in
    '') ;;
    --if-chrome)
      if [ -z "${CHROME_EXECUTABLE:-}" ]; then
        printf 'docs-site: sidebar check skipped: no CHROME_EXECUTABLE (the family image sets it on amd64 and arm64)
'
        return 0
      fi
      ;;
    *) die "bad argument" "check takes --if-chrome, got '$2'." ;;
  esac
  command -v node >/dev/null 2>&1 || die "no node" "the sidebar check runs on node, which the family image carries."
  node "${DOCS_SITE_HUB}/linux/scripts/check-docs-sidebars.js" "${site}"
  # A markdown site's API reference has its own layout, so the check runs over it on its own.
  if [ -e "${site}/api/crates.js" ] || [ -e "${site}/api/static-assets/docs.dart.js" ]; then
    node "${DOCS_SITE_HUB}/linux/scripts/check-docs-sidebars.js" "${site}/api"
  fi
}

# _docs_site_live_fixtures <dir>: ModelANT's two_cats.jpg, checked through the parity lock, and the tiny GenAI model, for an inference hook.
_docs_site_live_fixtures() {
  local lib="${DOCS_SITE_HUB}/linux/scripts/lib" photo
  source "${lib}/data-lock-member.sh"
  photo="$(data_lock_member "${lib}/ort-web-parity.lock" deim_dfine_n_coco.contract.tar.gz contracts/fixtures/two_cats.jpg "$1/lock")" || return 1
  mv "${photo}" "$1/two_cats.jpg"
  python3 -I "${lib}/tiny-genai-model.py" --out "$1/tiny-genai" >/dev/null
}

# live <site>: after the publish, check-live-site.js --isolated on each DOCS_ISOLATED_APPS app at DOCS_LIVE_URL, against the files and models published.
docs_site_live() {
  # Owned at the reader, not in lint-env-knobs.allow: empty is refused below, as build-docs.yml's inputs left unset.
  : "${DOCS_LIVE_URL:=}"
  : "${DOCS_ISOLATED_APPS:=}"
  local site="${1:?usage: docs-site.sh live <site dir>}" base="${DOCS_LIVE_URL:-}" app failed=0 fixtures=""
  local -a apps=() models=() inference=()
  case "${base}" in
    https://*) ;;
    *) die "bad live-url" "live-url is the published site's https:// address, got '${base}'." ;;
  esac
  read -ra apps <<<"${DOCS_ISOLATED_APPS:-}"
  [ "${#apps[@]}" -gt 0 ] || die "no isolated app" "the live check runs on the isolated-apps; none is named."
  [ -d "${site}" ] || die "no site" "'${site}' is not a directory: the checked site was not downloaded."
  command -v node >/dev/null 2>&1 || die "no node" "the live check runs on node, which the family image carries."
  for app in "${apps[@]}"; do
    app="${app%/}"
    _docs_site_relative "isolated app" "${app}"
    models=()
    # The published tree is the truth: a manifest in it means the server must answer each model with its bytes.
    [ ! -f "${site}/${app}/models/manifest.json" ] || models=(--models "${site}/${app}/models/manifest.json")
    inference=()
    # A published live-check.json declares the app's inference hook: docs/ftp-deploys.md#the-inference-hook
    if [ -f "${site}/${app}/live-check.json" ]; then
      if [ -z "${fixtures}" ]; then
        fixtures="$(mktemp -d)"
        _docs_site_live_fixtures "${fixtures}"
      fi
      inference=(--inference "${site}/${app}/live-check.json" --fixtures "${fixtures}")
    fi
    # Every app is checked even after a red one, so one run names every broken app.
    node "${DOCS_SITE_HUB}/linux/scripts/check-live-site.js" "${base%/}/${app}/" ${models[@]+"${models[@]}"} --files "${site}/${app}" --isolated \
      ${inference[@]+"${inference[@]}"} || failed=1
  done
  [ -z "${fixtures}" ] || rm -rf "${fixtures}"
  return "${failed}"
}

case "${1:-}" in
  plan) docs_site_plan ;;
  build) shift; docs_site_build "$@" ;;
  check) shift; docs_site_check "$@" ;;
  stage) shift; docs_site_stage "$@" ;;
  live) shift; docs_site_live "$@" ;;
  *) die "usage" "docs-site.sh plan | build [<site dir>] | check <site dir> [--if-chrome] | stage <site dir> [--allow FILE] [--no-htaccess] [--isolated-app DIR]... | live <site dir>" ;;
esac
