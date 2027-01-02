#!/usr/bin/env bash
# Golden trace of vulkan.sh's _build_vulkan_targets and its helpers; see docs/cross-build-verification.md#the-linuxscriptstests-suites
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
VULKAN_SH="${TESTS_DIR}/../02-toolchain/vulkan.sh"

# Only the functions under test: sourcing vulkan.sh sets -euo pipefail and pulls in 01-core.
_FNS=""
for _fn in _vulkan_native_host_link_args \
           _cross_build_sdk_component \
           _vk_note_attempt \
           _vk_note_success \
           _vk_build_target_component \
           _vulkan_setup_cross_pkgconfig \
           _vulkan_target_copy_headers \
           _vulkan_loader_wsi_missing \
           _vulkan_target_build_loader \
           _vulkan_target_build_spirv_tools \
           _vk_note_failure \
           _vulkan_target_install_component \
           _vulkan_target_src \
           _vulkan_patch_component \
           _vulkan_target_dynamic_args \
           _vulkan_target_build_sdk_rest \
           _vulkan_target_link_glslang_aliases \
           _vulkan_target_build_glslang \
           _vulkan_target_verdict \
           _vulkan_prune_sdk_sources \
           _vulkan_target_prune_nonsdk_dxc \
           _build_vulkan_targets; do
  _src="$(awk "/^${_fn}\(\) \{/,/^\}/" "${VULKAN_SH}")"
  t_case "vulkan.sh still defines ${_fn}"
  t_assert_contains "${_src}" "${_fn}() {" "helper renamed or removed?"
  _FNS="${_FNS}
${_src}"
done

_FNS="${_FNS}
$(t_fn_src "${TESTS_DIR}/../01-core/cmake-cache-linker.sh" append_cmake_compiler_cache_pin)
$(t_fn_src "${TESTS_DIR}/../01-core/cmake-cache-linker.sh" cmake_assert_configured_entries)
$(t_fn_src "${TESTS_DIR}/../01-core/cmake-cache-linker.sh" cmake_assert_compiler_cache_pin)"

# The real table, not a fixture: a lost row silently stops a component being cross-built.
t_case "vulkan.sh still defines the _VK_TARGET_COMPONENTS table"
_VK_TABLE_SRC="$(awk '/^_VK_TARGET_COMPONENTS="/,/^"$/' "${VULKAN_SH}")"
t_assert_contains "${_VK_TABLE_SRC}" 'shaderc|shaderc/src,shaderc|' "table renamed or removed?"
_FNS="${_FNS}
${_VK_TABLE_SRC}"

t_case "vulkan.sh still names the components whose loss is fatal"
_VK_REQ_SRC="$(sed -n '/^_VK_REQUIRED_COMPONENTS=/p' "${VULKAN_SH}")"
t_assert_contains "${_VK_REQ_SRC}" "vulkan-loader spirv-tools glslang" "required set renamed or removed?"
_FNS="${_FNS}
${_VK_REQ_SRC}"

t_case "vulkan.sh still names the loader's WSI entry points (CON41)"
_VK_WSI_SRC="$(sed -n '/^_VK_LOADER_WSI_SYMBOLS=/p' "${VULKAN_SH}")"
t_assert_eq '_VK_LOADER_WSI_SYMBOLS="vkCreateXcbSurfaceKHR vkCreateXlibSurfaceKHR vkCreateWaylandSurfaceKHR"' \
  "${_VK_WSI_SRC}" "X11, XCB and Wayland are what amd64's LunarG loader exports"
_FNS="${_FNS}
${_VK_WSI_SRC}"

SDK="$(mktemp -d)"
trap 'rm -rf "${SDK}"' EXIT

# mktemp honours TMPDIR, so the argv normaliser must too.
_TMP_RE="$(printf '%s' "${TMPDIR:-/tmp}" | sed -e 's#/*$##' -e 's#[^A-Za-z0-9_/-]#\\&#g')"

