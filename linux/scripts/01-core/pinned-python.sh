#!/usr/bin/env bash
# The one Python spelling: versions.env's PYTHON_VERSION, with no fallback to an older minor.

pinned_python_major_minor() {
  sed -n 's/^PYTHON_VERSION=\([0-9]*\.[0-9]*\)\..*/\1/p' "$1"
}

resolve_pinned_python() {
  local versions="$1" pin py
  pin="$(pinned_python_major_minor "${versions}")"
  [ -n "${pin}" ] || return 1
  for py in "python${pin}" python3 python "${HOME}/.local/bin/python${pin}.exe"; do
    command -v "${py}" >/dev/null 2>&1 || continue
    # Checks the version, not just that it runs: an older python3 runs fine too.
    if "${py}" -c "import sys; sys.exit(0 if '%d.%d' % sys.version_info[:2] == '${pin}' else 1)" >/dev/null 2>&1; then
      printf '%s\n' "${py}"
      return 0
    fi
  done
  return 1
}
