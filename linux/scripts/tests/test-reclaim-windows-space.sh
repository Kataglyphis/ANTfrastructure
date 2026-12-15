#!/usr/bin/env bash
# A fake Windows drive with fake tasklist.exe, cmd.exe, pwsh.exe and docker.exe where Windows installs them: pins the Windows step's rules.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/test-harness.sh"
{ read -r repo; read -r work; } < <(t_suite_init "$@")

box="${work}/box"
mkdir -p "${box}/host-config" "${box}/scripts/01-core" "${work}/bin" "${work}/windows/scripts/host"
cp "${repo}/linux/host-config/reclaim-build-space.sh" "${repo}/linux/host-config/reclaim-work-clones.sh" \
  "${repo}/linux/host-config/reclaim-windows-space.sh" "${box}/host-config/"
cp "${repo}/linux/scripts/01-core/disk-guard.sh" "${repo}/linux/scripts/01-core/chain-lifecycle.sh" \
  "${repo}/linux/scripts/01-core/runtime-push.sh" "${box}/scripts/01-core/"
: > "${work}/windows/scripts/host/Clear-DiskSpace.ps1"
calls="${work}/calls"
drive="${work}/c"
logs="${drive}/Users/fixture/claude-logs"

cat > "${work}/bin/df" <<'EOF'
#!/usr/bin/env bash
case "$*" in *"${FAKE_DRIVE}"*) printf 'Avail\n%sG\n' "$(cat "${FAKE_WIN_FREE_FILE}")" ;; *) printf 'Avail\n900G\n' ;; esac
EOF
cat > "${work}/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
cat > "${work}/bin/nerdctl" <<'EOF'
#!/usr/bin/env bash
case "$*" in "ps -q") printf '%s' "${FAKE_CONTAINERS}" ;; esac
exit 0
EOF
cat > "${work}/bin/wslpath" <<'EOF'
#!/usr/bin/env bash
case "$1" in
  -w) printf 'W:%s\n' "${2//\//\\}" ;;
  -u) p="${2#C:}"; printf '%s%s\n' "${FAKE_DRIVE}" "${p//\\//}" ;;
esac
EOF
fake_tool() {
  mkdir -p "$(dirname "$1")"
  cat > "$1"
  chmod +x "$1"
}
fake_tool "${work}/fakes/Windows/System32/tasklist.exe" <<'EOF'
#!/usr/bin/env bash
[ "${FAKE_TASKLIST_FAIL}" != 1 ] || exit 1
printf '"System","4","Services","0","144 K"\r\n'
[ -z "${FAKE_TASK}" ] || printf '"%s","42","Console","1","9.000 K"\r\n' "${FAKE_TASK}"
EOF
fake_tool "${work}/fakes/Windows/System32/cmd.exe" <<'EOF'
#!/usr/bin/env bash
printf 'C:\\Users\\fixture\r\n'
EOF
fake_tool "${work}/fakes/Program Files/PowerShell/7/pwsh.exe" <<'EOF'
#!/usr/bin/env bash
printf 'pwsh %s\n' "$*" >> "${FAKE_CALLS}"
printf 'Clear-DiskSpace says hello\r\n'
if [ -n "${FAKE_FREE_AFTER_CLEAR}" ]; then printf '%s' "${FAKE_FREE_AFTER_CLEAR}" > "${FAKE_WIN_FREE_FILE}"; fi
exit "${FAKE_PWSH_RC:-0}"
EOF
fake_tool "${work}/fakes/Program Files/Docker/docker.exe" <<'EOF'
#!/usr/bin/env bash
printf 'docker %s\n' "$*" >> "${FAKE_CALLS}"
case "$*" in
  "info --format {{.OSType}}") [ -n "${FAKE_DOCKER_OS}" ] || exit 1; printf '%s\r\n' "${FAKE_DOCKER_OS}" ;;
  "ps --format {{.Names}}") [ -z "${FAKE_WIN_CONTAINERS}" ] || printf '%s\r\n' "${FAKE_WIN_CONTAINERS}" ;;
  "builder prune -f") if [ -n "${FAKE_FREE_AFTER_CACHE}" ]; then printf '%s' "${FAKE_FREE_AFTER_CACHE}" > "${FAKE_WIN_FREE_FILE}"; fi ;;
esac
exit 0
EOF
chmod +x "${work}/bin/"*

# fixture <free GB on the drive> [docker]: a drive with the Windows tools in place, docker.exe only when asked.
fixture() {
  rm -rf "${drive}" "${calls}"
  mkdir -p "${drive}/Users/fixture/AppData/Local/Microsoft/WindowsApps" "${drive}/Windows" "${drive}/co/.git"
  cp -r "${work}/fakes/Windows/System32" "${drive}/Windows/"
  mkdir -p "${drive}/Program Files/PowerShell"
  cp -r "${work}/fakes/Program Files/PowerShell/7" "${drive}/Program Files/PowerShell/"
  if [ "${2:-}" = docker ]; then cp -r "${work}/fakes/Program Files/Docker" "${drive}/Program Files/"; fi
  : > "${calls}"
  printf '%s' "$1" > "${work}/winfree"
}

