#!/usr/bin/env bash
# verify-package-licenses.sh PACKAGE MEMBER=TEXT...: one call for every format; docs/third-party-licenses.md#checking-delivered-package-licences
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${script_dir}/../01-core/platform.sh"
source "${script_dir}/appimage-verification.sh"
declare work
if [ "$#" -lt 2 ]; then
  printf 'Usage: %s PACKAGE MEMBER=TEXT_OR_FOLDER...\n' "$0" >&2
  exit 2
fi
package="$1"
shift
rules=()
for rule in "$@"; do rules+=(--require "$rule"); done
printf 'Checking the license texts of %s\n' "$package"
# The lane's own AppImage unpacks itself, once for all texts: that needs neither 7-Zip nor FUSE.
case "${package,,}" in
  *.appimage)
    appimage_init "$package" "$(uname -m)"
    appimage_unpack
    package="$work/squashfs-root" ;;
esac
python3 "${script_dir}/../verify_package_license.py" "$package" "${rules[@]}"
