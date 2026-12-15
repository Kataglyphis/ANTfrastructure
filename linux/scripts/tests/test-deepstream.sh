#!/usr/bin/env bash
# deepstream.sh's pins, refusals and component list, and deepstream-verify.sh's verdicts; no download, no GPU.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
DS="${TESTS_DIR}/../05-frameworks/deepstream.sh"
DSV="${TESTS_DIR}/../05-frameworks/deepstream-verify.sh"
PAY="${TESTS_DIR}/../06-packaging/copy-media-payloads.sh"
ENVF="${TESTS_DIR}/../01-core/versions.env"
_T="$(mktemp -d)"
trap 'rm -rf "${_T}"' EXIT

# _ds <snippet> [VAR=value...]: deepstream.sh sourced (main does not run), the real pins loaded, then the snippet.
_ds() {
  local snippet="$1"; shift
  # The fixtures model an amd64 target, so a test on an arm64 host must not take its host's arch.
  env TARGET_ARCH=amd64 "$@" bash -c 'source "$1"; source "$2"; load_versions_env "$3"; eval "$4"' _ \
    "${DS}" "${TESTS_DIR}/../01-core/load-versions-env.sh" "${ENVF}" "${snippet}" 2>&1
}

t_case "the committed pins are all usable"
t_assert_eq "" "$(_ds ds_pin_problems)" "versions.env's DEEPSTREAM_* pins pass their own shape check"

t_case "a malformed or missing pin is refused, each by name"
t_assert_contains "$(_ds ds_pin_problems DEEPSTREAM_BINARIES_AMD64_SHA256=abc)" "DEEPSTREAM_BINARIES_AMD64_SHA256='abc' is not a 64-hex sha256"
t_assert_contains "$(_ds ds_pin_problems DEEPSTREAM_TRT_LIBNVINFER10_SHA256=" ")" "DEEPSTREAM_TRT_LIBNVINFER10_SHA256"
t_assert_contains "$(_ds ds_pin_problems DEEPSTREAM_COMMIT=v9.1.0)" "DEEPSTREAM_COMMIT='v9.1.0' is not a 40-hex commit"
t_assert_contains "$(_ds ds_pin_problems DEEPSTREAM_TENSORRT_VERSION=11.3.0.99)" "is not a TensorRT 10 version" \
  "DeepStream 9.1 links libnvinfer.so.10; the variant's TensorRT 11 pin must not leak in"
t_assert_contains "$(_ds ds_pin_problems DEEPSTREAM_VERSION=latest)" "DEEPSTREAM_VERSION='latest' is not X.Y.Z"
t_assert_fails env DEEPSTREAM_COMMIT=bad bash -c 'source "$1"; ds_load_pins' _ "${DS}"

t_case "the paths and URLs follow the pins"
t_assert_eq "/opt/nvidia/deepstream/deepstream-9.1 /opt/nvidia/deepstream/tensorrt-10.16.1.11" "$(_ds 'echo "$(ds_root) $(ds_trt_prefix)"')"
t_assert_eq "https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2404/x86_64/libnvinfer10_10.16.1.11-1+cuda13.2_amd64.deb" \
  "$(_ds 'ds_trt_deb_url libnvinfer10')"
t_assert_eq "6" "$(_ds 'ds_trt_debs | awk "NF==2 && length(\$2)==64" | wc -l')" "six debs, each with a sha256"

t_case "amd64 always, arm64 only with the staged SBSA libraries, and only the nvidia variant"
t_assert_eq "" "$(_ds 'ds_arch_problem amd64')"
t_assert_contains "$(_ds 'ds_arch_problem arm64' DS_SBSA_DIR="${_T}/no-sbsa")" "libnvbufsurface.so.1.0.0 is not staged: run linux/scripts/05-frameworks/stage-deepstream-sbsa.sh"
t_assert_contains "$(_ds 'ds_arch_problem riscv64')" "no runtime for 'riscv64'"
mkdir -p "${_T}/sbsa"
for f in libnvbufsurface.so.1.0.0 libnvbufsurftransform.so.1.0.0 libnvdsbufferpool.so libgstnvdsseimeta.so.1.0.0; do printf '%s' "${f}" > "${_T}/sbsa/${f}"; done
_SBSA_PINS=(DEEPSTREAM_SBSA_LIBNVBUFSURFACE_SHA256="$(printf 'libnvbufsurface.so.1.0.0' | sha256sum | cut -d' ' -f1)"
  DEEPSTREAM_SBSA_LIBNVBUFSURFTRANSFORM_SHA256="$(printf 'libnvbufsurftransform.so.1.0.0' | sha256sum | cut -d' ' -f1)"
  DEEPSTREAM_SBSA_LIBNVDSBUFFERPOOL_SHA256="$(printf 'libnvdsbufferpool.so' | sha256sum | cut -d' ' -f1)"
  DEEPSTREAM_SBSA_LIBGSTNVDSSEIMETA_SHA256="$(printf 'libgstnvdsseimeta.so.1.0.0' | sha256sum | cut -d' ' -f1)")
t_assert_eq "" "$(_ds 'ds_arch_problem arm64' DS_SBSA_DIR="${_T}/sbsa" "${_SBSA_PINS[@]}")" "the pinned bytes, all four staged: arm64 builds"
# nvmultistream2 (the new nvstreammux) and the SEI serialization link it; neither arm64 artefact of NVIDIA's ships it outside the SBSA container.
t_assert_contains "$(_ds 'ds_sbsa_libs' )" "libgstnvdsseimeta.so.1.0.0 DEEPSTREAM_SBSA_LIBGSTNVDSSEIMETA_SHA256" "the SEI metadata library is the fourth staged SBSA copy"
printf 'tampered' > "${_T}/sbsa/libnvdsbufferpool.so"
t_assert_contains "$(_ds 'ds_arch_problem arm64' DS_SBSA_DIR="${_T}/sbsa" "${_SBSA_PINS[@]}")" "libnvdsbufferpool.so is not the pinned DEEPSTREAM_SBSA_LIBNVDSBUFFERPOOL_SHA256" \
  "other bytes under the pinned name are refused, not shipped"
printf 'libnvdsbufferpool.so' > "${_T}/sbsa/libnvdsbufferpool.so"
t_assert_contains "$(_ds ds_pin_problems DEEPSTREAM_SBSA_IMAGE=nvcr.io/nvidia/deepstream:9.1-triton-sbsa-dgx-spark)" "is not an image reference pinned by digest" \
  "a tag can move; the container the libraries came from is named by digest"
t_assert_contains "$(_ds ds_pin_problems DEEPSTREAM_TRT_LIBNVINFER10_ARM64_SHA256=zz)" "DEEPSTREAM_TRT_LIBNVINFER10_ARM64_SHA256='zz' is not a 64-hex sha256"

