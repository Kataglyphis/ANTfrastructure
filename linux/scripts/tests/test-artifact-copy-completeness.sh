#!/usr/bin/env bash
# verify-artifact-copy-parity.sh fails on an uncopied manifest artifact and on an undeclared COPY; docs/artifact-copy-completeness.md
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
GATE="${TESTS_DIR}/../verify-artifact-copy-parity.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# The gate reads runtime-artifacts.manifest from its own dir, so each fixture gets a copy of the gate.
_stage() {
  local dir="${_work}/$1"; rm -rf "${dir}"; mkdir -p "${dir}"
  cp "${GATE}" "${dir}/gate.sh"
  printf '%s\n' "$2" > "${dir}/runtime-artifacts.manifest"
  printf '%s\n' "$3" > "${dir}/Dockerfile.pkg"
  ( bash "${dir}/gate.sh" "${dir}/Dockerfile.pkg" ) >"${dir}/out" 2>&1
  printf '%d' "$?"
}

_MANIFEST='/opt/flutter | flutter
/opt/vulkan | vulkan'

# A package Dockerfile whose package-image stage COPYs exactly the given paths, <stage>=<path> from that stage and any other from artifact-source.
_dockerfile() {
  printf 'FROM base AS artifact-source\nFROM base AS package-image\n'
  local p from
  for p in "$@"; do
    case "${p}" in *=*) from="${p%%=*}" ;; *) from=artifact-source ;; esac
    printf 'COPY --link --from=%s %s %s\n' "${from}" "${p#*=}" "${p#*=}"
  done
}
_FLUTTER=flutter-engine-src=/opt/flutter

t_case "a complete, consistent Dockerfile passes"
_rc="$(_stage ok "${_MANIFEST}" "$(_dockerfile "${_FLUTTER}" /opt/vulkan)")"
t_assert_eq "0" "${_rc}"

t_case "a manifest artifact that is NOT copied fails — the Flutter bug"
_rc="$(_stage dropped "${_MANIFEST}" "$(_dockerfile /opt/vulkan)")"
t_assert_eq "1" "${_rc}"

t_case "and it names the dropped path and the fix"
t_assert_contains "$(cat "${_work}/dropped/out")" "/opt/flutter is in runtime-artifacts.manifest but NOT COPY'd from flutter-engine-src"
t_assert_contains "$(cat "${_work}/dropped/out")" "add: COPY --link --from=flutter-engine-src /opt/flutter /opt/flutter" \
  "the hint must not bring back the COPY from a riscv64 artifact without an SDK"
_rc="$(_stage dropped-vulkan "${_MANIFEST}" "$(_dockerfile "${_FLUTTER}")")"
t_assert_eq "1" "${_rc}"
t_assert_contains "$(cat "${_work}/dropped-vulkan/out")" "add: COPY --link --from=artifact-source /opt/vulkan /opt/vulkan"

t_case "/opt/flutter from any stage but flutter-engine-src fails: riscv64's artifact holds none"
_rc="$(_stage flutter-artifact "${_MANIFEST}" "$(_dockerfile /opt/flutter /opt/vulkan)")"
t_assert_eq "1" "${_rc}"
t_assert_contains "$(cat "${_work}/flutter-artifact/out")" "MISMATCH: /opt/flutter is copied from artifact-source, not from flutter-engine-src"
_rc="$(_stage flutter-other "${_MANIFEST}" "$(_dockerfile sdk-src=/opt/flutter /opt/vulkan)")"
t_assert_eq "1" "${_rc}"
t_assert_contains "$(cat "${_work}/flutter-other/out")" "/opt/flutter is in runtime-artifacts.manifest but NOT COPY'd from flutter-engine-src"

t_case "nothing but /opt/flutter may come from the flutter image: its other trees are the sdk stage's"
for _p in /opt/vulkan /opt/flutter-engine; do
  _rc="$(_stage "engine${_p//\//-}" "${_MANIFEST}" "$(_dockerfile "${_FLUTTER}" /opt/vulkan "flutter-engine-src=${_p}")")"
  t_assert_eq "1" "${_rc}" "${_p}"
  t_assert_contains "$(cat "${_work}/engine${_p//\//-}/out")" "MISMATCH: ${_p} is copied from flutter-engine-src, not from artifact-source"
done

t_case "a COPY with no manifest entry fails — a stray/renamed artifact"
_rc="$(_stage stray "${_MANIFEST}" "$(_dockerfile "${_FLUTTER}" /opt/vulkan /opt/surprise)")"
t_assert_eq "1" "${_rc}"

t_case "and it names the undeclared path"
t_assert_contains "$(cat "${_work}/stray/out")" "/opt/surprise is COPY'd from artifact-source but NOT in runtime-artifacts.manifest"

t_case "a COPY to another path fails unless ALLOWED_RELOCATIONS documents it"
_relocated="$(_dockerfile "${_FLUTTER}")
COPY --link --from=artifact-source /opt/vulkan /opt/elsewhere"
_rc="$(_stage relocated "${_MANIFEST}" "${_relocated}")"
t_assert_eq "1" "${_rc}"
t_assert_contains "$(cat "${_work}/relocated/out")" "MISMATCH: /opt/vulkan -> /opt/elsewhere"
t_assert_contains "$(cat "${_work}/relocated/out")" "FAIL: 1 artifact COPY(s) with an undocumented relocation or the wrong stage."
_rc="$(_stage documented '/opt/llvm-target | llvm' "$(printf 'FROM base AS artifact-source\nFROM base AS package-image\nCOPY --link --from=artifact-source /opt/llvm-target /usr/local/llvm-target\n')")"
t_assert_eq "0" "${_rc}"
t_assert_contains "$(cat "${_work}/documented/out")" "OK (documented relocation): /opt/llvm-target -> /usr/local/llvm-target"

t_case "the REAL manifest and Dockerfile.package agree today"
_rc="$( ( bash "${GATE}" ) >/dev/null 2>&1; printf '%d' "$?" )"
t_assert_eq "0" "${_rc}"

t_case "the real manifest actually lists /opt/flutter (regression guard for this fix)"
t_assert_contains "$(cat "${TESTS_DIR}/../runtime-artifacts.manifest")" "/opt/flutter |"

t_case "Dockerfile.package actually COPYs /opt/flutter (regression guard for this fix)"
t_assert_contains "$(cat "${TESTS_DIR}/../../Dockerfile.package")" 'COPY --link --chown=${RUNTIME_UID}:${RUNTIME_UID} --from=flutter-engine-src /opt/flutter /opt/flutter' "the flutter COPY line"

t_summary