reclaim() {
  env PATH="${work}/bin:/usr/local/bin:/usr/bin:/bin" HOME="${work}/home" FAKE_CALLS="${calls}" XDG_RUNTIME_DIR="${work}" \
    CROSS_CHAIN_PIDFILE="${work}/chain.pid" BUILDKIT_CACHE_DIR="${work}/cache" CROSS_CONTEXT_ROOT="${work}/none" \
    RUNTIME_CONTEXT_ROOT="${work}/none" FAKE_DRIVE="${drive}" FAKE_WIN_FREE_FILE="${work}/winfree" FAKE_DOCKER_OS=windows \
    "$@" bash "${box}/host-config/reclaim-build-space.sh" --windows-drive="${drive}" ${RECLAIM_ARGS---windows-build-root=${drive}/co}
}

run_reclaim() { rc=0; out="$(reclaim "$@" 2>&1)" || rc=$?; }

log_file() { find "${logs}" -name 'reclaim-windows-space-*.log' 2>/dev/null | head -n 1; }

t_case "C: above the floor touches nothing on Windows"
fixture 150 docker
run_reclaim
t_assert_eq 0 "${rc}" "exit status"
t_assert_contains "${out}" "${drive}: 150G free, floor 100G: nothing to do"
t_assert_eq 0 "$(wc -l < "${calls}")" "no Windows tool ran"
t_assert_eq "" "$(log_file)" "no transcript"

t_case "below the floor without docker.exe: the files only, logged to the transcript"
fixture 40
run_reclaim
t_assert_eq 3 "${rc}" "a drive still short fails the run"
t_assert_contains "${out}" "no docker.exe: Windows container images are not checked"
t_assert_grep "${calls}" '^pwsh -NoProfile -NonInteractive -ExecutionPolicy Bypass -File W:.*\\windows\\scripts\\host\\Clear-DiskSpace\.ps1 -UserScopeOnly -BuildTreeOlderThanDays 3 -BuildTreeRoot W:.*\\c\\co -Apply$'
t_assert_no_grep "${calls}" '^docker'
t_assert_contains "${out}" "STILL BELOW the 100G floor on ${drive}"
t_assert_contains "$(cat "$(log_file)")" "Clear-DiskSpace says hello"
t_assert_contains "$(cat "$(log_file)")" "STILL BELOW the 100G floor"
t_assert_eq 0 "$(grep -c $'\r' "$(log_file)" || true)" "carriage returns are dropped"

t_case "below the floor with a Windows engine: files, then cache, then unused images"
fixture 40 docker
run_reclaim
t_assert_eq 3 "${rc}" "exit status"
t_assert_eq "pwsh|docker image prune -f|docker builder prune -f|docker image prune -a -f" \
  "$(grep -v -e '^docker info' -e '^docker ps' "${calls}" | cut -d" " -f1-5 | sed 's/^pwsh .*/pwsh/' | paste -sd'|')" "the order"

t_case "each step measures again and stops at the floor"
fixture 40 docker
run_reclaim FAKE_FREE_AFTER_CLEAR=150
t_assert_eq 0 "${rc}" "exit status"
t_assert_no_grep "${calls}" 'prune'
t_assert_contains "${out}" "floor met; stopping before the Windows container cache"
fixture 40 docker
run_reclaim FAKE_FREE_AFTER_CACHE=150
t_assert_grep "${calls}" '^docker builder prune -f$'
t_assert_no_grep "${calls}" 'image prune -a'

t_case "a running Windows build skips the whole step"
fixture 40 docker
run_reclaim FAKE_WIN_CONTAINERS=bb-build-persistent
t_assert_eq 0 "${rc}" "a skip is not a failure"
t_assert_contains "${out}" "SKIPPED the Windows step, nothing was touched: a Windows container is running: bb-build-persistent"
t_assert_no_grep "${calls}" '^pwsh|prune'
fixture 40 docker
run_reclaim FAKE_TASK=docker.exe
t_assert_contains "${out}" "a container client runs on Windows: docker.exe"
t_assert_no_grep "${calls}" '^pwsh|prune'
fixture 40
run_reclaim FAKE_TASK=buildctl.exe
t_assert_contains "${out}" "a container client runs on Windows: buildctl.exe"
t_assert_eq 0 "$(wc -l < "${calls}")" "nothing ran"