t_case "the arm64 route: Jetson's runtime asset, the sbsa TensorRT debs, the aarch64 multiarch dir and TARGET_DEVICE"
t_assert_eq "deepstream-binaries-x86_9.1.0_amd64.deb x86_64-linux-gnu x86_64" "$(_ds 'echo "$(ds_runtime_asset) $(ds_multiarch) $(ds_target_device)"' TARGET_ARCH=amd64)"
t_assert_eq "deepstream-binaries-aarch64_9.1.0_arm64.deb aarch64-linux-gnu aarch64" "$(_ds 'echo "$(ds_runtime_asset) $(ds_multiarch) $(ds_target_device)"' TARGET_ARCH=arm64)"
t_assert_eq "https://developer.download.nvidia.com/compute/cuda/repos/ubuntu2404/sbsa/libnvinfer10_10.16.1.11-1+cuda13.2_arm64.deb" \
  "$(_ds 'ds_trt_deb_url libnvinfer10' TARGET_ARCH=arm64)"
t_assert_eq "$(sed -n 's/^DEEPSTREAM_TRT_LIBNVINFER10_ARM64_SHA256=//p' "${ENVF}")" "$(_ds 'ds_trt_pin LIBNVINFER10' TARGET_ARCH=arm64)" "arm64 reads the _ARM64 pin"
t_assert_eq "$(sed -n 's/^DEEPSTREAM_TRT_LIBNVINFER10_SHA256=//p' "${ENVF}")" "$(_ds 'ds_trt_pin LIBNVINFER10' TARGET_ARCH=amd64)" "amd64 keeps its own"
t_assert_eq "6" "$(_ds 'ds_trt_debs | awk "NF==2 && length(\$2)==64" | wc -l' TARGET_ARCH=arm64)" "six arm64 debs, each with a sha256"
t_assert_eq "$(sed -n 's/^DEEPSTREAM_BINARIES_ARM64_SHA256=//p' "${ENVF}")" "$(_ds ds_runtime_asset_sha TARGET_ARCH=arm64)"
t_assert_contains "$(t_fn_src "${DS}" ds_stage_runtime_deb)" 'ds_stage_sbsa_libs' "the Jetson .deb is overlaid with the staged libraries"
t_assert_contains "$(t_fn_src "${DS}" ds_build_component)" 'TARGET_DEVICE=${DS_TARGET_DEVICE}' "the Makefiles read gcc -dumpmachine, which names the build host"

t_case "a cross build keeps each Makefile's compiler kind and swaps in the target toolchain"
_mfx() { printf '%s\n' "$1" > "${_T}/Makefile"; DS_CROSS_CC=aarch64-linux-gnu-gcc DS_CROSS_CXX=aarch64-linux-gnu-g++ bash -c 'source "$1"; ds_component_compiler "$2" "$3" /c.h' _ "${DS}" "${_T}/Makefile" "$2"; }
t_assert_eq "aarch64-linux-gnu-gcc -include /c.h" "$(_mfx 'CXX:= gcc' CXX)" "gstnvcustomhelper's C stays C: no C++-only flag for the cross gcc"
t_assert_eq "aarch64-linux-gnu-g++ -std=c++14 -include /c.h -Wno-error=non-c-typedef-for-linkage" "$(_mfx 'CXX=g++ -std=c++14' CXX)"
t_assert_eq "aarch64-linux-gnu-gcc -include /c.h" "$(_mfx 'SRCS:= a.cpp' CC)" "make's default cc becomes the cross gcc"
t_assert_contains "$(t_fn_src "${DS}" ds_cross_setup)" 'cuda_cross_load' "the gpu stage's CUDA cross target is loaded before any nvcc runs"
# The cross GCC's sysroot is /usr/<triplet>, so apt's :arm64 headers under /usr/include are invisible without these; the first SBSA media build (2026-11-05) died on zconf.h.
t_assert_contains "$(t_fn_src "${DS}" ds_cross_setup)" 'DS_CROSS_SYSFLAGS="-idirafter /usr/include/${multiarch} -idirafter /usr/include -L/usr/lib/${multiarch}"' "the target's multiarch headers and libs, lowest priority as cross-meson gives them"
t_assert_contains "$(t_fn_src "${DS}" ds_cross_setup)" 'DS_CROSS_CC="${CC} ${DS_CROSS_SYSFLAGS}" DS_CROSS_CXX="${CXX} ${DS_CROSS_SYSFLAGS}"' "on the compiler string every Makefile build (civetweb, the components) receives"
t_assert_contains "$(t_fn_src "${DS}" ds_build_rest_server_deps)" "grep -n -B2 -A2 -e 'error' \"\${w}/civetweb.log\"" "a failed civetweb prints its error lines, not only a warning-filled tail"
# TARGET_DEVICE=aarch64 makes the Makefiles install into and link against L4T's /usr/lib/<triplet>/tegra (the second SBSA build died on the cp).
t_assert_contains "$(t_fn_src "${DS}" ds_build_components)" 'DS_CROSS_CC="${CC}${DS_CROSS_SYSFLAGS:+ ${DS_CROSS_SYSFLAGS}}"' "the component builds keep the sysflags ds_cross_setup chose"
t_assert_contains "$(t_fn_src "${DS}" ds_build_component)" '"LIB_INSTALL_DIR=${lib_dir}"' "every component installs into and rpaths DeepStream's lib dir, as on amd64"
t_assert_contains "$(t_fn_src "${DS}" ds_link_tegra_dir)" 'ln -sfn "$(ds_root)/lib" "${link}"' "the hard-coded -L tegra dir resolves to that lib dir for the build"
t_assert_contains "$(t_fn_src "${DS}" ds_build)" '${DS_TEGRA_LINK:+"${DS_TEGRA_LINK}"}' "and the link does not ship"
# Both arches' DeepStream steps hit sccache 0 of 109 times on 2026-11-05: the mktemp dir changed every line marker.
t_assert_contains "$(t_fn_src "${DS}" ds_build)" 'tmp="${TMPDIR:-/tmp}/deepstream-build"; rm -rf "${tmp}"; mkdir -p "${tmp}"' "the build tree has a fixed path, so sccache's hash repeats across runs"
# gst-dsexample's dsexample_lib Makefile spells gcc, so the fourth SBSA build archived an x86-64 object (2026-11-05).
t_assert_contains "$(t_fn_src "${DS}" ds_fetch_sources)" 'ds_patch_literal_compiler "${dir}/src/gst-plugins/gst-dsexample/dsexample_lib/Makefile"' "the patch runs on the fetched tree"
_mk="${_T}/dsexample.mk"; printf 'all:\n\tgcc -ggdb -c -o dsexample_lib.o -fPIC dsexample_lib.c\n\tar rcs libdsexample.a dsexample_lib.o\n' > "${_mk}"
bash -c 'ds_die() { echo "DIE: $*" >&2; exit 1; }; source <(sed -n "/^ds_patch_literal_compiler()/,/^}/p" "$1"); ds_patch_literal_compiler "$2"' _ "${DS}" "${_mk}"
t_assert_eq $'all:\n\t$(CC) -ggdb -c -o dsexample_lib.o -fPIC dsexample_lib.c\n\tar rcs libdsexample.a dsexample_lib.o' "$(cat "${_mk}")" "the literal gcc becomes \$(CC), which make hands the sub-make from the command line"
printf 'all:\n\t$(CC) -c x.c\n' > "${_mk}"
t_assert_eq "1" "$(bash -c 'ds_die() { echo "DIE: $*" >&2; exit 1; }; source <(sed -n "/^ds_patch_literal_compiler()/,/^}/p" "$1"); ( ds_patch_literal_compiler "$2" ) 2>/dev/null; echo $?' _ "${DS}" "${_mk}")" "a Makefile without the anchor fails loudly"
# nvll_osd links -lcuda; the amd64 route finds the stub through LIBRARY_PATH, which a cross GCC ignores (third SBSA build, 2026-11-05).
t_assert_contains "$(t_fn_src "${DS}" ds_build_components)" '[ -z "${DS_TARGET_DEVICE:-}" ] || DS_TRT_LINK_FLAGS+=" -L/usr/local/cuda-${DS_CUDA_VER}/lib64 -L/usr/local/cuda-${DS_CUDA_VER}/lib64/stubs"' \
  "the cross components get the target's CUDA lib dir and its libcuda stub as explicit -L"