# _fixture <shape>: `full` has every source and host header; the others exercise skip branches.
_fixture() {
  rm -rf "${SDK:?}"/*
  case "$1" in
    empty) ;;
    glslang-main)
      mkdir -p "${SDK}/x86_64/include/vulkan" "${SDK}/source/glslang-main"
      : > "${SDK}/x86_64/include/vulkan/vulkan.h"
      ;;
    rest)
      # One component per _vulkan_target_src candidate shape: only, first, third.
      mkdir -p "${SDK}/x86_64/include/vulkan" "${SDK}/x86_64/include/vk_video"
      : > "${SDK}/x86_64/include/vulkan/vulkan.h"
      mkdir -p "${SDK}/source/volk" "${SDK}/source/shaderc/src" "${SDK}/source/vcv"
      ;;
    *)
      mkdir -p "${SDK}/x86_64/include/vulkan" "${SDK}/x86_64/include/vk_video"
      : > "${SDK}/x86_64/include/vulkan/vulkan.h"
      : > "${SDK}/x86_64/include/vk_video/vk_video.h"
      mkdir -p "${SDK}/source/Vulkan-Loader" "${SDK}/source/SPIRV-Tools" \
               "${SDK}/source/SPIRV-Headers" "${SDK}/source/glslang"
      # What cmake --install would leave; readelf is stubbed to read it.
      mkdir -p "${SDK}/aarch64/lib"
      : > "${SDK}/aarch64/lib/libvulkan.so.1"
      ;;
  esac
}

_target_sources() {
  _fixture empty
  mkdir -p "${SDK}/x86_64/include/vulkan"
  : > "${SDK}/x86_64/include/vulkan/vulkan.h"
  local component
  for component in "$@"; do mkdir -p "${SDK}/source/${component}"; done
}

_installed_glslang() {
  _fixture full
  mkdir -p "${SDK}/aarch64/bin"
  t_write_exec_stub "${SDK}/aarch64/bin/$1"
}

t_case "component fixtures retain the host header and each requested source directory"
_target_sources 'fixture source' nested/source
t_assert_ok test -f "${SDK}/x86_64/include/vulkan/vulkan.h"
t_assert_ok test -d "${SDK}/source/fixture source"
t_assert_ok test -d "${SDK}/source/nested/source"

# _trace <cmake rc> <record SUDO 0|1>: under errexit, an abort shows as a missing "EXIT 0".
_trace() {
  local rc="$1" record_sudo="$2"
  (
    set -euo pipefail
    eval "${_FNS}"
    log()  { printf 'LOG %s\n' "$*"; }
    warn() { printf 'WARN %s\n' "$*"; }
    die()  { printf 'DIE %s\n' "$*"; exit 9; }
    compute_jobs() { printf '4\n'; }
    cmake() { printf 'CMAKE %s\n' "$*"; return "${rc}"; }
    # The loader's dynamic symbol table; READELF_SYMS overrides the healthy one.
    readelf() { printf '%s\n' "${READELF_SYMS-  1: FUNC GLOBAL DEFAULT vkCreateXcbSurfaceKHR
  2: FUNC GLOBAL DEFAULT vkCreateXlibSurfaceKHR
  3: FUNC GLOBAL DEFAULT vkCreateWaylandSurfaceKHR}"; }
    _sudo_rec() { printf 'SUDO %s\n' "$*"; }
    SUDO=""
    [ "${record_sudo}" = "1" ] && SUDO=_sudo_rec
    unset CC CXX
    _build_vulkan_targets aarch64 "${SDK}" aarch64-linux-gnu
    printf 'EXIT %s\n' "$?"
  ) 2>&1 | sed -E "s#-B ${_TMP_RE}/[A-Za-z0-9._]+/#-B TMP/#; s#(--build|--install) ${_TMP_RE}/[A-Za-z0-9._]+/#\1 TMP/#; s#${SDK}#SDK#g"
}

# CMAKE_LIBRARY_ARCHITECTURE makes find_library search /usr/lib/<triplet> for the target's libraries.
_XTOOL='-G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 -DCMAKE_C_COMPILER=aarch64-linux-gnu-gcc -DCMAKE_CXX_COMPILER=aarch64-linux-gnu-g++ -DCMAKE_LIBRARY_ARCHITECTURE=aarch64-linux-gnu -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_POSITION_INDEPENDENT_CODE=ON'

_fixture full
_out="$(_trace 0 0)"

t_case "all three components: cmake argv is byte-for-byte the cross contract"
t_assert_contains "${_out}" \
  "CMAKE -S SDK/source/Vulkan-Loader -B TMP/vulkan-loader-aarch64 ${_XTOOL} -DCMAKE_INSTALL_PREFIX=SDK/aarch64 -DVULKAN_HEADERS_INSTALL_DIR=SDK/x86_64 -DBUILD_TESTS=OFF -DBUILD_WSI_XCB_SUPPORT=ON -DBUILD_WSI_XLIB_SUPPORT=ON -DBUILD_WSI_XLIB_XRANDR_SUPPORT=ON -DBUILD_WSI_WAYLAND_SUPPORT=ON -DBUILD_WSI_DIRECTFB_SUPPORT=OFF" \
  "loader flags changed: X11/XCB/Wayland WSI must stay ON (CON41)"
t_assert_contains "${_out}" \
  "CMAKE -S SDK/source/SPIRV-Tools -B TMP/spirv-tools-aarch64 ${_XTOOL} -DCMAKE_INSTALL_PREFIX=SDK/aarch64 -DSPIRV-Headers_SOURCE_DIR=SDK/source/SPIRV-Headers -DSPIRV_SKIP_TESTS=ON -DSPIRV_SKIP_EXECUTABLES=OFF"$'\n' \
  "SPIRV-Tools flags changed (upstream's -Werror stays on since SPIRV-Tools#6807)"
t_assert_contains "${_out}" \
  "CMAKE -S SDK/source/glslang -B TMP/glslang-aarch64 ${_XTOOL} -DCMAKE_INSTALL_PREFIX=SDK/aarch64 -DENABLE_OPT=OFF -DGLSLANG_TESTS=OFF -DBUILD_TESTING=OFF -DENABLE_GLSLANG_BINARIES=ON -DENABLE_SPVREMAPPER=OFF" \
  "glslang flags changed"

t_case "VULKAN_VERSION ships a SPIRV-Tools that GCC 16 builds with -Werror (SPIRV-Tools#6807, 1.4.363.0)"
_vulkan_pin="$(sed -n 's/^VULKAN_VERSION=//p' "${TESTS_DIR}/../01-core/versions.env")"
t_assert_eq "1.4.363.0" "$(printf '%s\n' 1.4.363.0 "$_vulkan_pin" | sort -V | head -n 1)" "VULKAN_VERSION=$_vulkan_pin predates SPIRV-Tools#6807: its timer.h fails -Werror=array-bounds"

t_case "step order: the four TVM needs, then the rest of the SDK, then the verdict"
t_assert_eq "vulkan-loader-aarch64 spirv-tools-aarch64 glslang-shared-aarch64 glslang-aarch64 spirv-headers-aarch64" \
  "$(printf '%s\n' "${_out}" | sed -n 's/^CMAKE -S .* -B TMP\/\([a-z-]*[0-9]*\) .*/\1/p' | tr '\n' ' ' | sed 's/ $//')"
t_assert_contains "${_out}" "LOG Vulkan cross-targets aarch64: 4/4 component(s) built"
t_assert_contains "${_out}" "EXIT 0"

t_case "headers are copied into the target archdir BEFORE the loader configures"
t_assert_ok test -d "${SDK}/aarch64/include/vulkan"
t_assert_ok test -d "${SDK}/aarch64/include/vk_video"
t_assert_ok test -d "${SDK}/aarch64/lib"

t_case "the loader's WSI exports are read, and a healthy loader counts as built"
t_assert_contains "${_out}" "LOG Installed target Vulkan loader with X11/XCB/Wayland WSI"

t_case "a loader that configured and installed WITHOUT WSI is fatal (CON41)"
# The shape that shipped: cmake exits 0 and libvulkan.so.1 exists without the surface entry points; a REQUIRED loader must die.
_fixture full
_out="$( READELF_SYMS='  1: FUNC GLOBAL DEFAULT vkCreateInstance
  2: FUNC GLOBAL DEFAULT vkCreateXlibSurfaceKHR' _trace 0 0 )"
t_assert_contains "${_out}" "LOG Target Vulkan loader for aarch64 does not export vkCreateXcbSurfaceKHR vkCreateWaylandSurfaceKHR" \
  "the message must name exactly the missing entry points"
t_assert_contains "${_out}" "DIE REQUIRED Vulkan cross-component(s) failed for aarch64: vulkan-loader"

t_case "a loader that was never installed has no WSI either"
_fixture full
rm -f "${SDK}/aarch64/lib/libvulkan.so.1"
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "does not export vkCreateXcbSurfaceKHR vkCreateXlibSurfaceKHR vkCreateWaylandSurfaceKHR" \
  "a missing file must not read as an empty-but-healthy symbol table"
t_assert_contains "${_out}" "DIE REQUIRED Vulkan cross-component(s) failed for aarch64: vulkan-loader"

t_case "a REQUIRED component that fails is fatal HERE, not a mystery hours later"
_fixture full
_out="$(_trace 1 0)"
t_assert_contains "${_out}" "LOG Vulkan cross-targets aarch64: 0/4 component(s) built"
t_assert_contains "${_out}" "DIE REQUIRED Vulkan cross-component(s) failed for aarch64: vulkan-loader spirv-tools glslang" \
  "the loader/SPIRV/glslang trio built on both foreign lanes; losing one is a regression"


t_case "VULKAN_CROSS_REQUIRED='' hands the decision back to the operator"
_fixture full
_out="$( VULKAN_CROSS_REQUIRED='' _trace 1 0 )"
t_assert_contains "${_out}" "WARN ALL 4 Vulkan cross-component(s) FAILED for aarch64"
t_assert_contains "${_out}" "broken aarch64-linux-gnu toolchain?"
t_assert_contains "${_out}" "EXIT 0" "with no required set, per-component failure stays non-fatal"

t_case "VULKAN_CROSS_STRICT=1 promotes the all-failed verdict to fatal"
_fixture full
_out="$( VULKAN_CROSS_REQUIRED='' VULKAN_CROSS_STRICT=1 _trace 1 0 )"
t_assert_contains "${_out}" "DIE VULKAN_CROSS_STRICT=1 and all 4 Vulkan cross-components failed for aarch64"

t_case "missing sources: each component logs its own skip, verdict is 0/0"
_fixture empty
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "LOG Vulkan-Loader source or host headers missing; skipping target loader"
t_assert_contains "${_out}" "LOG SPIRV-Tools source missing at SDK/source/SPIRV-Tools; skipping target SPIRV-Tools"
t_assert_contains "${_out}" "LOG glslang source missing at SDK/source/glslang; skipping target glslang"
t_assert_contains "${_out}" "LOG Vulkan cross-targets aarch64: 0/0 component(s) built"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep '^CMAKE' || true)" "nothing may configure"
t_assert_contains "${_out}" "EXIT 0"

