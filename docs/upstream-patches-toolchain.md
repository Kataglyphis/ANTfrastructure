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
`Makefile.am` and regenerate `Makefile.in`; do not send our `sed` on the generated file. Send it to
`gcc-patches@`, citing both bugs.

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
- 43. `./vulkansdk` runs `apt-get install` without `-y`; we write an apt `assume-yes` file.

## 44. slang: `Invariant` on `Position`

`lib/slang-compile.sh` patches every Output `BuiltIn Position` in the SPIR-V to `Invariant`,
because slangc could not emit the decoration. slang#15222 adds `[vk::invariant]` on master; the newest
release does not carry it yet. Drop the pass when consumers can use the attribute.

## 45 and 46. TVM

`05-frameworks/tvm.sh` edits TVM's `FindLLVM.cmake` twice and its version script once. FindLLVM
runs the target's `llvm-config` in a cross build when `LLVM_LIBS` is empty, so we link the imported
`LLVM` target. An installed LLVM package maps `all` to nothing, so we pick the static targets. The
version script keeps `llvm::` symbols local, because inline LLVM members escaped `--exclude-libs` and
crashed under Torch-ROCm. TVM's `main` deleted FindLLVM, so these matter only on the 0.27 line.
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
