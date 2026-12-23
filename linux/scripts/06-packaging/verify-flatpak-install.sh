#!/usr/bin/env bash
# verify-flatpak-install.sh BUNDLE APP_ID START...: installs a finished Flatpak for this user, starts it and removes it. See docs/shared-script-libraries.md#app-packagingsh--the-two-flatpak-entry-points
set -euo pipefail
# shellcheck source=linux/scripts/lib/app-packaging.sh
source "$(dirname "${BASH_SOURCE[0]}")/../lib/app-packaging.sh"

if [[ $# -lt 3 ]]; then
  echo 'usage: verify-flatpak-install.sh BUNDLE APP_ID START...; START is one argument for the app, or --command=PROGRAM' >&2
  exit 2
fi
bundle="$(realpath -e -- "$1")"
app_id="$2"
shift 2

app_packaging_flatpak_install_user "${bundle}"
work="$(mktemp -d)"
trap 'flatpak uninstall --user -y --noninteractive "${app_id}" > /dev/null; rm -rf -- "${work}"' EXIT
# Flatpak keeps the caller's folder where it can, and a checkout's files there could stand in for missing ones.
cd "${work}"
for start in "$@"; do
  case "${start}" in
    --command=*) run=("${start}" "${app_id}") ;;
    *) run=("${app_id}" "${start}") ;;
  esac
  printf 'flatpak run %s\n' "${run[*]}"
  timeout 120 flatpak run --user "${run[@]}" || {
    printf 'FAIL: flatpak run %s ended with %d\n' "${run[*]}" "$?" >&2
    exit 1
  }
done
printf 'PASS: %s installs and starts\n' "${bundle##*/}"