# The first SBSA package stage (2026-11-05) found nvinfer linked libnvinfer.so.11: the sysflags' -L/usr/lib/<triplet> preceded the SDK's -L on the compiler word.
t_assert_contains "$(t_fn_src "${DS}" ds_build_components)" '[ -z "${DS_TARGET_DEVICE:-}" ] || { DS_CROSS_CC="${CC} ${DS_TRT_LINK_FLAGS} ${DS_CROSS_SYSFLAGS}"; DS_CROSS_CXX="${CXX} ${DS_TRT_LINK_FLAGS} ${DS_CROSS_SYSFLAGS}"; }' \
  "on a cross build the TensorRT 10 SDK's -L precedes the sysroot flags"
# The same stage found 105 unresolved sonames: the Jetson .deb's files carry no RUNPATH and NEED a bare libcufft.so.
t_assert_contains "$(t_fn_src "${DS}" ds_build)" '[ -z "${DS_TARGET_DEVICE:-}" ] || ds_sbsa_runpaths "$(ds_root)" "/usr/local/cuda-${DS_CUDA_VER}/lib64" "/usr/local/cuda-${DS_CUDA_VER%%-*}/lib64"' "the cross build sets the RUNPATHs the amd64 .deb carries, naming the target's CUDA lib dir and the host toolkit's"
# The third SBSA package stage (2026-11-06) found libcublas.so, libnppial.so and libnppist.so NEEDed bare too; the fourth found the staged arm64 runtime holds only cudart's dev link, and libnvdsgst_deepstream_bins.so unable to reach its nine sibling plugins without $ORIGIN.
mkdir -p "${_T}/rp/lib/gst-plugins" "${_T}/rp/bin" "${_T}/rp/cuda" "${_T}/rp/host"; : > "${_T}/rp/lib/libwith.so"; : > "${_T}/rp/lib/libbare.so.1.0.0"; : > "${_T}/rp/lib/gst-plugins/libcufft-user.so"; : > "${_T}/rp/lib/notalib.txt"
printf '#!/usr/bin/env bash\ncase "$2" in *libwith*) echo " 0x1d (RUNPATH) Library runpath: [/x]";; *cufft-user*) printf " 0x1 (NEEDED) Shared library: [%%s]\\n" libcufft.so libnvds_meta.so libcublas.so libcudart.so.13;; *cuda/libcufft.so) echo " 0xe (SONAME) Library soname: [libcufft.so.12]";; *host/libcublas.so) echo " 0xe (SONAME) Library soname: [libcublas.so.13]";; *cuda/*|*host/*) exit 1;; esac\n' > "${_T}/rp/bin/readelf"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "${PATCHELF_CALLS}"\n' > "${_T}/rp/bin/patchelf"; chmod +x "${_T}/rp/bin/"*
: > "${_T}/rp/calls"
_out="$(PATH="${_T}/rp/bin:${PATH}" PATCHELF_CALLS="${_T}/rp/calls" bash -c 'set -euo pipefail; ds_log() { echo "$*"; }; source <(sed -n "/^ds_sbsa_runpaths()/,/^}/p" "$1"); source <(sed -n "/^ds_sbsa_cuda_soname()/,/^}/p" "$1"); ds_sbsa_runpaths "$2" "$2/cuda" "$2/host"' _ "${DS}" "${_T}/rp")"
t_assert_eq $'--set-rpath $ORIGIN:'"${_T}"$'/rp/lib '"${_T}"$'/rp/lib/gst-plugins/libcufft-user.so\n--replace-needed libcufft.so libcufft.so.12 '"${_T}"$'/rp/lib/gst-plugins/libcufft-user.so\n--replace-needed libcublas.so libcublas.so.13 '"${_T}"$'/rp/lib/gst-plugins/libcufft-user.so\n--set-rpath $ORIGIN:'"${_T}"$'/rp/lib '"${_T}"$'/rp/lib/libbare.so.1.0.0' "$(cat "${_T}/rp/calls")" \
  "a file with a RUNPATH is left alone; the others get \$ORIGIN then the lib dir; a bare NEEDED takes the SONAME of the target view's dev link, else the host toolkit's; libnvds_meta.so has neither and stays"
t_assert_contains "${_out}" "RUNPATH \$ORIGIN:${_T}/rp/lib set on 2 files that carried none"
t_assert_eq "3" "$(DSV_ARCH=arm64 bash -c 'source "$1"; printf "%s\n" "${DSV_ALLOWED_MISSING[@]}" | grep -c libnvvpi' _ "${DSV}")" "arm64 excuses the three VPI consumers"
t_assert_eq "0" "$(DSV_ARCH=amd64 bash -c 'source "$1"; printf "%s\n" "${DSV_ALLOWED_MISSING[@]}" | grep -c libnvvpi' _ "${DSV}")" "amd64 does not: its .deb resolves VPI"
# The same stage reported the UCX, Maxine and bare-bufferpool excuses STALE: the Jetson .deb has none of those files, and its sparse4d NEEDs libnvdsbufferpool.so.1.0.0.
t_assert_eq "0" "$(DSV_ARCH=arm64 bash -c 'source "$1"; printf "%s\n" "${DSV_ALLOWED_MISSING[@]}" | grep -cE "libnvdsgst_ucx|libNVCVImage|\|libnvdsbufferpool\.so\|"' _ "${DSV}")" "arm64 excuses neither UCX nor Maxine nor the bare bufferpool name"
t_assert_eq "1" "$(DSV_ARCH=arm64 bash -c 'source "$1"; printf "%s\n" "${DSV_ALLOWED_MISSING[@]}" | grep -c "lib/libnvdsgst_sparse4d.so|libnvdsbufferpool.so.1.0.0|"' _ "${DSV}")" "arm64 excuses sparse4d's versioned bufferpool NEEDED"
t_assert_eq "4" "$(DSV_ARCH=amd64 bash -c 'source "$1"; printf "%s\n" "${DSV_ALLOWED_MISSING[@]}" | grep -cE "libnvdsgst_ucx|libNVCVImage|\|libnvdsbufferpool\.so\|"' _ "${DSV}")" "amd64 keeps its four"
t_assert_eq "0" "$(DSV_ARCH=amd64 bash -c 'source "$1"; printf "%s\n" "${DSV_ALLOWED_MISSING[@]}" | grep -c "libnvdsbufferpool.so.1.0.0"' _ "${DSV}")" "amd64's .deb resolves the versioned name"
# The SBSA container ships libnvdsbufferpool.so bare; staged under that name, nothing that NEEDs its SONAME resolved (the third SBSA package stage).
mkdir -p "${_T}/st/opt/deepstream-9.1/lib"
_out="$(_ds 'ds_log() { :; }; ds_stage_sbsa_libs; find "$(ds_root)/lib" -mindepth 1 -printf "%y %f %l\n" | LC_ALL=C sort' DS_SBSA_DIR="${_T}/sbsa" DS_OPT="${_T}/st/opt" "${_SBSA_PINS[@]}")"
t_assert_contains "${_out}" "f libnvdsbufferpool.so.1.0.0 " "the bufferpool is a regular file under its SONAME"
t_assert_contains "${_out}" "l libnvdsbufferpool.so libnvdsbufferpool.so.1.0.0" "with the unversioned link the Makefiles' -lnvdsbufferpool needs"
t_assert_contains "${_out}" "l libnvbufsurface.so libnvbufsurface.so.1.0.0" "the versioned files keep their links"
t_assert_eq "8" "$(printf '%s\n' "${_out}" | grep -c -e '\.so')" "four files, four links, nothing else"
t_assert_contains "$(sed -n '/^DS_BUILD_PACKAGES=(/,/^)/p' "${DS}")" 'zlib1g-dev' "zlib's dev package is named, not inherited"
t_assert_contains "$(t_fn_src "${DS}" ds_build_components)" 'ds_write_cuda_cross_view' "the Makefiles' /usr/local/cuda-\$(CUDA_VER) resolves to the target's headers and libs"
t_assert_contains "$(_ds ds_gate_problem ENABLE_NVIDIA=false)" "needs ENABLE_NVIDIA=true"
mkdir -p "${_T}/cuda/bin"; printf '#!/bin/sh\necho "Cuda compilation tools, release 13.4, V13.4.92"\n' > "${_T}/cuda/bin/nvcc"; chmod +x "${_T}/cuda/bin/nvcc"
t_assert_eq "" "$(_ds ds_gate_problem ENABLE_NVIDIA=true CUDA_HOME="${_T}/cuda")"
t_assert_contains "$(_ds ds_gate_problem ENABLE_NVIDIA=true CUDA_HOME="${_T}/nocuda")" "no nvcc"
t_assert_eq "13.4" "$(_ds ds_cuda_ver CUDA_HOME="${_T}/cuda")"

