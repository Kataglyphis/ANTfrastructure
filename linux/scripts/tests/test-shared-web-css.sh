#!/usr/bin/env bash
# The sheets a web app copies round no corner, as the kataglyphis-theme asks; the sky's disc alone is a circle. Not covered: an app's own rules.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
CSS_DIR="${TESTS_DIR}/../../../shared/web/css"

for sheet in brand.css cookie.css; do
  t_assert_contains "$(< "${CSS_DIR}/${sheet}")" "var(--kg-panel)" "${sheet} is the sheet"
  t_assert_eq "" "$(grep -nE 'border[a-z-]*-radius:' "${CSS_DIR}/${sheet}" | grep -vE 'radius: (0|50%);')" "${sheet} rounds no corner"
done

t_summary
