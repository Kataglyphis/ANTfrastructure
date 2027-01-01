<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patches: compilers, sccache and SDK tools

Why each GCC, LLVM, sccache, Vulkan SDK and small-tool row of the [Linux upstream
inventory](upstreamable-patches.md) exists, with the text to send where one is ready.

## Register

The rows come from `docs/patches/linux-toolchain.json`; [the schema](patch-register.md) defines the columns.

<!-- generated:patch-register.linux-toolchain:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [1](#1-libstdc--nostdinc-for-srcc23) | gcc-mirror/gcc | libstdc++ `src/c++23` gets `-nostdinc++` | `linux/scripts/02-toolchain/build-gcc.sh::_c23_mkin` | required | a Canadian cross ships an empty C++23 `std` module | filed; [https://inbox.sourceware.org/gcc-patches/20260619094949.412620-1-erik@riscstar.com/](https://inbox.sourceware.org/gcc-patches/20260619094949.412620-1-erik@riscstar.com/) open; someone else's patch, no replies | GCC_VERSION at the first release with the flag | reply on the thread with our numbers |
| [28](#28-llvm-lldbs-symbolfilectf-uses-zlib-without-linking-it) | llvm/llvm-project | cross sysroot stages only zlib.h and zconf.h for LLDB | `linux/scripts/02-toolchain/llvm-cross.sh::llvm_cross_stage_zlib_headers` | policy | cross GCC does not search /usr/include; staging the whole host include tree could shadow target headers | wont-file; local two-header sysroot staging; the upstream LINK_LIBS defect is split to 163 and no verified fork patch or draft exists | n/a: local cross-sysroot policy | keep the two-header staging local; A/B the include path before narrowing and handle any upstream link fix under 163 |
| [163](#163) | llvm/llvm-project | `ZLIB::ZLIB` named in LLDB's SymbolFileCTF | `linux/scripts/02-toolchain/llvm-cross.sh::ZLIB::ZLIB` | required | with `LLVM_LINK_LLVM_DYLIB=ON` the plugin's compile gets no zlib include path | fixed-upstream; [llvm/llvm-project#257028](https://github.com/llvm/llvm-project/issues/257028) merged; merged on main after 23.1.8; not on release/23.x | LLVM_RELEASE at the first release with #257028, likely 24.x | at a release with #257028, drop the edit only after a clean cross build of LLDB without it |
| [29](#29-llvm-aarch64-instruction-selection-aborts-on-256-bit-vectors) | llvm/llvm-project | AArch64 isel abort at 256-bit llvmpipe vectors; no local fix, the width comes from entry 95 | `linux/Dockerfile.package::LP_NATIVE_VECTOR_WIDTH` | workaround | consumers see an intermittent arm64 llvmpipe abort | not-filed; unreduced | n/a: goes with entry 95, once Ubuntu ships Mesa 26.3 | drop with entry 95; capture the IR only if it aborts at the default width |
| [32](#30-to-36-sccache) | mozilla/sccache | three emcc fixes: version and environment in the key, separate settings | `shared/upstream/sccache/patches/0001-emcc-version-in-key.patch`, `shared/upstream/sccache/patches/0002-emcc-separate-setting.patch`, `shared/upstream/sccache/patches/0003-emcc-env-in-key.patch` | required | an emsdk bump can hit old objects, and `-s NAME=VALUE` compiles go uncached | wont-file; [mozilla/sccache#3308](https://github.com/mozilla/sccache/issues/3308) closed, [mozilla/sccache#3333](https://github.com/mozilla/sccache/issues/3333) closed, [mozilla/sccache#3334](https://github.com/mozilla/sccache/issues/3334) closed; too narrow for upstream | n/a: ours to keep | re-apply at each sccache bump |
| [33](#30-to-36-sccache) | mozilla/sccache | failed S3 writes parsed from the log and re-uploaded | `linux/scripts/01-core/sccache-s3-level.sh::_sccache_s3_log_filter`, `linux/scripts/01-core/sccache-s3-level.sh::_sccache_s3_failed_write_lines`, `linux/scripts/01-core/sccache-s3-level.sh::_sccache_s3_reupload_failed` | workaround | sccache counts failed background writes but does not retry them, so the shared level misses objects | not-filed; [mozilla/sccache#2898](https://github.com/mozilla/sccache/issues/2898) open, [mozilla/sccache#3332](https://github.com/mozilla/sccache/issues/3332) open; both change background writes; neither retries one | n/a: no upstream fix yet | wait for both, then propose with WH11 a retry for writes only; keep the drain |
| [152](#152) | mozilla/sccache | stale sccache socket rejected before reusing the server | `linux/scripts/01-core/sccache-s3-level.sh::_sccache_server_listening` | workaround | --show-stats can exit 0 behind a stale socket and skip the configured S3 start | not-filed; [mozilla/sccache#3142](https://github.com/mozilla/sccache/issues/3142) merged, [mozilla/sccache#3095](https://github.com/mozilla/sccache/issues/3095) closed; #3142 only warns on text stats when no server responds; its test keeps exit 0 and JSON unchanged, and it does not reject a stale socket or guarantee the configured S3 start | SCCACHE_SOURCE_REV at the first commit with fail-closed stale-socket detection; clean current-pin A/B required | keep the probe; reproduce the current-pin stale-socket/S3-start failure, then file a focused fail-closed request rather than treating #3142 as the fix |
| [153](#153) | mozilla/sccache | disk-only fallback when an S3 level fails startup | `linux/scripts/01-core/sccache-s3-level.sh::starting it on disk alone` | workaround | a refused S3 level otherwise leaves every compile uncached | not-filed; #3142 adds only a no-server stats warning; the dead-level/disk fallback remains unfiled | n/a: no upstream fix yet | capture a current-pin startup failure and file one focused issue; keep the fallback meanwhile |
| [34](#30-to-36-sccache) | mozilla/sccache | `EM_COMPILER_WRAPPER` cleared for a wrapped emcc | `linux/scripts/01-core/sccache-launcher.sh::EM_COMPILER_WRAPPER` | workaround | em++ compiles deadlock the jobserver | wont-file; [mozilla/sccache#3309](https://github.com/mozilla/sccache/issues/3309) closed; sccache set twice is our configuration | n/a: the cause is ours | keep |
| [35](#30-to-36-sccache) | mozilla/sccache | `-B` compiler resolution avoided by a probe | `linux/scripts/02-toolchain/probe-sccache.sh` | workaround | sccache fails on a compiler it cannot identify | filed; [mozilla/sccache#1102](https://github.com/mozilla/sccache/issues/1102) open | SCCACHE_SOURCE_REV once #1102 is fixed | keep the probe |
| [37](#37-pthreadpool-and-xnnpack-force-their-own-ccache-launcher) | google/XNNPACK | pthreadpool and XNNPACK `FORCE` their own ccache launcher | `linux/scripts/01-core/cmake-cache-linker.sh::append_cmake_compiler_cache_pin` | workaround | fetched ORT, LiteRT and torch trees skip our compiler cache | filed; [google/pthreadpool#105](https://github.com/google/pthreadpool/issues/105) open, [google/XNNPACK#12491](https://github.com/google/XNNPACK/issues/12491) open | n/a: the trees come at ORT, LiteRT and torch pins | address feedback on #105 and #12491 |
| [40](#38-to-43-vulkan-sdk-components) | shader-slang/slang-rhi | empty `SLANG_RHI_DAWN_URL` with WGPU off | `linux/scripts/02-toolchain/vulkan.sh::SLANG_RHI_DAWN_URL` | workaround | riscv64 stops at `Unsupported processor architecture` | filed; [shader-slang/slang-rhi#1052](https://github.com/shader-slang/slang-rhi/issues/1052) open | VULKAN_VERSION once its slang-rhi guards the Dawn block | address review feedback |
| [41](#38-to-43-vulkan-sdk-components) | SaschaWillems/VulkanCapsViewer | viewer VULKAN_LOADER_INSTALL_DIR passed explicitly | `linux/scripts/02-toolchain/vulkan.sh::vulkancapsviewer)` | workaround | the viewer links the host's `/lib/libvulkan.so` | filed; [SaschaWillems/VulkanCapsViewer#292](https://github.com/SaschaWillems/VulkanCapsViewer/issues/292) open; viewer-only scope; the independent vulkantools use is split to 154 | VULKAN_VERSION once the viewer falls back to `find_package(Vulkan)` | wait for the maintainer; keep 154 independent of #292 |
| [154](#154) | LunarG/VulkanTools | vulkantools VULKAN_LOADER_INSTALL_DIR passed explicitly | `linux/scripts/02-toolchain/vulkan.sh::vulkantools)` | workaround | an unset loader dir can select the host Vulkan library instead of the target sysroot | not-filed; independent of VulkanCapsViewer #292; no current vulkantools without-dir link A/B exists | n/a: no current-pin failure captured | capture the vulkantools link without the loader dir and file a focused issue; keep it local meanwhile |
| [42](#38-to-43-vulkan-sdk-components) | shader-slang/slang | extra `copy-gfx-slang-modules` target | `linux/scripts/02-toolchain/vulkan.sh::copy-gfx-slang-modules` | workaround | the SDK ships without the `.slang` modules | fixed-upstream; [shader-slang/slang#15206](https://github.com/shader-slang/slang/issues/15206) merged; in v2026.24.1, not in SDK 1.4.370.0 | VULKAN_VERSION at the first SDK with slang v2026.24.1 | at that SDK, drop the target only after a clean install and .slang-module artifact A/B |
| [44](#44-slang-invariant-on-position) | shader-slang/slang | `Invariant` added on `Position` after compile | `linux/scripts/lib/slang-compile.sh::Invariant` | workaround | vertex shaders lack an invariant `Position` | fixed-upstream; [shader-slang/slang#15222](https://github.com/shader-slang/slang/issues/15222) merged; in slang 2026.24.2 | SLANG_VERSION 2026.24.2 in every image | the shaders use the attribute; drop the pass once the images ship the pinned slangc |
| [45](#45-and-46-tvm) | apache/tvm-tirx | FindLLVM cross fallback to the imported LLVM target | `linux/scripts/05-frameworks/tvm.sh::patch_tvm_findllvm_dylib_fallback` | workaround | the cross build runs the target llvm-config when LLVM_LIBS is empty | filed; [apache/tvm-tirx#298](https://github.com/apache/tvm-tirx/issues/298) open; #298 covers this cross fallback only; private static selection and symbol localization are split to 155. Its CI has not run: a committer must comment `approve ci` for a first contribution | TVM_COMMIT once tvm-tirx carries the fix | ask a committer for `approve ci` on #298; keep 155 independent of it |
| [155](#155) | apache/tvm-tirx | private static LLVM selection and llvm:: symbol localization | `linux/scripts/05-frameworks/tvm.sh::patch_tvm_findllvm_private_static`, `linux/scripts/05-frameworks/tvm.sh::patch_tvm_compiler_llvm_symbols_local`, `linux/scripts/05-frameworks/tvm.sh::assert_tvm_private_llvm`, `linux/scripts/05-frameworks/tvm.sh::private-llvm.map` | policy | the installed package maps all to nothing and escaped LLVM symbols can crash Torch-ROCm | wont-file; local static-link and visibility policy; independent of #298's cross fallback | n/a: local LLVM linkage policy | keep local; A/B static selection, the version script and the symbol assertion separately before narrowing |
| [48](#47-to-51-small-host-tools) | dart-lang/dartdoc | theme follows `prefers-color-scheme` | `linux/scripts/lib/dartdoc-build.sh::prefers-color-scheme` | workaround | the API docs ignore the reader's dark mode | fixed-upstream; [dart-lang/dartdoc#4360](https://github.com/dart-lang/dartdoc/issues/4360) merged, [dart-lang/dartdoc#4069](https://github.com/dart-lang/dartdoc/issues/4069) open; in 10.1.0-wip, not in 10.0.0 | DARTDOC_VERSION 10.1.0 or later | at 10.1.0+, drop the injection only after a clean docs build and dark-mode artifact A/B |
| [49](#47-to-51-small-host-tools) | flutter/flutter | engine `compiler_prefix = "ccache "` replaced | `linux/scripts/05-frameworks/flutter/riscv64-engine-lib.sh::compiler_prefix` | workaround | the riscv64 engine compiles through ccache, not our launcher | filed; [flutter/flutter#199150](https://github.com/flutter/flutter/issues/199150) open | FLUTTER_RISCV64_MAIN_COMMIT once `BUILD.gn` takes a launcher argument | PR once the issue is answered |
| [50](#47-to-51-small-host-tools) | flutter/flutter | GCC's `libgcc_s` ahead of the engine's `_Unwind_*` exports | `linux/scripts/06-packaging/bundle-loader.sh::gcc-unwinder` | workaround | Flutter apps cannot catch another library's C++ exceptions | fixed-upstream; [flutter/flutter#196451](https://github.com/flutter/flutter/issues/196451) merged; in the 3.52 beta, not in stable 3.50.4; cherry-pick requested | FLUTTER_VERSION at the first stable with #196451 | at the first stable fix, drop only after a clean Flutter engine build and exception/runtime A/B |
| [51](#47-to-51-small-host-tools) | trifectatechfoundation/sudo-rs | `sudo` wrapper strips `--preserve-env*` | `linux/Dockerfile.toolchain::preserve-env` | workaround | sudo-rs ignores a bare `--preserve-env` with a warning; the list form works | filed; [trifectatechfoundation/sudo-rs#1299](https://github.com/trifectatechfoundation/sudo-rs/issues/1299) open | n/a: sudo-rs comes from Ubuntu, not a pin of ours | keep local; follow #1299 and retest current Ubuntu 26.04 sudo-rs with and without the wrapper before removal |
| [171](web-ai-runtimes.md#emscripten) | WebAssembly/binaryen | a stub for `directory_iterator_destruct` in the bundled LLVM | `linux/scripts/patches/binaryen/001-gcc16-directory-iterator-stub.patch` | required | riscv64's Binaryen does not link with GCC 16 | fixed-upstream; [WebAssembly/binaryen#8559](https://github.com/WebAssembly/binaryen/issues/8559) merged; in Emscripten 5.0.5, newer than the pinned release | ORT_EMSDK_VERSION at 5.0.5 or newer | drop at Emscripten 5.0.5 |

<!-- generated:patch-register.linux-toolchain:end -->

## 1. libstdc++: `-nostdinc++` for `src/c++23`

A `sed` on the pre-generated `Makefile.in` in `linux/scripts/02-toolchain/build-gcc.sh`, guarded by
`verify-critical-fixes.sh` as `fix10` so it cannot be dropped silently. The full write-up, with the
root cause and the upstream bugs PR100017 and PR101060, is
[upstream-libstdcxx-c++23-nostdinc++.md](upstream-libstdcxx-c++23-nostdinc++.md).

`src/c++17/Makefile.am` already carries `-nostdinc++`, the PR100017 fix, and it never reached
`src/c++23`, which builds the C++23 `std` and `std.compat` modules. In a Canadian cross the failure is
silent: the module compile fails and libstdc++ ships an empty `std` module. With the flag, `std.cc`
grows from 1 byte to 113108 bytes on native arm64 and riscv64.

```
libstdc++: add -nostdinc++ to src/c++23 (PR100017 parity with src/c++17)

In a Canadian cross (build != host == target) the host g++'s libstdc++ headers
are on the include path. <cfenv> reaches the target <fenv.h> wrapper, whose
#include_next then finds the *host* wrapper; both share the _GLIBCXX_FENV_H
guard, so the host wrapper is skipped and libc's <fenv.h> is never included.
fenv_t and every fe* are undeclared and the C++23 std module fails to compile.

src/c++17/Makefile.am already carries -nostdinc++ for exactly this reason
(PR100017). src/c++23 never got it. The failure is silent: the recipe ships an
empty std module instead of erroring out.

With the flag the generated std module goes from 1 byte to 113108 for both an
aarch64 and a riscv64 Canadian cross.
```

Rebase onto GCC trunk first and confirm `src/c++23/Makefile.am` still lacks the flag. Change
`Makefile.am` and regenerate `Makefile.in`; do not send our `sed` on the generated file. The same
patch is already on `gcc-patches@` with no replies: reply there with our numbers, not a second patch.
Trunk and 16.2 still lack the flag at `Makefile.am:137`
([the post](https://inbox.sourceware.org/gcc-patches/20260619094949.412620-1-erik@riscstar.com/)).

## 21. slang: riscv64 pointer size and byte order (fixed upstream)

Retired with the Vulkan SDK whose slang carries upstream PR #12305: `slang.h` derived
`SLANG_PTR_IS_64` and the byte order from a processor list without riscv64. Recheck on each SDK bump:
[foreign-arch SDK](vulkan-foreign-arch-sdk.md#upstream-patches-recheck-on-every-sdk-bump).

## 28. LLVM: lldb's `SymbolFileCTF` uses zlib without linking it

Record 28 is only our local cross-sysroot staging. `llvm_cross_stage_zlib_headers` copies `zlib.h` and
`zconf.h` into a private include directory and adds it with `-isystem`; staging all of `/usr/include`
could shadow target headers.

<a id="163"></a>
Record 163 is the upstream defect. `SymbolFileCTF.cpp` includes `<zlib.h>` under `LLVM_ENABLE_ZLIB`, but
its `CMakeLists.txt` does not name `ZLIB::ZLIB`. Static LLVM libraries hide that. Our build sets
`LLVM_LINK_LLVM_DYLIB=ON`, and there `main` of 2026-12-28 gives the file no zlib include path. The
[draft](../linux/upstream/lldb-ctf-zlib/PR.md) copies what `gdb-remote` does ([`CMakeLists.txt:1`](https://github.com/llvm/llvm-project/blob/b79aefbb04/lldb/source/Plugins/SymbolFile/CTF/CMakeLists.txt#L1),
[`SymbolFileCTF.cpp:41`](https://github.com/llvm/llvm-project/blob/b79aefbb04/lldb/source/Plugins/SymbolFile/CTF/SymbolFileCTF.cpp#L41)).

## 29. LLVM: AArch64 instruction selection aborts on 256-bit vectors

llvmpipe at `LP_NATIVE_VECTOR_WIDTH=256` (entry 95) sometimes aborts on arm64 with
`LLVM ERROR: Cannot select: v4f32 = bitcast … extract_subvector`. We change nothing for it. No llvm-project or Mesa issue matches
([search](https://github.com/llvm/llvm-project/issues?q=%22Do+not+know+how+to+split+this+operator%27s+operand%22+aarch64)).
Capture the llvmpipe IR with `GALLIVM_DEBUG=dumpbc` at width 256 and reproduce with `llc` on `main`.

## 30 to 36. sccache

Entry 32 is the hub's sccache build: three small patches for Emscripten only. They stay
ours: the owner closed sccache#3308, #3333 and #3334 as too narrow for upstream. What each fixes and the
proof are on [the sccache build page](../shared/upstream/sccache/README.md).
Entries 30 and 31 retired with v0.23.0, which has both fixes (mozilla/sccache#3119 and #3124).
`main` still does not know emcc, and its probe still inherits `SCCACHE_START_SERVER`
([`compiler.rs:1934`](https://github.com/mozilla/sccache/blob/14f2903/src/compiler/compiler.rs#L1934),
[`cmdline.rs:204`](https://github.com/mozilla/sccache/blob/14f2903/src/cmdline.rs#L204)).

- 33. A failed S3 write is logged only at warn and never retried, so the drain parses the server log
  and re-uploads each named object. The S3 store still only counts failed background writes
  ([`s3.rs:14`](https://github.com/mozilla/sccache/blob/14f2903/src/cache/s3.rs#L14)).
  [sccache#3067](https://github.com/mozilla/sccache/pull/3067) removed a retry layer that also retried
  the startup check: a proposal, shared with WH11, must cover writes only.
- <a id="152"></a>152. `--show-stats` exited 0 behind a stale socket, skipping the configured S3 start.
  [sccache#3142](https://github.com/mozilla/sccache/pull/3142) merged only a text-mode no-server warning
  and closed [sccache#3095](https://github.com/mozilla/sccache/issues/3095). Its test explicitly retains
  exit 0 and JSON output is unchanged. It neither rejects a stale socket nor guarantees the S3 start, so
  the fail-closed behaviour remains unfiled and the local probe stays pending a current-pin reproduction.
- <a id="153"></a>153. One level that fails its start-up check can still stop the whole server, so the
  script falls back to disk alone. #3142 is stats-only and does not cover this dead level.
- 34. `01-core/sccache-launcher.sh` clears `EM_COMPILER_WRAPPER` for a wrapped emcc. Otherwise the
  em++ compiles hold every job token while emcc's inner calls wait for one. The nested sccache is our
  configuration; sccache#3309 proposed the same in sccache and is closed: it stays ours.
- 35. mozilla/sccache#1102: sccache mishandles `-B`. `02-toolchain/probe-sccache.sh` detects the
  broken shape and avoids it; there is no patch.

## 37. pthreadpool and XNNPACK force their own ccache launcher

Both run `FIND_PROGRAM(CCACHE_BINARY ccache)` and then set `CMAKE_<LANG>_COMPILER_LAUNCHER` with
`CACHE … FORCE`, which overrides the launcher for the whole tree they are fetched into (ORT, LiteRT,
torch). `append_cmake_compiler_cache_pin` in `01-core/cmake-cache-linker.sh` passes
`-DCCACHE_BINARY=<our launcher>` so the forced value is ours. Filed as
[pthreadpool#105](https://github.com/google/pthreadpool/pull/105) and
[XNNPACK#12491](https://github.com/google/XNNPACK/pull/12491), which drop `FORCE` so that a launcher
the parent already chose survives
([XNNPACK `CMakeLists.txt:25`](https://github.com/google/XNNPACK/blob/5dbaecf736/CMakeLists.txt#L25-L31),
[pthreadpool `CMakeLists.txt:15`](https://github.com/google/pthreadpool/blob/3008616a63/CMakeLists.txt#L15-L21)).

## 38 to 43. Vulkan SDK components

`02-toolchain/vulkan.sh` builds the SDK with LunarG's `./vulkansdk` and carries these changes:

- 38 and 39. Retired: the compiler shims that appended `-Wno-error`, and `-DSPIRV_WERROR=OFF`. Both came
  in for GCC 16's `-Warray-bounds` in SPIRV-Tools' `source/util/timer.h`, silenced since
  [SPIRV-Tools#6807](https://github.com/KhronosGroup/SPIRV-Tools/pull/6807). SDK 1.4.363.1 has it in
  SPIRV-Tools and in DXC's own copy, and on x86-64 all its components build without the two.
- 40. slang-rhi runs its Dawn URL block even when WGPU is off and stops at
  `Unsupported processor architecture` on riscv64. We pass `-DSLANG_RHI_DAWN_URL=`.
  [slang-rhi#1052](https://github.com/shader-slang/slang-rhi/pull/1052) guards the block with the WGPU switch
  ([`CMakeLists.txt:277`](https://github.com/shader-slang/slang-rhi/blob/d29c45d3f4b9/CMakeLists.txt#L277)).
- 41. VulkanCapsViewer links `${VULKAN_LOADER_INSTALL_DIR}/lib/libvulkan.so`, which becomes the host's
  `/lib/libvulkan.so` when the variable is unset.
  [VulkanCapsViewer#292](https://github.com/SaschaWillems/VulkanCapsViewer/pull/292) falls back to
  `find_package(Vulkan)`
  ([`CMakeLists.txt:90`](https://github.com/SaschaWillems/VulkanCapsViewer/blob/0f95d9518f82/CMakeLists.txt#L90)).
  The maintainer takes no PR written with closed AI models. One written by hand or with an open-weight model is fine.
- <a id="154"></a>154. The separate `vulkantools` case passes `VULKAN_LOADER_INSTALL_DIR` for
  `LunarG/VulkanTools`, not Khronos `Vulkan-Tools` or `Vulkan-Loader`.
  [LunarG#2588](https://github.com/LunarG/VulkanTools/issues/2588) concerns runtime discovery, not this
  CMake link edit. No current without-dir link A/B exists; capture it before filing or removal.
- 42. A plain slang install does not copy the `.slang` modules, so we build
  `copy-gfx-slang-modules` too. slang installs the modules from the source tree since
  [slang#15206](https://github.com/shader-slang/slang/pull/15206), in v2026.24.1 but not in
  SDK 1.4.370.0; at a carrying SDK, drop the target only after a clean install and .slang-module artifact A/B.
- 43. Retired: the apt `assume-yes` file. `./vulkansdk` runs with `--skip-deps`, and
  `install_vulkan_prereqs` installs what its `install_deps` names. Compare the two at an SDK bump.

## 44. slang: `Invariant` on `Position`

`lib/slang-compile.sh` marks every Output `BuiltIn Position` in the SPIR-V as `Invariant`.
slangc 2026.24.2, now pinned, does it for a member that carries `[vk::invariant]`
([slang#15222](https://github.com/shader-slang/slang/pull/15222)). OxidANT's and BeschleunigerBallett's shaders carry it.
With them the pass adds nothing. Drop it once every image ships the new compiler; an older slangc ignores the attribute.

2026.24.2 passes a uniform struct to a function as `ptr<uniform, …>`, which naga 30.0.2 and 31.0.1 refuse.
A shader hands the function a copy instead, as OxidANT's `sky_grid` and `cloud_unpack` do.
Before the pin moves again, validate every WGSL file of the new slangc with OxidANT's naga.

## 45 and 46. TVM

Record 45 covers only the FindLLVM cross fallback. FindLLVM runs the target's `llvm-config` in a cross
build when `LLVM_LIBS` is empty, so we link the imported `LLVM` target. FindLLVM moved to apache/tvm-tirx
with the defect intact; [tvm-tirx#298](https://github.com/apache/tvm-tirx/pull/298) links the imported
target there ([`FindLLVM.cmake:118`](https://github.com/apache/tvm-tirx/blob/31c158a/cmake/utils/FindLLVM.cmake#L118-L122)).

<a id="155"></a>
Record 155 is independent local linkage policy. An installed LLVM package maps `all` to nothing, so
`patch_tvm_findllvm_private_static` picks the static targets. `patch_tvm_compiler_llvm_symbols_local`
writes `private-llvm.map` to keep `llvm::` symbols local because inline LLVM members escaped
`--exclude-libs` and crashed under Torch-ROCm. `assert_tvm_private_llvm` checks the result. Keep these
mechanisms local and A/B them separately before narrowing; #298 does not retire them.

46 is retired: the `cxxabi.h` shim never fired, because no LLVM we use ships that header.

## 47 to 51. Small host tools

- 47 is retired: gersemi replaced cmake-format, which needed a patched lexer on Python 3.15.
- 48. `lib/dartdoc-build.sh` injects a script that makes the theme follow `prefers-color-scheme`.
  dart-lang/dartdoc#4069 asked for exactly that, and
  [dartdoc#4360](https://github.com/dart-lang/dartdoc/pull/4360) does it on `main` as 10.1.0-wip, not in
  10.0.0. At 10.1.0+, drop the injection only after a clean docs build and dark-mode artifact A/B.
- 49. `05-frameworks/flutter/riscv64-engine-lib.sh` replaces the engine's
  `compiler_prefix = "ccache "` in `build/toolchain/linux/BUILD.gn` with our launcher. `use_ccache` is
  the only knob; a `cc_wrapper` gn argument, as Chromium has, would do. Flutter merged a similar
  outside ccache change, [flutter#180737](https://github.com/flutter/flutter/pull/180737)
  ([`BUILD.gn:27`](https://github.com/flutter/flutter/blob/9200f83ae2/engine/src/build/toolchain/linux/BUILD.gn#L27-L29)).
- 50. `06-packaging/bundle-loader.sh --gcc-unwinder` puts GCC's `libgcc_s` ahead of the `_Unwind_*`
  symbols the Flutter 3.50 engine exports, which cannot catch another library's C++ exceptions. flutter/flutter#196451 fixed it on master; the
  cherry-pick request is in [Linux upstream drafts](../linux/upstream/README.md).
- 51. `linux/Dockerfile.toolchain` installs a `sudo` wrapper that strips `--preserve-env*`, which
  sudo-rs mishandled. [sudo-rs#1299](https://github.com/trifectatechfoundation/sudo-rs/issues/1299) is
  open and deliberately not done. Keep the wrapper; re-test current Ubuntu 26.04 sudo-rs with and
  without it before removal. Retired entry 43 is unrelated.