t_case "the components find /opt/gstreamer's pkg-config dir though the build stage exports none"
mkdir -p "${_T}/gst/lib/x86_64-linux-gnu/pkgconfig"
: > "${_T}/gst/lib/x86_64-linux-gnu/pkgconfig/gstreamer-1.0.pc"
t_assert_eq "${_T}/gst/lib/x86_64-linux-gnu/pkgconfig" "$(_ds ds_gst_pkgconfig_path GSTREAMER_PREFIX="${_T}/gst" PKG_CONFIG_PATH=)"
t_assert_eq "${_T}/gst/lib/x86_64-linux-gnu/pkgconfig:/a" "$(_ds ds_gst_pkgconfig_path GSTREAMER_PREFIX="${_T}/gst" PKG_CONFIG_PATH=/a)"
t_assert_contains "$(_ds ds_gst_pkgconfig_path GSTREAMER_PREFIX="${_T}/nogst")" "no gstreamer-1.0.pc under ${_T}/nogst/lib"
t_assert_eq "1" "$(grep -c 'PKG_CONFIG_PATH="$(ds_gst_pkgconfig_path)"' "${DS}")" "ds_build_components sets it before its first pkg-config"

t_case "the build stage's loader ranks /opt/gstreamer first, as the final image's 000-gstreamer.conf does"
mkdir -p "${_T}/ldconf"
_ds 'ldconfig() { :; }; ds_write_gst_ldconf' GSTREAMER_PREFIX="${_T}/gst" DS_LDCONF_DIR="${_T}/ldconf" >/dev/null
t_assert_eq "${_T}/gst/lib/x86_64-linux-gnu"$'\n'"${_T}/gst/lib" "$(cat "${_T}/ldconf/000-gstreamer.conf" 2>/dev/null)" \
  "without it ld.so took packagekit's distro 1.28 core, which refused nvinfer and five more 1.29 plugins (2026-10-10)"
t_assert_fails env GSTREAMER_PREFIX="${_T}/nogst" DS_LDCONF_DIR="${_T}/ldconf" bash -c 'source "$1"; ldconfig() { :; }; ds_write_gst_ldconf' _ "${DS}"
_BUILD="$(t_fn_src "${DS}" ds_build)"
t_assert_contains "${_BUILD}" 'ds_write_gst_ldconf' "ds_build writes it"
t_assert_eq "1" "$(printf '%s\n' "${_BUILD}" | awk '/ds_write_gst_ldconf/{g=NR} /deepstream-verify.sh/{v=NR} END{print (g && v && g<v) ? 1 : 0}')" "before the gates run"

