#!/usr/bin/env bash
# verify-flatpak-install.sh with a stand-in flatpak that records its calls; no real Flatpak is installed here.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
CHECK="${_T_SCRIPTS}/06-packaging/verify-flatpak-install.sh"
work="$(realpath -e "$(mktemp -d)")"
trap 'rm -rf -- "${work}"' EXIT
mkdir "${work}/bin" "${work}/tmp" "${work}/checkout"
printf 'bundle\n' > "${work}/app.flatpak"
printf 'data\n' > "${work}/checkout/data"

cat > "${work}/bin/dbus-daemon" <<'STUB'
#!/usr/bin/env bash
sleep 30 > /dev/null 2>&1 &
printf 'unix:path=/stub/bus\n%s\n' "$!"
STUB
cat > "${work}/bin/flatpak" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${CALLS}"
case "$1" in
  install) exit "${INSTALL_RC:-0}" ;;
  uninstall) exit "${UNINSTALL_RC:-0}" ;;
  run) ls >> "${FOLDER}"; [[ "$*" != *"${BROKEN:-nothing broken}"* ]] || exit 7 ;;
esac
STUB
chmod +x "${work}/bin/dbus-daemon" "${work}/bin/flatpak"
export CALLS="${work}/calls" FOLDER="${work}/folder"

# _check ARG...: the check, started in a checkout; the recorded calls and folder listings are this run's own.
_check() {
  rm -f "${CALLS}" "${FOLDER}"
  (cd "${work}/checkout" && PATH="${work}/bin:${PATH}" TMPDIR="${work}/tmp" bash "${CHECK}" "$@" 2>&1)
}
installed="install --user -y --noninteractive ${work}/app.flatpak"
removed='uninstall --user -y --noninteractive org.example.app'

t_case 'the app is installed, started once per START and removed again'
out="$(_check ../app.flatpak org.example.app --version --command=demo)"
t_assert_eq 0 "$?"
t_assert_eq "${installed}
run --user org.example.app --version
run --user --command=demo org.example.app
${removed}" "$(cat "${CALLS}")"
t_assert_contains "${out}" 'PASS: app.flatpak installs and starts'

t_case 'every start runs in an empty folder, which is gone afterwards'
t_assert_eq '' "$(cat "${FOLDER}")"
t_assert_eq '' "$(ls "${work}/tmp")"

t_case 'a start that fails ends the check with its status named, and the app is still removed'
out="$(BROKEN=--resources _check ../app.flatpak org.example.app --version --resources --later)"
t_assert_eq 1 "$?"
t_assert_contains "${out}" 'FAIL: flatpak run org.example.app --resources ended with 7'
t_assert_eq "${installed}
run --user org.example.app --version
run --user org.example.app --resources
${removed}" "$(cat "${CALLS}")"

t_case 'a refused installation fails the check, and an app the user already had is not removed'
INSTALL_RC=3 _check ../app.flatpak org.example.app --version > /dev/null
t_assert_eq 3 "$?"
t_assert_eq "${installed}" "$(cat "${CALLS}")"

t_case 'an app that cannot be removed again fails the check'
UNINSTALL_RC=5 _check ../app.flatpak org.example.app --version > /dev/null
t_assert_eq 5 "$?"

t_case 'a call without a START or without the bundle is refused before anything is installed'
t_assert_rc 2 _check ../app.flatpak org.example.app
t_assert_fails _check ../missing.flatpak org.example.app --version
t_assert_fails test -e "${CALLS}"
t_summary
