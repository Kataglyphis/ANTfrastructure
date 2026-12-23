#!/usr/bin/env bash
# One call grades every package format; a stand-in AppImage copies the fixture tree, so no real AppImage runtime runs here.
set -u
# test-deps: linux/scripts/01-core/platform.sh linux/scripts/verify_package_license.py linux/scripts/06-packaging/appimage-verification.sh linux/scripts/06-packaging/verify-package-licenses.sh
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/texts/crates/one [1]" "$work/tmp"
printf 'Project license\n' > "$work/texts/LICENSE"
printf 'Crate one\n' > "$work/texts/crates/one [1]/LICENSE"
printf 'Crate two\n' > "$work/texts/crates/two.txt"
cat > "$work/app.AppImage" <<'IMAGE'
#!/usr/bin/env bash
set -euo pipefail
printf 'unpacked\n' >> "$TRACE"
[ "$*" = --appimage-extract ]
case "${EXTRACTION:-tree}" in
  tree) cp -a "$TREE" squashfs-root ;;
  link) ln -s "$TREE" squashfs-root ;;
  fail) exit 15 ;;
esac
IMAGE
chmod +x "$work/app.AppImage"
export TREE="$work/tree" TRACE="$work/trace" TMPDIR="$work/tmp"
packages=("$work/tree" "$work/app.tar.gz" "$work/app.AppImage")
if command -v dpkg-deb >/dev/null 2>&1; then packages+=("$work/app.deb"); fi

# pack [COMMAND...]: a fresh payload, changed by COMMAND inside it, in every format.
pack() {
  rm -rf "$TREE" "$work/deb"
  mkdir -p "$TREE/opt"
  cp -a "$work/texts" "$TREE/opt/app"
  [ "$#" -eq 0 ] || (cd "$TREE/opt/app" && "$@")
  tar -C "$TREE" -czf "$work/app.tar.gz" opt
  command -v dpkg-deb >/dev/null 2>&1 || return 0
  mkdir -p "$work/deb/DEBIAN"
  cp -a "$TREE/opt" "$work/deb/"
  printf 'Package: app\nVersion: 1.0\nArchitecture: all\nMaintainer: Test <test@example.invalid>\nDescription: test\n' > "$work/deb/DEBIAN/control"
  dpkg-deb --root-owner-group --build "$work/deb" "$work/app.deb" >/dev/null
}
check() { bash "${_T_SCRIPTS}/06-packaging/verify-package-licenses.sh" "$1" "*app/LICENSE=$work/texts/LICENSE" "opt/app/crates=$work/texts/crates"; }

t_case 'one call finds a single text and a whole folder of texts in every format'
pack
for package in "${packages[@]}"; do
  t_assert_ok check "$package"
  t_assert_contains "$(check "$package")" '3 declared license text(s)'
done

t_case 'an AppImage unpacks itself once for all texts and leaves nothing behind'
rm -f "$TRACE"
t_assert_ok check "$work/app.AppImage"
t_assert_eq 1 "$(t_count_lines "$TRACE")"
t_assert_eq 0 "$(find "$work/tmp" -mindepth 1 | wc -l | tr -d ' ')"

t_case 'a missing, changed or linked text fails in every format, also one deep in the folder'
for change in 'rm LICENSE' 'rm crates/two.txt' 'cp LICENSE crates/two.txt' "ln -sf $work/texts/LICENSE LICENSE"; do
  read -r -a command <<< "$change"
  pack "${command[@]}"
  for package in "${packages[@]}"; do t_assert_fails check "$package"; done
done

t_case 'a failed extraction keeps its status, and a linked extraction root fails'
pack
t_assert_eq 15 "$(EXTRACTION=fail t_rc check "$work/app.AppImage")"
t_assert_fails env EXTRACTION=link bash "${_T_SCRIPTS}/06-packaging/verify-package-licenses.sh" "$work/app.AppImage" "opt/app/LICENSE=$work/texts/LICENSE"

t_case 'a call without a text is refused before it runs the AppImage'
rm -f "$TRACE"
t_assert_eq 2 "$(t_rc bash "${_T_SCRIPTS}/06-packaging/verify-package-licenses.sh" "$work/app.AppImage")"
t_assert_fails test -e "$TRACE"
t_summary