t_case "the registration gate refuses a gst-inspect-1.0 that loads another GStreamer core"
mkdir -p "${_T}/bin-distro" "${_T}/bin-prefix"
for b in distro prefix; do printf '#!/bin/sh\n' > "${_T}/bin-${b}/gst-inspect-1.0"; done
printf '#!/bin/sh\necho "\tlibgstreamer-1.0.so.0 => /usr/lib/x86_64-linux-gnu/libgstreamer-1.0.so.0 (0x1)"\n' > "${_T}/bin-distro/ldd"
printf '#!/bin/sh\necho "\tlibgstreamer-1.0.so.0 => /opt/gstreamer/lib/x86_64-linux-gnu/libgstreamer-1.0.so.0 (0x1)"\n' > "${_T}/bin-prefix/ldd"
chmod +x "${_T}"/bin-*/*
_core() { PATH="${_T}/bin-$1:${PATH}" GSTREAMER_PREFIX=/opt/gstreamer bash -c 'source "$1"; dsv_check_gst_core; echo "fail=${dsv_fail}"' _ "${DSV}"; }
t_assert_contains "$(_core distro)" "gst-inspect-1.0 loads a GStreamer core outside /opt/gstreamer"
t_assert_contains "$(_core distro)" "fail=1"
t_assert_contains "$(_core prefix)" "fail=0"
t_assert_contains "$(t_fn_src "${DSV}" dsv_main)" 'dsv_check_gst_core' "the core check is a gate"

t_case "the component list: build.sh's order, minus the documented exclusions"
_S="${_T}/src"
for d in src/gst-utils/gstnvcustomhelper src/gst-utils/gst-nvdssr src/gst-utils/gstnvdscustomhelper src/utils/nvds_rest_server \
         src/utils/nvdsinfer src/utils/nvdsinferserver src/utils/nvds_msgapi/mqtt_protocol_adaptor \
         src/utils/nvds_msgapi/azure_protocol_adaptor/device_client src/utils/ds3d/dataloader/lidarsource \
         src/gst-plugins/gst-nvinfer src/gst-plugins/gst-nvinferserver src/gst-plugins/gst-nvdsudp \
         src/gst-plugins/gst-nvdspostprocess/postprocesslib_impl; do
  mkdir -p "${_S}/${d}"; : > "${_S}/${d}/Makefile"
done
mkdir -p "${_S}/src/utils/nvds_msgapi/azure_protocol_adaptor"
_LIST="$(_ds "ds_components ${_S}")"
t_assert_eq "src/gst-utils/gstnvcustomhelper" "$(printf '%s\n' "${_LIST}" | head -1)" "gst-utils first"
t_assert_eq "src/gst-plugins/gst-nvdspostprocess/postprocesslib_impl" "$(printf '%s\n' "${_LIST}" | tail -1)" "helper libraries last"
t_assert_eq "1" "$(printf '%s\n' "${_LIST}" | grep -cx src/utils/nvds_rest_server)" "nvds_rest_server once, with gst-utils"
for d in src/utils/nvdsinfer src/utils/nvds_msgapi/mqtt_protocol_adaptor src/utils/ds3d/dataloader/lidarsource src/gst-plugins/gst-nvinfer; do
  t_assert_contains "${_LIST}" "${d}" "${d} is built"
done
for d in src/utils/nvdsinferserver src/gst-plugins/gst-nvinferserver src/gst-plugins/gst-nvdsudp \
         src/utils/nvds_msgapi/azure_protocol_adaptor/device_client; do
  t_assert_eq "0" "$(printf '%s\n' "${_LIST}" | grep -cx "${d}")" "${d} is excluded"
  t_assert_ok bash -c 'source "$1"; ds_excluded_reason "$2" >/dev/null' _ "${DS}" "${d}"
done
t_assert_eq "0" "$(printf '%s\n' "${_LIST}" | grep -cx src/utils/nvds_msgapi/azure_protocol_adaptor)" "a dir without a Makefile is not a component"

t_case "each component keeps its Makefile's compilers; only C++ gets the C++-only flag"
_mf() { printf '%s\n' "$1" > "${_T}/Makefile"; bash -c 'source "$1"; ds_component_compiler "$2" "$3" /c.h' _ "${DS}" "${_T}/Makefile" "$2"; }
t_assert_eq "gcc -include /c.h" "$(_mf 'CXX:= gcc' CXX)" "gstnvcustomhelper compiles C with CXX:=gcc; g++ rejects its enum conversions"
t_assert_eq "g++ -std=c++14 -include /c.h -Wno-error=non-c-typedef-for-linkage" "$(_mf 'CXX=g++ -std=c++14 # comment' CXX)"
t_assert_eq "g++ -include /c.h -Wno-error=non-c-typedef-for-linkage" "$(_mf 'SRCS:= a.cpp' CXX)" "no CXX line means make's g++"
t_assert_eq "cc -include /c.h" "$(_mf 'SRCS:= a.cpp' CC)" "nvds_analytics compiles its C++ with make's default CC; it still needs the includes"
t_assert_eq "g++ -include /c.h" "$(_mf 'CC:= g++' CC)" "a Makefile that links with CC:=g++ keeps g++, or libstdc++ goes missing"

t_case "only GStreamer plugins may stay in gst-plugins/"
if command -v cc >/dev/null 2>&1 && command -v nm >/dev/null 2>&1; then
  mkdir -p "${_T}/gp"
  printf 'const void *gst_plugin_demo_get_desc(void) { return 0; }\n' > "${_T}/p.c"
  printf 'int helper(void) { return 1; }\n' > "${_T}/h.c"
  cc -shared -fPIC -o "${_T}/gp/libplugin.so" "${_T}/p.c" && cc -shared -fPIC -o "${_T}/gp/libhelper.so" "${_T}/h.c"
  t_assert_eq "${_T}/gp/libhelper.so" "$(bash -c 'source "$1"; dsv_non_plugins "$2"' _ "${DSV}" "${_T}/gp")" \
    "a helper .so is found; the registry scan would dlclose() it and crash the next plugin"
  # nm sorts by name, so thousands of symbols after the descriptor outlive a grep -q, which SIGPIPEs nm under pipefail.
  { printf 'const void *gst_plugin_big_get_desc(void) { return 0; }\n'; for i in $(seq 1 6000); do printf 'int zz_padding_after_the_descriptor_%05d(void) { return %d; }\n' "$i" "$i"; done; } > "${_T}/big.c"
  mkdir -p "${_T}/gp2"; cc -shared -fPIC -o "${_T}/gp2/libbig.so" "${_T}/big.c"
  t_assert_eq "" "$(bash -c 'set -o pipefail; source "$1"; dsv_non_plugins "$2"' _ "${DSV}" "${_T}/gp2")" \
    "libgstnvvideo4linux2.so was moved out of gst-plugins/ this way on 2026-10-01"
else
  t_needs "a C compiler and nm" false
fi

t_case "apt may not bring in a distro GStreamer"
_apt() { bash -c 'source "$1"; apt_update_retry() { "$@"; }; apt-get() { case " $* " in *" -s "*) printf "Inst %s (1 x)\n" $PULL;; esac; return 0; }; ds_apt_install libfoo-dev' _ "${DS}" 2>&1; }
t_assert_contains "$(PULL="libfoo-dev libgstreamer1.0-0" _apt)" "would install a distro GStreamer: libgstreamer1.0-0"
t_assert_eq "" "$(PULL="libfoo-dev libyaml-cpp0.8" _apt)" "a GStreamer-free plan installs"

t_case "ENABLE_DEEPSTREAM=false images must not carry the tree"
mkdir -p "${_T}/opt-present"
t_assert_fails bash -c 'source "$1"; DS_OPT="$2" ds_assert_absent' _ "${DS}" "${_T}/opt-present"
t_assert_ok bash -c 'source "$1"; DS_OPT="$2" ds_assert_absent' _ "${DS}" "${_T}/opt-absent"

t_case "the package copies the tree only when asked, and fails when asked for a tree the artifact lacks"
_FNS='warn() { printf "[WARN] %s\n" "$*" >&2; }'$'\n'
for _fn in _dest copy_path copy_deepstream_payload; do _FNS+="$(t_fn_src "${PAY}" "${_fn}")"$'\n' || exit 1; done
_copy() { ENABLE_DEEPSTREAM="$1" SRCPREFIX="$2" COPY_TARGET_DIR="$3" bash -c "set -euo pipefail"$'\n'"${_FNS}"$'\ncopy_deepstream_payload' >/dev/null 2>&1; echo $?; }
mkdir -p "${_T}/art/opt/nvidia/deepstream/deepstream-9.1/lib" "${_T}/empty" "${_T}/d1" "${_T}/d2" "${_T}/d3"
echo so > "${_T}/art/opt/nvidia/deepstream/deepstream-9.1/lib/libnvds_meta.so"
t_assert_eq "0" "$(_copy true "${_T}/art" "${_T}/d1")"
t_assert_eq "so" "$(cat "${_T}/d1/opt/nvidia/deepstream/deepstream-9.1/lib/libnvds_meta.so" 2>/dev/null)" "the tree is copied"
t_assert_eq "1" "$(_copy true "${_T}/empty" "${_T}/d2")" "asked for, but the artifact has none"
t_assert_eq "0" "$(_copy false "${_T}/art" "${_T}/d3")"
t_assert_eq "absent" "$([ -e "${_T}/d3/opt/nvidia" ] && echo present || echo absent)" "a DeepStream artifact does not leak into an image that did not ask"
t_assert_contains "$(t_fn_src "${PAY}" copy_media_payloads)" "copy_deepstream_payload" "the copy is wired into the payload run"

t_case "closure verdict: driver sonames pass, an unexcused miss is BROKEN, an unused excuse is STALE"
_verdict() { printf '%b' "$1" | DSV_ARCH=amd64 bash -c 'source "$1"; dsv_closure_verdict' _ "${DSV}"; }
_ALL_EXCUSED="$(DSV_ARCH=amd64 bash -c 'source "$1"; for e in "${DSV_ALLOWED_MISSING[@]}"; do IFS="|" read -r f n _ <<< "$e"; echo "$f $n"; done' _ "${DSV}")"
t_assert_eq "" "$(_verdict "${_ALL_EXCUSED}\nlib/gst-plugins/libnvdsgst_infer.so libcuda.so.1\nlib/libnvds_stats.so libnvidia-ml.so.1\n")"
t_assert_contains "$(_verdict "${_ALL_EXCUSED}\nlib/gst-plugins/libnvdsgst_infer.so libnvinfer.so.10\n")" \
  "BROKEN lib/gst-plugins/libnvdsgst_infer.so -> libnvinfer.so.10"
t_assert_contains "$(_verdict "$(printf '%s\n' "${_ALL_EXCUSED}" | grep -v 'libnvdsgst_ucx.so libucs.so.0')\n")" "STALE lib/gst-plugins/libnvdsgst_ucx.so -> libucs.so.0"

t_case "one GStreamer: a plugin resolving a GStreamer soname outside the prefix is flagged"
_gst() { printf '%b' "$1" | GSTREAMER_PREFIX=/opt/gstreamer bash -c 'source "$1"; dsv_gst_origin_verdict' _ "${DSV}"; }
t_assert_eq "" "$(_gst 'libnvdsgst_infer.so libgstreamer-1.0.so.0 /opt/gstreamer/lib/x86_64-linux-gnu/libgstreamer-1.0.so.0\nlibnvdsgst_infer.so libglib-2.0.so.0 /usr/lib/x86_64-linux-gnu/libglib-2.0.so.0\n')" \
  "GLib is the distro's by design; GStreamer from the prefix"
t_assert_contains "$(_gst 'libgstnvvideoconvert.so libgstvideo-1.0.so.0 /usr/lib/x86_64-linux-gnu/libgstvideo-1.0.so.0\n')" "SECOND-GSTREAMER libgstnvvideoconvert.so"

t_case "DeepStream resolves TensorRT 10 from its own prefix, never the image's TensorRT 11"
_P=/opt/nvidia/deepstream/tensorrt-10.16.1.11
_trtv() { printf '%b' "$1" | DS_TRT_PREFIX="${_P}" bash -c 'source "$1"; dsv_trt_origin_verdict' _ "${DSV}"; }
t_assert_eq "" "$(_trtv "lib/libnvds_infer.so libnvinfer.so.10 ${_P}/lib/libnvinfer.so.10\nlib/libnvds_infer.so libnvonnxparser.so.10 ${_P}/lib/libnvonnxparser.so.10\nlib/libnvds_infer.so libcudart.so.13 /usr/local/cuda/lib64/libcudart.so.13\n")" \
  "TensorRT 10 from the prefix, nothing else judged"
t_assert_contains "$(_trtv 'lib/libnvds_infer.so libnvinfer.so.11 /usr/lib/x86_64-linux-gnu/libnvinfer.so.11\n')" "FOREIGN-TRT lib/libnvds_infer.so -> libnvinfer.so.11"
t_assert_contains "$(_trtv 'lib/libnvds_utils.so libnvinfer_plugin.so.10 /usr/lib/x86_64-linux-gnu/libnvinfer_plugin.so.10\n')" "TRT10-ELSEWHERE lib/libnvds_utils.so"
t_assert_contains "$(_trtv 'lib/libnvds_utils.so libnvinfer.so.10 NOTFOUND\n')" "TRT10-ELSEWHERE" "an unresolved TensorRT 10 is a finding too"
t_assert_contains "$(cat "${DSV}")" $'    dsv_check_trt_origin\n    dsv_check_elements' "dsv_main runs the check"

t_case "an engine build finds TensorRT 10's builder resources, which it dlopen()s by file name"
t_needs "real symlinks (ln -s copies under Git Bash)" t_posix_symlinks
_TRT="${_T}/opt/tensorrt-10.16.1.11/lib"; _SYS="${_T}/syslib"
mkdir -p "${_TRT}" "${_SYS}"
for r in sm75 sm86 ptx; do : > "${_TRT}/libnvinfer_builder_resource_${r}.so.10.16.1"; done
ln -s libnvinfer_builder_resource_sm75.so.10.16.1 "${_TRT}/do_not_link_against_nvinfer_builder_resource_sm75"
_link() { _ds 'ds_link_trt_builder_resources' DS_OPT="${_T}/opt" DS_SYSLIB_DIR="$1"; }
t_assert_contains "$(_link "${_SYS}")" "linked 3 TensorRT 10.16.1.11 builder resources"
t_assert_eq "${_TRT}/libnvinfer_builder_resource_sm75.so.10.16.1" "$(readlink "${_SYS}/libnvinfer_builder_resource_sm75.so.10.16.1")" \
  "the 2080's sm_75 resource: without it nvinfer stopped with 'Unable to load library' (2026-10-01)"
t_assert_eq "absent" "$([ -e "${_SYS}/do_not_link_against_nvinfer_builder_resource_sm75" ] && echo present || echo absent)" \
  "only the names TensorRT dlopen()s, not the SONAME links ldconfig made"
_vtrt() { DS_ROOT="${_T}/none" DS_TRT_PREFIX="${_T}/opt/tensorrt-10.16.1.11" DS_SYSLIB_DIR="$1" bash -c 'source "$1"; dsv_check_trt_builder_resources; echo "fail=${dsv_fail}"' _ "${DSV}"; }
t_assert_contains "$(_vtrt "${_SYS}")" "fail=0"
t_assert_contains "$(_vtrt "${_T}/syslib-empty")" "builder resources an engine build cannot dlopen"
t_assert_contains "$(_vtrt "${_T}/syslib-empty")" "fail=1"
mkdir -p "${_T}/opt-empty/tensorrt-10.16.1.11/lib"
t_assert_fails env DS_OPT="${_T}/opt-empty" DS_SYSLIB_DIR="${_SYS}" bash -c 'source "$1"; source "$2"; load_versions_env "$3"; ds_link_trt_builder_resources' _ \
  "${DS}" "${TESTS_DIR}/../01-core/load-versions-env.sh" "${ENVF}"

t_case "the TensorRT prefix ships only the runtime: a header, a dev link, a tool or an archive fails"
_sdkv() { printf '%b' "$1" | bash -c 'source "$1"; dsv_trt_sdk_verdict' _ "${DSV}"; }
t_assert_eq "" "$(_sdkv 'doc/libnvinfer10/copyright\nlib/libnvinfer.so.10\nlib/libnvinfer.so.10.16.1\nlib/libnvinfer_builder_resource_sm75.so.10.16.1\nlib/do_not_link_against_nvinfer_builder_resource_sm75\n')" \
  "the runtime .so files, ldconfig's links and the docs pass"
t_assert_contains "$(_sdkv 'include/NvInfer.h\n')" "NOT-RUNTIME include/NvInfer.h"
t_assert_contains "$(_sdkv 'lib/libnvinfer.so\n')" "NOT-RUNTIME lib/libnvinfer.so" "a dev link"
t_assert_contains "$(_sdkv 'bin/trtexec\n')" "NOT-RUNTIME bin/trtexec"
t_assert_contains "$(_sdkv 'lib/libnvinfer_static.a\n')" "NOT-RUNTIME lib/libnvinfer_static.a"
# The published :latest-nvidia of 2026-10-19 (sha256:0e9dec34...): 13 headers and 3 dev links beside the runtime.
_SHIP="${_T}/shipped/tensorrt-10.16.1.11"; mkdir -p "${_SHIP}/include" "${_SHIP}/lib" "${_SHIP}/doc/libnvinfer10"
: > "${_SHIP}/lib/libnvinfer.so.10.16.1"; : > "${_SHIP}/doc/libnvinfer10/copyright"
_vrt() { DS_ROOT="${_T}/none" DS_TRT_PREFIX="$1" bash -c 'source "$1"; dsv_check_trt_runtime_only; echo "fail=${dsv_fail}"' _ "${DSV}"; }
t_assert_contains "$(_vrt "${_SHIP}")" "fail=0" "the runtime alone passes"
: > "${_SHIP}/include/NvInfer.h"; : > "${_SHIP}/lib/libnvinfer.so"
t_assert_contains "$(_vrt "${_SHIP}")" "carries 2 files beyond TensorRT's runtime .so files"
t_assert_contains "$(_vrt "${_SHIP}")" "fail=1"
t_assert_contains "$(_vrt "${_T}/no-such-prefix")" "no TensorRT prefix at"
t_assert_contains "$(t_fn_src "${DSV}" dsv_main)" 'dsv_check_trt_runtime_only' "dsv_main runs it, in the build, the package and the smoke"

t_case "the build stages TensorRT 10's headers and dev links in its tmp only; the prefix gets the runtime"
t_needs "real symlinks (ln -s copies under Git Bash)" t_posix_symlinks
# dpkg-deb -x's stand-in: each deb's layout, one file per kind; the deb is <dir>.<package>.deb.
_fake_deb() {
  local pkg="${2##*/}" d="$3/usr/lib/x86_64-linux-gnu" so
  pkg="${pkg#*.}"; pkg="${pkg%.deb}"
  mkdir -p "${d}" "$3/usr/include/x86_64-linux-gnu" "$3/usr/share/doc/${pkg}"
  : > "$3/usr/share/doc/${pkg}/copyright"
  case "${pkg}" in
    libnvinfer10) so=libnvinfer; : > "${d}/libnvinfer_builder_resource_sm75.so.10.16.1" ;;
    libnvinfer-plugin10) so=libnvinfer_plugin ;;
    libnvonnxparsers10) so=libnvonnxparser ;;
    *) : > "$3/usr/include/x86_64-linux-gnu/NvInfer-${pkg}.h"; : > "${d}/libnvonnxparser.so"; return 0 ;;
  esac
  : > "${d}/${so}.so.10.16.1"; ln -sf "${so}.so.10.16.1" "${d}/${so}.so.10"
}
_BT="${_T}/dsbuild"; mkdir -p "${_BT}"
_ds "$(declare -f _fake_deb); ds_fetch() { : > \"\$3\"; }; dpkg-deb() { _fake_deb \"\$@\"; }; ds_stage_tensorrt '${_BT}'" DS_OPT="${_T}/opt-trt" >/dev/null
_PFX="${_T}/opt-trt/tensorrt-10.16.1.11"
t_assert_contains "$(_vrt "${_PFX}")" "fail=0" "the prefix passes the runtime-only gate"
t_assert_eq "absent" "$([ -e "${_PFX}/include" ] && echo present || echo absent)" "no include/ in the prefix"
t_assert_eq "libnvinfer-plugin10 libnvinfer10 libnvonnxparsers10" "$(ls "${_PFX}/doc" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')" "the runtime debs' docs only"
t_assert_eq "${_PFX}/lib/libnvinfer.so.10" "$(readlink "${_BT}/trt-sdk/lib/libnvinfer.so")" "the dev link lives in the build's tmp"
t_assert_eq "3" "$(find "${_BT}/trt-sdk/include" -name 'NvInfer-*' | wc -l | tr -d ' ')" "all three header debs' headers"
t_assert_contains "$(t_fn_src "${DS}" ds_build)" 'ds_build_components "${tmp}/src" "${tmp}/logs" "$(ds_trt_sdk "${tmp}")"' "the components compile against it"
t_assert_contains "$(t_fn_src "${DS}" ds_build_components)" 'export CPATH="${sdk}/include' "headers from the tmp dir"
t_assert_contains "$(t_fn_src "${DS}" ds_build_components)" 'DS_TRT_LINK_FLAGS="-L${sdk}/lib"' "an explicit -L: GCC 16 searches the system multiarch dir (TensorRT 11) before a bare LIBRARY_PATH dir"
t_assert_contains "$(t_fn_src "${DS}" ds_build_component)" 'CXX "${DS_COMPAT_H}")${DS_TRT_LINK_FLAGS:+ ${DS_TRT_LINK_FLAGS}}"' "the link dir rides on the compiler word, ahead of every Makefile -L"
t_assert_contains "$(t_fn_src "${DS}" ds_build_component)" 'CC "${DS_COMPAT_H}")${DS_TRT_LINK_FLAGS:+ ${DS_TRT_LINK_FLAGS}}"' "for the components that link with CC too"

