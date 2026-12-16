#!/usr/bin/env bash
# Prove incomplete ELF evidence and direct search-order ambiguity fail closed, not inherited loader scopes; -k elf|minimums|symbols picks a file.
set -euo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
for tool in cc readelf ldconfig dpkg patchelf; do t_skip_unless "${tool}" command -v "${tool}"; done
_section_elf() {
  t_case 'real ELF, static ELF and corrupted dependency evidence'
  t_assert_ok python3 "${TESTS_DIR}/test-python-deb-depends.py"
}
_section_minimums() {
  t_case 'versioned host minimums through dependencies()'
  t_assert_ok python3 "${TESTS_DIR}/test-python-deb-depends-minimums.py"
}
_section_symbols() {
  t_case 'per-symbol minimums from Debian symbols files'
  t_assert_ok python3 "${TESTS_DIR}/test-python-deb-symbols.py"
}
t_sections _section_elf _section_minimums _section_symbols -- "$@"
t_summary
