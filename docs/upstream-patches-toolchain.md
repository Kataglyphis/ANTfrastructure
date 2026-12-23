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
| [28](#28-llvm-lldbs-symbolfilectf-uses-zlib-without-linking-it) | llvm/llvm-project | lldb's `SymbolFileCTF` uses zlib without linking it | `linux/scripts/02-toolchain/llvm-cross.sh::llvm_cross_stage_zlib_headers` | workaround | the cross lldb CTF plugin cannot find `zlib.h` | draft-ready; branch `lldb-ctf-zlib` on our llvm-project fork | LLVM_RELEASE at the first release with the `LINK_LIBS` fix | the owner writes the PR, as LLVM asks |
| [29](#29-llvm-aarch64-instruction-selection-aborts-on-256-bit-vectors) | llvm/llvm-project | AArch64 isel abort at 256-bit llvmpipe vectors; nothing changed locally | `linux/Dockerfile.package::LP_NATIVE_VECTOR_WIDTH` | workaround | consumers see an intermittent arm64 llvmpipe abort | not-filed; unreduced | n/a: no upstream fix yet | capture the IR with `GALLIVM_DEBUG=dumpbc`, reproduce with `llc` |
| [30](#30-to-36-sccache) | mozilla/sccache | `-iwithsysroot` read as a preprocessor path | `shared/upstream/sccache/patches/0001-clang-iwithsysroot-preprocessor-path.patch` | required | every emcc compile is non-cacheable | fixed-upstream; [mozilla/sccache#3119](https://github.com/mozilla/sccache/issues/3119) merged; not in our pin | SCCACHE_SOURCE_REV at or after b12d0face | drop at the re-pin |
| [31](#30-to-36-sccache) | mozilla/sccache | no colour flag on a plain `.s` | `shared/upstream/sccache/patches/0002-plainasm-no-diagnostics-color.patch` | required | every cold-cache emcc configure fails under `-Werror` | fixed-upstream; [mozilla/sccache#3124](https://github.com/mozilla/sccache/issues/3124) merged; not in our pin | SCCACHE_SOURCE_REV at or after b12d0face | drop at the re-pin |
| [32](#30-to-36-sccache) | mozilla/sccache | emcc and em++ launcher detection | `shared/upstream/sccache/patches/0003-emcc-launcher-detection.patch` | required | every em++ compile fails with `Compiler not supported` | draft-ready; branches `detection-probe-env` and `emcc-support` on our sccache fork | SCCACHE_SOURCE_REV once both PRs merge | the owner writes both PRs, the probe environment first |
| [33](#30-to-36-sccache) | mozilla/sccache | failed S3 writes re-uploaded; stale-socket and dead-level checks | `linux/scripts/01-core/sccache-s3-level.sh::sccache_start_server` | workaround | failed S3 writes are lost and one dead level stops the server | not-filed; [mozilla/sccache#3095](https://github.com/mozilla/sccache/issues/3095) closed; sccache#3142 closed #3095; the write retry is not filed | n/a: no upstream fix yet | file the write-retry issue |
| [34](#30-to-36-sccache) | mozilla/sccache | `EM_COMPILER_WRAPPER` cleared for a wrapped emcc | `linux/scripts/01-core/sccache-launcher.sh::EM_COMPILER_WRAPPER` | policy | em++ compiles deadlock the jobserver | wont-file; our configuration | n/a: our launcher setup, never retires | a sentence in the emcc PR |
| [35](#30-to-36-sccache) | mozilla/sccache | `-B` compiler resolution avoided by a probe | `linux/scripts/02-toolchain/probe-sccache.sh` | workaround | sccache fails on a compiler it cannot identify | filed; [mozilla/sccache#1102](https://github.com/mozilla/sccache/issues/1102) open | SCCACHE_SOURCE_REV once #1102 is fixed | keep the probe |
| [36](#30-to-36-sccache) | mozilla/sccache | cache-key suffix for module interface units | `linux/scripts/01-core/sccache-module-buster.sh` | workaround | a stale module object could be served; never reproduced | wont-file; cause unproven | n/a: nothing to report upstream | keep |
| [37](#37-pthreadpool-and-xnnpack-force-their-own-ccache-launcher) | google/XNNPACK | pthreadpool and XNNPACK `FORCE` their own ccache launcher | `linux/scripts/01-core/cmake-cache-linker.sh::append_cmake_compiler_cache_pin` | workaround | fetched ORT, LiteRT and torch trees skip our compiler cache | filed; [google/pthreadpool#105](https://github.com/google/pthreadpool/issues/105) open, [google/XNNPACK#12491](https://github.com/google/XNNPACK/issues/12491) open | n/a: the trees come at ORT, LiteRT and torch pins | address feedback on #105 and #12491 |
| [38](#38-to-43-vulkan-sdk-components) | LunarG Vulkan SDK | compiler shims append `-Wno-error` | `linux/scripts/02-toolchain/vulkan.sh::_cc_shim_dir` | workaround | GCC 16 warnings fail `-Werror` SDK components | not-filed; SDK 1.4.363.1 on x86-64 with GCC 16.2.0: all 21 components build without them | n/a: the warnings are uncaptured | remove the shims and let a chain build confirm |
| [39](#38-to-43-vulkan-sdk-components) | microsoft/DirectXShaderCompiler | `-DSPIRV_WERROR=OFF` on the DXC row | `linux/scripts/02-toolchain/vulkan.sh::-DHLSL_INCLUDE_TESTS=OFF -DSPIRV_WERROR=OFF` | workaround | GCC 16's `-Warray-bounds` on the vendored `timer.h` failed `-Werror` | fixed-upstream; [KhronosGroup/SPIRV-Tools#6807](https://github.com/KhronosGroup/SPIRV-Tools/issues/6807) merged; the DXC in our SDK vendors a SPIRV-Tools with it | VULKAN_VERSION 1.4.363.0, already reached | build DXC with SPIRV_WERROR=ON, then remove the flag |
| [40](#38-to-43-vulkan-sdk-components) | shader-slang/slang-rhi | empty `SLANG_RHI_DAWN_URL` with WGPU off | `linux/scripts/02-toolchain/vulkan.sh::SLANG_RHI_DAWN_URL` | workaround | riscv64 stops at `Unsupported processor architecture` | filed; [shader-slang/slang-rhi#1052](https://github.com/shader-slang/slang-rhi/issues/1052) open | VULKAN_VERSION once its slang-rhi guards the Dawn block | address review feedback |
| [41](#38-to-43-vulkan-sdk-components) | SaschaWillems/VulkanCapsViewer | `VULKAN_LOADER_INSTALL_DIR` passed explicitly | `linux/scripts/02-toolchain/vulkan.sh::VULKAN_LOADER_INSTALL_DIR` | workaround | the viewer links the host's `/lib/libvulkan.so` | filed; [SaschaWillems/VulkanCapsViewer#292](https://github.com/SaschaWillems/VulkanCapsViewer/issues/292) open | VULKAN_VERSION once the viewer falls back to `find_package(Vulkan)` | address review feedback |
| [42](#38-to-43-vulkan-sdk-components) | shader-slang/slang | extra `copy-gfx-slang-modules` target | `linux/scripts/02-toolchain/vulkan.sh::copy-gfx-slang-modules` | workaround | the SDK ships without the `.slang` modules | fixed-upstream; [shader-slang/slang#15206](https://github.com/shader-slang/slang/issues/15206) merged; in v2026.24.1, not in SDK 1.4.370.0 | VULKAN_VERSION at the first SDK with slang v2026.24.1 | drop the target at that SDK |
| [43](#38-to-43-vulkan-sdk-components) | LunarG Vulkan SDK | global apt `assume-yes` for `./vulkansdk` | `linux/scripts/02-toolchain/vulkan.sh::90assume-yes` | policy | `./vulkansdk` aborts at the apt prompt | wont-file; the prompt is intended | n/a: the cause is ours | pass `--skip-deps` instead |
| [44](#44-slang-invariant-on-position) | shader-slang/slang | `Invariant` added on `Position` after compile | `linux/scripts/lib/slang-compile.sh::Invariant` | workaround | vertex shaders lack an invariant `Position` | fixed-upstream; [shader-slang/slang#15222](https://github.com/shader-slang/slang/issues/15222) merged; unreleased | SLANG_VERSION at the first release with `[vk::invariant]` | drop the pass once consumers use the attribute |
| [45](#45-and-46-tvm) | apache/tvm-tirx | FindLLVM cross fallback, static pick, `llvm::` kept local | `linux/scripts/05-frameworks/tvm.sh::patch_tvm_findllvm_dylib_fallback` | workaround | the cross build runs the target `llvm-config`; Torch-ROCm crashes | filed; [apache/tvm-tirx#298](https://github.com/apache/tvm-tirx/issues/298) open; covers the cross fallback only | TVM_COMMIT once tvm-tirx carries the fix | address review feedback |
| [46](#45-and-46-tvm) | apache/tvm | `cxxabi.h` shim prefers GCC's header | `linux/scripts/05-frameworks/tvm-llvm-compat.sh::cxxabi` | workaround | probably nothing; it may never fire | wont-file | n/a: local shim | confirm it fires, or delete it |
| [47](#47-to-51-small-host-tools) | cheshirekow/cmake_format | vendored `re.Scanner` for Python 3.15 | `linux/scripts/lib/cmakelang-py315.py` | workaround | cmake-format fails on Python 3.15 | wont-file; [cheshirekow/cmake_format#356](https://github.com/cheshirekow/cmake_format/issues/356) closed; unmaintained; the same fix closed unmerged | n/a: upstream is unmaintained | keep |
| [48](#47-to-51-small-host-tools) | dart-lang/dartdoc | theme follows `prefers-color-scheme` | `linux/scripts/lib/dartdoc-build.sh::prefers-color-scheme` | workaround | the API docs ignore the reader's dark mode | fixed-upstream; [dart-lang/dartdoc#4360](https://github.com/dart-lang/dartdoc/issues/4360) merged, [dart-lang/dartdoc#4069](https://github.com/dart-lang/dartdoc/issues/4069) open; in 10.1.0-wip, not in 10.0.0 | DARTDOC_VERSION 10.1.0 or later | drop the injection at 10.1.0 |
| [49](#47-to-51-small-host-tools) | flutter/flutter | engine `compiler_prefix = "ccache "` replaced | `linux/scripts/05-frameworks/flutter/riscv64-engine-lib.sh::compiler_prefix` | workaround | the riscv64 engine compiles through ccache, not our launcher | filed; [flutter/flutter#199150](https://github.com/flutter/flutter/issues/199150) open | FLUTTER_RISCV64_MAIN_COMMIT once `BUILD.gn` takes a launcher argument | PR once the issue is answered |
| [50](#47-to-51-small-host-tools) | flutter/flutter | GCC's `libgcc_s` ahead of the engine's `_Unwind_*` exports | `linux/scripts/06-packaging/bundle-loader.sh::gcc-unwinder` | workaround | Flutter apps cannot catch another library's C++ exceptions | fixed-upstream; [flutter/flutter#196451](https://github.com/flutter/flutter/issues/196451) merged; not in stable; cherry-pick requested | FLUTTER_VERSION at the first stable with #196451 | drop after the stable bump |
| [51](#47-to-51-small-host-tools) | trifectatechfoundation/sudo-rs | `sudo` wrapper strips `--preserve-env*` | `linux/Dockerfile.toolchain::preserve-env` | workaround | `sudo --preserve-env` misbehaves in the image | filed; [trifectatechfoundation/sudo-rs#1299](https://github.com/trifectatechfoundation/sudo-rs/issues/1299) open | n/a: sudo-rs comes from Ubuntu, not a pin of ours | re-test; at most a +1 on #1299 |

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
Checked upstream: trunk and 16.2 still lack the flag at `Makefile.am:137`
([the post](https://inbox.sourceware.org/gcc-patches/20260619094949.412620-1-erik@riscstar.com/)).

## 21. slang: riscv64 pointer size and byte order (fixed upstream)

Retired with the Vulkan SDK whose slang carries upstream PR #12305. `slang.h` derived
`SLANG_PTR_IS_64` and the byte order from a processor list without riscv64. Our patch backported the
fix and left with that bump. The recheck on each SDK bump:
[foreign-arch SDK](vulkan-foreign-arch-sdk.md#upstream-patches-recheck-on-every-sdk-bump).

## 28. LLVM: lldb's `SymbolFileCTF` uses zlib without linking it

`02-toolchain/llvm-cross.sh` (`llvm_cross_stage_zlib_headers`) copies `zlib.h` and `zconf.h` into a
private include directory and adds it with `-isystem`. `SymbolFileCTF.cpp` includes `<zlib.h>` under
`LLVM_ENABLE_ZLIB`, but its `CMakeLists.txt` links only lldbCore and lldbSymbol. The file is unchanged
on `main`. The branch `lldb-ctf-zlib` on our fork links
`ZLIB::ZLIB` as the gdb-remote plugin does. LLVM wants PR text written by a person, so the owner files it
([`CMakeLists.txt:1`](https://github.com/llvm/llvm-project/blob/b79aefbb04/lldb/source/Plugins/SymbolFile/CTF/CMakeLists.txt#L1),
[`SymbolFileCTF.cpp:41`](https://github.com/llvm/llvm-project/blob/b79aefbb04/lldb/source/Plugins/SymbolFile/CTF/SymbolFileCTF.cpp#L41)).

## 29. LLVM: AArch64 instruction selection aborts on 256-bit vectors

llvmpipe at `LP_NATIVE_VECTOR_WIDTH=256` (entry 95) sometimes aborts on arm64 with
`LLVM ERROR: Cannot select: v4f32 = bitcast … extract_subvector`. We change nothing for it; consumers
see it as an intermittent red. No llvm-project or Mesa issue matches
([search](https://github.com/llvm/llvm-project/issues?q=%22Do+not+know+how+to+split+this+operator%27s+operand%22+aarch64)).
Capture the llvmpipe IR with `GALLIVM_DEBUG=dumpbc` at width 256 and reproduce with `llc` on `main`.

## 30 to 36. sccache

Entries 30, 31 and 32 are the three patches of the hub's sccache build; their fixes, proof and the
way back to mozilla's release are on [the sccache build page](../shared/upstream/sccache/README.md).
Patch `0003` touches two concerns, so it goes as two PRs: the probe environment, then emcc support.
Both are rebased on `main` as the branches `detection-probe-env` and `emcc-support` of our fork.
sccache wants the PR text in the contributor's own words, so the owner writes it.
Upstream merged `0001` and `0002` as mozilla/sccache#3119 and #3124 after our pinned revision.
`main` still does not know emcc, and its probe still inherits `SCCACHE_START_SERVER`
([`compiler.rs:1934`](https://github.com/mozilla/sccache/blob/14f2903/src/compiler/compiler.rs#L1934),
[`cmdline.rs:204`](https://github.com/mozilla/sccache/blob/14f2903/src/cmdline.rs#L204)).

- 33. `01-core/sccache-s3-level.sh` works around three behaviours. A failed S3 write is logged only
  at warn and never retried, so a drain re-uploads it. `--show-stats` exits 0 behind a stale
  socket. One level that fails its start-up check stops the whole server. The S3 store still has no
  retry layer and only counts failed background writes
  ([`s3.rs:14`](https://github.com/mozilla/sccache/blob/14f2903/src/cache/s3.rs#L14),
  [sccache#3067](https://github.com/mozilla/sccache/pull/3067)). The dead-server part is
  [sccache#3095](https://github.com/mozilla/sccache/issues/3095), closed by
  [sccache#3142](https://github.com/mozilla/sccache/pull/3142); a write-only retry is not filed.
- 34. `01-core/sccache-launcher.sh` clears `EM_COMPILER_WRAPPER` for a wrapped emcc. Otherwise the
  em++ compiles hold every job token while emcc's inner calls wait for one. The nested sccache is our
  configuration, so this is at most a sentence in the emcc PR.
- 35. mozilla/sccache#1102: sccache mishandles `-B`. `02-toolchain/probe-sccache.sh` detects the
  broken shape and avoids it; there is no patch.
- 36. `01-core/sccache-module-buster.sh` adds a cache-key suffix for module interface units. The
  stale object never reproduced, so there is nothing to report.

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

- 38. Compiler shims append `-Wno-error` to every call. On x86-64 with GCC 16.2.0 all 21 components of
  SDK 1.4.363.1 build without them; a chain build has to confirm the removal.
- 39. `-DSPIRV_WERROR=OFF`, on the DXC row only. GCC 16 reported `-Warray-bounds` in SPIRV-Tools'
  `source/util/timer.h`. SPIRV-Tools silences it by pragma since
  [SPIRV-Tools#6807](https://github.com/KhronosGroup/SPIRV-Tools/pull/6807), in SDK 1.4.363.0, so its own
  build keeps `-Werror`. DXC vendors a SPIRV-Tools with that fix, so the flag can go after a `-Werror` run
  of DXC. The row's `LLVM_ENABLE_WERROR=OFF` repeats DXC's default and can go.
- 40. slang-rhi runs its Dawn URL block even when WGPU is off and stops at
  `Unsupported processor architecture` on riscv64. We pass `-DSLANG_RHI_DAWN_URL=`.
  [slang-rhi#1052](https://github.com/shader-slang/slang-rhi/pull/1052) guards the block with the WGPU switch
  ([`CMakeLists.txt:277`](https://github.com/shader-slang/slang-rhi/blob/d29c45d3f4b9/CMakeLists.txt#L277)).
- 41. VulkanCapsViewer links `${VULKAN_LOADER_INSTALL_DIR}/lib/libvulkan.so`, which becomes the host's
  `/lib/libvulkan.so` when the variable is unset.
  [VulkanCapsViewer#292](https://github.com/SaschaWillems/VulkanCapsViewer/pull/292) falls back to
  `find_package(Vulkan)`
  ([`CMakeLists.txt:90`](https://github.com/SaschaWillems/VulkanCapsViewer/blob/0f95d9518f82/CMakeLists.txt#L90)).
- 42. A plain slang install does not copy the `.slang` modules, so we build
  `copy-gfx-slang-modules` too. slang installs the modules from the source tree since
  [slang#15206](https://github.com/shader-slang/slang/pull/15206), in v2026.24.1 but not in
  SDK 1.4.370.0; drop our target with the next SDK.
- 43. `./vulkansdk` runs `apt-get install` without `-y`; we write an apt `assume-yes` file. The
  prompt is intended, so the cause is ours: pass `--skip-deps` instead (`vulkansdk` lines 582 and
  755 in SDK 1.4.370.0).

## 44. slang: `Invariant` on `Position`

`lib/slang-compile.sh` patches every Output `BuiltIn Position` in the SPIR-V to `Invariant`,
because slangc could not emit the decoration. slang#15222 adds `[vk::invariant]` on master; the newest
release does not carry it yet. Drop the pass when consumers can use the attribute.

## 45 and 46. TVM

`05-frameworks/tvm.sh` edits TVM's `FindLLVM.cmake` twice and its version script once. FindLLVM
runs the target's `llvm-config` in a cross build when `LLVM_LIBS` is empty, so we link the imported
`LLVM` target. An installed LLVM package maps `all` to nothing, so we pick the static targets. The
version script keeps `llvm::` symbols local, because inline LLVM members escaped `--exclude-libs` and
crashed under Torch-ROCm. FindLLVM moved to apache/tvm-tirx with the defect intact;
[tvm-tirx#298](https://github.com/apache/tvm-tirx/pull/298) links the imported target there
([`FindLLVM.cmake:118`](https://github.com/apache/tvm-tirx/blob/31c158a/cmake/utils/FindLLVM.cmake#L118-L122)).
`tvm-llvm-compat.sh` (46) prefers GCC's `cxxabi.h`; it probably never fires with our LLVM.

## 47 to 51. Small host tools

- 47. `lib/cmakelang-py315.py` gives cmakelang a vendored `re.Scanner`, because Python 3.15 rejects
  its capturing groups. The project has been inactive for years, and a PR with this exact fix,
  [cmake_format#356](https://github.com/cheshirekow/cmake_format/pull/356), was closed unmerged.
- 48. `lib/dartdoc-build.sh` injects a script that makes the theme follow `prefers-color-scheme`.
  dart-lang/dartdoc#4069 asked for exactly that, and
  [dartdoc#4360](https://github.com/dart-lang/dartdoc/pull/4360) does it on `main` as 10.1.0-wip, not in
  10.0.0. The injection goes with dartdoc 10.1.0.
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
  open and deliberately not done. Re-test before a +1; the image runs as root anyway.