t_case "the gates by arch: nvv4l2decoder and the libv4l2 plugin are amd64's; a cross build stage defers what needs the target's loader"
t_assert_eq "9" "$(DSV_ARCH=amd64 bash -c 'source "$1"; dsv_elements | wc -l' _ "${DSV}")"
t_assert_eq "8" "$(DSV_ARCH=arm64 bash -c 'source "$1"; dsv_elements | wc -l' _ "${DSV}")"
t_assert_eq "0" "$(DSV_ARCH=arm64 bash -c 'source "$1"; dsv_elements | grep -c nvv4l2decoder' _ "${DSV}")" "no NVDEC v4l2 element on the SBSA route"
t_assert_eq "1" "$(DSV_ARCH=amd64 bash -c 'source "$1"; dsv_elements | grep -c nvv4l2decoder' _ "${DSV}")"
_MAIN="$(t_fn_src "${DSV}" dsv_main)"
t_assert_contains "${_MAIN}" 'DSV_CROSS' "a cross build stage runs the file gates only"
t_assert_contains "${_MAIN}" 'deferred to the package stage' "and says which gates wait"
t_assert_contains "${_MAIN}" 'if [ "$(dsv_arch)" = amd64 ]; then dsv_check_v4l2_plugin; else dsv_ok' "the libv4l2 plugin gate is amd64's"
t_assert_contains "$(t_fn_src "${DS}" ds_stage_runtime)" 'if [ "$(ds_arch)" = amd64 ]; then ds_link_v4l2_plugin; else ds_log' "the package stage links the plugin on amd64 only"
# The first arm64 package stage (2026-11-05) died on lib/aarch64-linux-gnu/gstreamer-1.0: the cross GStreamer installs into lib/, and lib/multiarch is the link the image's GST_PLUGIN_PATH names on every arch.
t_assert_contains "$(t_fn_src "${DS}" ds_stage_runtime)" 'gst_dir="${GSTREAMER_PREFIX:-/opt/gstreamer}/lib/multiarch/gstreamer-1.0"' "the plugin link lands in the directory the registry scans"
mkdir -p "${_T}/gpx"; printf 'x' > "${_T}/gpx/libthing.so"
t_assert_contains "$(DSV_NM="${_T}/fake-nm" bash -c 'source "$1"; dsv_non_plugins "$2"' _ "${DSV}" "${_T}/gpx" 2>&1)" "libthing.so" "a foreign ELF is judged by the toolchain's nm (DSV_NM), not the host's"

