#!/usr/bin/env bash
# Sourced by run-tests.sh --root: which tracked script suites of a repository run here. docs/test-tiers.md#a-consumers-script-suites
[ -n "${_SUITE_INVENTORY_LOADED:-}" ] && return 0
_SUITE_INVENTORY_LOADED=1
# shellcheck source=log-bootstrap.sh
source "$(dirname "${BASH_SOURCE[0]}")/log-bootstrap.sh"

# <file> <marker>: what `# <marker>: ...` says in the file's first 15 lines, or nothing.
_suite_marker() {
  sed -n "1,15{/^# $2: ./{s/^# $2: //;p;q;}}" "$1"
}

# <file>: a Python file that only defines its tests exits 0 without running one.
_suite_starts_its_tests() {
  [ "${1%.py}" = "$1" ] || ! grep -qE '^ *(async )?def test_' "$1" || grep -qF '__main__' "$1"
}

# <root> <lane>: SUITES_HERE gets every tracked suite that names no other runner; with lane 0, one that needs the image is left out by name.
suite_inventory() {
  local root="${1:?repo root required}" lane="${2:?lane flag required}" listing suite runner needs elsewhere=0 lost=0
  SUITES_HERE=()
  listing="$(git -C "${root}" ls-files -- ':(glob)scripts/**/tests/test[-_]*.sh' ':(glob)scripts/**/tests/test[-_]*.py')" || return 2
  while IFS= read -r suite; do
    [ -n "${suite}" ] || continue
    runner="$(_suite_marker "${root}/${suite}" suite-runner)"
    needs="$(_suite_marker "${root}/${suite}" suite-lane-only)"
    if [ -n "${runner}" ]; then
      # Named back, or a renamed suite would run nowhere while its marker still says otherwise.
      if [ -f "${root}/${runner}" ] && grep -qF -e "${suite##*/}" "${root}/${runner}"; then
        elsewhere=$((elsewhere + 1))
        printf 'suite inventory: %s runs in %s\n' "${suite}" "${runner}"
      else
        lost=$((lost + 1))
        printf 'suite inventory: UNREFERENCED %s (its runner %s does not name it)\n' "${suite}" "${runner}" >&2
      fi
    elif [ "${lane}" -eq 0 ] && [ -n "${needs}" ]; then
      printf 'suite inventory: SKIPPED %s (the lane runs it: it needs %s)\n' "${suite}" "${needs}"
    elif ! _suite_starts_its_tests "${root}/${suite}"; then
      lost=$((lost + 1))
      printf 'suite inventory: RUNS NO TEST %s (it has no __main__ block that starts them)\n' "${suite}" >&2
    else
      SUITES_HERE+=("${root}/${suite}")
    fi
  done <<< "${listing}"
  printf 'suite inventory: %d run here, %d elsewhere, %d nowhere\n' "${#SUITES_HERE[@]}" "${elsewhere}" "${lost}"
  [ "${lost}" -eq 0 ] || return 1
}
