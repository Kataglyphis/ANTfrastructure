#!/usr/bin/env bash
# Fakes stand in for nerdctl, df, pgrep, curl and prune-safe.sh, so the host stores and ghcr are never touched; it pins the keep rules.
set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/reclaim-fixture.sh"
{ read -r work; read -r repo; } < <(reclaim_fixture_init "$@")
reclaim_fixture_nerdctl "${work}/bin"
calls="${work}/calls"

cat > "${work}/box/host-config/prune-safe.sh" <<'EOF'
#!/usr/bin/env bash
printf 'prune-safe keep=%s dup=%s dry=%s\n' "${PRUNE_KEEP_GB:-}" "${PRUNE_DUP_CACHEMOUNTS:-}" "${DRY_RUN:-}" >> "${FAKE_CALLS}"
if [ -n "${FAKE_FREE_AFTER_PRUNE}" ]; then printf '%s' "${FAKE_FREE_AFTER_PRUNE}" > "${FAKE_FREE_FILE}"; fi
EOF
cat > "${work}/bin/df" <<'EOF'
#!/usr/bin/env bash
printf 'Avail\n%sG\n' "$(cat "${FAKE_FREE_FILE}")"
EOF
cat > "${work}/bin/pgrep" <<'EOF'
#!/usr/bin/env bash
[ -z "${FAKE_PGREP_RC}" ] || exit "${FAKE_PGREP_RC}"
[ -n "${FAKE_BUSY_PID}" ] || exit 1
printf '%s\n' "${FAKE_BUSY_PID}"
EOF
cat > "${work}/bin/curl" <<'EOF'
#!/usr/bin/env bash
[ "${FAKE_REGISTRY_DOWN}" != 1 ] || exit 7
case "$*" in
  *ghcr.io/token*) printf '{"token":"t"}' ;;
  *"/manifests/"*) url="${*: -1}"; case " ${FAKE_PUBLISHED} " in *" ${url##*/} "*) printf 'HTTP/2 200\r\n' ;; *) printf 'HTTP/2 404\r\ncontent-length: 70\r\n'; exit 22 ;; esac ;;
esac
EOF
# The build-space step's own calls; the shared fake answers containers, mounts and volumes.
cat > "${work}/bin/nerdctl-more" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "images -q --filter dangling=true") printf 'aaa\n' ;;
  "volume ls -q --filter dangling=true") [ -z "${FAKE_NO_DANGLING}" ] || { echo 'level=fatal msg="invalid filter"' >&2; exit 1; }; printf 'anon1\nox-target\nlane-var-cache-sccache\nllm_open-webui-data\nbb-build\nbb-sccache\nox-cargo-home\nbb-cargo\nrepo-uv-cache\nforgejo-bb-data\n' ;;
  "volume inspect "*) case "${*: -1}" in llm_*) printf '{"com.docker.compose.project":"llm"}' ;; *) printf 'null' ;; esac ;;
  "images --format"*) printf 'ghcr.io/o/p:latest\tsha256:pub\nghcr.io/o/p:base\tsha256:local\ndocker.io/x:1\tsha256:pub\nghcr.io/o/p:<none>\tsha256:pub\n' ;;
esac
EOF
chmod +x "${work}/box/host-config/prune-safe.sh" "${work}/bin/"*

vols="${work}/vols"

# Fresh fixture: one old and one new handoff and cache export, build volumes with old, fresh and deep-fresh trees, the disk at <free> GB.
fixture() {
  rm -rf "${work}/cache" "${work}/ctx" "${vols}" "${calls}"
  mkdir -p "${work}/ctx/old" "${work}/ctx/new" "${work}/cache/old-slug" "${work}/cache/new-slug"
  touch "${work}/cache/old-slug/blob" "${work}/cache/new-slug/blob"
  touch -d '2 days ago' "${work}/ctx/old"
  touch -d '20 days ago' "${work}/cache/old-slug/blob" "${work}/cache/old-slug"
  mkdir -p "${vols}/bb-build/old-tree/sub" "${vols}/bb-build/new-tree" "${vols}/bb-build/deep-tree/a/b" \
    "${vols}/ox-target/old-tree" "${vols}/held-build/old-tree"
  touch "${vols}/bb-build/old-tree/sub/obj" "${vols}/bb-build/new-tree/obj" "${vols}/bb-build/deep-tree/a/b/fresh" \
    "${vols}/ox-target/old-tree/obj" "${vols}/held-build/old-tree/obj"
  touch -d '5 days ago' "${vols}/bb-build/old-tree/sub/obj" "${vols}/bb-build/old-tree/sub" "${vols}/bb-build/old-tree" \
    "${vols}/bb-build/deep-tree/a/b" "${vols}/bb-build/deep-tree/a" "${vols}/bb-build/deep-tree" \
    "${vols}/ox-target/old-tree/obj" "${vols}/ox-target/old-tree" "${vols}/held-build/old-tree/obj" "${vols}/held-build/old-tree"
  : > "${calls}"
  printf '%s' "$1" > "${work}/free"
}