t_case "the chain's flag: amd64 always, arm64 with the staged libraries, else false and said why"
_BH="${TESTS_DIR}/../01-core/build-helpers.sh"
_sup() { DEEPSTREAM_SBSA_DIR="$1" bash -c 'source "$1" >/dev/null 2>&1; deepstream_arch_supported "$2"; echo $?' _ "${_BH}" "$2"; }
t_assert_eq "0" "$(_sup "${_T}/no-sbsa" amd64)"
t_assert_eq "1" "$(_sup "${_T}/no-sbsa" arm64)" "unstaged: no route"
t_assert_eq "0" "$(_sup "${_T}/sbsa" arm64)" "staged: the route exists"
t_assert_eq "1" "$(_sup "${_T}/sbsa" riscv64)"
_args() { DEEPSTREAM_SBSA_DIR="$1" ENABLE_DEEPSTREAM=true bash -c 'source "$1" >/dev/null 2>&1; a=(); append_deepstream_build_arg a "$2" media; printf "%s\n" "${a[@]}"' _ "${_BH}" "$2" 2>&1; }
t_assert_contains "$(_args "${_T}/no-sbsa" arm64)" "ENABLE_DEEPSTREAM=false"
t_assert_contains "$(_args "${_T}/no-sbsa" arm64)" "no DeepStream route for arm64"
t_assert_contains "$(_args "${_T}/sbsa" arm64)" "ENABLE_DEEPSTREAM=true"
t_assert_contains "$(_args "${_T}/no-sbsa" amd64)" "ENABLE_DEEPSTREAM=true"
t_assert_eq "1" "$(grep -c 'append_deepstream_build_arg _csba_out' "${TESTS_DIR}/../01-core/stage-defs.sh")" "the media stage asks the same predicate"
t_assert_contains "$(grep -c 'linux/deepstream-sbsa,target=/opt/deepstream-sbsa' "${TESTS_DIR}/../../Dockerfile.media")" "1" "the media RUN mounts the staged libraries"