t_case "glslang falls back to the source/glslang-main checkout name"
_fixture glslang-main
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "CMAKE -S SDK/source/glslang-main -B TMP/glslang-aarch64"
t_assert_contains "${_out}" "LOG Vulkan cross-targets aarch64: 1/1 component(s) built"

# ${SUDO} is recorded, not run: no host symlinks.
t_case "glslang installed as 'glslang' also gets the glslangValidator alias"
_installed_glslang glslang
_out="$(_trace 0 1)"
t_assert_contains "${_out}" "SUDO ln -s glslang SDK/aarch64/bin/glslangValidator"
t_assert_contains "${_out}" "SUDO ln -sf SDK/aarch64/bin/glslang /usr/local/bin/glslang"
# The recorder creates no alias, so the loop's last `[ -e ]` is false under errexit.
t_assert_contains "${_out}" "EXIT 0" \
  "_vulkan_target_link_glslang_aliases must not leak a false [ -e ] test under set -e"

t_case "glslang installed as 'glslangValidator' gets the reverse alias"
_installed_glslang glslangValidator
_out="$(_trace 0 1)"
t_assert_contains "${_out}" "SUDO ln -s glslangValidator SDK/aarch64/bin/glslang"
t_assert_contains "${_out}" "EXIT 0"

# Everything beyond the four TVM needs is table-driven, so the table is the behaviour
_fixture rest
_out="$(_trace 0 0)"

t_case "the component table drives one cross-install per row that has a source"
t_assert_eq "volk-aarch64 shaderc-aarch64 vulkancapsviewer-aarch64" \
  "$(printf '%s\n' "${_out}" | sed -n 's/^CMAKE -S .* -B TMP\/\([a-z-]*[0-9]*\) .*/\1/p' | tr '\n' ' ' | sed 's/ $//')" \
  "table order is dependency order: config packages before the components that find_package them"
t_assert_contains "${_out}" "LOG Vulkan cross-targets aarch64: 3/3 component(s) built"
t_assert_contains "${_out}" "EXIT 0"

t_case "_vulkan_target_src picks the FIRST candidate directory that exists"
t_assert_contains "${_out}" "CMAKE -S SDK/source/shaderc/src -B TMP/shaderc-aarch64" \
  "shaderc keeps its CMake project one level down; the bare checkout name must lose to it"
t_assert_contains "${_out}" "CMAKE -S SDK/source/vcv -B TMP/vulkancapsviewer-aarch64" \
  "a third candidate must be reached, not just the first two"

t_case "every row gets the shared cross contract plus its own extra args"
t_assert_contains "${_out}" \
  "CMAKE -S SDK/source/volk -B TMP/volk-aarch64 ${_XTOOL} -DCMAKE_INSTALL_PREFIX=SDK/aarch64 -DCMAKE_PREFIX_PATH=SDK/aarch64 -DBUILD_TESTS=OFF -DBUILD_TESTING=OFF -DVULKAN_HEADERS_INSTALL_DIR=SDK/aarch64 -DSPIRV_HEADERS_INSTALL_DIR=SDK/aarch64 -DVOLK_INSTALL=ON" \
  "the row's extra column must survive word-splitting onto the argv"
t_assert_contains "${_out}" "-DSHADERC_SKIP_TESTS=ON -DSHADERC_SKIP_EXAMPLES=ON -DSHADERC_ENABLE_INSTALL=ON" \
  "a multi-flag extra column must not collapse to one word"

t_case "a row with no source skips, logs, and is not counted as attempted"
t_assert_contains "${_out}" "LOG vulkan-validationlayers: source missing at SDK/source/Vulkan-ValidationLayers; skipping"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -e '-B TMP/vulkan-validationlayers-aarch64' || true)" \
  "a skipped row must not configure"