reclaim() {
  ${RECLAIM_VIA:-} env PATH="${work}/bin:${PATH}" FAKE_CALLS="${calls}" FAKE_FREE_FILE="${work}/free" XDG_RUNTIME_DIR="${work}" \
    CROSS_CHAIN_PIDFILE="${work}/chain.pid" BUILDKIT_CACHE_DIR="${work}/cache" FAKE_VOLROOT="${vols}" CROSS_CONTEXT_ROOT="${work}/ctx" \
    RUNTIME_CONTEXT_ROOT="${work}/none" FAKE_MOUNT_NAME= FAKE_MOUNT_SOURCE=/srv/data FAKE_VOLUMES="bb-build ox-target held-build" \
    FAKE_NERDCTL_MORE="${work}/bin/nerdctl-more" \
    "$@" bash "${work}/box/host-config/reclaim-build-space.sh" ${RECLAIM_ARGS:-}
}

# run_reclaim <free GB> <env...>: a fresh fixture, then sets out and rc.
run_reclaim() {
  fixture "$1"
  shift
  rc=0
  out="$(reclaim "$@")" || rc=$?
}

t_case "a running build skips everything"
printf '#!/usr/bin/env bash\nsleep 20\n' > "${work}/build-cross-chain.sh"
bash "${work}/build-cross-chain.sh" &
chain_fixture=$!
for _i in $(seq 1 50); do grep -q -e 'build-cross-chain' "/proc/${chain_fixture}/cmdline" 2>/dev/null && break; sleep 0.1; done
run_reclaim 10 FAKE_BUSY_PID="${chain_fixture}"
t_assert_eq 0 "${rc}" "a skip is not a failure"
t_assert_contains "${out}" "SKIPPED: a build or container is running"
t_assert_eq 0 "$(grep -c -v -e '^nerdctl ps -q$' "${calls}" || true)" "no store was touched"
t_assert_eq yes "$(exists "${work}/ctx/old")" "the old handoff stays"
t_assert_eq yes "$(exists "${vols}/bb-build/old-tree")" "the old build tree stays"
t_stop_children "${chain_fixture}"

t_case "a running container skips the floor-driven steps"
run_reclaim 10 FAKE_CONTAINERS=c1
t_assert_eq 0 "${rc}" "a skip is not a failure"
t_assert_contains "${out}" "SKIPPED the floor-driven steps: a container is running"
t_assert_contains "${out}" "container c1"
t_assert_eq yes "$(exists "${work}/cache/old-slug")" "the old export stays"
t_assert_eq yes "$(exists "${work}/ctx/old")" "the old handoff stays"
t_assert_no_grep "${calls}" -e '^nerdctl (rmi|volume rm|image prune|images)'
t_assert_no_grep "${calls}" '^prune-safe'

t_case "an unrelated running container does not block the build-tree step"
run_reclaim 500 FAKE_CONTAINERS=c1
t_assert_eq no "$(exists "${vols}/bb-build/old-tree")" "the old tree goes"
t_assert_eq no "$(exists "${vols}/held-build/old-tree")" "so does the other idle volume's"

t_case "a check that cannot answer counts as busy"
run_reclaim 10 FAKE_PGREP_RC=2
t_assert_contains "${out}" "processes: pgrep failed (2)"
run_reclaim 10 FAKE_PS_FAIL=1
t_assert_contains "${out}" "containers: nerdctl ps failed"
t_assert_eq yes "$(exists "${work}/ctx/old")" "nothing was touched"

t_case "the caller's own chain is not a build in its way"
mkdir -p "${work}/caller"
printf '#!/usr/bin/env bash\nexport FAKE_BUSY_PID=$$\n"$@"\n' > "${work}/caller/build-cross-chain.sh"
RECLAIM_VIA="bash ${work}/caller/build-cross-chain.sh" run_reclaim 500
t_assert_contains "${out}" "floor met; stopping before handoffs"

