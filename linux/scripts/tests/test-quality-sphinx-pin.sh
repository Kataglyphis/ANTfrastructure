#!/usr/bin/env bash
# Pins the quality env's Sphinx to the docs lock; it does not check that ty resolves imports (test-python-static.sh stubs the scanners).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HUB="$(cd "${TESTS_DIR}/../../.." && pwd)"
source "${TESTS_DIR}/test-harness.sh"

# The version line follows its name line in a uv.lock [[package]] block.
lock_version() {
  awk -v want="$2" '$0 == "name = \"" want "\"" { getline; sub(/^version = "/, ""); sub(/"$/, ""); print; exit }' "$1"
}

docs_sphinx="$(lock_version "$HUB/docs/uv.lock" sphinx)"
quality_lock_sphinx="$(lock_version "$HUB/quality/uv.lock" sphinx)"
quality_pin="$(sed -n 's/^  "sphinx==\([^"]*\)",$/\1/p' "$HUB/quality/pyproject.toml")"

t_case "the docs lock pins a Sphinx version"
t_assert_ok test -n "$docs_sphinx"

t_case "the quality pyproject pins the docs lock's Sphinx"
t_assert_eq "$docs_sphinx" "$quality_pin"

t_case "the quality lock resolves the docs lock's Sphinx"
t_assert_eq "$docs_sphinx" "$quality_lock_sphinx"

t_summary