# volk alone, an optional row: `rest` also carries shaderc, whose loss is fatal.
t_case "a row that FAILS to build degrades the prefix, it does not fail the lane"
_target_sources volk
_out="$(_trace 1 0)"
t_assert_contains "${_out}" "LOG volk unavailable on aarch64; the target SDK ships without it"
t_assert_contains "${_out}" "EXIT 0" "an OPTIONAL component that will not cross-build is non-fatal by contract"

# vulkan-profiles finds jsoncpp and valijson through find_package, so they need rows of their own.
t_case "jsoncpp and valijson are cross-built BEFORE vulkan-profiles"
_target_sources jsoncpp valijson Vulkan-Profiles
_out="$(_trace 0 0)"
t_assert_eq "jsoncpp-aarch64 valijson-aarch64 vulkan-profiles-aarch64" \
  "$(printf '%s\n' "${_out}" | sed -n 's/^CMAKE -S .* -B TMP\/\([a-z-]*[0-9]*\) .*/\1/p' | tr '\n' ' ' | sed 's/ $//')" \
  "a config package that lands AFTER its consumer is the same failure as no row at all"
t_assert_contains "${_out}" "-DBUILD_STATIC_LIBS=ON" "jsoncpp must ship a linkable library"
t_assert_contains "${_out}" "-Dvalijson_INSTALL_HEADERS=ON" "valijson is header-only; the headers ARE the install"

# Canadian-cross rows: a generator or moc that must run on the build host
t_case "slang takes the host generators when ./vulkansdk left them behind"
_target_sources slang slang/build/generators/Release/bin
t_write_exec_stub "${SDK}/source/slang/build/generators/Release/bin/slang-embed"
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "-DSLANG_GENERATORS_PATH=SDK/source/slang/build/generators/Release/bin" \
  "without this the cross build links slang-embed for the TARGET and runs it: exit 127"
t_assert_contains "${_out}" "-DSLANG_ENABLE_DXIL=OFF" "the DXC slang fetches is an x86_64 prebuilt"

t_case "slang without host generators says so instead of passing an empty path"
_target_sources slang
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "LOG slang: no host generators at SDK/source/slang/build/generators/Release/bin"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -e '-DSLANG_GENERATORS_PATH' || true)"

t_case "glslang is configured TWICE, shared first and static LAST -- VK6"
# BUILD_SHARED_LIBS=ON replaces the static installs, and the static pass must land last: it owns the CMake package.
_fixture full
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "-B TMP/glslang-shared-aarch64" "the shared pass must exist at all"
t_assert_contains "${_out}" "-DBUILD_SHARED_LIBS=ON" "without it the pass is a duplicate of the static one"
t_assert_contains "${_out}" "-DBUILD_SHARED_LIBS=OFF" "the static pass must say so explicitly, not rely on the default"
_shared_at="$(printf '%s\n' "${_out}" | grep -n -e '-B TMP/glslang-shared-aarch64' | head -1 | cut -d: -f1)"
_static_at="$(printf '%s\n' "${_out}" | grep -n -e '-B TMP/glslang-aarch64' | head -1 | cut -d: -f1)"
t_assert_eq "shared-first" "$([ "${_shared_at}" -lt "${_static_at}" ] && echo shared-first || echo WRONG-ORDER)" \
  "static last, or lib/cmake/glslang describes SHARED imported targets and every find_package consumer changes meaning"

t_case "spirv-cross also emits the shared C API -- VK6"
t_assert_contains "${_VK_TABLE_SRC}" "-DSPIRV_CROSS_SHARED=ON" \
  "purely additive here: it ADDS libspirv-cross-c-shared.so* and its .pc without turning the static targets off"

t_case "the caps viewer gets target Qt6 from the sysroot and host moc from /usr"
_fixture rest
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "-DQT_HOST_PATH=/usr"
t_assert_contains "${_out}" "-DCMAKE_PREFIX_PATH=SDK/aarch64;/usr/lib/aarch64-linux-gnu" \
  "the dynamic prefix path must come AFTER the shared one so it wins"
t_assert_contains "${_out}" "-DVULKAN_LOADER_INSTALL_DIR=SDK/aarch64" \
  "upstream interpolates \${VULKAN_LOADER_INSTALL_DIR}/lib/libvulkan.so RAW -- unset it resolves to the HOST /lib/libvulkan.so and ninja refuses the graph before any rule runs"

# VK4: see docs/vulkan-foreign-arch-sdk.md#vk4-the-components-the-vendor-builds-and-we-did-not

t_case "the HOST list checks out dxc, vulkantools and cdl, or nothing can build them"
_HOST_SRC="$(awk '/^_vulkan_build_components\(\) \{/,/^\}/' "${VULKAN_SH}")"
for _c in vulkantools dxc cdl; do
  t_assert_contains "${_HOST_SRC}" "${_c}" \
    "a name missing here takes the CHECKOUT with it, and the row then skips without being counted"
done

t_case "vulkantools gets Qt6, the raw loader path and the config-package dirs"
_target_sources VulkanTools
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "CMAKE -S SDK/source/VulkanTools -B TMP/vulkantools-aarch64"
t_assert_contains "${_out}" "-DQT_HOST_PATH=/usr" "vkconfig-gui is Qt6, same split as the caps viewer"
t_assert_contains "${_out}" "-DCMAKE_REQUIRE_FIND_PACKAGE_Qt6=TRUE" \
  "upstream's find_package(Qt6 QUIET) drops the configurator with a message() and exits 0: the row would count as BUILT while shipping no vkconfig"
t_assert_contains "${_out}" "-DVULKAN_LOADER_INSTALL_DIR=SDK/aarch64"
t_assert_contains "${_out}" "-DJSONCPP_INSTALL_DIR=SDK/aarch64 -DVALIJSON_INSTALL_DIR=SDK/aarch64"
t_assert_contains "${_out}" "-DSDK_VERSION=" "the vendor passes it; unset it labels the build wrongly"

t_case "the crash diagnostic layer gets glslang and yaml-cpp from the target prefix"
_target_sources CrashDiagnosticLayer
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "-DGLSLANG_INSTALL_DIR=SDK/aarch64 -DYAML_CPP_INSTALL_DIR=SDK/aarch64" \
  "yaml-cpp is CDL's own dependency and has its own row above it"

t_case "dxc gets the vendor cache file and the HOST tblgens"
_target_sources DirectXShaderCompiler/cmake/caches DirectXShaderCompiler/build/bin
: > "${SDK}/source/DirectXShaderCompiler/cmake/caches/PredefinedParams.cmake"
for _g in llvm-tblgen clang-tblgen; do
  t_write_exec_stub "${SDK}/source/DirectXShaderCompiler/build/bin/${_g}"