t_case "a process check that cannot answer counts as a build"
fixture 40 docker
run_reclaim FAKE_TASKLIST_FAIL=1
t_assert_contains "${out}" "SKIPPED the Windows step, nothing was touched: tasklist.exe failed"
t_assert_no_grep "${calls}" '^pwsh|prune'
fixture 40
rm "${drive}/Windows/System32/tasklist.exe"
run_reclaim
t_assert_contains "${out}" "tasklist.exe not found"
t_assert_eq 0 "$(wc -l < "${calls}")" "nothing ran"

t_case "an engine for Linux containers, or none answering, leaves the images alone"
fixture 40 docker
run_reclaim FAKE_DOCKER_OS=linux
t_assert_contains "${out}" "docker.exe engine runs linux containers, not Windows ones"
t_assert_grep "${calls}" '^pwsh '
t_assert_no_grep "${calls}" 'prune|^docker ps'
fixture 40 docker
run_reclaim FAKE_DOCKER_OS=
t_assert_contains "${out}" "docker.exe engine does not answer"
t_assert_no_grep "${calls}" 'prune'

t_case "--dry-run asks Clear-DiskSpace.ps1 for a report and writes nothing"
fixture 40 docker
RECLAIM_ARGS="--windows-build-root=${drive}/co --dry-run" run_reclaim
t_assert_eq 0 "${rc}" "exit status"
t_assert_grep "${calls}" '^pwsh .* -UserScopeOnly .*-BuildTreeRoot W:.*\\c\\co$'
t_assert_no_grep "${calls}" '-Apply|prune'
t_assert_contains "${out}" "would run: docker.exe image prune -a -f"
t_assert_eq "" "$(log_file)" "no transcript"

t_case "roots and leaves travel ;-joined; --windows-log-dir and --build-tree-age-days apply"
fixture 40
mkdir -p "${drive}/co2/.git"
RECLAIM_ARGS="--windows-build-root=${drive}/co --windows-build-root=${drive}/co2 --windows-build-leaf=build-a-* --windows-build-leaf=out --windows-log-dir=${work}/mylogs --build-tree-age-days=9" \
  run_reclaim
t_assert_grep "${calls}" '-BuildTreeOlderThanDays 9 -BuildTreeRoot W:[^ ]*\\c\\co;W:[^ ]*\\c\\co2 -BuildTreeLeaf build-a-\*;out -Apply$'
t_assert_eq 1 "$(find "${work}/mylogs" -name 'reclaim-windows-space-*.log' | wc -l)" "the transcript is where it was told"

t_case "a failing Clear-DiskSpace.ps1 is logged and the rest goes on"
fixture 40 docker
run_reclaim FAKE_PWSH_RC=2
t_assert_contains "${out}" "Clear-DiskSpace.ps1 exited 2"
t_assert_grep "${calls}" '^docker builder prune -f$'

t_case "--always runs it with room to spare; no drive or no --windows skips it"
fixture 150
RECLAIM_ARGS="--windows --always --dry-run" run_reclaim
t_assert_grep "${calls}" '^pwsh '
fixture 40
RECLAIM_ARGS="--windows-drive=${work}/nodrive" run_reclaim
t_assert_contains "${out}" "no Windows drive at ${work}/nodrive: not a WSL host, skipped"
t_assert_eq 0 "$(wc -l < "${calls}")" "nothing ran"
fixture 40
rc=0; out="$(env PATH="${work}/bin:/usr/bin:/bin" HOME="${work}/home" FAKE_CALLS="${calls}" XDG_RUNTIME_DIR="${work}" \
  BUILDKIT_CACHE_DIR="${work}/cache" CROSS_CONTEXT_ROOT="${work}/none" RUNTIME_CONTEXT_ROOT="${work}/none" \
  CROSS_CHAIN_PIDFILE="${work}/chain.pid" bash "${box}/host-config/reclaim-build-space.sh" --min-free-gb=1 2>&1)" || rc=$?
t_assert_eq 0 "$(grep -c -e 'windows_space' <<< "${out}" || true)" "no Windows step without --windows"

t_case "a bad Windows argument is refused"
fixture 40
for bad in --windows-min-free-gb=0 --windows-drive= --windows-build-root=; do
  RECLAIM_ARGS="${bad}" run_reclaim
  t_assert_eq 2 "${rc}" "${bad} is refused"
done
t_assert_eq 0 "$(wc -l < "${calls}")" "nothing ran"

t_case "the installed unit runs both steps from this checkout"
unit="$(bash -c 'source "$1/linux/host-config/prefix-common.sh"; render_host_config "$1/linux/host-config/reclaim-build-space.service" /dev/stdout' _ "${repo}")"
t_assert_contains "${unit}" "ExecStart=/usr/bin/env bash ${repo}/linux/host-config/reclaim-build-space.sh --min-free-gb=300 --work-clones --windows"

t_summary
