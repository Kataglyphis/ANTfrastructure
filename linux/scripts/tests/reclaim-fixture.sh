#!/usr/bin/env bash
# reclaim-fixture.sh — the reclaim suites' sandbox: their own copy of the reclaim scripts, and every store the run touches inside the work dir.
[ -n "${_RECLAIM_FIXTURE_LOADED:-}" ] && return 0
_RECLAIM_FIXTURE_LOADED=1
source "$(dirname "${BASH_SOURCE[0]}")/test-harness.sh"

# reclaim_fixture_box <repo> <box>: host-config/ and scripts/01-core/ as the checkout lays them out.
reclaim_fixture_box() {
  local name
  mkdir -p "$2/host-config" "$2/scripts/01-core"
  for name in reclaim-build-space.sh reclaim-busy.sh reclaim-disks.sh reclaim-work-clones.sh reclaim-leftovers.sh reclaim-agent-logs.sh reclaim-windows-space.sh \
    reclaim-rust-trees.sh prefix-common.sh; do
    cp "$1/linux/host-config/${name}" "$2/host-config/"
  done
  for name in disk-guard.sh chain-lifecycle.sh runtime-push.sh path-helpers.sh; do
    cp "$1/linux/scripts/01-core/${name}" "$2/scripts/01-core/"
  done
}

# reclaim_fixture_idle <bin>: pgrep finds no build, as on an idle host.
reclaim_fixture_idle() {
  printf '#!/usr/bin/env bash\nexit 1\n' > "$1/pgrep"
  chmod +x "$1/pgrep"
}

# reclaim_fixture_run <work> [VAR=value...] [-- args...]: runs <work>/box's copy, fakes logging to <work>/calls, with only <work>/bin and the system on PATH, so no host tool answers.
reclaim_fixture_run() {
  local work="$1" cut
  shift
  for ((cut = 1; cut <= $#; cut++)); do [ "${!cut}" != -- ] || break; done
  env PATH="${work}/bin:/usr/local/bin:/usr/bin:/bin" HOME="${work}/home" FAKE_CALLS="${work}/calls" XDG_RUNTIME_DIR="${work}" \
    CROSS_CHAIN_PIDFILE="${work}/chain.pid" BUILDKIT_CACHE_DIR="${work}/cache" CROSS_CONTEXT_ROOT="${work}/none" \
    RUNTIME_CONTEXT_ROOT="${work}/none" "${@:1:cut-1}" bash "${work}/box/host-config/reclaim-build-space.sh" "${@:cut+1}"
}

# reclaim_fixture_init [repo]: prints a fresh work dir that holds bin/ and the box, then the repo.
reclaim_fixture_init() {
  local repo work
  { read -r repo; read -r work; } < <(t_suite_init "$@")
  mkdir -p "${work}/bin" "${work}/home"
  # Nobody can set a folder's change time, so an aged fixture has its write time asked instead; FAKE_CHANGED=1 asks the real one.
  # shellcheck disable=SC2016 # the fake expands this when it runs
  printf '#!/usr/bin/env bash\n[ -n "${FAKE_CHANGED+x}" ] || set -- "${@/#-newerct/-newermt}"\nexec /usr/bin/find "$@"\n' > "${work}/bin/find"
  chmod +x "${work}/bin/find"
  reclaim_fixture_box "${repo}" "${work}/box"
  printf '%s\n%s\n' "${work}" "${repo}"
}

# reclaim_fixture_nerdctl <bin>: logs each call and answers containers, mounts and volumes; FAKE_NERDCTL_MORE answers the rest.
reclaim_fixture_nerdctl() {
  cat > "$1/nerdctl" <<'EOF'
#!/usr/bin/env bash
printf 'nerdctl %s\n' "$*" >> "${FAKE_CALLS}"
case "$*" in
  "ps -q") [ "${FAKE_PS_FAIL}" != 1 ] || exit 1; printf '%s' "${FAKE_CONTAINERS}" ;;
  "inspect --format "*) printf '%s|%s\n|/etc/hosts\n' "${FAKE_MOUNT_NAME}" "${FAKE_MOUNT_SOURCE}" ;;
  "volume ls -q") printf '%s\n' ${FAKE_VOLUMES} ;;
  "volume inspect --format {{.Mountpoint}} "*) printf '%s/%s' "${FAKE_VOLROOT}" "${*: -1}" ;;
  *) [ -z "${FAKE_NERDCTL_MORE}" ] || exec "${FAKE_NERDCTL_MORE}" "$@" ;;
esac
exit 0
EOF
  chmod +x "$1/nerdctl"
}

# reclaim_fixture_quiet [repo]: prints a fresh work dir on an idle host whose engine answers with the shared fake.
reclaim_fixture_quiet() {
  local work
  work="$(reclaim_fixture_init "$@" | sed -n 1p)"
  reclaim_fixture_nerdctl "${work}/bin"
  reclaim_fixture_idle "${work}/bin"
  printf '%s\n' "${work}"
}

# await_argument <pid> <word>: waits until the process shows that argument; a forked child shows the suite's own until its exec lands.
await_argument() {
  local _i
  for _i in $(seq 1 50); do grep -q -z -x -e "$2" "/proc/$1/cmdline" 2>/dev/null && break; sleep 0.1; done
}

# exists <path>: yes or no, for t_assert_eq.
exists() { if [ -e "$1" ]; then echo yes; else echo no; fi; }
