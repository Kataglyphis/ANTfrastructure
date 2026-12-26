#!/usr/bin/env bash
# The shared Ruff base in a consumer tree that extends it with the README's own example.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-harness.sh
source "${TESTS_DIR}/test-harness.sh"
CONFIG="$(cd "${TESTS_DIR}/../../../shared/config" && pwd)"
RUFF=(ruff)
command -v ruff >/dev/null 2>&1 || RUFF=(uvx "ruff@$(sed -n 's/^RUFF_VERSION=//p' "${TESTS_DIR}/../01-core/tool-pins.env")")

W="$(t_mktemp -d)" || exit 1
mkdir -p "${W}/third_party/ANTfrastructure/shared/config" "${W}/pkg" "${W}/tests"
cp "${CONFIG}/ruff-base.toml" "${W}/third_party/ANTfrastructure/shared/config/"
EXAMPLE="$(sed -n '/^```toml$/,/^```$/p' "${CONFIG}/README.md" | sed '/^```/d')"
HEAD='# Copyright (c) 2026 Kataglyphis'
printf '%s\nimport os\n' "${HEAD}" > "${W}/pkg/__init__.py"
printf '%s\n"""Doc."""\n\nimport sys\n\n\nif len(sys.argv) > 37:\n    print("many")\n' "${HEAD}" > "${W}/pkg/a.py"
printf '%s\n' "${HEAD}" > "${W}/tests/__init__.py"
printf '%s\n"""Doc."""\n\n\ndef test_a() -> None:\n    """Doc."""\n    assert len("a") < 37\n' "${HEAD}" > "${W}/tests/test_a.py"

# _findings <pyproject text>: "<file> <code>" of every finding under those settings.
_findings() {
  printf '[project]\nname = "a"\nversion = "1"\nrequires-python = ">=3.10"\n%s\n' "$1" > "${W}/pyproject.toml"
  (cd "${W}" && "${RUFF[@]}" check --no-cache --output-format concise pkg tests 2>&1) \
    | tr '\\' '/' | sed -nE 's/^([^ :]+):[0-9]+:[0-9]+: ([A-Z]+[0-9]+).*/\1 \2/p; s/^(error|Error|ruff failed).*/&/p'
}

t_case "the README's example turns every rule on but the listed exceptions"
t_assert_contains "${EXAMPLE}" 'ruff-base.toml"' "the page shows how a consumer extends the base"
t_assert_eq "pkg/a.py T201" "$(_findings "${EXAMPLE}")" "a print is found; the number, the package file and the test's assert are not"

t_case "a consumer's own ignore list adds to the base"
t_assert_eq "" "$(_findings "${EXAMPLE}
[tool.ruff.lint]
ignore = [\"T201\"]")" "the base's exceptions stay beside it"

t_case "the base holds nothing that Ruff would drop in a consumer"
t_assert_eq "" "$(grep -nE '^target-version|^"[^"]*/' "${CONFIG}/ruff-base.toml")" "a target version and a folder pattern belong to the consumer"

t_summary