done
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "-CSDK/source/DirectXShaderCompiler/cmake/caches/PredefinedParams.cmake" \
  "most of DXC's option set does not EXIST until the vendor cache file is read"
t_assert_contains "${_out}" "-DLLVM_TABLEGEN=SDK/source/DirectXShaderCompiler/build/bin/llvm-tblgen"
t_assert_contains "${_out}" "-DCLANG_TABLEGEN=SDK/source/DirectXShaderCompiler/build/bin/clang-tblgen" \
  "an LLVM 3.7 fork: both generators must EXECUTE on the build host"
t_assert_eq "0" "$(printf '%s' "${_out}" | grep -c SPIRV_WERROR || true)" \
  "DXC's own SPIRV-Tools copy keeps -Werror since SPIRV-Tools#6807"

t_case "dxc without host tblgens says so instead of passing an empty path"
_target_sources DirectXShaderCompiler
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "LOG dxc: no host tblgen at SDK/source/DirectXShaderCompiler/build/bin"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -e '-DLLVM_TABLEGEN' || true)"

# VK7: the vendor's own DXC prune; see docs/vulkan-foreign-arch-sdk.md#the-dxc-prune-mirrors-the-vendors-own
_dxc_installed() {
  mkdir -p "${SDK}/aarch64/include/clang/Basic" "${SDK}/aarch64/include/clang-c" \
           "${SDK}/aarch64/include/llvm/IR" "${SDK}/aarch64/include/llvm-c" \
           "${SDK}/aarch64/include/dxc" "${SDK}/aarch64/lib" "${SDK}/aarch64/bin"
  : > "${SDK}/aarch64/include/clang/Basic/Version.inc"
  : > "${SDK}/aarch64/include/clang-c/Index.h"
  : > "${SDK}/aarch64/include/llvm/IR/Module.h"
  : > "${SDK}/aarch64/include/llvm-c/Core.h"
  : > "${SDK}/aarch64/include/dxc/dxcapi.h"
  : > "${SDK}/aarch64/include/dxc/WinAdapter.h"
  local _l
  for _l in libdxil.so libLLVMDxilHash.a libLLVMDxilValidation.a libdxcvalidator.a \
            libdxcompiler.so libLLVMDxilContainer.a libclangSPIRV.a libLLVMSupport.a; do
    : > "${SDK}/aarch64/lib/${_l}"
  done
  : > "${SDK}/aarch64/bin/dxc"
}
_present() { test -e "${SDK}/aarch64/$1" && echo kept || echo gone; }

t_case "the four DXC include trees and four libs the vendor prunes are dropped"
_target_sources DirectXShaderCompiler
_dxc_installed
_out="$(_trace 0 0)"
t_assert_contains "${_out}" "LOG Pruning the DXC non-SDK files LunarG prunes from its own tarball under SDK/aarch64"
for _p in include/clang include/clang-c include/llvm include/llvm-c \
          lib/libdxil.so lib/libLLVMDxilHash.a lib/libLLVMDxilValidation.a lib/libdxcvalidator.a; do
  t_assert_eq "gone" "$(_present "${_p}")" \
    "${_p} is in clean_nonsdk_files' BUILD_DXC arm; the amd64 tarball has never carried it"
done
t_assert_contains "${_out}" "EXIT 0"

t_case "everything the vendor KEEPS from the same install survives"
for _p in include/dxc/dxcapi.h include/dxc/WinAdapter.h bin/dxc lib/libdxcompiler.so \
          lib/libLLVMDxilContainer.a lib/libclangSPIRV.a lib/libLLVMSupport.a; do
  t_assert_eq "kept" "$(_present "${_p}")" \
    "amd64 ships this (lib/ 118 vs 52 on 2026-09-09); pruning it swaps one asymmetry for another"
done

t_case "the prune runs AFTER the row that installs them, or it deletes nothing"
t_assert_eq "_vulkan_target_build_sdk_rest _vulkan_target_prune_nonsdk_dxc _vulkan_target_verdict" \
  "$(awk '/^_build_vulkan_targets\(\) \{/,/^\}/' "${VULKAN_SH}" \
     | sed -n 's/^  \(_vulkan_target_\(build_sdk_rest\|prune_nonsdk_dxc\|verdict\)\) .*/\1/p' \
     | tr '\n' ' ' | sed 's/ $//')" \
  "dxc is the LAST table row; a prune ahead of it is a no-op that still reports success"

t_case "a prefix where dxc did not land is left alone"
_fixture empty
mkdir -p "${SDK}/x86_64/include/vulkan" "${SDK}/aarch64/include/llvm" "${SDK}/aarch64/lib"
: > "${SDK}/x86_64/include/vulkan/vulkan.h"
: > "${SDK}/aarch64/include/llvm/IR.h"
: > "${SDK}/aarch64/lib/libdxil.so"
_out="$(_trace 0 0)"
t_assert_eq "kept" "$(_present include/llvm/IR.h)" \
  "include/dxc/dxcapi.h is the marker that this prefix IS a dxc install; /opt/llvm-target carries a 41 MB include/llvm of its own"
t_assert_eq "kept" "$(_present lib/libdxil.so)"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -e 'Pruning the DXC' || true)"

# Component failures behind the VK2 routes; see docs/vulkan-foreign-arch-sdk.md
t_case "every target-side SDK component is built PIC"
t_assert_contains "$(awk '/^_cross_build_sdk_component\(\) \{/,/^\}/' "${VULKAN_SH}")" \
  "-DCMAKE_POSITION_INDEPENDENT_CODE=ON" \
  "jsoncpp_static inherits no PIC from jsoncpp_object, so libjsoncpp.a could not go into libVkLayer_khronos_profiles.so: R_AARCH64_ADR_PREL_PG_HI21"

t_case "the GL header family is bridged into the cross include dir, not just X11/xcb"
_bridge="$(grep -e 'for entry in X11 xcb' "${VULKAN_SH}")"
for _h in GL KHR EGL; do
  t_assert_contains "${_bridge}" "${_h}" \
    "gfxreconstruct finds the target LIBS but not the headers; GL/gl.h includes <KHR/khrplatform.h>, so KHR is not optional"
