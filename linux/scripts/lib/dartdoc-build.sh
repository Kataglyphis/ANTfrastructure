#!/usr/bin/env bash
# Sourced core (no shell options); dart doc's only seams are styles.css and its HTML. docs/shared-script-libraries.md#dartdoc-buildsh--theme-and-enrich-a-dart-doc-site
[ -n "${_DARTDOC_BUILD_SH_LOADED:-}" ] && return 0
_DARTDOC_BUILD_SH_LOADED=1

_DARTDOC_BUILD_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./log-bootstrap.sh
source "${_DARTDOC_BUILD_LIB_DIR}/log-bootstrap.sh"

_dartdoc_build_root() {
  printf '%s\n' "${DARTDOC_BUILD_PROJECT_ROOT:-$(pwd)}"
}

_dartdoc_build_doc_root() {
  printf '%s\n' "${DARTDOC_BUILD_DOC_ROOT:-$(_dartdoc_build_root)/doc}"
}

# DARTDOC_BUILD_API_DIR: another generator's site, such as rustdoc's target/doc, for the guide steps.
_dartdoc_build_api_dir() {
  printf '%s\n' "${DARTDOC_BUILD_API_DIR:-$(_dartdoc_build_doc_root)/api}"
}

# A missing tree means the generator never ran; a later step would report green over nothing.
_dartdoc_build_require_api_dir() {
  local api_dir
  api_dir="$(_dartdoc_build_api_dir)"
  if [[ ! -d "${api_dir}" ]]; then
    err "No generated documentation at ${api_dir} (did dartdoc_build_generate run?)."
  fi
  printf '%s\n' "${api_dir}"
}

# The family image's interpreter prefix: inside it, the parser comes from the image or not at all.
_DARTDOC_BUILD_IMAGE_VENV=/opt/venv

# _dartdoc_build_parser_pin <requirements>: the markdown-it-py version the renderer is written against.
_dartdoc_build_parser_pin() {
  sed -n 's/^markdown-it-py==\([0-9][0-9.]*\).*/\1/p' "$1" | head -n 1
}

# _dartdoc_build_locked_pin [project]: the pin from quality/dartdoc's uv.lock, read from a throwaway export.
_dartdoc_build_locked_pin() {
  local project="${1:-${_DARTDOC_BUILD_LIB_DIR}/../../../quality/dartdoc}" req pin="" rc=0
  req="$(mktemp "${TMPDIR:-/tmp}/dartdoc-guides.XXXXXX")" || return 1
  bash "${_DARTDOC_BUILD_LIB_DIR}/../01-core/uv-lock-export.sh" "${project}" "${req}" >&2 || rc=$?
  [ "${rc}" -ne 0 ] || pin="$(_dartdoc_build_parser_pin "${req}")"
  rm -f -- "${req}"
  printf '%s\n' "${pin}"
  return "${rc}"
}

# _dartdoc_build_has_parser <python> <version> [parts]: does it import markdown_it at that version, or at one with the same first parts?
_dartdoc_build_has_parser() {
  "$1" -c 'import sys, markdown_it
have, want = (version.split(".")[: int(sys.argv[2])] for version in (markdown_it.__version__, sys.argv[1]))
sys.exit(have != want)' "$2" "${3:-9}" >/dev/null 2>&1
}

# _dartdoc_build_host_venv [requirements]: a workstation without the image; the one path that downloads.
_dartdoc_build_host_venv() {
  local venv_dir python
  venv_dir="${DARTDOC_BUILD_VENV_DIR:-${TMPDIR:-/tmp}/kataglyphis-dartdoc-venv}"
  warn "No python3 with the pinned markdown-it-py; installing it into ${venv_dir} (a workstation only)"
  # shellcheck source=../01-core/python_uv.sh
  source "${_DARTDOC_BUILD_LIB_DIR}/../01-core/python_uv.sh" || return 1
  uv_ensure_installed || return 1
  uv_venv_create "${venv_dir}" "" || return 1 # "" skips the --python pin, honouring UV_PYTHON
  if [[ -n "${DARTDOC_BUILD_REQUIREMENTS:-}" ]]; then
    uv_pip_install_requirements "${venv_dir}" "$1" || return 1
  else
    uv_pip_install_locked_project "${venv_dir}" "${_DARTDOC_BUILD_LIB_DIR}/../../../quality/dartdoc" || return 1
  fi

  python="${venv_dir}/bin/python"
  if [[ ! -x "${python}" ]]; then
    python="${venv_dir}/Scripts/python.exe"
  fi
  if [[ ! -x "${python}" ]]; then
    err "No usable interpreter in ${venv_dir} after uv_venv_create."
  fi
  DARTDOC_BUILD_PYTHON="${python}"
}

