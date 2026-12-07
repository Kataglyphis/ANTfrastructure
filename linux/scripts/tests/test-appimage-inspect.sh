#!/usr/bin/env bash
# 06-packaging/appimage-inspect.sh on crafted AppImages; see docs/consumer-image-contract.md#appimage-inspection-without-running-it
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
LIB="${TESTS_DIR}/../06-packaging/appimage-inspect.sh"
# shellcheck source=../06-packaging/appimage-inspect.sh
source "${LIB}"

t_skip_unless "squashfs-tools (mksquashfs and unsquashfs)" command -v mksquashfs unsquashfs

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
_runtime="${_work}/runtime"
cp -L "$(type -P true)" "${_runtime}"

# <name> <setup command...>: a runtime ELF with a SquashFS of the tree the setup built appended.
_craft() {
  local name="$1"
  shift
  rm -rf "${_work}/tree"
  mkdir -p "${_work}/tree/usr/bin"
  printf 'payload\n' > "${_work}/tree/usr/bin/app"
  (cd "${_work}/tree" && "$@")
  mksquashfs "${_work}/tree" "${_work}/${name}.sqfs" -quiet -noappend -all-root -no-progress >/dev/null
  cat "${_runtime}" "${_work}/${name}.sqfs" > "${_work}/${name}.AppImage"
  chmod 0644 "${_work}/${name}.AppImage"
}

t_case "the payload offset is the runtime's size, read from the ELF header without running it"
_craft good ln -s bin/app usr/ok
t_assert_eq "$(stat -c %s "${_runtime}")" "$(appimage_payload_offset "${_work}/good.AppImage")"

t_case "a file that is no ELF, or has no SquashFS behind its header, is refused"
printf 'not an elf' > "${_work}/plain"
t_assert_fails appimage_payload_offset "${_work}/plain"
t_assert_fails appimage_payload_offset "${_runtime}"

t_case "list prints the payload, with a relative in-tree link as a link"
_out="$(appimage_list "${_work}/good.AppImage")"
t_assert_contains "${_out}" "squashfs-root/usr/bin/app"
t_assert_contains "${_out}" "squashfs-root/usr/ok -> bin/app"

t_case "extract writes a clean payload into a new directory"
t_assert_ok appimage_extract "${_work}/good.AppImage" "${_work}/out-good"
t_assert_eq "payload" "$(cat "${_work}/out-good/usr/bin/app")"
t_assert_eq "bin/app" "$(readlink "${_work}/out-good/usr/ok")"

t_case "extract refuses a directory that already exists"
t_assert_fails appimage_extract "${_work}/good.AppImage" "${_work}/out-good"

t_case "an absolute symlink is refused and nothing is extracted"
_craft abs ln -s /etc/passwd abs
t_assert_fails appimage_extract "${_work}/abs.AppImage" "${_work}/out-abs"
t_assert_fails test -e "${_work}/out-abs"

t_case "a relative symlink that climbs out of the payload is refused"
_craft esc ln -s ../../etc/passwd usr/esc
t_assert_fails appimage_extract "${_work}/esc.AppImage" "${_work}/out-esc"
t_assert_contains "$(appimage_list "${_work}/esc.AppImage" | appimage_listing_problems)" "escaping the payload: usr/esc -> ../../etc/passwd"

t_case "a link whose name or target holds ' -> ' is ambiguous and refused"
_craft weird ln -s 'a -> b' weird
t_assert_contains "$(appimage_list "${_work}/weird.AppImage" | appimage_listing_problems)" "ambiguous symlink entry"

t_case "a dot-dot path, an unparseable line and a device node are refused by the listing check"
_listing="$(printf '%s\n' \
  'drwxr-xr-x 0/0 3 2026-12-07 14:35 squashfs-root' \
  '-rw-r--r-- 0/0 3 2026-12-07 14:35 squashfs-root/a/../../b' \
  'crw-r--r-- 0/0 1,  3 2026-12-07 14:35 squashfs-root/null' \
  'garbage')"
_problems="$(printf '%s\n' "${_listing}" | appimage_listing_problems)"
t_assert_contains "${_problems}" "path with a dot component: a/../../b"
t_assert_contains "${_problems}" "unparseable or device entry: crw"
t_assert_contains "${_problems}" "unparseable or device entry: garbage"
t_assert_fails appimage_listing_problems <<< "${_listing}"

t_case "a file past the size cap stops the extraction with status 153"
_craft big dd if=/dev/zero of=usr/big bs=1M count=3 status=none
t_assert_rc 153 appimage_extract "${_work}/big.AppImage" "${_work}/out-big" 1

t_summary
