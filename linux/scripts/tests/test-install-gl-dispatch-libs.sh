#!/usr/bin/env bash
# install-gl-dispatch-libs.sh retries apt on a partial index and gives up with exit 1 after its attempts.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"

_WORK="$(mktemp -d)"
trap 'rm -rf "${_WORK}"' EXIT
SCRIPT="${TESTS_DIR}/../install-gl-dispatch-libs.sh"

# Stubs: sudo runs its command as it is; apt-get logs each call and fails as the environment says.
mkdir -p "${_WORK}/bin"
printf '#!/usr/bin/env bash\nexec "$@"\n' > "${_WORK}/bin/sudo"
cat > "${_WORK}/bin/apt-get" <<'APT'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${APT_LOG}"
if [ "$1" = update ]; then
  calls=$(grep -c '^update' "${APT_LOG}")
  if [ "${calls}" -le "${FAIL_UPDATE_CALLS:-0}" ]; then exit 100; fi
  exit 0
fi
if [ -n "${FAIL_INSTALL:-}" ]; then exit 100; fi
exit 0
APT
chmod +x "${_WORK}/bin/sudo" "${_WORK}/bin/apt-get"

# _run <apt-log> [VAR=value...]: runs the installer against the stubs, prints its exit code, output in <apt-log>.out.
_run() {
  local log="$1"
  shift
  : > "${log}"
  env PATH="${_WORK}/bin:${PATH}" APT_LOG="${log}" INSTALL_GL_RETRY_DELAY=0 "$@" \
    bash "${SCRIPT}" > "${log}.out" 2>&1
  printf '%s' "$?"
}

t_case "a partial apt index recovers on the second attempt"
rc="$(_run "${_WORK}/recover.log" FAIL_UPDATE_CALLS=1)"
t_assert_eq 0 "${rc}" "the installer exits 0"
t_assert_eq 2 "$(grep -c '^update' "${_WORK}/recover.log")" "apt-get update runs a second time"
t_assert_contains "$(cat "${_WORK}/recover.log")" "install -y -q --no-install-recommends libegl1 libgl1 libglx0 libopengl0" "all four libraries are requested"

t_case "a clean index installs in one attempt"
rc="$(_run "${_WORK}/clean.log")"
t_assert_eq 0 "${rc}" "the installer exits 0"
t_assert_eq 1 "$(grep -c '^update' "${_WORK}/clean.log")" "apt-get update runs once"

t_case "a failing install is retried, then the installer gives up with exit 1"
rc="$(_run "${_WORK}/install.log" FAIL_INSTALL=1)"
t_assert_eq 1 "${rc}" "the installer exits 1 when every attempt fails"
t_assert_eq 3 "$(grep -c '^install' "${_WORK}/install.log")" "three install attempts, not more"
t_assert_contains "$(cat "${_WORK}/install.log.out")" "could not install" "the failure names the packages"

t_case "an index that never recovers stops after three update attempts"
rc="$(_run "${_WORK}/never.log" FAIL_UPDATE_CALLS=99)"
t_assert_eq 1 "${rc}" "the installer exits 1"
t_assert_eq 3 "$(grep -c '^update' "${_WORK}/never.log")" "three update attempts, not more"

t_summary