done

t_case "slang gets the vendor's between-build-and-install copy step"
_target_sources slang slang/build/generators/Release/bin
t_write_exec_stub "${SDK}/source/slang/build/generators/Release/bin/slang-embed"
t_assert_contains "$(awk '/^_vulkan_target_dynamic_args\(\) \{/,/^\}/' "${VULKAN_SH}")" \
  "copy-gfx-slang-modules" \
  "./vulkansdk build_slang() copies gfx.slang and slang.slang between --build and --install; the generic helper had no such step"
t_assert_contains "$(awk '/^_cross_build_sdk_component\(\) \{/,/^\}/' "${VULKAN_SH}")" \
  '--target "${_t}"' \
  "and the helper has to actually drive them, between build and install"

t_case "slang keeps WebGPU where Dawn has a prebuilt, and drops it where it does not"
# slang-rhi's Dawn prebuilts exist for x86_64/aarch64 only, and any other arch FATAL_ERRORs unless the URL is defined.
_slangargs() {
  ( eval "$(awk '/^_vulkan_target_dynamic_args\(\) \{/,/^\}/' "${VULKAN_SH}")"
    log() { :; }
    local -a _o=(); local -a _xbuild_extra_targets=()
    _vulkan_target_dynamic_args slang SDK SDK/"$2" "$1" _o
    printf '%s ' "${_o[@]}" )
}
t_assert_eq "" "$(_slangargs aarch64-linux-gnu aarch64 | grep -oe 'SLANG_RHI_ENABLE_WGPU=OFF' || true)" \
  "aarch64 HAS a Dawn prebuilt -- turning WebGPU off there would be a regression"
t_assert_contains "$(_slangargs riscv64-linux-gnu riscv64)" "-DSLANG_RHI_ENABLE_WGPU=OFF" \
  "no riscv64 Dawn binary exists upstream"
t_assert_contains "$(_slangargs riscv64-linux-gnu riscv64)" "-DSLANG_RHI_DAWN_URL=" \
  "the URL-default block runs even with the backend off; defining it is what skips the FATAL_ERROR"

t_case "no SDK component is skipped for the target arch -- amd64 is the reference"
# Code only: a comment in the component list names riscv64, which this case must not read.
_bcsrc="$(awk '/^_vulkan_build_components\(\) \{/,/^\}/' "${VULKAN_SH}" | grep -ve '^[[:space:]]*#')"
t_assert_eq "" "$(printf '%s\n' "${_bcsrc}" | grep -e '_vulkan_skip' || true)" \
  "an arch-keyed skip table is exactly what cost riscv64 slang"
t_assert_eq "" "$(printf '%s\n' "${_bcsrc}" | grep -e 'riscv64' || true)" \
  "no arch name may appear in the component selection at all"
for _c in vulkan-tools gfxreconstruct vcv slang; do
  t_assert_contains "${_bcsrc}" "${_c}" "every arch builds ${_c}"
done

t_case "gfxreconstruct is configured the way ./vulkansdk configures it"
# OpenXR's bundled older jsoncpp compiles against our newer header and fails; the vendor disables OpenXR too.
_gfxrow="$(grep -e '^gfxreconstruct|' "${VULKAN_SH}")"
for _f in GFXRECON_ENABLE_OPENXR=OFF D3D12_SUPPORT=OFF GFXRECON_TOCPP_SUPPORT=OFF \
          GFXRECON_INCLUDE_TEST_APPS=OFF; do
  t_assert_contains "${_gfxrow}" "${_f}" "./vulkansdk build_gfxreconstruct() passes it; the cross row must not diverge"
done

t_case "the extra-target list is RESET per component, or it leaks across rows"
t_assert_contains "$(awk '/^_vulkan_target_dynamic_args\(\) \{/,/^\}/' "${VULKAN_SH}")" \
  "_xbuild_extra_targets=()" \
  "the table is walked in one loop; without a reset slang's target would be driven for every component after it"

# Dropped in the RUN that produced it, so no downstream layer carries the build tree.
_prune() {
  (
    set -euo pipefail
    eval "${_FNS}"
    log() { printf 'LOG %s\n' "$*"; }
    unset SUDO
    _vulkan_prune_sdk_sources "$1"
    printf 'EXIT %s\n' "$?"
  ) 2>&1 | sed "s#${SDK}#SDK#g"
}

t_case "the SDK source tree is pruned, the host prefix the SDK stage still uses is not"
_fixture full
_out="$(_prune "${SDK}")"
t_assert_contains "${_out}" "LOG Pruning the Vulkan SDK build tree at SDK/source"
t_assert_ok test '!' -e "${SDK}/source"
t_assert_ok test -d "${SDK}/x86_64"
t_assert_contains "${_out}" "EXIT 0"

t_case "no source/ prunes to a no-op that errexit does not turn into an abort"
_fixture empty
mkdir -p "${SDK}/x86_64"
_out="$(_prune "${SDK}")"
t_assert_eq "" "$(printf '%s\n' "${_out}" | grep -e '^LOG Pruning')" "nothing to prune must log nothing"
t_assert_contains "${_out}" "EXIT 0" "the directory guard must absorb the miss under errexit"

t_case "the cross install prunes AFTER _build_vulkan_targets consumed the sources"
_XSRC="$(awk '/^_build_vulkan_sdk_cross\(\) \{/,/^\}/' "${VULKAN_SH}")"
t_assert_contains "${_XSRC}" '_vulkan_prune_sdk_sources "${target_dir}"' \
  "the prune is unreachable unless the cross install calls it"
t_assert_eq "targets prune" \
  "$(printf '%s\n' "${_XSRC}" | sed -n 's/.*_build_vulkan_targets .*/targets/p; s/.*_vulkan_prune_sdk_sources .*/prune/p' | tr '\n' ' ' | sed 's/ $//')" \
  "pruning before the targets build would delete the loader/SPIRV-Tools/glslang sources"

# A hardcoded /tmp left 5 of 35 assertions un-normalised under an override.
if [ -z "${VULKAN_TMPDIR_CASE:-}" ]; then
  t_case "the whole suite still passes with TMPDIR pointed elsewhere"
  _alt="$(mktemp -d)"
  t_assert_ok env "TMPDIR=${_alt}" VULKAN_TMPDIR_CASE=1 bash "${TESTS_DIR}/$(basename "${BASH_SOURCE[0]}")"
  rm -rf "${_alt}"
