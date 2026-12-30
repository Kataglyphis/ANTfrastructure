#!/usr/bin/env bash
# Pins disk-hogs.sh's size order, the kind of a path and an unreadable folder; not the real disk or a running chain.
set -euo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
{ read -r repo; read -r work; } < <(t_suite_init "$@")
script="${repo}/linux/host-config/disk-hogs.sh"

t_case "the bigger folder is listed first"
mkdir -p "${work}/big" "${work}/small"
head -c 3000000 /dev/zero > "${work}/big/f"
head -c 1000000 /dev/zero > "${work}/small/f"
out="$(bash "${script}" --root="${work}" --depth=1 --top=10)"
big_line="$(printf '%s\n' "${out}" | grep -n -F "${work}/big" | cut -d: -f1)"
small_line="$(printf '%s\n' "${out}" | grep -n -F "${work}/small" | cut -d: -f1)"
t_assert_eq 1 "$([ "${big_line}" -lt "${small_line}" ] && echo 1 || echo 0)" "big is listed before small"

t_case "--top limits the listing"
t_assert_eq 1 "$(bash "${script}" --root="${work}" --depth=1 --top=1 | grep -c '\[')" "one entry"

t_case "a path is sorted into its kind by name"
kind_of() { HOME=/h/u bash "${script}" --classify="$1" | cut -f1; }
t_assert_eq chain "$(kind_of /h/u/.local/share/buildkit)" "the buildkit store belongs to a chain"
t_assert_eq cache "$(kind_of /h/u/.cache/uv)" "the uv cache is a cache"
t_assert_eq archive "$(kind_of /h/u/work/ai-fleet/archive-wp)" "an archive folder is the owner's call"
t_assert_eq build "$(kind_of /h/u/.cache/kataglyphis/oxidant-target)" "a target folder is build output"
t_assert_eq chain "$(kind_of /h/u/.cache/opencode/cross-stage-contexts)" "stage contexts belong to a running chain"
t_assert_eq cache "$(kind_of /h/u/.cache/uv/archive-v0)" "uv archive cache is still a cache"
t_assert_eq chain "$(kind_of /h/u/.cache/kata-buildcache/ghcr.io_x_cross-sdk-riscv64)" "chain cache exports belong to a chain"
t_assert_eq mixed "$(kind_of /h/u/.cache/opencode)" "opencode holds chain contexts, so it is mixed"
t_assert_eq project "$(kind_of /h/u/.cache/kataglyphis)" "the kataglyphis folder is project data"

t_case "an image store on a disk of its own is listed, with its free room"
mkdir -p "${work}/host/.local/share/containerd" "${work}/bin"
# stat and df stand in for a second disk; du is not under test here.
cat > "${work}/bin/stat" <<'STUB'
#!/usr/bin/env bash
case "$*" in *containerd) echo 2 ;; *) echo "${FAKE_HOME_DISK}" ;; esac
STUB
cat > "${work}/bin/df" <<'STUB'
#!/usr/bin/env bash
case "$*" in *containerd) disk=/store ;; *) disk=/ ;; esac
printf 'Mounted Avail Use%%\n%s 5G 90%%\n' "${disk}"
STUB
printf '#!/usr/bin/env bash\nexit 0\n' > "${work}/bin/du"
chmod +x "${work}/bin/stat" "${work}/bin/df" "${work}/bin/du"
store_run() { HOME="${work}/host" PATH="${work}/bin:${PATH}" FAKE_HOME_DISK="$1" bash "${script}"; }
out="$(store_run 1)"
t_assert_contains "${out}" "/usr ${work}/host/.local/share/containerd, depth"
t_assert_contains "${out}" "Free space on /store: 5G free, 90% used"
t_assert_eq 2 "$(printf '%s\n' "${out}" | grep -c 'Free space on')" "each disk once"
t_assert_contains "$(store_run 2)" "Roots: ${work}/host /var /opt /usr, depth" "a store on the home disk is part of the home"

t_case "an unreadable folder does not stop the listing"
mkdir -p "${work}/locked/inner" "${work}/open"
head -c 1000000 /dev/zero > "${work}/open/f"
chmod 000 "${work}/locked"
rc=0
out="$(bash "${script}" --root="${work}" --depth=2)" || rc=$?
chmod 755 "${work}/locked"
t_assert_eq 0 "${rc}" "exit status"
t_assert_eq 1 "$(printf '%s\n' "${out}" | grep -c -F "${work}/open")" "the readable folder is listed"

t_summary