t_case "a met floor touches nothing but stale build trees"
run_reclaim 500
t_assert_eq 0 "${rc}" "exit status"
t_assert_contains "${out}" "step stale_build_trees (age-based: runs at any free space)"
t_assert_contains "${out}" "floor met; stopping before handoffs"
t_assert_eq no "$(exists "${vols}/bb-build/old-tree")" "a stale build tree goes at any free space"
t_assert_eq 0 "$(grep -c -v -E '^nerdctl (ps -q|volume ls -q|volume inspect --format \{\{\.Mountpoint\}\} .*)$' "${calls}" || true)" \
  "no floor-driven step ran"
t_assert_eq yes "$(exists "${work}/ctx/old")" "the old handoff stays"

t_case "a stale build tree goes; a fresh one, a deep fresh file and other volumes keep theirs"
run_reclaim 500
t_assert_eq no "$(exists "${vols}/bb-build/old-tree")" "the old tree goes"
t_assert_contains "${out}" "removing stale build tree ("
t_assert_contains "${out}" "unwritten for 3+ days): bb-build:old-tree"
t_assert_eq yes "$(exists "${vols}/bb-build/new-tree")" "a fresh tree stays"
t_assert_eq yes "$(exists "${vols}/bb-build/deep-tree/a/b/fresh")" "one fresh file deep inside keeps the tree"
t_assert_eq yes "$(exists "${vols}/ox-target/old-tree")" "a volume not named *-build is not a build volume"
t_assert_eq no "$(exists "${vols}/held-build/old-tree")" "an idle *-build volume is one"

t_case "--build-tree-age-days moves the limit"
RECLAIM_ARGS=--build-tree-age-days=10 run_reclaim 500
t_assert_eq yes "$(exists "${vols}/bb-build/old-tree")" "five days is fresh under a ten-day limit"

t_case "--build-volume names the volumes, replacing the *-build match"
RECLAIM_ARGS="--build-volume=ox-target --build-volume=held-build" run_reclaim 500
t_assert_eq no "$(exists "${vols}/ox-target/old-tree")" "a named volume is reclaimed"
t_assert_eq yes "$(exists "${vols}/bb-build/old-tree")" "an unnamed one is left"
t_assert_no_grep "${calls}" '^nerdctl volume ls -q$'

t_case "a volume a running container mounts keeps its trees"
run_reclaim 500 FAKE_CONTAINERS=c9 FAKE_MOUNT_NAME=held-build
t_assert_contains "${out}" "keeping volume held-build: a running container mounts it"
t_assert_eq yes "$(exists "${vols}/held-build/old-tree")" "the mounted volume's old tree stays"
t_assert_eq no "$(exists "${vols}/bb-build/old-tree")" "an unmounted volume is still reclaimed"
run_reclaim 500 FAKE_CONTAINERS=c9 FAKE_MOUNT_SOURCE="${vols}/held-build/old-tree"
t_assert_eq yes "$(exists "${vols}/held-build/old-tree")" "a bind mount of a path inside the volume holds it too"

t_case "mounts that cannot be read keep every build tree"
run_reclaim 500 FAKE_PS_FAIL=1
t_assert_eq 0 "${rc}" "exit status"
t_assert_contains "${out}" "keeping every build tree"
t_assert_eq yes "$(exists "${vols}/bb-build/old-tree")" "the old tree stays"
t_assert_eq yes "$(exists "${work}/ctx/old")" "the floor-driven steps stay skipped"

t_case "a nerdctl that refuses to list unused volumes is named, and the later steps still run"
run_reclaim 10 FAKE_NO_DANGLING=1
t_assert_contains "${out}" 'SKIPPED the volumes, nerdctl does not list the unused ones: level=fatal msg="invalid filter"'
t_assert_grep "${calls}" '^prune-safe keep=120 dup=0 dry=$'

