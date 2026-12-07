#!/usr/bin/env bash
# CPackCommon's NSIS defaults and its path check; does not run makensis, signtool or a setup.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root --native)"
_root="$(mktemp -d)"
trap 'rm -rf "${_root}"' EXIT

# _nsis_project <dir> <macro arguments> [preamble]: a Windows CPack project that prints the NSIS settings.
_nsis_project() {
  mkdir -p "$1/docs/packaging"
  printf 'licence terms\n' > "$1/LICENSE"
  printf 'readme\n' > "$1/README.md"
  printf 'welcome\n' > "$1/docs/packaging/WelcomeFile.txt"
  cat > "$1/CMakeLists.txt" <<EOF
cmake_minimum_required(VERSION 3.25)
project(p VERSION 1.2.3 LANGUAGES NONE)
set(WIN32 TRUE)
set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS_SKIP TRUE)
${3:-}
include("${HUB_CMAKE}/CPackCommon.cmake")
kataglyphis_cpack_common(VENDOR Example WIX_UPGRADE_GUID 01234567-89AB-CDEF-0123-456789ABCDEF APPIMAGE_DEFAULT OFF $2)
foreach(_v CPACK_GENERATOR CPACK_PACKAGE_INSTALL_REGISTRY_KEY CPACK_RESOURCE_FILE_LICENSE CPACK_PRE_BUILD_SCRIPTS
           CPACK_NSIS_EXECUTABLE_PRE_ARGUMENTS CPACK_WIX_LICENSE_RTF)
  message(STATUS "KG \${_v}=[\${\${_v}}]")
endforeach()
include(CPack)
EOF
}

# _nsis_config <dir> [cmake args...]: configures and prints the KG lines.
_nsis_config() {
  local dir="$1"
  shift
  cmake -S "${dir}" -B "${dir}/b" "$@" 2>&1 | sed -n 's/^-- KG //p'
}

_kg() { printf '%s\n' "$1" | sed -n "s/^$2=\[\(.*\)\]$/\1/p"; }

t_case "a Windows package builds NSIS beside the ZIP by default, under one uninstall key for every version"
_default="${_root}/default"
_nsis_project "${_default}" ""
_out="$(_nsis_config "${_default}")"
t_assert_eq "NSIS;ZIP" "$(_kg "${_out}" CPACK_GENERATOR)" "NSIS_DEFAULT is ON"
t_assert_eq "p" "$(_kg "${_out}" CPACK_PACKAGE_INSTALL_REGISTRY_KEY)" "the uninstall key carries no version"
t_assert_eq "${HUB_CMAKE}/CPackNsisPathCheck.cmake" "$(_kg "${_out}" CPACK_PRE_BUILD_SCRIPTS)" "the path check runs before packaging"
t_assert_eq "" "$(_kg "${_out}" CPACK_NSIS_EXECUTABLE_PRE_ARGUMENTS)" "no signing without NSIS_SIGN_PFX"
t_assert_eq "${_default}/LICENSE" "$(_kg "${_out}" CPACK_RESOURCE_FILE_LICENSE)" "no runtime, so the page is LICENSE"

t_case "NSIS_DEFAULT OFF leaves the ZIP, and the cache option can turn it back on"
_off="${_root}/off"
_nsis_project "${_off}" "NSIS_DEFAULT OFF WIX_DEFAULT ON"
t_assert_eq "ZIP;WIX" "$(_kg "$(_nsis_config "${_off}")" CPACK_GENERATOR)" "no NSIS generator"
t_assert_eq "NSIS;ZIP;WIX" "$(_kg "$(_nsis_config "${_off}" -DENABLE_NSIS_PACKAGING=ON)" CPACK_GENERATOR)" \
  "ENABLE_NSIS_PACKAGING overrides the default"

