<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patches: compilers, sccache and SDK tools

Why each GCC, LLVM, sccache, Vulkan SDK and small-tool row of the [Linux upstream
inventory](upstreamable-patches.md) exists, with the text to send where one is ready.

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

## 21. slang: riscv64 pointer size and byte order (fixed upstream)

Retired with the Vulkan SDK whose slang carries upstream PR #12305. `slang.h` derived
`SLANG_PTR_IS_64` and the byte order from a processor list without riscv64. Our patch backported the
fix and left with that bump. The recheck on each SDK bump:
[foreign-arch SDK](vulkan-foreign-arch-sdk.md#upstream-patches-recheck-on-every-sdk-bump).

## 28. LLVM: lldb's `SymbolFileCTF` uses zlib without linking it

`02-toolchain/llvm-cross.sh` (`llvm_cross_stage_zlib_headers`) copies `zlib.h` and `zconf.h` into a
private include directory and adds it with `-isystem`. `SymbolFileCTF.cpp` includes `<zlib.h>` under
`LLVM_ENABLE_ZLIB`, but its `CMakeLists.txt` links only lldbCore and lldbSymbol. The file is unchanged
on `main`. The fix for upstream adds `${LLVM_ZLIB_LIBRARIES}` to `LINK_LIBS`.

## 29. LLVM: AArch64 instruction selection aborts on 256-bit vectors

llvmpipe at `LP_NATIVE_VECTOR_WIDTH=256` (entry 95) sometimes aborts on arm64 with
`LLVM ERROR: Cannot select: v4f32 = bitcast … extract_subvector`. We change nothing for it; consumers
see it as an intermittent red. No llvm-project issue matches. Capture the IR before filing.

## 30 to 36. sccache

Entries 30, 31 and 32 are the three patches of the hub's sccache build; their fixes, proof and the
way back to mozilla's release are on [the sccache build page](../shared/upstream/sccache/README.md).
Patch `0003` touches two concerns, so send it as two PRs: the probe environment, then emcc support.

- 33. `01-core/sccache-s3-level.sh` works around three behaviours. A failed S3 write is logged only
  at warn and never retried, so a drain re-uploads it. `--show-stats` exits 0 behind a stale
  socket. One level that fails its start-up check stops the whole server. No upstream issue matches.
- 34. `01-core/sccache-launcher.sh` clears `EM_COMPILER_WRAPPER` for a wrapped emcc. Otherwise the
  em++ compiles hold every job token while emcc's inner calls wait for one.
- 35. mozilla/sccache#1102: sccache mishandles `-B`. `02-toolchain/probe-sccache.sh` detects the
  broken shape and avoids it; there is no patch.
- 36. `01-core/sccache-module-buster.sh` adds a cache-key suffix for module interface units. The
  stale object never reproduced, so there is nothing to report.

## 37. pthreadpool and XNNPACK force their own ccache launcher

Both run `FIND_PROGRAM(CCACHE_BINARY ccache)` and then set `CMAKE_<LANG>_COMPILER_LAUNCHER` with
`CACHE … FORCE`, which overrides the launcher for the whole tree they are fetched into (ORT, LiteRT,
torch). `append_cmake_compiler_cache_pin` in `01-core/cmake-cache-linker.sh` passes
`-DCCACHE_BINARY=<our launcher>` so the forced value is ours. The fix upstream: set the launcher only
when the user has not, and without `FORCE`.

## 38 to 43. Vulkan SDK components

`02-toolchain/vulkan.sh` builds the SDK with LunarG's `./vulkansdk` and carries these changes:

- 38. Compiler shims append `-Wno-error` to every call, for GCC 16 warnings nobody has captured yet.
- 39. `-DSPIRV_WERROR=OFF`: GCC 16 reports `-Warray-bounds` in SPIRV-Tools' `source/util/timer.h`,
  likely a false positive. Reduce it to decide between a GCC and a SPIRV-Tools report. The DXC row's
  `LLVM_ENABLE_WERROR=OFF` repeats DXC's default and can go.
- 40. slang-rhi runs its Dawn URL block even when WGPU is off and stops at
  `Unsupported processor architecture` on riscv64. We pass `-DSLANG_RHI_DAWN_URL=`. Upstream should
  guard the block with the WGPU switch.
- 41. VulkanCapsViewer links `${VULKAN_LOADER_INSTALL_DIR}/lib/libvulkan.so`, which becomes the host's
  `/lib/libvulkan.so` when the variable is unset. `find_package(Vulkan)` is the fix.
- 42. A plain slang install does not copy the `.slang` modules, so we build
  `copy-gfx-slang-modules` too. slang#15161 fixed a related regression; re-check after the bump.
- 43. `./vulkansdk` runs `apt-get install` without `-y`; we write an apt `assume-yes` file. The
  prompt is intended, so the cause is ours: pass `--skip-deps` instead.

## 44. slang: `Invariant` on `Position`

`lib/slang-compile.sh` patches every Output `BuiltIn Position` in the SPIR-V to `Invariant`,
because slangc could not emit the decoration. slang#15222 adds `[vk::invariant]` on master; the newest
release does not carry it yet. Drop the pass when consumers can use the attribute.

## 45 and 46. TVM

`05-frameworks/tvm.sh` edits TVM's `FindLLVM.cmake` twice and its version script once. FindLLVM
runs the target's `llvm-config` in a cross build when `LLVM_LIBS` is empty, so we link the imported
`LLVM` target. An installed LLVM package maps `all` to nothing, so we pick the static targets. The
version script keeps `llvm::` symbols local, because inline LLVM members escaped `--exclude-libs` and
crashed under Torch-ROCm. FindLLVM moved to apache/tvm-tirx with the defect intact, so a fix goes there.
`tvm-llvm-compat.sh` (46) prefers GCC's `cxxabi.h`; it probably never fires with our LLVM.

## 47 to 51. Small host tools

- 47. `lib/cmakelang-py315.py` gives cmakelang a vendored `re.Scanner`, because Python 3.15 rejects
  its capturing groups. The project has been inactive for years.
- 48. `lib/dartdoc-build.sh` injects a script that makes the theme follow `prefers-color-scheme`.
  dart-lang/dartdoc#4069 asks for exactly that.
- 49. `05-frameworks/flutter/riscv64-engine-lib.sh` replaces the engine's
  `compiler_prefix = "ccache "` in `build/toolchain/linux/BUILD.gn` with our launcher. `use_ccache` is
  the only knob; a `cc_wrapper` gn argument, as Chromium has, would do.
- 50. `06-packaging/bundle-loader.sh --gcc-unwinder` puts GCC's `libgcc_s` ahead of the `_Unwind_*`
  symbols the Flutter 3.50 engine exports, which cannot catch another library's C++ exceptions. flutter/flutter#196451 fixed it on master; the
  cherry-pick request is in [Linux upstream drafts](../linux/upstream/README.md).
- 51. `linux/Dockerfile.toolchain` installs a `sudo` wrapper that strips `--preserve-env*`, which
  sudo-rs mishandled. sudo-rs#1299 is open. Re-test before filing; the image runs as root anyway.

## Verification

The verification pass checked each row below against upstream's current code. [The verdicts](upstreamable-patches.md#verification-verdicts) are defined on the Linux page.

| Row | Verdict | Why | Evidence |
| --- | --- | --- | --- |
| [1](#1-libstdc--nostdinc-for-srcc23) | filed | Trunk and 16.2 still lack the flag, but the same patch is already on `gcc-patches@` with no replies. Reply there with our numbers (`std.cc` 1 byte to 113108 bytes); send no second patch. | [gcc-patches post](https://inbox.sourceware.org/gcc-patches/20260619094949.412620-1-erik@riscstar.com/), `Makefile.am:137` |
| [28](#28-llvm-lldbs-symbolfilectf-uses-zlib-without-linking-it) | send | The plugin includes `zlib.h` and calls `inflate` but does not link `ZLIB::ZLIB`. One line in `LINK_LIBS`; no issue or PR exists. | [`CMakeLists.txt:1`](https://github.com/llvm/llvm-project/blob/b79aefbb04/lldb/source/Plugins/SymbolFile/CTF/CMakeLists.txt#L1), [`SymbolFileCTF.cpp:41`](https://github.com/llvm/llvm-project/blob/b79aefbb04/lldb/source/Plugins/SymbolFile/CTF/SymbolFileCTF.cpp#L41) |
| [29](#29-llvm-aarch64-instruction-selection-aborts-on-256-bit-vectors) | unclear | No matching LLVM or Mesa issue, and we have only a sporadic abort. Capture the llvmpipe IR (`GALLIVM_DEBUG=dumpbc`) at width 256 and reproduce with `llc` on LLVM `main`. | [LLVM issue search](https://github.com/llvm/llvm-project/issues?q=%22Do+not+know+how+to+split+this+operator%27s+operand%22+aarch64) |
| [32](#30-to-36-sccache) | send | sccache `main` does not know emcc, and the probe still inherits `SCCACHE_START_SERVER`. No issue or PR; the maintainer merges. Send two PRs: probe environment, then emcc detection. | [`compiler.rs:1934`](https://github.com/mozilla/sccache/blob/14f2903/src/compiler/compiler.rs#L1934), [`cmdline.rs:204`](https://github.com/mozilla/sccache/blob/14f2903/src/cmdline.rs#L204) |
| [33](#30-to-36-sccache) | send | The S3 store still has no retry layer and only counts failed background writes. A write-only retry is general; the dead-server part is already #3095. | [`s3.rs:14`](https://github.com/mozilla/sccache/blob/14f2903/src/cache/s3.rs#L14), [sccache#3067](https://github.com/mozilla/sccache/pull/3067), [sccache#3095](https://github.com/mozilla/sccache/issues/3095) |
| [34](#30-to-36-sccache) | skip | A nested sccache through `EM_COMPILER_WRAPPER` is our configuration, fixed by one launcher line. At most a sentence in the emcc PR (32). | [`sccache-launcher.sh:60`](../linux/scripts/01-core/sccache-launcher.sh), [`build-cache-tiers.md:2144`](../docs/build-cache-tiers.md) |
| [37](#37-pthreadpool-and-xnnpack-force-their-own-ccache-launcher) | send | Both projects still `FORCE` the ccache they find over the user's launcher. An `if(NOT CMAKE_<LANG>_COMPILER_LAUNCHER)` guard is small and general; no issue or PR exists. | [XNNPACK `CMakeLists.txt:25`](https://github.com/google/XNNPACK/blob/5dbaecf736/CMakeLists.txt#L25-L31), [pthreadpool `CMakeLists.txt:15`](https://github.com/google/pthreadpool/blob/3008616a63/CMakeLists.txt#L15-L21) |
| [38](#38-to-43-vulkan-sdk-components) | unclear | Without the GCC 16 warnings per SDK component neither owner nor defect is known. The SDK sets no `-Werror` itself; capture a log without the shims first. | [`vulkan.sh:278`](../linux/scripts/02-toolchain/vulkan.sh) |
| [39](#38-to-43-vulkan-sdk-components) | fixed | SPIRV-Tools silences the `timer.h` warning by pragma since PR #6807, in v2026.4 and SDK 1.4.363.0. Drop `SPIRV_WERROR=OFF` at the next bump, after a `-Werror` run. | [SPIRV-Tools#6807](https://github.com/KhronosGroup/SPIRV-Tools/pull/6807) |
| [40](#38-to-43-vulkan-sdk-components) | send | The Dawn URL block stops riscv64 with `FATAL_ERROR` although WGPU is off. A guard on the WGPU option is small and saves us two cache overrides. | [`CMakeLists.txt:277`](https://github.com/shader-slang/slang-rhi/blob/d29c45d3f4b9/CMakeLists.txt#L277) |
| [41](#38-to-43-vulkan-sdk-components) | send | With `VULKAN_LOADER_INSTALL_DIR` empty, Linux links `/lib/libvulkan.so` silently. A `find_package(Vulkan)` fallback is small, and the maintainer takes build PRs. | [`CMakeLists.txt:90`](https://github.com/SaschaWillems/VulkanCapsViewer/blob/0f95d9518f82/CMakeLists.txt#L90) |
| [42](#38-to-43-vulkan-sdk-components) | fixed | slang installs the `.slang` modules from the source tree since PR #15206, in v2026.24.1 but not in SDK 1.4.370.0. Drop our target with the next SDK. | [slang#15206](https://github.com/shader-slang/slang/pull/15206) |
| [43](#38-to-43-vulkan-sdk-components) | skip | The cause is ours: the prompt is intended for an interactive installer, which has `--skip-deps`. Pass `--skip-deps` instead of the global apt `assume-yes` file. | `vulkansdk` lines 582 and 755 in SDK 1.4.370.0 |
| [45](#45-and-46-tvm) | send | FindLLVM moved to apache/tvm-tirx, where a cross build still runs the target's `llvm-config` and `llvm::` symbols stay exported. Write the fix against tvm-tirx. | [tvm-tirx `FindLLVM.cmake:118`](https://github.com/apache/tvm-tirx/blob/31c158a/cmake/utils/FindLLVM.cmake#L118-L122) |
| [47](#47-to-51-small-host-tools) | skip | cmake_format has had no commit for years, and a PR with this exact Python 3.15 fix (#356) was closed unmerged. | [cmake_format#356](https://github.com/cheshirekow/cmake_format/pull/356), [`__init__.py:135`](https://github.com/cheshirekow/cmake_format/blob/eff5df1f41/cmakelang/lex/__init__.py#L135) |
| [48](#47-to-51-small-host-tools) | fixed | dartdoc follows `prefers-color-scheme` on first load since PR #4360, on `main` as 10.1.0-wip, not in 10.0.0. Our patch goes with dartdoc 10.1.0. | [dartdoc#4360](https://github.com/dart-lang/dartdoc/pull/4360), [`_head.html:34`](https://github.com/dart-lang/dartdoc/blob/0843fa5ada/lib/templates/_head.html#L34) |
| [49](#47-to-51-small-host-tools) | send | The engine's `BUILD.gn` still hard-codes `compiler_prefix = "ccache "`. A gn argument for the launcher is small, and Flutter merged a similar outside ccache change (#180737). | [flutter `BUILD.gn:27`](https://github.com/flutter/flutter/blob/9200f83ae2/engine/src/build/toolchain/linux/BUILD.gn#L27-L29), [flutter#180737](https://github.com/flutter/flutter/pull/180737) |
| [51](#47-to-51-small-host-tools) | filed | Issue #1299 is open with long discussion and deliberately not done. At most a +1; the wrapper does not matter for an image that runs as root. | [sudo-rs#1299](https://github.com/trifectatechfoundation/sudo-rs/issues/1299) |
