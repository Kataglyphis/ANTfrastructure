#!/usr/bin/env bash
# verify_pester_lane.py over fixture suites; -k <section> picks cases. See docs/mutation-gate-windows-lane.md#the-lane-marker-gate-pester-lane
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
_work="$(t_mktemp -d)"
MARK='# mutation-gate: runs on the Windows lane'

# _suite <body> [name]: a git root whose windows/scripts/tests holds one suite with that body after #requires.
_suite() {
  local d; d="$(mktemp -d "${_work}/repo.XXXXXX")"
  mkdir -p "${d}/windows/scripts/tests"
  printf '#requires -Version 7.0\n%s\n' "$1" > "${d}/windows/scripts/tests/${2:-Demo.Tests.ps1}"
  git -C "${d}" init -q
  printf '%s' "${d}"
}

_grade() { "${PREFLIGHT_PYTHON:-python3}" "${TESTS_DIR}/../verify_pester_lane.py" --root "$1"; }
# _says <text> <why> <body> [name]: the gate's output on that suite holds the text.
_says() { t_assert_contains "$(t_out _grade "$(_suite "$3" "${4-}")")" "$1" "$2"; }
# _flags <why> <body>: the gate fails on that suite, and passes once the suite carries the marker.
_flags() {
  _verdict 1 "$1" "$(_suite "$2")"
  _verdict 0 "the marker makes it the Windows job's: $1" "$(_suite "${MARK}"$'\n'"$2")"
}
_clean() { _verdict 0 "$1" "$(_suite "$2")"; }
# _verdict <rc> <why> <root>: the gate's exit status on that root.
_verdict() { t_assert_eq "$1" "$(t_rc _grade "$3")" "$2"; }

_section_if() {
  t_case "an It inside if (\$IsWindows) needs the marker"
  _flags "a then-branch It" $'Describe \'d\' {\n    if ($IsWindows) {\n        It \'w\' { 1 }\n    }\n}'
  _flags "a Describe wrapped on one line" $'if ($IsWindows) { Describe \'d\' {\n    It \'w\' { 1 }\n} }'
  _flags "no spaces, any case" $'if($iswindows){it \'w\' { 1 }}'
  _flags "a compound condition is still Windows-only" $'if ($IsWindows -and $env:CI) {\n    Context \'c\' { It \'w\' { 1 } }\n}'

  t_case "the finding names file, line and the fix"
  local body=$'Describe \'d\' {\n    if ($IsWindows) {\n        It \'w\' { 1 }\n    }\n}'
  _says "windows/scripts/tests/Msi.Demo.Tests.ps1:4: It under the \$IsWindows test on line 3" "file and line of the It" "${body}" Msi.Demo.Tests.ps1
  _says "${MARK#\# }" "the marker to add" "${body}"
  _says "docs/mutation-gate-windows-lane.md#the-lane-marker-gate-pester-lane" "the page that explains it" "${body}"
}

_section_negated() {
  t_case "the else of if (-not \$IsWindows), past any elseif, is Windows-only"
  _flags "an else It" $'if (-not $IsWindows) { $x = 1 } else {\n    It \'w\' { 1 }\n}'
  _flags "an else after elseif" $'if (!$IsWindows) { $x = 1 } elseif ($y) { $x = 2 } else { It \'w\' { 1 } }'

  t_case "an early return when not on Windows leaves the rest of the block Windows-only"
  _flags "a return guard" $'Describe \'d\' {\n    if (-not $IsWindows) { return }\n    It \'w\' { 1 }\n}'

  t_case "an It that runs only off Windows is not this gate's finding"
  _clean "a Linux-only It" $'if (-not $IsWindows) {\n    It \'l\' { 1 }\n}'
}

_section_skip() {
  t_case "-Skip:(-not \$IsWindows) needs the marker"
  _flags "an It skipped off Windows" $'It \'w\' -Skip:(-not $IsWindows) { 1 }'
  _flags "the ! form on a Describe" $'Describe \'d\' -Skip:(!$IsWindows) { It \'w\' { 1 } }'
  _clean "a skip on another condition" $'It \'w\' -Skip:($env:NO_NET -eq 1) { 1 }'
}

_section_masked() {
  t_case "strings, here-strings and comments are not code"
  _clean "a single-quoted string" $'$s = \'if ($IsWindows) { It "w" { 1 } }\'\nIt \'p\' { 1 }'
  _clean "a double-quoted string with a subexpression" $'$s = "$(if ($IsWindows) { \'a\' }) It \'w\' {"\nIt \'p\' { 1 }'
  _clean "a here-string, a lone quote in it" $'$s = @\'\ndon\'t\nif ($IsWindows) {\n    It "w" { 1 }\n}\n\'@\nIt \'p\' { 1 }'
  _clean "a comment" $'# if ($IsWindows) { It \'w\' { 1 } }\nIt \'p\' { 1 }'
  _clean "a block comment" $'<#\nif ($IsWindows) { It \'w\' { 1 } }\n#>\nIt \'p\' { 1 }'

  t_case "a value chosen by host, or an assertion inside an It, is no Windows-only block"
  _clean "an if expression" $'$tar = if ($IsWindows) { \'tar.exe\' } else { \'tar\' }\nIt \'p\' { 1 }'
  _clean "a branch inside an It" $'It \'p\' {\n    if ($IsWindows) { $x = 1 }\n}'

  t_case "a CRLF suite reads the same"
  _says "Demo.Tests.ps1:4:" "the line counts CRLF lines" $'Describe \'d\' {\r\n    if ($IsWindows) {\r\n        It \'w\' { 1 }\r\n    }\r\n}'
}

_section_scope() {
  t_case "a tree with no suite is not a pass"
  local d; d="$(mktemp -d "${_work}/bare.XXXXXX")"
  git -C "${d}" init -q
  _verdict 1 "a gate that reads nothing must not pass" "${d}"
  t_assert_contains "$(t_out _grade "${d}")" "no *.Tests.ps1"

  t_case "only *.Tests.ps1 is a suite"
  d="$(_suite $'if ($IsWindows) { It \'w\' { 1 } }' Helper.ps1)"
  printf $'#requires -Version 7.0\nIt \'p\' { 1 }\n' > "${d}/windows/scripts/tests/Demo.Tests.ps1"
  _verdict 0 "a helper script is no suite" "${d}"

  t_case "a root that is no git checkout grades nothing"
  _verdict 2 "a missing root is an error" "${_work}/none"
}

_section_wiring() {
  t_case "preflight runs the gate"
  t_assert_contains "$(PREFLIGHT_ONLY=pester-lane bash "${TESTS_DIR}/../preflight.sh" 2>&1)" "pester windows-lane marker" "the slug reaches the script"
}

t_sections _section_if _section_negated _section_skip _section_masked _section_scope _section_wiring -- "$@"
t_summary
