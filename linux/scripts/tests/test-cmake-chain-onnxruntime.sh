#!/usr/bin/env bash
# ChainOnnxRuntime.cmake over fixture libraries that hold the strings read from published chain builds; no real ONNX Runtime is loaded.
set -u
# test-deps: linux/scripts/03-media/build/onnxruntime/build/lib/common.sh windows/scripts/build/Build-MediaCoreAll.ps1
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
HUB_CMAKE="$(cmake_fixture_module_root --native)"
REPO="${TESTS_DIR}/../../.."
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

# linux_checkout <ORT|GENAI>: the folder the Linux chain builds that library in, as the build script defaults it.
linux_checkout() {
  (unset ORT_SRC_DIR GENAI_SRC_DIR
    eval "$(grep -E '^  (ORT|GENAI)_SRC_DIR=' "${REPO}/linux/scripts/03-media/build/onnxruntime/build/lib/common.sh")"
    if [ "$1" = ORT ]; then printf '%s' "${ORT_SRC_DIR}"; else printf '%s' "${GENAI_SRC_DIR}"; fi)
}

# windows_checkout <build script>: the folder the Windows chain hands that script.
windows_checkout() {
  sed -n "s/.*Script = '$1'; *SourceDir = '\([^']*\)'.*/\1/p" "${REPO}/windows/scripts/build/Build-MediaCoreAll.ps1"
}

ORT_LINUX="$(linux_checkout ORT)"
GENAI_LINUX="$(linux_checkout GENAI)"
ORT_WINDOWS="$(windows_checkout Build-OnnxFromSource.ps1)"
GENAI_WINDOWS="$(windows_checkout Build-OnnxGenaiFromSource.ps1)"

# proof <onnxruntime|genai> <system> <string...>: asks the module about a library that holds those strings, NUL-terminated; exits as the configure does.
proof() {
  local check="$1" system="$2"
  shift 2
  { printf 'ELF\0\001\0'; printf '%s\0' "$@"; printf '\002tail\0'; } > "${WORK}/library"
  cmake_fixture_output "include(\"${HUB_CMAKE}/ChainOnnxRuntime.cmake\")
set(CMAKE_SYSTEM_NAME ${system})
kataglyphis_assert_chain_${check}(\"\${LIBRARY}\")" "-DLIBRARY=${LIBRARY:-${WORK}/library}"
}

# refuses <text> <command...>: the configure that command runs fails, and says so in these words.
refuses() {
  local text="$1" out status
  shift
  t_capture_command out status "$@"
  t_assert_eq 1 "${status}" "the configure's exit status for: $*"
  t_assert_contains "$(cmake_fixture_joined "${out}")" "${text}"
}

t_case "cmake is here: the cases below configure a real project"
t_assert_ok cmake --version

t_case "the chain's own libraries pass, from the folders the build scripts name"
t_assert_ok proof onnxruntime Linux "${ORT_LINUX}/onnxruntime/core/session/inference_session.cc"
t_assert_ok proof onnxruntime Windows "${ORT_WINDOWS}\\onnxruntime\\core\\session\\inference_session.cc"
t_assert_ok proof genai Linux "${GENAI_LINUX}/build/Linux/Release/_deps/dlib-src/dlib/matrix/matrix_trsm.h"
t_assert_ok proof genai Windows "${GENAI_WINDOWS}\\src\\ep\\dml\\interface.cpp"

t_case "a source path that MSVC's include search spells with both separators passes"
t_assert_ok proof genai Windows "${GENAI_WINDOWS}\\build\\Windows-ClangCL\\Release\\_deps\\dlib-src\\dlib\\matrix/matrix.h"

t_case "a bare directory is no proof: OxidANT's loader and GenAI's own llguidance name one as data"
refuses "is not the family's chain build" proof onnxruntime Linux "${ORT_LINUX}/onnxruntime/core/"
refuses "is not the family's chain build" proof genai Linux "${GENAI_LINUX}/.pinned-deps/llguidance"
refuses "is not the family's chain build" proof onnxruntime Windows "${ORT_WINDOWS}\\onnxruntime\\core\\"

t_case "a source path must end its string, as __FILE__ leaves it"
refuses "is not the family's chain build" proof onnxruntime Linux "${ORT_LINUX}/onnxruntime/core/session/inference_session.cc is missing"

t_case "a sentence that names the folder and ends in another file is no source path"
refuses "is not the family's chain build" proof onnxruntime Linux "${ORT_LINUX}/onnxruntime/core/ is absent, see build.h"

t_case "a build from another checkout is refused, and the message names the folder it lacks"
refuses "no source path under /opt/onnxruntime/onnxruntime/core/ in it" \
  proof onnxruntime Linux /home/runner/work/onnxruntime/onnxruntime/core/session/inference_session.cc
refuses "no source path under C:/temp/onnx-src/onnxruntime/core/ in it" \
  proof onnxruntime Windows 'C:\__w\1\s\onnxruntime\core\session\inference_session.cc'
refuses "ONNX Runtime GenAI:" proof genai Linux /home/runner/work/onnxruntime-genai/src/generators.cpp

t_case "GenAI is not ONNX Runtime, nor the other way round"
refuses "is not the family's chain build" proof onnxruntime Linux "${GENAI_LINUX}/build/Linux/Release/_deps/dlib-src/dlib/matrix/matrix_trsm.h"
refuses "is not the family's chain build" proof genai Linux "${ORT_LINUX}/onnxruntime/core/session/inference_session.cc"

t_case "a missing library is named as missing"
LIBRARY="${WORK}/absent.so" refuses "absent.so is missing" proof onnxruntime Linux x

t_case "a system without a chain build is refused, not waved through"
refuses "no chain build is known for 'Darwin'" proof onnxruntime Darwin "${ORT_LINUX}/onnxruntime/core/session/inference_session.cc"

# plugin <plugin root>: the module path kataglyphis_amdgpu_ep_module returns with the image's root there.
plugin() {
  ORT_AMDGPU_EP_ROOT="$1" cmake_fixture_output "include(\"${HUB_CMAKE}/ChainOnnxRuntime.cmake\")
kataglyphis_amdgpu_ep_module(_module)
message(STATUS \"MODULE=\${_module}\")"
}

t_case "AMD's plugin module comes from the staging helper's own name and folder"
mkdir -p "${WORK}/ep/lib" "${WORK}/empty/lib"
printf 'plugin\n' > "${WORK}/ep/lib/libmigraphx-ep.so"
_root="$(cd "${WORK}" && { pwd -W 2>/dev/null || pwd; })"
t_assert_eq "-- MODULE=${_root}/ep/lib/libmigraphx-ep.so" "$(plugin "${_root}/ep" | grep MODULE=)" "the image's module, by path"

t_case "an image without the plugin module fails the configure and names the place"
refuses "is not at '${_root}/empty/lib/libmigraphx-ep.so'" plugin "${_root}/empty"

t_case "a folder with the module's name is not the module"
mkdir -p "${WORK}/folder/lib/libmigraphx-ep.so"
refuses "is not at '${_root}/folder/lib/libmigraphx-ep.so'" plugin "${_root}/folder"

t_summary
