#!/usr/bin/env bash
# Static check of the riscv64 Flutter SDK and engine store: it proves the layout and the ELF machine, and runs no riscv64 binary (CON70).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=riscv64-engine-lib.sh
. "${HERE}/riscv64-engine-lib.sh"

COMMIT=""
SDK="/opt/flutter"
STORAGE="/opt/flutter-engine"
LOCK="${HERE}/riscv64-engine.lock"
PASSED=0
FAILED=0

check() {
  local label="$1"
  shift
  if "$@"; then
    echo "PASS ${label}"
    PASSED=$((PASSED + 1))
  else
    echo "FAIL ${label}"
    FAILED=$((FAILED + 1))
  fi
}

sdk_pinned() {
  [ "$(git -C "${SDK}" rev-parse HEAD 2>/dev/null)" = "${COMMIT}" ] || return 1
  return 0
}

flutter_bin() {
  [ -x "${SDK}/bin/flutter" ] || return 1
  return 0
}

sdk_has_version() {
  local version=""
  version="$(re_lock_value "${LOCK}" version)"
  [ -n "${version}" ] || return 1
  [ "$(git -C "${SDK}" tag --points-at HEAD 2>/dev/null)" = "${version}" ] || return 1
  return 0
}

# gclient's x86-64 tools sit in the same checkout; the image's arch gate refuses them two hours later.
sdk_has_no_program() {
  local found=""
  found="$(re_elf_files "${SDK}")" || return 1
  if [ -n "${found}" ]; then
    printf '%s\n' "${found}"
    return 1
  fi
}

# <path on Google's host> <path in the store>: that file is in the store with the lock's bytes.
hosted_ok() {
  local sha=""
  sha="$(re_locked_sha "${LOCK}" "$1")"
  [ -n "${sha}" ] || return 1
  [ "$(sha256sum < "${STORAGE}/$2" | cut -d' ' -f1)" = "${sha}" ] || return 1
  return 0
}

zip_ok() {
  if [ ! -f "$1" ]; then
    return 1
  fi
  python3 -I -c 'import sys, zipfile; sys.exit(0 if zipfile.ZipFile(sys.argv[1]).testzip() is None else 1)' "$1"
}

# A Dart SDK for riscv64 carries a riscv64 ELF (e_machine 243) for bin/dart.
dart_is_riscv64() {
  if [ ! -f "$1" ]; then
    return 1
  fi
  python3 -I -c '
import sys, zipfile
names = [n for n in zipfile.ZipFile(sys.argv[1]).namelist() if n == "bin/dart" or n.endswith("/bin/dart")]
if len(names) != 1:
    sys.exit(1)
head = zipfile.ZipFile(sys.argv[1]).read(names[0])[:20]
ok = head[:4] == b"\x7fELF" and head[4] == 2 and head[5] == 1 and int.from_bytes(head[18:20], "little") == 243
sys.exit(0 if ok else 1)
' "$1"
}

main() {
  re_parse_options --commit:COMMIT --sdk:SDK --storage:STORAGE --lock:LOCK -- "$@"
  re_valid_commit "${COMMIT}" || re_die "--commit must be a full 40-hex commit"
  local engine hosted name from to store
  engine="$(re_engine_hash "${SDK}")" || re_die "the SDK names no engine"
  hosted="$(re_hosted_files "${SDK}")" || re_die "the SDK names no hosted files"
  store="${STORAGE}/flutter_infra_release/flutter/${engine}"

  check "SDK checkout is the pinned commit" sdk_pinned
  check "SDK carries its version as a tag" sdk_has_version
  check "bin/flutter is executable" flutter_bin
  check "SDK holds source only, no program" sdk_has_no_program
  for name in linux-riscv64/artifacts.zip linux-riscv64/font-subset.zip linux-riscv64/impeller_sdk.zip \
    linux-riscv64/linux-riscv64-embedder.zip linux-riscv64-debug/linux-riscv64-flutter-gtk.zip \
    linux-riscv64-profile/linux-riscv64-flutter-gtk.zip linux-riscv64-release/linux-riscv64-flutter-gtk.zip \
    flutter_patched_sdk.zip flutter_patched_sdk_product.zip; do
    check "store has a valid ${name}" zip_ok "${store}/${name}"
  done
  while read -r from to; do
    check "store has the locked ${to##*/}" hosted_ok "${from}" "${to}"
  done <<< "${hosted}"
  check "dart in the Dart SDK is riscv64" dart_is_riscv64 "${store}/dart-sdk-linux-riscv64.zip"

  local total
  total=$((PASSED + FAILED))
  echo "riscv64 Flutter static smoke: ${PASSED} of ${total} checks passed"
  if [ "${FAILED}" -ne 0 ]; then
    exit 1
  fi
}

main "$@"