t_case "nvv4l2decoder reaches NVDEC only through NVIDIA's plugin in the distro libv4l2's dir"
t_needs "real symlinks (ln -s copies under Git Bash)" t_posix_symlinks
_DSR="${_T}/opt/deepstream-9.1"; mkdir -p "${_DSR}/lib/libv4l/plugins"; : > "${_DSR}/lib/libv4l/plugins/libcuvidv4l2_plugin.so"
_V4L="${_T}/v4l-plugins"
_ds 'ds_link_v4l2_plugin' DS_OPT="${_T}/opt" DS_V4L2_PLUGIN_DIR="${_V4L}" >/dev/null
t_assert_eq "${_DSR}/lib/libv4l/plugins/libcuvidv4l2_plugin.so" "$(readlink "${_V4L}/libcuvidv4l2_plugin.so")" \
  "without it the decoder opened /dev/nvidia0 as a plain V4L2 node: 'It isn't a v4l2 driver' (2026-10-01)"
t_assert_fails env DS_OPT="${_T}/opt-empty" DS_V4L2_PLUGIN_DIR="${_V4L}" bash -c 'source "$1"; source "$2"; load_versions_env "$3"; ds_link_v4l2_plugin' _ \
  "${DS}" "${TESTS_DIR}/../01-core/load-versions-env.sh" "${ENVF}"
_vv4l() { DS_ROOT="${_DSR}" DS_TRT_PREFIX="" DS_V4L2_PLUGIN_DIR="$1" bash -c 'source "$1"; dsv_check_v4l2_plugin; echo "fail=${dsv_fail}"' _ "${DSV}"; }
t_assert_contains "$(DSV_WIRED=1 _vv4l "${_V4L}")" "fail=0"
t_assert_contains "$(DSV_WIRED=1 _vv4l "${_T}/v4l-empty")" "nvv4l2decoder cannot reach NVDEC"
t_assert_eq "fail=0" "$(DSV_WIRED=0 _vv4l "${_T}/v4l-empty")" "the build stage wires no plugin dir, so only the package checks it"

t_case "the image selects the new nvstreammux; the legacy one fails on GStreamer >= 1.28"
PKGF="${TESTS_DIR}/../../Dockerfile.package"
t_assert_contains "$(cat "${PKGF}")" 'ARG DS_NEW_MUX=${ENABLE_DEEPSTREAM/false/}'
t_assert_contains "$(cat "${PKGF}")" 'ENV USE_NEW_NVSTREAMMUX=${DS_NEW_MUX/true/yes}' \
  "NVIDIA's prebuilt legacy mux reads GstMapInfo.data after gst_buffer_unmap(), which 1.28 clears"

t_case "the gates are wired into both images"
MEDIA="${TESTS_DIR}/../../Dockerfile.media"; PKG="${TESTS_DIR}/../../Dockerfile.package"
t_assert_contains "$(cat "${MEDIA}")" 'deepstream.sh build' "the media stage builds it"
t_assert_contains "$(cat "${MEDIA}")" 'if [ "${ENABLE_DEEPSTREAM}" = "true" ]; then' "gated on ENABLE_DEEPSTREAM"
t_assert_contains "$(cat "${MEDIA}")" 'ARG ENABLE_DEEPSTREAM=false' "off by default"
t_assert_contains "$(cat "${PKG}")" 'deepstream.sh stage-runtime' "the package wires and re-verifies it"
t_assert_contains "$(cat "${PKG}")" 'deepstream.sh assert-absent' "and proves its absence otherwise"
t_assert_contains "$(t_fn_src "${DS}" ds_build)" 'deepstream-verify.sh' "the build ends in the gates"
t_assert_contains "$(t_fn_src "${DS}" ds_stage_runtime)" 'DSV_WIRED=1' "the package checks the image's own plugin path"
t_assert_contains "$(t_fn_src "${DS}" ds_stage_runtime)" 'ds_link_v4l2_plugin' "the package links the NVDEC plugin"
t_assert_contains "$(t_fn_src "${DS}" ds_stage_runtime)" 'ds_link_trt_builder_resources' "the package links the builder resources"
t_assert_contains "$(t_fn_src "${DS}" ds_build)" 'ds_link_trt_builder_resources' "and so does the build, whose gate checks them"
t_assert_contains "$(t_fn_src "${DSV}" dsv_main)" 'dsv_check_v4l2_plugin' "the plugin link is a gate"
t_assert_contains "$(t_fn_src "${DSV}" dsv_main)" 'dsv_check_trt_builder_resources' "the builder-resource links are a gate"

t_summary
