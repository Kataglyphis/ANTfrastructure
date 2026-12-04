#!/usr/bin/env bash
# forgejo-local-mirror.sh - builds, runs and mirrors the local Forgejo proof of concept.
# The page is docs/forgejo-local-mirror.md#set-it-up-again; read it before you change a default here.
#
# Usage: forgejo-local-mirror.sh [--dry-run] [--recreate] <command>
#   shim       write the git wrapper that the container mounts
#   up         create the data volume and start the container (--recreate replaces it)
#   admin      create the admin account, then its API token in a 600 file
#   mirror     create the pull mirror of the GitHub branch and wait until the branch is there
#   sync       ask Forgejo to fetch the mirror now
#   status     container, health on loopback and LAN, and the mirror's branch against GitHub
#   down       stop the container; the data volume stays
#   firewall   print the Windows firewall rules that open the port to the LAN
#
# Every FBM_* variable defaults to the proof of concept. A throwaway instance sets FBM_NAME,
# FBM_PORT, FBM_BIND, FBM_VOLUME, FBM_STATE_DIR, FBM_HOST_ADDRESS, FBM_ADMIN_USER and FBM_OWNER.
set -uo pipefail

FBM_NAME="${FBM_NAME:-forgejo-bb}"
FBM_PORT="${FBM_PORT:-3300}"
FBM_BIND="${FBM_BIND:-0.0.0.0}"
FBM_VOLUME="${FBM_VOLUME:-forgejo-bb-data}"
FBM_IMAGE="${FBM_IMAGE:-codeberg.org/forgejo/forgejo:17.0.2}"
FBM_STATE_DIR="${FBM_STATE_DIR:-${HOME}/.config/forgejo-bb}"
FBM_HOST_ADDRESS="${FBM_HOST_ADDRESS:-}"
FBM_ADMIN_USER="${FBM_ADMIN_USER:-bbadmin}"
FBM_OWNER="${FBM_OWNER:-bbadmin}"
FBM_REPO="${FBM_REPO:-BeschleunigerBallett}"
FBM_SOURCE_URL="${FBM_SOURCE_URL:-https://github.com/Kataglyphis/BeschleunigerBallett.git}"
FBM_BRANCH="${FBM_BRANCH:-develop}"
FBM_MIRROR_INTERVAL="${FBM_MIRROR_INTERVAL:-1h}"
FBM_DRY_RUN=0
FBM_RECREATE=0
FBM_RUN_ARGS=()

_fbm_die() { printf 'forgejo-local-mirror: %s\n' "$*" >&2; exit 1; }

_fbm_usage() { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; }

# Runs the command, or in a dry run prints it instead.
_fbm_run() {
  if _fbm_dry_note "$*"; then return 0; fi
  "$@"
}

# The address this host uses towards the LAN; FBM_HOST_ADDRESS overrides it.
_fbm_host_address() {
  if [ -n "${FBM_HOST_ADDRESS}" ]; then printf '%s\n' "${FBM_HOST_ADDRESS}"; return 0; fi
  ip -4 route get 1.1.1.1 2>/dev/null | awk '{ for (i = 1; i < NF; i++) if ($i == "src") { print $(i + 1); exit } }'
}

# The address for the container's public URL. A dry run prints a placeholder when none is found.
_fbm_address() {
  local addr
  addr="$(_fbm_host_address)"
  if [ -n "${addr}" ]; then printf '%s\n' "${addr}"; return 0; fi
  if [ "${FBM_DRY_RUN}" = 1 ]; then printf '<host-address>\n'; return 0; fi
  _fbm_die "no LAN address found; set FBM_HOST_ADDRESS"
}

_fbm_ensure_state_dir() {
  if _fbm_dry_note "mkdir -p ${FBM_STATE_DIR}, mode 700"; then return 0; fi
  mkdir -p "${FBM_STATE_DIR}" && chmod 700 "${FBM_STATE_DIR}"
}