fi

# Host tools must not see the cross pkg-config path: a target LIBRARY_DIRS hint becomes an absolute path ld cannot skip.
_pkgconf_env() {
  bash -c '
    set -u
    cross_build_is_active() { return 0; }
    cross_pkg_config_libdir() { printf "/usr/%s/lib/pkgconfig:/usr/lib/%s/pkgconfig" "$1" "$1"; }
    log() { :; }
    dpkg-architecture() { printf "x86_64-linux-gnu"; }
    '"$(sed -n '/^_vulkan_setup_cross_pkgconfig()/,/^}/p' "${VULKAN_SH}")"'
    _vulkan_setup_cross_pkgconfig aarch64-linux-gnu
    printf "CROSS=%s\nHOST=%s\n" "${PKG_CONFIG_LIBDIR}" "${VULKAN_HOST_PKG_CONFIG_LIBDIR}"' 2>&1
}

t_case "the cross path leads with the target triplet -- that is what it is for"
t_assert_contains "$(_pkgconf_env | sed -n 's/^CROSS=//p')" "aarch64-linux-gnu" \
  "the target build must find the target's modules first"

t_case "the HOST half is exported separately and names no target triplet"
_host_half="$(_pkgconf_env | sed -n 's/^HOST=//p')"
t_assert_eq "0" "$(printf '%s' "${_host_half}" | grep -c aarch64-linux-gnu || true)" \
  "a host tool searching here is how vulkaninfo got an absolute aarch64 libxcb"
t_assert_contains "${_host_half}" "pkgconfig" "it still has to be a real search path"

t_case "the host swap is applied and then undone around the host SDK build"
_run_src="$(sed -n '/^_vulkan_run_vulkansdk()/,/^}/p' "${VULKAN_SH}")"
t_assert_contains "${_run_src}" "_vulkan_pkgconfig_use_host" \
  "the host build must not inherit the cross search path"
t_assert_contains "${_run_src}" "_vulkan_pkgconfig_restore" \
  "and the cross value has to come back for the target build that follows"

t_case "./vulkansdk gets the gcc and g++ on PATH by name, also through sudo, and the cross pair comes back"
_host="$(mktemp -d)"
mkdir "${_host}/bin"
for _c in gcc g++ ../vulkansdk; do t_write_exec_stub "${_host}/bin/${_c}"; done
echo 'echo "during=$CC $CXX $1 $2"' >> "${_host}/vulkansdk"
for _sudo in "" _strict_sudo; do
  _seen="$(cd "${_host}" && PATH="${_host}/bin:${PATH}" JOBS=1 SUDO="${_sudo}" bash -c '
    set -euo pipefail; CC=cross-gcc CXX=cross-g++
    _vulkan_pkgconfig_use_host() { :; }; _vulkan_pkgconfig_restore() { :; }
    _vulkan_prepare_sdk_sources() { echo "sources=${1##*/}"; }; _vulkan_build_host_generators() { echo "generators=${CC##*/}"; }
    _strict_sudo() {
      local names n kept=(); IFS=, read -r -a names <<< "${1#--preserve-env=}"; shift
      for n in "${names[@]}"; do kept+=("${n}=${!n-}"); done
      env -i "${kept[@]}" "$@"
    }
    '"${_run_src}"'
    _vulkan_run_vulkansdk glslang; echo "after=${CC} ${CXX}"' 2>&1)"
  t_assert_eq "during=${_host}/bin/gcc ${_host}/bin/g++ --skip-deps --skip-building
sources=source
generators=gcc
after=cross-gcc cross-g++" "${_seen}" "SUDO='${_sudo}'"
done

t_case "only the two generators are built for the host, and a missing one stops the stage"
_gen_src="$(t_fn_src "${VULKAN_SH}" _vulkan_build_host_generator)
$(t_fn_src "${VULKAN_SH}" _vulkan_build_host_generators)"
# _generators <tool that never appears>: a cmake that prints its builds and makes the tools.
_generators() {
  rm -rf "${_host}/src"
  LOST="$1" JOBS=3 SUDO="" bash -c '
    set -euo pipefail; eval "$1"; log() { :; }; warn() { echo "WARN $*"; }
    cmake() {
      if [ "$1" != --build ]; then case "$*" in *DirectX*COPY_GENERATED_SOURCES=ON*) echo "dxc copies" ;; esac; return 0; fi
      echo "${2#"${SRC}/"} ${*:3}"
      for t in generators/Release/bin/slang-bootstrap bin/clang-tblgen; do
        [ "${t##*/}" = "${LOST}" ] || { mkdir -p "$2/${t%/*}"; printf "#!/bin/sh\n" > "$2/$t"; chmod +x "$2/$t"; }
      done
    }
    SRC="$2"; _vulkan_build_host_generators "$2" && echo BUILT || echo STOPPED' _ "${_gen_src}" "${_host}/src" 2>&1
}
t_assert_eq "slang/build -j 3 --target all-generators
dxc copies
DirectXShaderCompiler/build -j 3 --target llvm-tblgen clang-tblgen
BUILT" "$(_generators none)"
t_assert_contains "$(_generators slang-bootstrap)" "STOPPED" "the target build would run an arm64 slang-bootstrap: exit 127"
t_assert_contains "$(_generators clang-tblgen)" "no bin/clang-tblgen after the build"

t_case "the checkouts get the vendor's own edits, which it makes only when it builds"
mkdir -p "${_host}/co/shaderc/src/third_party" "${_host}/co/volk"
printf 'import pathlib\npathlib.Path("fetched").touch()\n' > "${_host}/co/shaderc/update_shaderc_sources.py"
printf 'install(x $<NOT:${SKIP_GLSLANG_INSTALL}>)\n' > "${_host}/co/shaderc/src/third_party/CMakeLists.txt"
printf 'inc($<INSTALL_INTERFACE:include>)\n' > "${_host}/co/volk/CMakeLists.txt"
bash -c 'set -euo pipefail; SUDO=""; eval "$1"; _vulkan_prepare_sdk_sources "$2"' _ "$(t_fn_src "${VULKAN_SH}" _vulkan_prepare_sdk_sources)" "${_host}/co"
t_assert_eq "yes" "$([ -e "${_host}/co/shaderc/fetched" ] && echo yes)" "shaderc fetches its own third_party"
t_assert_eq "install(x OFF)" "$(cat "${_host}/co/shaderc/src/third_party/CMakeLists.txt")"
t_assert_eq 'inc($<INSTALL_INTERFACE:include/volk>)' "$(cat "${_host}/co/volk/CMakeLists.txt")"

