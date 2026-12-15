#!/usr/bin/env bash

# ubuntu-mirror.sh - shared helpers for Ubuntu archive/security/ports mirrors

[ -n "${_UBUNTU_MIRROR_SH_LOADED:-}" ] && return 0
_UBUNTU_MIRROR_SH_LOADED=1

_UBUNTU_MIRROR_SH_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# use-fast-ubuntu-mirror.sh sources only this file, so pull in platform.sh for is_truthy.
# shellcheck disable=SC1090,SC1091
[ -n "${_PLATFORM_SH_LOADED:-}" ] || \
  { [ -f "${_UBUNTU_MIRROR_SH_DIR}/platform.sh" ] && source "${_UBUNTU_MIRROR_SH_DIR}/platform.sh"; }

# Alias of is_truthy, kept for existing callers.
ubuntu_mirror_is_truthy() {
  is_truthy "${1:-false}"
}

ubuntu_mirror_normalize_url() {
  local url="${1:-}"

  case "${url}" in
    */) printf '%s' "${url}" ;;
    *) printf '%s/' "${url}" ;;
  esac
}

# Callers filter missing sources.list themselves and expect nullglob cleared afterward.
ubuntu_mirror_source_files() {
  local -n _umsf_output="$1"
  local _umsf_root="$2"
  shopt -s nullglob
  _umsf_output=(
    "${_umsf_root%/}/etc/apt/sources.list"
    "${_umsf_root%/}/etc/apt/sources.list.d/"*.list
    "${_umsf_root%/}/etc/apt/sources.list.d/"*.sources
  )
  shopt -u nullglob
}

ubuntu_archive_regex() {
  printf '%s' 'https?://([A-Za-z0-9-]+\.)?archive\.ubuntu\.com/ubuntu/?'
}

ubuntu_security_regex() {
  printf '%s' 'https?://security\.ubuntu\.com/ubuntu/?'
}

ubuntu_ports_regex() {
  printf '%s' 'https?://ports\.ubuntu\.com/ubuntu-ports/?'
}

ubuntu_default_archive_mirror_url() {
  printf '%s' 'https://archive.ubuntu.com/ubuntu/'
}

ubuntu_default_ports_mirror_url() {
  printf '%s' 'http://ports.ubuntu.com/ubuntu-ports/'
}

ubuntu_archive_mirror_is_official() {
  local normalized_url

  normalized_url="$(ubuntu_mirror_normalize_url "${1:-$(ubuntu_default_archive_mirror_url)}")"
  if [[ "${normalized_url}" =~ ^https?://([A-Za-z0-9-]+\.)?archive\.ubuntu\.com/ubuntu/$ ]]; then return 0; fi
  return 1
}

ubuntu_ports_mirror_from_archive() {
  local archive_url

  archive_url="$(ubuntu_mirror_normalize_url "${1:-$(ubuntu_default_archive_mirror_url)}")"
  if ubuntu_archive_mirror_is_official "${archive_url}"; then
    ubuntu_default_ports_mirror_url
    return 0
  fi

  case "${archive_url}" in
    */ubuntu/)
      printf '%s' "${archive_url%/ubuntu/}/ubuntu-ports/"
      ;;
    *)
      printf '%s' "${archive_url}"
      ;;
  esac
}

# One table for host and target stanzas (386 is i386). docs/cross-build-verification.md#host-and-target-apt-sources-must-expose-the-same-pockets
ubuntu_arch_uses_ports() {
  case "${1:-}" in
    amd64|i386|386) return 1 ;;
    "") return 1 ;;
    *) return 0 ;;
  esac
}

ubuntu_effective_ports_mirror_url() {
  local archive_url; archive_url="${1:-$(ubuntu_default_archive_mirror_url)}"
  local explicit_ports_url="${2:-}"

  if [ -n "${explicit_ports_url}" ]; then
    ubuntu_mirror_normalize_url "${explicit_ports_url}"
    return 0
  fi

  ubuntu_ports_mirror_from_archive "${archive_url}"
}

# The one Ubuntu deb822 template: <file> <URIs> <codename> <arch> [with_security=1]
ubuntu_write_deb822_source() {
  local file="$1" uris="$2" codename="$3" arch="$4" with_security="${5:-1}"
  local suites="${codename} ${codename}-updates ${codename}-backports"

  if [ "${with_security}" = "1" ]; then
    suites="${suites} ${codename}-security"
  fi

  printf 'Types: deb\nURIs: %s\nSuites: %s\nComponents: main universe restricted multiverse\nSigned-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\nArchitectures: %s\n' \
    "${uris}" "${suites}" "${arch}" > "${file}"
}

init_mirror_defaults() {
  : "${USE_FAST_UBUNTU_MIRROR:=false}"
  : "${FAST_UBUNTU_MIRROR_URL:=${FAST_UBUNTU_MIRROR_URL_DEFAULT:-https://archive.ubuntu.com/ubuntu/}}"
  : "${FAST_UBUNTU_PORTS_MIRROR_URL:=}"
}

# A mirror sync takes minutes, so the last wait outlives one: docs/linux-cross-failures.md#apt-get-update-fails-with-mirror-sync-in-progress
APT_UPDATE_RETRY_DELAYS=(30 60 120 240)

# <command...>: runs an apt index update (e.g. apt-get update -qq) until it succeeds; non-zero after the last attempt.
apt_update_retry() {
  local attempt=1 max rc=0 wait_s
  max=$((${#APT_UPDATE_RETRY_DELAYS[@]} + 1))
  [ "$#" -gt 0 ] || { printf 'apt_update_retry: no command given\n' >&2; return 2; }
  while :; do
    rc=0
    "$@" || rc=$?
    [ "${rc}" -ne 0 ] || return 0
    if [ "${attempt}" -ge "${max}" ]; then
      printf 'ERROR: apt_update_retry: "%s" failed %d times (last rc=%d); the mirror or network is broken\n' "$*" "${max}" "${rc}" >&2
      return "${rc}"
    fi
    wait_s="${APT_UPDATE_RETRY_DELAYS[$((attempt - 1))]}"
    printf 'WARN: apt_update_retry: "%s" failed (rc=%d, attempt %d/%d); retrying in %ss\n' "$*" "${rc}" "${attempt}" "${max}" "${wait_s}" >&2
    sleep "${wait_s}"
    attempt=$((attempt + 1))
  done
}