t_case "a package with the MSVC runtime shows LICENSE and the runtime notice on one page, in NSIS and WiX"
_msvc="${_root}/msvc"
mkdir -p "${_root}/vs/VC/Redist/MSVC/14.50/x64" "${_root}/vs/Licenses/1033"
printf 'redist terms\n' > "${_root}/vs/Licenses/1033/Redist.txt"
_nsis_project "${_msvc}" "WIX_DEFAULT ON" "set(MSVC_REDIST_DIR \"${_root}/vs/VC/Redist/MSVC/14.50\")
set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS \"C:/crt/msvcp140.dll\")"
_out="$(_nsis_config "${_msvc}")"
_page="$(_kg "${_out}" CPACK_RESOURCE_FILE_LICENSE)"
t_assert_eq "${_msvc}/b/kataglyphis-license-page.txt" "${_page}" "NSIS reads the combined page"
t_assert_contains "$(cat "${_page}")" "licence terms" "the page opens with LICENSE"
t_assert_contains "$(cat "${_page}")" "$(head -n 1 "${HUB_CMAKE}/msvc-runtime-notice.txt")" "the runtime notice follows"
t_assert_contains "$(cat "$(_kg "${_out}" CPACK_WIX_LICENSE_RTF)")" "licence terms" "WiX's RTF comes from the same page"

t_case "NSIS_SIGN_PFX signs the setup and its uninstaller through makensis, the password never on its command line"
_sign="${_root}/sign"
_nsis_project "${_sign}" "NSIS_SIGN_PFX \"${_root}/test.pfx\""
_out="$(_nsis_config "${_sign}")"
_nsh="$(cat "${_sign}/b/kataglyphis-nsis-sign.nsh")"
for _directive in '!finalize' '!uninstfinalize'; do
  t_assert_contains "${_nsh}" "${_directive} '\"" "${_directive} runs the signing script"
done
t_assert_contains "${_nsh}" "Invoke-NsisSign.ps1\" -Path \"%1\" -PfxPath \"${_root}/test.pfx\"" "the PFX path reaches the script"
t_assert_contains "${_nsh}" "' = 0" "a nonzero exit stops makensis"
t_assert_no_grep "${_sign}/b/kataglyphis-nsis-sign.nsh" "[Pp][Aa][Ss][Ss][Ww][Oo][Rr][Dd]|/p "
printf 'include("%s")\nmessage("ARG=[${CPACK_NSIS_EXECUTABLE_PRE_ARGUMENTS}]")\n' "${_sign}/b/CPackConfig.cmake" > "${_root}/read.cmake"
t_assert_contains "$(cmake -P "${_root}/read.cmake" 2>&1)" "ARG=[X\"!include '${_sign}/b/kataglyphis-nsis-sign.nsh'\"]" \
  "CPack reads the argument back with its quotes"
_nsis_project "${_sign}" "NSIS_SIGN_PFX test.pfx"
t_assert_fails cmake -S "${_sign}" -B "${_sign}/b"

t_case "the path check names a staged path of 260 characters before makensis fails on it"
_check() { cmake -DCPACK_GENERATOR="$1" -DCPACK_TEMPORARY_INSTALL_DIRECTORY="$2" -P "${HUB_CMAKE}/CPackNsisPathCheck.cmake" 2>&1; }
_stage="${_root}/stage"
mkdir -p "${_stage}/bin"
: > "${_stage}/bin/app.exe"
t_assert_rc 0 _check NSIS "${_stage}"
_pad=$((259 - ${#_stage} - 1))
_long="${_stage}/$(printf 'a%.0s' $(seq 1 "${_pad}"))"
: > "${_long}"
t_assert_rc 0 _check NSIS "${_stage}"
_too_long="${_long}b"
mv "${_long}" "${_too_long}"
t_assert_fails _check NSIS "${_stage}"
t_assert_contains "$(_check NSIS "${_stage}")" "260 ${_too_long}" "the failure names the path and its length"
t_assert_rc 0 _check ZIP "${_stage}"
t_assert_fails _check NSIS "${_root}/missing"

t_summary