t_case "the prerequisites hold every package ./vulkansdk would install, as it runs with --skip-deps"
# install_deps' Ubuntu list in SDK 1.4.370.0.
_prereqs=" $(sed -n '/host_packages=(/,/^  )/p' "${TESTS_DIR}/../02-toolchain/vulkan-install.sh" | tr '\n' ' ') "
for _p in libglm-dev cmake libxcb-dri3-0 libxcb-present0 libpciaccess0 libpng-dev libxcb-keysyms1-dev libxcb-dri3-dev \
  libx11-dev g++ gcc libwayland-dev libxrandr-dev libxcb-randr0-dev libxcb-ewmh-dev git python-is-python3 bison \
  libx11-xcb-dev liblz4-dev libzstd-dev ocaml-core ninja-build pkg-config libxml2-dev wayland-protocols python3-jsonschema \
  clang-format qtbase5-dev qt6-base-dev libxcb-glx0-dev qt6-wayland-dev python3-venv; do
  t_assert_contains "${_prereqs}" " ${_p} "
done

t_case "the swap actually replaces the path, and the restore puts it back"
_swapped="$(bash -c '
  set -u
  log() { :; }
  '"$(sed -n '/^_vulkan_pkgconfig_use_host()/,/^}/p' "${VULKAN_SH}")"'
  '"$(sed -n '/^_vulkan_pkgconfig_restore()/,/^}/p' "${VULKAN_SH}")"'
  export PKG_CONFIG_LIBDIR=/cross/aarch64-linux-gnu/pkgconfig
  export PKG_CONFIG_SYSROOT_DIR=/ PKG_CONFIG_ALLOW_CROSS=1
  VULKAN_HOST_PKG_CONFIG_LIBDIR=/host/pkgconfig
  _saved=$PKG_CONFIG_LIBDIR
  _vulkan_pkgconfig_use_host
  printf "during=%s sysroot=%s\n" "${PKG_CONFIG_LIBDIR}" "${PKG_CONFIG_SYSROOT_DIR:-unset}"
  _vulkan_pkgconfig_restore "$_saved" "/" "1"
  printf "after=%s\n" "${PKG_CONFIG_LIBDIR}"' 2>&1)"
t_assert_contains "${_swapped}" "during=/host/pkgconfig" "the host build searches the host half only"
t_assert_contains "${_swapped}" "sysroot=unset" "a cross sysroot has no meaning for a host tool"
t_assert_contains "${_swapped}" "after=/cross/aarch64-linux-gnu/pkgconfig" \
  "the target build that follows still needs the cross path"

t_case "a Vulkan component configures with the pinned launcher, and a replaced one stops the build"
_pin_src="$(t_fn_src "${TESTS_DIR}/../01-core/cmake-cache-linker.sh" append_cmake_compiler_cache_pin)
$(t_fn_src "${TESTS_DIR}/../01-core/cmake-cache-linker.sh" cmake_assert_configured_entries)
$(t_fn_src "${TESTS_DIR}/../01-core/cmake-cache-linker.sh" cmake_assert_compiler_cache_pin)
$(sed -n '/^_vulkan_native_host_link_args() {/,/^}/p' "${VULKAN_SH}")
$(sed -n '/^_cross_build_sdk_component() {/,/^}/p' "${VULKAN_SH}")"
# _component <launcher the configure records>: one component, with a cmake that writes what it was told, or what a FORCE left.
_component() {
  CMAKE_CXX_COMPILER_LAUNCHER=/l/sccache-launcher.sh RECORD="$1" bash -c '
    set -euo pipefail
    eval "$1"
    log() { :; }; err() { printf "ERR %s\n" "$*"; exit 9; }
    compute_jobs() { echo 1; }; build_arch_oci() { echo amd64; }; arch_deb_multiarch_triplet_for() { echo x86_64-linux-gnu; }
    _xbuild_triplet=aarch64-linux-gnu _xbuild_proc=aarch64 _xbuild_cc=cc _xbuild_cxx=c++ SUDO=""
    cmake() {
      if [ "$1" = -S ]; then
        printf "CONFIGURE %s\n" "$*"; mkdir -p "$4"
        printf "CMAKE_C_COMPILER_LAUNCHER:STRING=%s\nCMAKE_CXX_COMPILER_LAUNCHER:STRING=%s\n" "${RECORD}" "${RECORD}" > "$4/CMakeCache.txt"
      fi
      return 0
    }
    _cross_build_sdk_component /src glslang-aarch64 && printf "BUILT\n"' _ "${_pin_src}" 2>&1
}
_out="$(_component /l/sccache-launcher.sh)"
t_assert_contains "${_out}" "-DCCACHE_BINARY=/l/sccache-launcher.sh" "the configure carries the pin"
t_assert_contains "${_out}" "BUILT"
_rc=0; _out="$(_component /usr/bin/ccache)" || _rc=$?
t_assert_eq "9" "${_rc}" "${_out}"
t_assert_contains "${_out}" "ERR glslang-aarch64: the Vulkan component does not compile through /l/sccache-launcher.sh"

t_case "the host generators get the resolved launcher"
_cross_src="$(sed -n '/^_build_vulkan_sdk_cross() {/,/^}/p' "${VULKAN_SH}")"
t_assert_contains "${_cross_src}" "_vulkan_export_compiler_cache || return \$?
    _vulkan_run_vulkansdk" "their cmake reads the launchers from the environment"
_exported="$(bash -c '
  '"$(sed -n '/^_vulkan_export_compiler_cache() {/,/^}/p' "${VULKAN_SH}")"'
  log() { :; }; warn() { printf "WARN %s\n" "$*"; }
  compiler_cache_launcher_env() { :; }; compiler_cache_launcher() { printf /l/sccache-launcher.sh; }
  _vulkan_export_compiler_cache; printf "%s|%s\n" "${CMAKE_C_COMPILER_LAUNCHER}" "${CMAKE_CXX_COMPILER_LAUNCHER}"' 2>&1)"
t_assert_eq "/l/sccache-launcher.sh|/l/sccache-launcher.sh" "${_exported}"

t_summary