# A dry run prints the action and returns 0 so the caller skips it; a real run returns 1.
_fbm_dry_note() {
  if [ "${FBM_DRY_RUN}" != 1 ]; then return 1; fi
  printf '+ %s\n' "$1" >&2
}

# The admin file holds the admin user and a generated password. It is created once and kept at mode 600.
_fbm_write_admin_env() {
  local file="${FBM_STATE_DIR}/admin.env"
  if _fbm_dry_note "write ${file}, if missing"; then return 0; fi
  if [ -f "${file}" ]; then chmod 600 "${file}"; return 0; fi
  umask 077
  printf 'ADMIN_USER=%s\nADMIN_PASSWORD=%s\n' "${FBM_ADMIN_USER}" "$(openssl rand -hex 16)" > "${file}"
}

# Prints one value of the admin file. A dry run prints *** instead, so no secret reaches the output.
_fbm_secret() {
  if [ "${FBM_DRY_RUN}" = 1 ]; then printf '***\n'; return 0; fi
  grep -m1 "^$1=" "${FBM_STATE_DIR}/admin.env" | cut -d= -f2- | tr -d '\r'
}

# The wrapper the container mounts as git. It removes the forced object-check options from the command
# line and turns those checks off for this instance only. Every other argument passes through unchanged.
_fbm_write_shim() {
  local file="${FBM_STATE_DIR}/git-wrapper"
  if _fbm_dry_note "write ${file}"; then return 0; fi
  cat > "${file}.tmp" <<'SHIM'
#!/bin/sh
# Local PoC shim (see docs/forgejo-local-mirror.md): strips the forced object-check options from the
# command line and turns those checks off for this instance's git only. Arguments pass through unchanged.
n=$#; i=0
while [ "$i" -lt "$n" ]; do
  a=$1; shift; i=$((i + 1))
  if [ "$a" = "-c" ] && [ "$i" -lt "$n" ]; then
    val=$1; shift; i=$((i + 1))
    case "$val" in transfer.fsckObjects=*|fetch.fsckObjects=*|receive.fsckObjects=*) continue ;; esac
    set -- "$@" -c "$val"
  else
    set -- "$@" "$a"
  fi
done
export GIT_CONFIG_COUNT=3
export GIT_CONFIG_KEY_0=transfer.fsckObjects GIT_CONFIG_VALUE_0=false
export GIT_CONFIG_KEY_1=fetch.fsckObjects GIT_CONFIG_VALUE_1=false
export GIT_CONFIG_KEY_2=receive.fsckObjects GIT_CONFIG_VALUE_2=false
exec /usr/bin/git "$@"
SHIM
  chmod 755 "${file}.tmp" && mv -f "${file}.tmp" "${file}"
}

_fbm_shim() {
  _fbm_ensure_state_dir
  _fbm_write_shim
  printf 'shim: %s/git-wrapper\n' "${FBM_STATE_DIR}"
}

# Prints missing, stopped or running for the container.
_fbm_container_state() {
  local names
  if [ "${FBM_DRY_RUN}" = 1 ]; then printf 'missing\n'; return 0; fi
  names="$(nerdctl ps -a --format '{{.Names}}')"
  if ! grep -qx "${FBM_NAME}" <<< "${names}"; then printf 'missing\n'; return 0; fi
  names="$(nerdctl ps --format '{{.Names}}')"
  if grep -qx "${FBM_NAME}" <<< "${names}"; then printf 'running\n'; else printf 'stopped\n'; fi
}

_fbm_volume_exists() {
  if [ "${FBM_DRY_RUN}" = 1 ]; then return 1; fi
  nerdctl volume inspect "${FBM_VOLUME}" >/dev/null 2>&1
}

