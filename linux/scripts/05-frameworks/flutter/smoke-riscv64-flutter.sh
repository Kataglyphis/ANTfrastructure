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
# <archive> <a program it must hold>; the two patched SDKs hold none.
ENGINE_ARCHIVES="linux-riscv64/artifacts.zip flutter_tester
linux-riscv64/font-subset.zip font-subset
linux-riscv64/impeller_sdk.zip libimpeller.so
linux-riscv64/linux-riscv64-embedder.zip libflutter_engine.so
linux-riscv64-debug/linux-riscv64-flutter-gtk.zip libflutter_linux_gtk.so
linux-riscv64-profile/linux-riscv64-flutter-gtk.zip libflutter_linux_gtk.so
linux-riscv64-release/linux-riscv64-flutter-gtk.zip libflutter_linux_gtk.so
flutter_patched_sdk.zip
flutter_patched_sdk_product.zip"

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

# <zip> [suffix]: a sound archive with files, whose programs are all riscv64 ELF (e_machine 243); a suffix must name exactly one of those programs.
zip_ok() {
  if [ ! -f "$1" ]; then
    return 1
  fi
  python3 -I -c '
import sys, zipfile
archive = zipfile.ZipFile(sys.argv[1])
heads = {name: archive.open(name).read(20) for name in archive.namelist() if not name.endswith("/")}
programs = [name for name, head in heads.items() if head[:4] == b"\x7fELF"]
foreign = [name for name in programs if heads[name][4:6] != b"\x02\x01" or heads[name][18:20] != b"\xf3\x00"]
named = [name for name in programs if name.endswith(tuple(sys.argv[2:]))]
if foreign:
    print("not riscv64:", *foreign)
sys.exit(0 if heads and not foreign and len(named) == len(sys.argv[2:]) and archive.testzip() is None else 1)
' "$@"
}

main() {
  re_parse_options --commit:COMMIT --sdk:SDK --storage:STORAGE --lock:LOCK -- "$@"
  re_valid_commit "${COMMIT}" || re_die "--commit must be a full 40-hex commit"
  local engine hosted name program from to store
  engine="$(re_engine_hash "${SDK}")" || re_die "the SDK names no engine"
  hosted="$(re_hosted_files "${SDK}")" || re_die "the SDK names no hosted files"
  store="${STORAGE}/flutter_infra_release/flutter/${engine}"

  check "SDK checkout is the pinned commit" sdk_pinned
  check "SDK carries its version as a tag" sdk_has_version
  check "bin/flutter is executable" flutter_bin
  check "SDK holds source only, no program" sdk_has_no_program
  while read -r name program; do
    check "store has a valid ${name}" zip_ok "${store}/${name}" ${program:+"${program}"}
  done <<< "${ENGINE_ARCHIVES}"
  while read -r from to; do
    check "store has the locked ${to##*/}" hosted_ok "${from}" "${to}"
  done <<< "${hosted}"
  check "dart in the Dart SDK is riscv64" zip_ok "${store}/dart-sdk-linux-riscv64.zip" /bin/dart

  local total
  total=$((PASSED + FAILED))
  echo "riscv64 Flutter static smoke: ${PASSED} of ${total} checks passed"
  if [ "${FAILED}" -ne 0 ]; then
    exit 1
  fi
}

main "$@"
