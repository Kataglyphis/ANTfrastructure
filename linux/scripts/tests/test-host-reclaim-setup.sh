#!/usr/bin/env bash
# A host names what its daily reclaim lacks, and the installer sets up only the reclaim units; systemctl is stubbed, no real unit is touched.
set -u
source "$(dirname "${BASH_SOURCE[0]}")/test-harness.sh"
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"

STUBS="$(t_mktemp -d)"
cat > "${STUBS}/systemctl" <<'SH'
#!/usr/bin/env bash
case "$*" in
  *is-enabled*) echo "${FAKE_ENABLED}" ;;
  *"-p Result"*) echo "${FAKE_RESULT}" ;;
esac
SH
printf '#!/usr/bin/env bash\necho "${FAKE_LINGER}"\n' > "${STUBS}/loginctl"
printf '#!/usr/bin/env bash\necho "${FAKE_KERNEL}"\n' > "${STUBS}/uname"
printf '#!/usr/bin/env bash\n[ -n "${FAKE_BUILD:-}" ] || exit 1\necho "${FAKE_BUILD}"\n' > "${STUBS}/pgrep"
chmod +x "${STUBS}"/*

# new_host [checkout]: a fresh HOME with a hub checkout at that place in it.
new_host() {
  H="$(t_mktemp -d)"
  HUB="${H}/${1:-hub}"
  mkdir -p "${HUB}/linux/scripts" "${HUB}/shared/python"
  cp -R "${REPO}/linux/host-config" "${HUB}/linux/host-config"
  cp -R "${REPO}/linux/scripts/01-core" "${HUB}/linux/scripts/01-core"
  cp -R "${REPO}/shared/contracts" "${HUB}/shared/contracts"
  cp "${REPO}/shared/python/grant_reclaim_permission.py" "${HUB}/shared/python/"
  git init -q -b develop "${HUB}"
}
in_host() { env HOME="${H}" CLAUDE_CONFIG_DIR="" PATH="${STUBS}:/usr/bin:/bin" CROSS_CHAIN_PIDFILE="${H}/no-chain.pid" \
  FAKE_ENABLED=enabled FAKE_RESULT=success FAKE_LINGER=yes FAKE_KERNEL=6.6.0-generic "$@"; }
installed() { (cd "${H}/.config/systemd/user" 2>/dev/null && printf '%s\n' *) | paste -sd' ' -; }
install() { OUT="$(in_host "$@" bash "${HUB}/linux/host-config/apply-host-config.sh" --reclaim-only 2>&1)"; RC=$?; }
verify() { OUT="$(in_host "$@" bash "${HUB}/linux/host-config/verify-host-config.sh" --reclaim 2>&1)"; RC=$?; }

(exec -a buildctl bash -c 'sleep 60; true' build) &
build=$!

t_case "a bare host is told what is missing and the command that installs it"
new_host
verify FAKE_ENABLED=disabled FAKE_LINGER=no
t_assert_contains "${OUT}" "sudo loginctl enable-linger"
t_assert_eq 0 "${RC}" "a note is no failure"
t_assert_contains "${OUT}" "no daily disk reclaim on this host — bash ${HUB}/linux/host-config/apply-host-config.sh --reclaim-only"
t_assert_contains "${OUT}" "reclaim-build-space.timer is not enabled"
t_assert_contains "${OUT}" "reclaim-rust-trees.timer is not enabled"

t_case "the units-only installer asks nothing, works beside a build and leaves buildkit alone"
install FAKE_BUILD="${build}"
t_assert_eq 0 "${RC}" "the install: ${OUT}"
t_assert_eq "reclaim-build-space.service reclaim-build-space.timer reclaim-rust-trees.service reclaim-rust-trees.timer" "$(installed)"
t_assert_fails test -e "${H}/.config/buildkit"
t_assert_contains "${OUT}" "systemctl --user enable --now reclaim-build-space.timer reclaim-rust-trees.timer"
t_assert_contains "${OUT}" "python3 shared/python/grant_reclaim_permission.py"
t_assert_fails test -e "${H}/.claude"
t_assert_grep "${H}/.config/systemd/user/reclaim-build-space.service" "^ExecStart=/usr/bin/env bash ${HUB}/linux/host-config/reclaim-build-space.sh --agent$"

t_case "an installed and healthy reclaim gets no note, nor does WSL for its missing linger"
verify
t_assert_eq "" "${OUT}"
verify FAKE_LINGER=no FAKE_KERNEL=6.6.0-microsoft-standard-WSL2
t_assert_eq "" "${OUT}"

t_case "a failed last run, an older command and a missing script are each named"
verify FAKE_RESULT=exit-code
t_assert_contains "${OUT}" "the last daily disk reclaim ended with exit-code"
sed -i 's/ --agent$/ --work-clones/' "${H}/.config/systemd/user/reclaim-build-space.service"
verify
t_assert_contains "${OUT}" "runs an older command or a missing script"
install
mv "${HUB}/linux/host-config/reclaim-build-space.sh" "${HUB}/moved.sh"
verify
t_assert_contains "${OUT}" "runs an older command or a missing script"

t_case "a missing and an older permission are named with the owner's command, which adds it"
new_host
install
GRANT="python3 ${HUB}/shared/python/grant_reclaim_permission.py"
mkdir -p "${H}/.claude"
verify
t_assert_eq "NOTE: agents have no permission to free disk space here — the owner runs: ${GRANT}" "${OUT}" "a fresh Claude Code has no settings"
older="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["replaces"][0])' "${HUB}/shared/contracts/reclaim-permission.json")"
printf '{"env":{"TOKEN":"hidden"},"autoMode":{"allow":["$defaults","%s"]}}\n' "${older}" > "${H}/.claude/settings.json"
verify
t_assert_eq "NOTE: agents have an older permission to free disk space here — the owner runs: ${GRANT}" "${OUT}"
OUT="$(in_host ${GRANT} 2>&1)"; RC=$?
t_assert_eq 0 "${RC}" "the printed command: ${OUT}"
verify
t_assert_eq "" "${OUT}" "with the permission nothing is missing"

t_case "the whole config still waits for an idle host"
new_host
OUT="$(in_host FAKE_BUILD="${build}" bash "${HUB}/linux/host-config/apply-host-config.sh" --force 2>&1)"; RC=$?
t_assert_eq 1 "${RC}" "a running build stops it"
t_assert_eq "" "$(installed)"
t_stop_children "${build}"

t_case "a checkout that goes away is no place for a daily command"
new_host .cache/task/hub
install
t_assert_eq 1 "${RC}" "a work clone is refused"
t_assert_contains "${OUT}" "removed once finished"
new_host
git -C "${HUB}" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -q --allow-empty -m base
git -C "${HUB}" add linux
git -C "${HUB}" -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -q -m files
git -C "${HUB}" worktree add -q --detach "${H}/linked"
HUB="${H}/linked"
install
t_assert_eq 1 "${RC}" "a linked worktree is refused"
t_assert_contains "${OUT}" "linked worktree"
t_assert_eq "" "$(installed)"

t_summary