# Python environment: the image's python3 carries the parser, so CI never downloads it. docs/shared-script-libraries.md#the-renderers-python
dartdoc_build_prepare_python_env() {
  local requirements pin python
  if [[ -n "${DARTDOC_BUILD_PYTHON:-}" ]]; then
    info "Using the caller's interpreter: ${DARTDOC_BUILD_PYTHON}"
    return 0
  fi
  if [[ -n "${DARTDOC_BUILD_REQUIREMENTS:-}" ]]; then
    requirements="${DARTDOC_BUILD_REQUIREMENTS}"
    pin="$(_dartdoc_build_parser_pin "${requirements}")"
  else
    requirements="quality/dartdoc's uv.lock"
    pin="$(_dartdoc_build_locked_pin)" || pin=""
  fi
  if [[ -z "${pin}" ]]; then
    err "No markdown-it-py==<version> pin in ${requirements}."
  fi
  python="$(command -v python3 || true)"
  if [[ -n "${python}" ]] && _dartdoc_build_has_parser "${python}" "${pin}"; then
    info "Using ${python}: it imports markdown-it-py ${pin}"
  elif [[ "${CI:-}" == "true" || -d "${_DARTDOC_BUILD_IMAGE_VENV}" ]]; then
    # A pin moves hours or days before the image that carries it.
    _dartdoc_build_has_parser "${python}" "${pin}" 1 ||
      err "python3 (${python:-not found}) lacks markdown-it-py ${pin%%.*}; CI and the image never download it. Put ${pin} in the image from ${requirements}, or set DARTDOC_BUILD_PYTHON."
    warn "${python} has another markdown-it-py ${pin%%.*} than the ${pin} of ${requirements}; the next image brings that one"
  else
    _dartdoc_build_host_venv "${DARTDOC_BUILD_REQUIREMENTS:-}" || return 1
    python="${DARTDOC_BUILD_PYTHON}"
  fi
  DARTDOC_BUILD_PYTHON="${python}"
  export DARTDOC_BUILD_PYTHON
}

# The SDK's dartdoc can lag fixes; keep its pub tool isolated from the caller's app and global tools.
_dartdoc_build_default_doc() {
  local loader_status
  # shellcheck source=../01-core/load-versions-env.sh
  source "${_DARTDOC_BUILD_LIB_DIR}/../01-core/load-versions-env.sh"
  loader_status=$?
  if [ "$loader_status" -ne 0 ]; then return "$loader_status"; fi
  declare -F version_has_numeric_parts >/dev/null || err 'Required version_has_numeric_parts missing from load-versions-env.sh.'
  load_versions_env "${_DARTDOC_BUILD_LIB_DIR}/../01-core/tool-pins.env"
  if ! version_has_numeric_parts "${DARTDOC_VERSION:-}" 3; then
    err "No exact DARTDOC_VERSION in tool-pins.env."
  fi
  local cache
  cache="${DARTDOC_BUILD_TOOL_CACHE:-$(_dartdoc_build_root)/.dart_tool/dartdoc-tool}/${DARTDOC_VERSION}"
  if ! PUB_CACHE="${cache}" dart pub global list | grep -qxF "dartdoc ${DARTDOC_VERSION}"; then
    info "Resolving official dartdoc ${DARTDOC_VERSION} in ${cache}"
    PUB_HOSTED_URL=https://pub.dev PUB_CACHE="${cache}" \
      dart pub global activate dartdoc "${DARTDOC_VERSION}" --no-executables || return 1
  fi
  if ! PUB_CACHE="${cache}" dart pub global list | grep -qxF "dartdoc ${DARTDOC_VERSION}"; then
    err "The docs tool cache does not contain dartdoc ${DARTDOC_VERSION} after activation."
  fi
  PUB_HOSTED_URL=https://pub.dev PUB_CACHE="${cache}" dart pub global run dartdoc:dartdoc
}