t_case "below the floor every step runs and only the allowed items go"
run_reclaim 10 FAKE_PUBLISHED=sha256:pub
t_assert_eq no "$(exists "${work}/ctx/old")" "an old handoff goes"
t_assert_eq yes "$(exists "${work}/ctx/new")" "a fresh handoff stays"
t_assert_grep "${calls}" '^nerdctl image prune -f$'
t_assert_grep "${calls}" '^nerdctl volume rm anon1$'
t_assert_grep "${calls}" '^nerdctl volume rm ox-target$'
t_assert_no_grep "${calls}" 'volume rm lane-var-cache-sccache'
t_assert_no_grep "${calls}" 'volume rm llm_open-webui-data'
t_assert_no_grep "${calls}" 'volume rm forgejo-bb-data'
for kept in bb-build bb-sccache ox-cargo-home bb-cargo repo-uv-cache; do
  t_assert_no_grep "${calls}" "volume rm ${kept}\$"
done
t_assert_grep "${calls}" '^prune-safe keep=120 dup=0 dry=$'
t_assert_grep "${calls}" '^nerdctl rmi ghcr.io/o/p:latest$'
t_assert_no_grep "${calls}" 'rmi ghcr.io/o/p:base'
t_assert_contains "${out}" "keeping ghcr.io/o/p:base: ghcr.io does not serve sha256:local"
t_assert_no_grep "${calls}" 'rmi docker.io'
t_assert_no_grep "${calls}" 'rmi .*<none>'
t_assert_eq no "$(exists "${work}/cache/old-slug")" "an unwritten export goes"
t_assert_eq yes "$(exists "${work}/cache/new-slug")" "a fresh export stays"
t_assert_eq 3 "${rc}" "still below the floor fails loudly"
t_assert_contains "${out}" "STILL BELOW the 300G floor"

t_case "the steps stop once the floor is met"
fixture 10
rc=0; reclaim FAKE_FREE_AFTER_PRUNE=400 FAKE_PUBLISHED=sha256:pub > /dev/null || rc=$?
t_assert_eq 0 "${rc}" "exit status"
t_assert_no_grep "${calls}" '^nerdctl rmi'
t_assert_eq yes "$(exists "${work}/cache/old-slug")" "exports are the last step and stay"

t_case "an unreachable registry keeps every image"
fixture 10
reclaim FAKE_PUBLISHED=sha256:pub FAKE_REGISTRY_DOWN=1 > /dev/null || true
t_assert_no_grep "${calls}" '^nerdctl rmi'

t_case "--dry-run removes nothing and does not fail"
RECLAIM_ARGS=--dry-run run_reclaim 10 FAKE_PUBLISHED=sha256:pub
t_assert_eq 0 "${rc}" "exit status"
t_assert_eq yes "$(exists "${work}/ctx/old")" "the old handoff stays"
t_assert_eq yes "$(exists "${work}/cache/old-slug")" "the old export stays"
t_assert_no_grep "${calls}" -e '^nerdctl (rmi|volume rm|image prune)'
t_assert_grep "${calls}" '^prune-safe keep= dup= dry=1$'
t_assert_contains "${out}" "would run: nerdctl rmi ghcr.io/o/p:latest"
t_assert_eq yes "$(exists "${vols}/bb-build/old-tree")" "the old build tree stays"
t_assert_contains "${out}" "would remove stale build tree ("

t_case "--always runs every step with room to spare"
fixture 500
RECLAIM_ARGS=--always reclaim FAKE_PUBLISHED=sha256:pub > /dev/null
t_assert_grep "${calls}" '^nerdctl rmi ghcr.io/o/p:latest$'

t_case "a bad argument is refused before anything runs"
fixture 10
rc=0; RECLAIM_ARGS=--min-free-gb=abc reclaim > /dev/null 2>&1 || rc=$?
t_assert_eq 2 "${rc}" "exit status"
t_assert_eq 0 "$(wc -l < "${calls}")" "nothing ran"
for bad in --build-tree-age-days=0 --build-volume=; do
  rc=0; RECLAIM_ARGS="${bad}" reclaim > /dev/null 2>&1 || rc=$?
  t_assert_eq 2 "${rc}" "${bad} is refused"
done
t_assert_eq yes "$(exists "${vols}/bb-build/old-tree")" "no build tree went"

t_case "the installed unit runs every step from this checkout's script"
unit="$(bash -c 'source "$1/linux/host-config/prefix-common.sh"; render_host_config "$1/linux/host-config/reclaim-build-space.service" /dev/stdout' _ "${repo}")"
t_assert_contains "${unit}" "ExecStart=/usr/bin/env bash ${repo}/linux/host-config/reclaim-build-space.sh --min-free-gb=300 --work-clones --windows"
t_assert_eq 0 "$(printf '%s\n' "${unit}" | grep -c '@' || true)" "no placeholder is left"

t_summary
