#!/usr/bin/env bash
# replace-library.sh BUILT SHIPPED: put BUILT in SHIPPED's place if it has the same soname and every symbol SHIPPED exports.
set -euo pipefail
[ "$#" -eq 2 ] || { echo "usage: replace-library.sh BUILT SHIPPED" >&2; exit 2; }
built="$1" shipped="$2"
soname() { readelf -d "$1" | sed -n 's/.*(SONAME).*\[\(.*\)\]$/\1/p'; }
exports() { nm -D --defined-only "$1" | awk '{ print $3 }' | LC_ALL=C sort -u; }
[ "$(soname "${built}")" = "$(soname "${shipped}")" ] || { echo "ERROR: ${built} has another soname than ${shipped}" >&2; exit 1; }
shipped_exports="$(exports "${shipped}")"
[ -n "${shipped_exports}" ] || { echo "ERROR: ${shipped} exports nothing" >&2; exit 1; }
missing="$(LC_ALL=C comm -13 <(exports "${built}") - <<< "${shipped_exports}")"
[ -z "${missing}" ] || { printf 'ERROR: %s lacks symbols of the shipped library:\n%s\n' "${built}" "${missing}" >&2; exit 1; }
install -m 0644 "${built}" "${shipped}"
echo "rocdxg: replaced ${shipped}"
