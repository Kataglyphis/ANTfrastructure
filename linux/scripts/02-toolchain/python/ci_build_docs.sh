#!/usr/bin/env bash
# Sphinx docs; COVERAGE_VERSION (arg 1, default the pinned X.Y) must name the ci_tests.sh leg whose coverage is published.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/ci-common.sh" || { echo "Error: failed to source ci-common.sh" >&2; exit 1; }

detect_workspace

COVERAGE_VERSION="${1:-${COVERAGE_VERSION:-${DEFAULT_PYTHON_VERSION:?no pinned Python: keep versions.env beside python_uv.sh, or pass a version}}}"

prepare_ci_workspace

VENV_DIR="$WORKSPACE_ROOT/.venv-docs"

# uv_venv_ensure activates only an existing venv, so a fresh one is activated here.
venv_existed=0
uv_venv_ensure "$VENV_DIR" "${COVERAGE_VERSION}" "docs venv" venv_existed
if [ "$venv_existed" -eq 0 ]; then
  uv_venv_activate "$VENV_DIR"
fi
uv_sync_project

# The start page, the sidebar and the project pages come from the README. docs/docs-site-structure.md
python3 "$SCRIPT_DIR/../../stage_markdown_site.py" --beside --root "$WORKSPACE_ROOT" "$WORKSPACE_ROOT/docs/source"

SRC="$WORKSPACE_ROOT/logs/test-results"
STATIC_DIR="$WORKSPACE_ROOT/docs/source/_static"
COVERAGE_DST=$STATIC_DIR/coverage
TEST_RESULTS_DST=$STATIC_DIR/test_results

mkdir -p "$COVERAGE_DST" "$TEST_RESULTS_DST"

info "Looking for coverage HTML in $SRC ..."
if [ -d "$SRC/coverage-html-${COVERAGE_VERSION}" ]; then
  cp -R "$SRC/coverage-html-${COVERAGE_VERSION}/." "$COVERAGE_DST/"
  info "Copied $SRC/coverage-html-${COVERAGE_VERSION} -> $COVERAGE_DST/"
elif [ -d "$SRC/coverage" ]; then
  cp -R "$SRC/coverage/." "$COVERAGE_DST/"
  info "Copied $SRC/coverage -> $COVERAGE_DST/"
elif [ -d "$SRC/htmlcov" ]; then
  cp -R "$SRC/htmlcov/." "$COVERAGE_DST/"
  info "Copied $SRC/htmlcov -> $COVERAGE_DST/"
else
  found=$(find "$SRC" -maxdepth 3 -type f -name index.html | grep -v pytest-report | head -n1 || true)
  if [ -n "$found" ]; then
    base=$(dirname "$found")
    cp -R "$base/." "$COVERAGE_DST/"
    info "Copied discovered coverage HTML from $base -> $COVERAGE_DST/"
  else
    warn "No coverage HTML folder found in $SRC."
  fi
fi

if [ -f "$SRC/coverage-${COVERAGE_VERSION}.xml" ]; then
  cp "$SRC/coverage-${COVERAGE_VERSION}.xml" "$STATIC_DIR/coverage.xml"
  info "Copied coverage-${COVERAGE_VERSION}.xml -> $STATIC_DIR/coverage.xml"
elif [ -f "$SRC/coverage.xml" ]; then
  cp "$SRC/coverage.xml" "$STATIC_DIR/coverage.xml"
  info "Copied coverage.xml -> $STATIC_DIR/coverage.xml"
fi

info "Copying pytest HTML reports..."
for html_file in "$SRC"/pytest-report-*.html; do
  if [ -f "$html_file" ]; then
    cp "$html_file" "$TEST_RESULTS_DST/"
    info "Copied $(basename "$html_file") to $TEST_RESULTS_DST/"
  fi
done

for xml_file in "$SRC"/report-*.xml; do
  if [ -f "$xml_file" ]; then
    cp "$xml_file" "$TEST_RESULTS_DST/"
    info "Copied $(basename "$xml_file") to $TEST_RESULTS_DST/"
  fi
done

for md_file in "$SRC"/pytest-report-*.md; do
  if [ -f "$md_file" ]; then
    cp "$md_file" "$STATIC_DIR/"
  fi
done

# The published leg and its free-threaded twin under names without a version, so a docs page survives a Python upgrade.
for ext in html md; do
  dst="$TEST_RESULTS_DST"; [ "$ext" = md ] && dst="$STATIC_DIR"
  [ ! -f "$SRC/pytest-report-${COVERAGE_VERSION}.${ext}" ] || cp "$SRC/pytest-report-${COVERAGE_VERSION}.${ext}" "$dst/pytest-report.${ext}"
  [ ! -f "$SRC/pytest-report-${COVERAGE_VERSION}t.${ext}" ] || cp "$SRC/pytest-report-${COVERAGE_VERSION}t.${ext}" "$dst/pytest-report-free-threaded.${ext}"
done

cd "$WORKSPACE_ROOT/docs"
make html
# Published from an artifact, so the sidebar toggles are clicked here, in the image that built the site.
bash "$SCRIPT_DIR/../../docs-site.sh" check "$WORKSPACE_ROOT/docs/build/html" --if-chrome

if [ "$WORKSPACE_ROOT" = "/workspace" ] && [ -d /workspace ]; then
  OWNER_UID=$(stat -c "%u" /workspace)
  OWNER_GID=$(stat -c "%g" /workspace)
  info "Fixing ownership of docs to ${OWNER_UID}:${OWNER_GID}"
  chown -R ${OWNER_UID}:${OWNER_GID} "$WORKSPACE_ROOT/docs" || true
fi
