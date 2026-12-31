#!/usr/bin/env bash
# Builds the hub's Sphinx site; in the image from its own Sphinx stack, offline. See docs/project-info.md#building-the-hubs-docs
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${REPO_ROOT}"

VENV_DIR="${REPO_ROOT}/docs/.venv"
IMAGE_VENV=/opt/venv
# Owned at the reader, not in lint-env-knobs.allow: only build-docs.yml sets it, for a pull request's check.
: "${DOCS_FROM_LOCK:=}"

# Without the DocumANTation submodule, make html would fail deep inside sphinx.
THEME="${REPO_ROOT}/third_party/DocumANTation/sphinx-kataglyphis-theme"
if [ ! -d "${THEME}" ]; then
  echo "ERROR: ${THEME} is missing — check out the DocumANTation submodule first" >&2
  exit 1
fi

# shellcheck source=01-core/python_uv.sh
source "${REPO_ROOT}/linux/scripts/01-core/python_uv.sh"

# image_docs_venv <python>: a venv that sees <python>'s site-packages through a .pth, with the vendored theme in it.
image_docs_venv() {
  local python="$1" site venv_site
  site="$("${python}" -c 'import sysconfig; print(sysconfig.get_path("purelib"))')"
  rm -rf "${VENV_DIR}"
  uv venv --offline --quiet --python "${python}" "${VENV_DIR}"
  venv_site="$("${VENV_DIR}/bin/python" -c 'import sysconfig; print(sysconfig.get_path("purelib"))')"
  printf '%s\n' "${site}" > "${venv_site}/image-site-packages.pth"
  # No build isolation: setuptools comes from the image too, so nothing is downloaded.
  uv pip install --offline --quiet --python "${VENV_DIR}/bin/python" --no-deps --no-build-isolation -e "${THEME}"
}

# theme_requirements_met: every requirement the theme declares is installed at a version it accepts; names the rest.
theme_requirements_met() {
  "${VENV_DIR}/bin/python" - <<'PY'
import sys
from importlib.metadata import PackageNotFoundError, requires, version

try:
    from packaging.requirements import Requirement
except ImportError:
    from pip._vendor.packaging.requirements import Requirement

unmet = []
for spec in requires("sphinx-kataglyphis-theme") or []:
    req = Requirement(spec)
    if req.marker is not None and not req.marker.evaluate({"extra": ""}):
        continue
    try:
        have = version(req.name)
    except PackageNotFoundError:
        unmet.append(f"{req} (absent)")
        continue
    if not req.specifier.contains(have, prereleases=True):
        unmet.append(f"{req} (the image has {have})")
if unmet:
    print("the image lacks what sphinx-kataglyphis-theme needs: " + ", ".join(unmet), file=sys.stderr)
    sys.exit(1)
PY
}

# theme_lock_version_drift: names a theme version the lock records differently; offline, uv reports that as a missing build backend.
theme_lock_version_drift() {
  local dynamic=no locked=no recorded
  local manifest="${THEME}/pyproject.toml" lock="${REPO_ROOT}/docs/uv.lock"
  if [ ! -f "${manifest}" ] || [ ! -f "${lock}" ]; then return 0; fi
  if grep -Eq '^dynamic = .*"version"' "${manifest}"; then dynamic=yes; fi
  recorded="$(sed -n '/^name = "sphinx-kataglyphis-theme"$/{n;/^version = /p;}' "${lock}")"
  if [ -n "${recorded}" ]; then locked=yes; fi
  if [ "${dynamic}" = "${locked}" ]; then
    echo "the theme's version is $([ "${dynamic}" = yes ] && echo dynamic || echo static), and docs/uv.lock disagrees: a setuptools error above means this"
  fi
  return 0
}

check_docs_lock() {
  uv lock --project "${REPO_ROOT}/docs" --check --offline && return 0
  theme_lock_version_drift
  err "docs/uv.lock is missing or stale; run uv lock --project docs"
}

# docs_venv: the image's stack offline, which every published site comes from; a workstation and a pull request's check sync the lock.
docs_venv() {
  if [ -d "${IMAGE_VENV}" ]; then
    check_docs_lock
    image_docs_venv "$(command -v python3)"
    theme_requirements_met || err "CI and the image never download the docs stack; put it in the image"
    info "Docs from the image's Sphinx stack and the vendored theme, offline"
  elif [ "${CI:-}" = true ] && [ "${DOCS_FROM_LOCK}" != true ]; then
    err "no ${IMAGE_VENV}: the docs build in the family image (build-docs.yml), never from PyPI in CI"
  else
    check_docs_lock
    UV_PROJECT_ENVIRONMENT="${VENV_DIR}" uv sync --project "${REPO_ROOT}/docs" --locked
  fi
}

docs_venv
uv_venv_activate "${VENV_DIR}"

# DOCS_SOURCE_DIR and DOCS_HTML_DIR: another tree in the hub's docs stack, as the markdown builder stages one (docs/docs-site-structure.md).
if [ -n "${DOCS_SOURCE_DIR:-}" ]; then
  HTML_DIR="${DOCS_HTML_DIR:?DOCS_SOURCE_DIR needs DOCS_HTML_DIR, where the site goes}"
  # Warnings are errors: a staged tree starts strict, so a broken link fails the build, not the visitor.
  "${VENV_DIR}/bin/python" -m sphinx -W --keep-going -j auto -b html "${DOCS_SOURCE_DIR}" "${HTML_DIR}"
else
  HTML_DIR="${REPO_ROOT}/docs/_build/html"
  "${VENV_DIR}/bin/python" "${REPO_ROOT}/linux/scripts/stage_markdown_site.py" --beside --root "${REPO_ROOT}" "${REPO_ROOT}/docs"
  cd "${REPO_ROOT}/docs"
  # The venv's own interpreter, since the image's sphinx-build lacks the theme; -j auto as its extensions are parallel safe.
  make html SPHINXBUILD="${VENV_DIR}/bin/python -m sphinx" SPHINXOPTS="-j auto"
fi

# Without an index, a deploy would publish an empty directory over the live site.
if [ ! -f "${HTML_DIR}/index.html" ]; then
  echo "ERROR: the Sphinx build reported success but ${HTML_DIR}/index.html is absent" >&2
  exit 1
fi
echo "DOCS BUILD OK: ${HTML_DIR}"