# Generation: explicit caller commands still win over the shared default tool.
dartdoc_build_generate() {
  local root
  local -a clean_cmd=() doc_cmd=()
  root="$(_dartdoc_build_root)"
  if [[ -n "${DARTDOC_BUILD_CLEAN_CMD+set}" ]]; then
    clean_cmd=("${DARTDOC_BUILD_CLEAN_CMD[@]}")
  fi
  if [[ -n "${DARTDOC_BUILD_DOC_CMD+set}" ]]; then
    doc_cmd=("${DARTDOC_BUILD_DOC_CMD[@]}")
  fi
  if [[ ${#doc_cmd[@]} -eq 0 ]]; then
    doc_cmd=(_dartdoc_build_default_doc)
  fi

  if [[ ${#clean_cmd[@]} -gt 0 ]]; then
    info "Cleaning the build tree: ${clean_cmd[*]}"
    (
      cd "${root}" || exit 1
      "${clean_cmd[@]}"
    ) || return 1
  fi
  info "Generating API documentation: ${doc_cmd[*]}"
  (
    cd "${root}" || exit 1
    "${doc_cmd[@]}"
  )
}

# Theming: truncate a previous append at the sheet's first line so rebuilds cannot stack copies.
dartdoc_build_apply_theme() {
  local theme api_dir target marker
  theme="${DARTDOC_BUILD_THEME_CSS:-}"
  if [[ -z "${theme}" ]]; then
    err "No theme sheet configured (set DARTDOC_BUILD_THEME_CSS to the generated dartdoc.css)."
  fi
  if [[ ! -f "${theme}" ]]; then
    err "Theme sheet not found: ${theme} (run DocumANTation style/generate_style.py --write)."
  fi
  api_dir="$(_dartdoc_build_require_api_dir)" || return 1
  target="${api_dir}/static-assets/styles.css"
  if [[ ! -f "${target}" ]]; then
    err "No dartdoc stylesheet at ${target}; the generated tree is incomplete."
  fi

  marker="$(head -n 1 "${theme}")"
  if grep -qxF -- "${marker}" "${target}"; then
    info "Removing the previous theme append from ${target}"
    awk -v marker="${marker}" '$0 == marker { exit } { print }' "${target}" >"${target}.new"
    mv "${target}.new" "${target}"
  fi
  info "Appending the generated brand theme to ${target}"
  cat "${theme}" >>"${target}"
}

# Without a saved theme-button choice the browser's scheme decides, as on the Sphinx and rustdoc sites. docs/shared-script-libraries.md#dartdoc-buildsh--theme-and-enrich-a-dart-doc-site
_DARTDOC_BUILD_THEME_SCRIPT='<script data-kataglyphis-theme>try{if(localStorage.getItem("colorTheme")===null\&\&matchMedia("(prefers-color-scheme: dark)").matches){document.body.classList.replace("light-theme","dark-theme")}}catch(e){}</script>'
dartdoc_build_follow_browser_theme() {
  local api_dir
  api_dir="$(_dartdoc_build_require_api_dir)" || return 1
  info "Making the browser's colour scheme the default in ${api_dir}"
  find "${api_dir}" -type f -name '*.html' -print0 |
    # grep -L exits 1 when no page has the script yet, which is every first build; 2 is still a failure.
    xargs -0 -r sh -c 'grep -LZ -- data-kataglyphis-theme "$@"; [ "$?" -le 1 ]' _ |
    xargs -0 -r sed -i -e 's/class="dark-theme"/class="light-theme"/' \
      -e "s|<body[^>]*>|&${_DARTDOC_BUILD_THEME_SCRIPT}|"
}

# Assets and guide pages
dartdoc_build_copy_images() {
  local images api_dir
  images="${DARTDOC_BUILD_IMAGES_DIR:-}"
  if [[ -z "${images}" ]]; then
    info "No image directory configured; nothing to copy"
    return 0
  fi
  if [[ ! -d "${images}" ]]; then
    err "DARTDOC_BUILD_IMAGES_DIR points at a missing directory: ${images}"
  fi
  api_dir="$(_dartdoc_build_require_api_dir)" || return 1
  info "Copying ${images} into ${api_dir}/images"
  mkdir -p "${api_dir}/images"
  cp -a "${images}/." "${api_dir}/images/"
}

# <fields> <shape> <setting> <entries>...; the one | splitter, whose last field absorbs further |.
_dartdoc_build_split() {
  local want="$1" shape="$2" name="$3" entry a b c
  shift 3
  for entry in "$@"; do
    c=""
    if [[ "${want}" -eq 3 ]]; then
      IFS='|' read -r a b c <<<"${entry}"
    else
      IFS='|' read -r a b <<<"${entry}"
    fi
    if [[ -z "${a}" || -z "${b}" ]] || { [[ "${want}" -eq 3 ]] && [[ -z "${c}" ]]; }; then
      err "${name} entry must be '${shape}', got: ${entry}"
    fi
    printf '%s\t%s\t%s\n' "${a}" "${b}" "${c}"
  done
}

# Entries are <source>|<slug>|<nav title>; the slug names the staged md and guide-<slug>.html.
_dartdoc_build_guide_rows() {
  _dartdoc_build_split 3 '<path>|<slug>|<title>' DARTDOC_BUILD_GUIDES \
    ${DARTDOC_BUILD_GUIDES[@]+"${DARTDOC_BUILD_GUIDES[@]}"}
}

dartdoc_build_stage_guides() {
  local api_dir md_dir rows src slug
  api_dir="$(_dartdoc_build_require_api_dir)" || return 1
  md_dir="${api_dir}/md"
  mkdir -p "${md_dir}"
  rm -f "${api_dir}"/guide-*.html
  # Collected first so err() exits the script, not a process-substitution subshell.
  rows="$(_dartdoc_build_guide_rows)" || exit 1
  while IFS=$'\t' read -r src slug _; do
    [[ -n "${src}" ]] || continue
    if [[ ! -f "${src}" ]]; then
      err "Guide source not found: ${src} (listed in DARTDOC_BUILD_GUIDES)."
    fi
    cp "${src}" "${md_dir}/${slug}.md"
  done <<<"${rows}"
  info "Staged the configured Markdown guides under ${md_dir}"
}

# Tab-separated, so titles and labels may hold any character without shell quoting.
_dartdoc_build_write_render_config() {
  local out rows
  out="$1"
  : >"${out}"
  printf 'title_suffix\t%s\n' "${DARTDOC_BUILD_TITLE_SUFFIX:-}" >>"${out}"
  printf 'footer_title\t%s\n' "${DARTDOC_BUILD_FOOTER_TITLE:-}" >>"${out}"
  printf 'project_root\t%s\n' "$(_dartdoc_build_root)" >>"${out}"
  # Empty: the renderer asks the checkout's origin.
  printf 'repo_url\t%s\n' "${DARTDOC_BUILD_REPO_URL:-}" >>"${out}"
  # rustdoc: each guide in rustdoc's layout, written beside DARTDOC_BUILD_SHELL, a crate's index.html.
  printf 'flavor\t%s\n' "${DARTDOC_BUILD_FLAVOR:-dartdoc}" >>"${out}"
  printf 'shell\t%s\n' "${DARTDOC_BUILD_SHELL:-index.html}" >>"${out}"
  rows="$(_dartdoc_build_guide_rows)" || exit 1
  printf '%s\n' "${rows}" |
    awk -F'\t' 'NF { printf "guide\t%s\t%s\t%s\n", $2, $3, $1 }' >>"${out}"
  rows="$(_dartdoc_build_split 2 '<label>|<url>' DARTDOC_BUILD_FOOTER_LINKS \
    ${DARTDOC_BUILD_FOOTER_LINKS[@]+"${DARTDOC_BUILD_FOOTER_LINKS[@]}"})" || exit 1
  printf '%s\n' "${rows}" |
    awk -F'\t' 'NF { printf "footer\t%s\t%s\n", $1, $2 }' >>"${out}"
}

dartdoc_build_render_guides() {
  local api_dir python config
  api_dir="$(_dartdoc_build_require_api_dir)" || return 1
  python="${DARTDOC_BUILD_PYTHON:-python3}"
  config="$(mktemp)"
  _dartdoc_build_write_render_config "${config}"
  info "Rendering the Markdown guides and navigation into ${api_dir}"
  if ! "${python}" "${_DARTDOC_BUILD_LIB_DIR}/dartdoc-guides.py" "${api_dir}" "${config}"; then
    rm -f "${config}"
    err "dartdoc-guides.py failed; the documentation tree is incomplete."
  fi
  rm -f "${config}"
}

# Ownership: root wrote doc/ over a bind mount, so a failing chown is a real failure.
dartdoc_build_fix_ownership() {
  local root doc_root owner_uid owner_gid
  if [[ "${CI:-}" != "true" ]]; then
    info "Not in CI; leaving documentation ownership alone"
    return 0
  fi
  root="$(_dartdoc_build_root)"
  doc_root="$(_dartdoc_build_doc_root)"
  owner_uid="$(stat -c '%u' "${root}")"
  owner_gid="$(stat -c '%g' "${root}")"
  info "Restoring ownership of ${doc_root} to ${owner_uid}:${owner_gid}"
  chown -R "${owner_uid}:${owner_gid}" "${doc_root}"
}

# Full pipeline: generate, theme, stage and render the guides, fix ownership.
dartdoc_build_main() {
  dartdoc_build_generate
  dartdoc_build_apply_theme
  dartdoc_build_follow_browser_theme
  dartdoc_build_copy_images
  dartdoc_build_stage_guides
  dartdoc_build_prepare_python_env
  dartdoc_build_render_guides
  dartdoc_build_fix_ownership
  info "Dartdoc site build completed successfully"
}
