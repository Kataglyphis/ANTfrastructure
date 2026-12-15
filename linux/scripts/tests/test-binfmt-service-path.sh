#!/usr/bin/env bash
# Stub tools on a private PATH cover the unit's PATH line, not a real systemd boot or the registration itself.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
subject="${1:-${TESTS_DIR}/../setup-rootless-binfmt.sh}"
WORK="$(t_mktemp -d)"
{
  t_fn_src "${subject}" _binfmt_service_path || exit 1
  t_fn_src "${subject}" install_service || exit 1
} > "${WORK}/functions.sh"
mkdir -p "${WORK}/stack" "${WORK}/other" "${WORK}/sys" "${WORK}/home"
t_write_exec_stub "${WORK}/stack/containerd-rootless-setuptool.sh"
t_write_exec_stub "${WORK}/stack/nerdctl"
t_write_exec_stub "${WORK}/other/nerdctl-alt"
printf '#!/bin/sh\necho "$*" >> "%s/systemctl.log"\n' "${WORK}" > "${WORK}/sys/systemctl"
chmod +x "${WORK}/sys/systemctl"
BASH_BIN="$(command -v bash)"
CORE_DIR="$(dirname "$(command -v dirname)")"
[ ! -e "${CORE_DIR}/containerd-rootless-setuptool.sh" ] || { echo "FAIL: ${CORE_DIR} holds the setup tool, so the missing-tool cases cannot fail" >&2; exit 1; }

# run_fn <PATH> <NERDCTL> <body>: the extracted functions on that PATH plus the core utilities, which hold no container tool.
run_fn() {
  PATH="$1:${CORE_DIR}" NERDCTL="$2" HOME="${WORK}/home" ARCHES=arm64 \
    "${BASH_BIN}" -c "source '${WORK}/functions.sh'; $3" 2>&1
}

t_case 'the stack directory comes first, once, ahead of the system directories'
out="$(run_fn "${WORK}/stack:${WORK}/sys" nerdctl _binfmt_service_path)"
t_assert_eq "${WORK}/stack:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" "${out}"

t_case 'a nerdctl in another directory joins the PATH after the setup tool'
out="$(run_fn "${WORK}/stack:${WORK}/other:${WORK}/sys" nerdctl-alt _binfmt_service_path)"
t_assert_eq "${WORK}/stack:${WORK}/other:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" "${out}"

t_case 'a setup tool missing from PATH fails instead of writing a unit that fails at boot'
t_assert_rc 1 run_fn "${WORK}/other:${WORK}/sys" nerdctl-alt _binfmt_service_path
out="$(run_fn "${WORK}/other:${WORK}/sys" nerdctl-alt _binfmt_service_path)"
t_assert_contains "${out}" 'containerd-rootless-setuptool.sh is not on PATH'

t_case 'install_service writes the PATH into the unit and enables it'
run_fn "${WORK}/stack:${WORK}/sys" nerdctl install_service >/dev/null
unit="${WORK}/home/.config/systemd/user/rootless-binfmt.service"
t_assert_grep "${unit}" "^Environment=\"PATH=${WORK}/stack:/usr/local/sbin:"
t_assert_grep "${WORK}/systemctl.log" '^--user enable --now rootless-binfmt.service$'

t_case 'install_service stops before writing a unit when the tool is missing'
rm -rf "${WORK}/home/.config" "${WORK}/systemctl.log"
t_assert_rc 1 run_fn "${WORK}/other:${WORK}/sys" nerdctl-alt install_service
t_assert_eq absent "$([ -e "${unit}" ] && echo present || echo absent)"
t_assert_eq absent "$([ -e "${WORK}/systemctl.log" ] && echo present || echo absent)"

t_summary
