#!/usr/bin/env bash
# Stubbed android CLI proves retries, scratch HOME, empty stdin and the license record; no downloads, apt, real SDK or delay runs here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_source_functions "${TESTS_DIR}/../02-toolchain/android-sdk.sh" sdkmanager_install verify_sdk_license || exit 1
D="$(mktemp -d)"
trap 'rm -rf "${D}"' EXIT
export ANDROID_HOME="${D}/sdk with spaces" SDK_CALLS="${D}/calls" SDK_SLEEPS="${D}/sleeps"
cat > "${D}/android" <<'STUB'
#!/usr/bin/env bash
count=0
[ ! -f "${SDK_CALLS}" ] || count="$(wc -l < "${SDK_CALLS}")"
printf '<%s>' "$@" >> "${SDK_CALLS}"
printf ' home=%s stdin=%s\n' "${HOME}" "$(readlink /proc/self/fd/0)" >> "${SDK_CALLS}"
if [ "$((count + 1))" -lt "${SUCCEED_ON:-1}" ]; then
  printf 'Done.\n'
  exit 7
fi
printf 'Installed\n'
exit 0
STUB
chmod +x "${D}/android"
export android_cli="${D}/android"
sleep() { printf '%s\n' "$1" >> "${SDK_SLEEPS}"; }
_reset() { : > "${SDK_CALLS}"; : > "${SDK_SLEEPS}"; }
_reset
t_case "installation trusts status rather than a Done message"
t_assert_eq 1 "$(SUCCEED_ON=99 t_rc sdkmanager_install 'platforms;android-35' 'a package with spaces')"
t_assert_eq 4 "$(wc -l < "${SDK_CALLS}")"
t_assert_eq $'5\n5\n5' "$(cat "${SDK_SLEEPS}")"
t_assert_contains "$(head -1 "${SDK_CALLS}")" "<--no-metrics><--sdk=${ANDROID_HOME}><sdk><install><platforms;android-35><a package with spaces>"
_reset
t_case "transient install failures stop at the first successful exit"
t_assert_eq 0 "$(SUCCEED_ON=3 t_rc sdkmanager_install 'package%name')"
t_assert_eq 3 "$(wc -l < "${SDK_CALLS}")"
t_assert_eq $'5\n5' "$(cat "${SDK_SLEEPS}")"
_reset
t_case "each install runs with empty stdin and a scratch HOME that is removed afterwards"
t_assert_eq 0 "$(t_rc sdkmanager_install 'platform-tools')"
t_assert_contains "$(cat "${SDK_CALLS}")" "stdin=/dev/null"
home_seen="$(sed -n 's/.* home=\([^ ]*\) stdin=.*/\1/p' "${SDK_CALLS}")"
t_assert_ok test "${home_seen}" != "${HOME}"
t_assert_ok test ! -e "${home_seen}"
_reset
t_case "the license record must exist and be non-empty"
mkdir -p "${ANDROID_HOME}/licenses"
: > "${ANDROID_HOME}/licenses/android-sdk-license"
t_assert_eq 1 "$(t_rc verify_sdk_license)"
printf '%s\n' 24333f8a63b6825ea9c5514f83c2829b004d1fee > "${ANDROID_HOME}/licenses/android-sdk-license"
t_assert_eq 0 "$(t_rc verify_sdk_license)"
rm -f "${ANDROID_HOME}/licenses/android-sdk-license"
t_assert_eq 1 "$(t_rc verify_sdk_license)"
t_assert_contains "$(verify_sdk_license 2>&1 || true)" "android-sdk-license missing after the install"
t_summary