# The container's command line, as the proof of concept runs it.
_fbm_build_run_args() {
  local addr="$1"
  FBM_RUN_ARGS=(nerdctl run -d --name "${FBM_NAME}" --memory 1g --cpus 2
    -p "${FBM_BIND}:${FBM_PORT}:3000"
    -v "${FBM_VOLUME}:/data"
    -v "${FBM_STATE_DIR}/git-wrapper:/usr/local/bin/git:ro"
    -e USER_UID=1000 -e USER_GID=1000
    -e "FORGEJO__server__ROOT_URL=http://${addr}:${FBM_PORT}/"
    -e "FORGEJO__server__DOMAIN=${addr}"
    -e FORGEJO__server__DISABLE_SSH=true
    -e FORGEJO__database__DB_TYPE=sqlite3
    -e FORGEJO__security__INSTALL_LOCK=true
    -e FORGEJO__service__DISABLE_REGISTRATION=true
    "${FBM_IMAGE}")
}

# A new volume belongs to the host user; the image's git user needs it, so it is handed over once.
_fbm_chown_volume() {
  _fbm_run nerdctl run --rm --user root --entrypoint chown -v "${FBM_VOLUME}:/data" "${FBM_IMAGE}" -R 1000:1000 /data
}

# Runs the check up to TRIES times, DELAY seconds apart; returns 0 on the first pass.
_fbm_poll() {
  local tries="$1" delay="$2"
  shift 2
  for _ in $(seq 1 "${tries}"); do
    if "$@"; then return 0; fi
    sleep "${delay}"
  done
  return 1
}

_fbm_healthz() { curl -fs "http://127.0.0.1:${FBM_PORT}/api/healthz" >/dev/null 2>&1; }

_fbm_wait_healthy() {
  if [ "${FBM_DRY_RUN}" = 1 ]; then return 0; fi
  if _fbm_poll 60 2 _fbm_healthz; then return 0; fi
  _fbm_die "Forgejo does not answer on port ${FBM_PORT}; see: nerdctl logs ${FBM_NAME}"
}

_fbm_up() {
  local addr state
  addr="$(_fbm_address)" || exit 1
  _fbm_ensure_state_dir
  _fbm_write_shim
  if ! _fbm_volume_exists; then
    _fbm_run nerdctl volume create "${FBM_VOLUME}" >/dev/null
    _fbm_chown_volume
  fi
  state="$(_fbm_container_state)"
  if [ "${FBM_RECREATE}" = 1 ] && [ "${state}" != missing ]; then
    _fbm_run nerdctl stop "${FBM_NAME}" >/dev/null
    _fbm_run nerdctl rm "${FBM_NAME}" >/dev/null
    state=missing
  fi
  case "${state}" in
    missing) _fbm_build_run_args "${addr}"; _fbm_run "${FBM_RUN_ARGS[@]}" >/dev/null ;;
    stopped) _fbm_run nerdctl start "${FBM_NAME}" >/dev/null ;;
    running) printf 'already running: %s\n' "${FBM_NAME}" ;;
  esac
  _fbm_wait_healthy
}

# The Forgejo command line runs as the image's git user, uid 1000.
_fbm_forgejo() {
  _fbm_run nerdctl exec -u 1000:1000 "${FBM_NAME}" forgejo "$@"
}

# Prints the API call in a dry run, otherwise calls the API on loopback with the saved token.
_fbm_api() {
  local method="$1" path="$2" body="${3:-}" url tok
  url="http://127.0.0.1:${FBM_PORT}/api/v1${path}"
  if [ "${FBM_DRY_RUN}" = 1 ]; then printf '+ api %s %s\n' "${method}" "${url}" >&2; return 0; fi
  tok="$(cat "${FBM_STATE_DIR}/token")" || return 1
  if [ -n "${body}" ]; then
    curl -sS -X "${method}" -H "Content-Type: application/json" -H "Authorization: token ${tok}" -d "${body}" "${url}"
  else
    curl -sS -X "${method}" -H "Authorization: token ${tok}" "${url}"
  fi
}

