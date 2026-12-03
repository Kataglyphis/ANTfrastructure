#!/usr/bin/env bash
# Tests for forgejo-local-mirror.sh: the dry-run plans, the masked secrets, the shim and the firewall text. See docs/forgejo-local-mirror.md#set-it-up-again
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPT="${TESTS_DIR}/../forgejo-local-mirror.sh"
FIX="$(t_mktemp -d)"

t_case "the script parses and passes shellcheck at warning level"
t_assert_ok bash -n "${SCRIPT}"
t_assert_ok shellcheck -S warning "${SCRIPT}"

t_case "the container plan pins the image, binds the port to all interfaces and caps memory and CPUs"
PLAN="$(FBM_STATE_DIR="${FIX}/plan" FBM_HOST_ADDRESS=192.168.0.10 "${SCRIPT}" --dry-run up 2>&1)"
t_assert_contains "${PLAN}" "codeberg.org/forgejo/forgejo:17.0.2" "pinned image"
t_assert_contains "${PLAN}" "-p 0.0.0.0:3300:3000" "port on all interfaces"
t_assert_contains "${PLAN}" "--memory 1g" "memory cap"
t_assert_contains "${PLAN}" "--cpus 2" "CPU cap"

t_case "the container plan names the LAN address as its public URL and keeps registration closed"
t_assert_contains "${PLAN}" "FORGEJO__server__ROOT_URL=http://192.168.0.10:3300/" "public URL"
t_assert_contains "${PLAN}" "FORGEJO__service__DISABLE_REGISTRATION=true" "registration closed"
t_assert_contains "${PLAN}" "FORGEJO__server__DISABLE_SSH=true" "SSH off"

t_case "the container plan mounts the shim as git on the container's path"
t_assert_contains "${PLAN}" ":/usr/local/bin/git:ro" "shim mount"

t_case "the container plan gives a new volume to the image's git user once"
t_assert_contains "${PLAN}" "--user root --entrypoint chown" "chown step"
t_assert_contains "${PLAN}" "-R 1000:1000 /data" "owner of the data"

t_case "a dry run prints the admin password masked and never the stored value"
mkdir -p "${FIX}/secret"
printf 'ADMIN_USER=bbadmin\nADMIN_PASSWORD=S3CRET-TEST-VALUE\n' > "${FIX}/secret/admin.env"
ADM="$(FBM_STATE_DIR="${FIX}/secret" "${SCRIPT}" --dry-run admin 2>&1)"
t_assert_contains "${ADM}" "--password ***" "masked password"
t_assert_eq "$(printf '%s' "${ADM}" | grep -c 'S3CRET-TEST-VALUE' || true)" "0" "no stored secret in the output"

t_case "shim writes an executable wrapper that drops the forced object-check options"
FBM_STATE_DIR="${FIX}/state" "${SCRIPT}" shim >/dev/null
t_assert_ok test -x "${FIX}/state/git-wrapper"
t_assert_contains "$(cat "${FIX}/state/git-wrapper")" "receive.fsckObjects=*" "receive checks are dropped"
t_assert_contains "$(sh "${FIX}/state/git-wrapper" version 2>&1)" "git version" "arguments reach git"

t_case "the firewall subcommand prints the Windows rule and the Hyper-V rule for the port"
FW="$("${SCRIPT}" firewall)"
t_assert_contains "${FW}" "New-NetFirewallRule" "Windows rule"
t_assert_contains "${FW}" "-LocalPort 3300" "port in the Windows rule"
t_assert_contains "${FW}" "New-NetFirewallHyperVRule" "Hyper-V rule"

t_case "an unknown argument fails"
t_assert_fails "${SCRIPT}" --no-such-option

t_summary
