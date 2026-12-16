#!/usr/bin/env bash
# A core.autocrlf=true clone writes CRLF over LF blobs, and every gate then grades those bytes. See docs/line-endings.md#agent-clones-are-lf
# shellcheck source=log-bootstrap.sh
source "${BASH_SOURCE[0]%/*}/log-bootstrap.sh" || return

# clone_eol_crlf <root>: prints why the checkout is not LF and returns 0; returns 1 for an LF checkout.
clone_eol_crlf() {
  local root="$1" setting drift
  setting="$(git -C "${root}" config --get core.autocrlf 2>/dev/null || true)"
  # The bytes, not the config: WSL's git cannot see the Windows git config that wrote them.
  drift="$(git -C "${root}" ls-files --eol 2>/dev/null \
    | awk -F'\t' '$1 ~ /^i\/lf +w\/crlf / && $1 !~ /eol=crlf/' | wc -l)"
  if [ "${setting}" = true ]; then
    printf 'core.autocrlf=true in %s, so a checkout writes CRLF over LF blobs: clone with git -c core.autocrlf=false clone, then git config core.autocrlf false in it (docs/line-endings.md#agent-clones-are-lf)\n' "${root}"
    return 0
  fi
  if [ "${drift}" -gt 0 ]; then
    printf '%s tracked file(s) in %s are LF in git but CRLF on disk, a core.autocrlf=true checkout: clone with git -c core.autocrlf=false clone, then git config core.autocrlf false in it (docs/line-endings.md#agent-clones-are-lf)\n' "${drift}" "${root}"
    return 0
  fi
  return 1
}