# Creates the API token once. Its name carries a timestamp, so a lost file never clashes with an old token.
_fbm_new_token() {
  local tok
  if [ "${FBM_DRY_RUN}" = 1 ]; then
    _fbm_forgejo admin user generate-access-token --username "${FBM_ADMIN_USER}" --token-name "poc-mirror-$(date +%s)" --scopes all
    return 0
  fi
  if [ -s "${FBM_STATE_DIR}/token" ]; then printf 'token exists\n'; return 0; fi
  tok="$(_fbm_forgejo admin user generate-access-token --username "${FBM_ADMIN_USER}" \
    --token-name "poc-mirror-$(date +%s)" --scopes all 2>/dev/null | grep -o -E '[0-9a-f]{40}' | head -n 1)"
  if [ -z "${tok}" ]; then _fbm_die "no token in the Forgejo output"; fi
  umask 077
  printf '%s' "${tok}" > "${FBM_STATE_DIR}/token"
  printf 'token saved, mode 600\n'
}

# The admin account; the password reaches the CLI as an argument, which stays on this host.
_fbm_create_admin() {
  _fbm_forgejo admin user create --admin --username "${FBM_ADMIN_USER}" --password "$1" \
    --email admin@localhost --must-change-password=false
}

_fbm_admin() {
  local pw out
  _fbm_ensure_state_dir
  _fbm_write_admin_env
  pw="$(_fbm_secret ADMIN_PASSWORD)"
  if [ "${FBM_DRY_RUN}" = 1 ]; then
    _fbm_create_admin "${pw}"
    _fbm_new_token
    return 0
  fi
  if ! out="$(_fbm_create_admin "${pw}" 2>&1)"; then
    case "${out}" in
      *"already exists"*) printf 'admin user exists: %s\n' "${FBM_ADMIN_USER}" ;;
      *) _fbm_die "admin user create failed" ;;
    esac
  fi
  _fbm_new_token
}

_fbm_repo_exists() {
  local body
  body="$(_fbm_api GET "/repos/${FBM_OWNER}/${FBM_REPO}" 2>/dev/null)"
  case "${body}" in *'"full_name"'*) return 0 ;; *) return 1 ;; esac
}

_fbm_migrate_body() {
  printf '{"clone_addr":"%s","repo_name":"%s","repo_owner":"%s","mirror":true,"mirror_interval":"%s","private":false,"service":"git","description":"Pull mirror of the GitHub repository (PoC)"}' \
    "${FBM_SOURCE_URL}" "${FBM_REPO}" "${FBM_OWNER}" "${FBM_MIRROR_INTERVAL}"
}

# The first clone takes minutes. The wait ends when the branch appears, or after 20 minutes.
_fbm_branch_ready() {
  local body
  body="$(_fbm_api GET "/repos/${FBM_OWNER}/${FBM_REPO}/branches/${FBM_BRANCH}" 2>/dev/null)"
  case "${body}" in *'"commit"'*) printf 'branch %s is in the mirror\n' "${FBM_BRANCH}"; return 0 ;; esac
  return 1
}

_fbm_wait_branch() {
  if [ "${FBM_DRY_RUN}" = 1 ]; then return 0; fi
  if _fbm_poll 80 15 _fbm_branch_ready; then return 0; fi
  _fbm_die "branch ${FBM_BRANCH} is not in the mirror after 20 minutes; see: nerdctl logs ${FBM_NAME}"
}

_fbm_mirror() {
  if [ "${FBM_DRY_RUN}" = 1 ]; then
    _fbm_api POST /repos/migrate "$(_fbm_migrate_body)"
    return 0
  fi
  if _fbm_repo_exists; then
    printf 'mirror exists: %s/%s\n' "${FBM_OWNER}" "${FBM_REPO}"
  else
    _fbm_api POST /repos/migrate "$(_fbm_migrate_body)" >/dev/null || _fbm_die "migration request failed"
    printf 'mirror requested from %s\n' "${FBM_SOURCE_URL}"
  fi
  _fbm_wait_branch
}

