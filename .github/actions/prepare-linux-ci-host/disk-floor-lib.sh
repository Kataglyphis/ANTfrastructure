#!/usr/bin/env bash
# disk-floor-lib.sh: the helpers select-disk-cleanup.sh and check-disk-floor.sh share. Sourced, so it sets no shell options.
# whole_number_or_die <name> <value>: a floor that is not a whole number fails the step; nothing is guessed.
whole_number_or_die() {
  case "$2" in ''|*[!0-9]*) printf '::error::%s must be a whole number, not %s\n' "$1" "$2" >&2; exit 1 ;; esac
}
# free_gb_of <path>: prints the whole GB free on path's filesystem; an unreadable disk fails, because a guess would hide the pull failure the floors exist for.
free_gb_of() {
  local free_gb
  free_gb="$(df -BG --output=avail "$1" | tail -n 1 | tr -dc '0-9')"
  [ -n "${free_gb}" ] || { printf '::error::cannot read the free space of %s\n' "$1" >&2; exit 1; }
  printf '%s\n' "${free_gb}"
}