_fbm_sync() {
  _fbm_api POST "/repos/${FBM_OWNER}/${FBM_REPO}/mirror-sync" >/dev/null || _fbm_die "mirror-sync request failed"
  printf 'sync requested\n'
}

_fbm_http_code() { curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$1" 2>/dev/null || true; }

# Prints the first ten characters of the mirror's branch tip, or none.
_fbm_mirror_sha() {
  local body
  body="$(_fbm_api GET "/repos/${FBM_OWNER}/${FBM_REPO}/branches/${FBM_BRANCH}" 2>/dev/null)"
  printf '%s' "${body}" | python3 -c 'import json, sys
try:
    print(json.load(sys.stdin)["commit"]["id"][:10])
except (ValueError, KeyError, TypeError):
    print("none")'
}

_fbm_status() {
  local addr
  if [ "${FBM_DRY_RUN}" = 1 ]; then printf '+ status (read-only, not run in a dry run)\n' >&2; return 0; fi
  printf 'container %s: %s\n' "${FBM_NAME}" "$(_fbm_container_state)"
  printf 'loopback health: %s\n' "$(_fbm_http_code "http://127.0.0.1:${FBM_PORT}/api/healthz")"
  addr="$(_fbm_host_address)"
  if [ -n "${addr}" ]; then
    printf 'LAN health at %s: %s\n' "${addr}" "$(_fbm_http_code "http://${addr}:${FBM_PORT}/api/healthz")"
  fi
  printf 'mirror %s/%s branch %s: %s\n' "${FBM_OWNER}" "${FBM_REPO}" "${FBM_BRANCH}" "$(_fbm_mirror_sha)"
  printf 'GitHub branch %s: %s\n' "${FBM_BRANCH}" "$(git ls-remote "${FBM_SOURCE_URL}" "refs/heads/${FBM_BRANCH}" 2>/dev/null | cut -c1-10)"
}

_fbm_down() { _fbm_run nerdctl stop "${FBM_NAME}" >/dev/null; }

# Windows side, to run in an elevated PowerShell. Mirrored WSL needs the Windows rule and the Hyper-V rule.
_fbm_firewall() {
  cat <<EOF
New-NetFirewallRule -DisplayName "Forgejo LAN ${FBM_PORT}" -Direction Inbound -Protocol TCP -LocalPort ${FBM_PORT} -RemoteAddress <LAN-SUBNET> -Action Allow -Profile Any
New-NetFirewallHyperVRule -Name ([guid]::NewGuid().ToString()) -DisplayName "Forgejo LAN ${FBM_PORT}" -Direction Inbound -VMCreatorId Any -Protocol TCP -LocalPorts ${FBM_PORT} -Action Allow -Profiles Any
# Replace <LAN-SUBNET> with your subnet, for example 192.168.0.0/24. The Hyper-V rule has no subnet filter.
EOF
}

# Reads the flags and the command; --help prints the usage and exits.
_fbm_parse() {
  FBM_COMMAND=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --dry-run) FBM_DRY_RUN=1 ;;
      --recreate) FBM_RECREATE=1 ;;
      -h | --help) _fbm_usage; exit 0 ;;
      shim | up | admin | mirror | sync | status | down | firewall) FBM_COMMAND="$1" ;;
      *) _fbm_die "unknown argument: $1 (try --help)" ;;
    esac
    shift
  done
}

main() {
  _fbm_parse "$@"
  case "${FBM_COMMAND}" in
    shim) _fbm_shim ;;
    up) _fbm_up ;;
    admin) _fbm_admin ;;
    mirror) _fbm_mirror ;;
    sync) _fbm_sync ;;
    status) _fbm_status ;;
    down) _fbm_down ;;
    firewall) _fbm_firewall ;;
    *) _fbm_usage >&2; return 2 ;;
  esac
}

main "$@"
