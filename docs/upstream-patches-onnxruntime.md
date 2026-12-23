<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patches: ONNX Runtime, GenAI and MIGraphX

Why each ONNX Runtime, plugin EP, GenAI, llguidance and MIGraphX row of the [Linux upstream
inventory](upstreamable-patches.md) exists, with the text to send where one is ready.

`apply_ort_cpu_source_patches` and `apply_ort_gpu_source_patches` in
`03-media/build/onnxruntime/build/lib/common.sh` apply the ONNX Runtime patches.

## Register

The rows come from `docs/patches/linux-onnxruntime.json`; [the register page](patch-register.md) defines the
columns. Records 26, 104, 105, 111 and 112 are shared with the Windows lane.

<!-- generated:patch-register.linux-onnxruntime:start -->
<!-- Written by docs/scripts/patch_register.py --write from docs/patches/; edit the records, not this table. -->

| ID | Upstream | Change | Where | Class | Breaks without it | Status | Retired by | Next |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| [3](#3-onnxruntime-genai-riscv64-is-not-a-known-target-platform) | microsoft/onnxruntime-genai | riscv64 arm in cmake/target_platform.cmake | `linux/scripts/patches/onnxruntime-genai/001-riscv64-target-platform.patch` | required | configure stops at Unsupported architecture on riscv64 | filed; [microsoft/onnxruntime-genai#3115](https://github.com/microsoft/onnxruntime-genai/issues/3115) open | ONNXRUNTIME_GENAI_VERSION at the first release with a riscv64 arm | address review feedback |
| [7](#7-onnxruntime-android-gradle-plugin-742-is-too-old-for-current-tooling) | microsoft/onnxruntime | Android Gradle Plugin 7.4.2 to 8.3.1, buildConfig opt-in | `linux/scripts/patches/onnxruntime/001-android-gradle-agp8-compat.patch` | required | the Android AAR build fails with current Gradle and JDK | filed; [microsoft/onnxruntime#34772](https://github.com/microsoft/onnxruntime/issues/34772) open | ONNXRUNTIME_VERSION at the first release on AGP 8 | address review feedback |
| [26](#26-onnxruntime-joined-cuda-standard-options-for-sccache) | microsoft/onnxruntime | CUDA plugin `SHELL:--std c++20` joined to `-std=c++20` | `linux/scripts/patches/onnxruntime/003-cuda-standard-sccache.patch`, `windows/scripts/build/Build-OnnxFromSource.ps1::ConvertTo-OrtCudaStandardText` | optimisation | nothing breaks; every CUDA compile misses the cache | draft-ready; branch `nvcc-long-std` on our sccache fork | SCCACHE_SOURCE_REV once sccache's nvcc table knows --std | the owner writes the PR, as sccache asks |
| [27](#27-onnxruntime-matmulnbits-marks-unfolded-4-bit-scales-as-packed) | microsoft/onnxruntime | MatMulNBits shared prepack takes PrePack's scale-fold guard | `linux/scripts/patches/onnxruntime/004-mlas-shared-prepack-scales-guard.patch` | required | riscv64 4-bit CompInt8 nodes fault on a null scale | filed; [microsoft/onnxruntime#34749](https://github.com/microsoft/onnxruntime/issues/34749) open; not built on `main`; #34516 covers only x64 | ONNXRUNTIME_VERSION at the first release with the guard | address review feedback |
| [99](#99-to-103-onnx-runtime-build-workarounds) | microsoft/onnxruntime | empty RUNPATH entries stripped from the plugins | `linux/scripts/06-packaging/normalize-ort-run-paths.sh` | policy | ld.so searches the working directory for the plugins' libraries | wont-file; the official wheel has only $ORIGIN | n/a: the cause is our linker flags, not upstream | find the empty entry in our flags |
| [100](#99-to-103-onnx-runtime-build-workarounds) | microsoft/onnxruntime | `<cstdint>` in dynamic_sparse_attention_impl.h | `linux/scripts/patches/onnxruntime/002-cuda-dynamic-sparse-attention-cstdint.patch` | required | nvcc fails under GCC 16 on uint32_t | filed; [microsoft/onnxruntime#34748](https://github.com/microsoft/onnxruntime/issues/34748) open; not rebuilt with the fix on `main` | ONNXRUNTIME_VERSION at the first release with the include | address review feedback |
| [101](#99-to-103-onnx-runtime-build-workarounds) | microsoft/cpp_client_telemetry | telemetry off | `linux/scripts/03-media/build/onnxruntime/build/30-build-native.sh::--no_telemetry`, `linux/scripts/03-media/build/onnxruntime/build/60-build-genai.sh::--no_telemetry`, `linux/scripts/03-media/build/onnxruntime/android/build-android.sh::--no_telemetry` | policy | telemetry stays off | wont-file; the sqlite warning does not reproduce with v1.31.1 | n/a: telemetry stays off by policy | keep |
| [103](#99-to-103-onnx-runtime-build-workarounds) | microsoft/onnxruntime | onnxruntimeConfig.cmake written for the plugin builds | `linux/scripts/03-media/build/onnxruntime/build/35-build-migraphx-plugin-ep.sh::onnxruntimeConfig.cmake` | policy | the plugin EPs' find_package(onnxruntime) fails | wont-file; ORT installs it through install(EXPORT) | n/a: upstream installs one; our staging drops it | fix our staging of the prefix |
| [104](#104-to-107-amds-migraphx-plugin-ep) | onnxruntime/onnxruntime-ep-amdgpu | NodeComputeInfo base with a virtual destructor | `linux/scripts/03-media/build/onnxruntime/build/patches/001-node-compute-info-lifetime.patch`, `windows/scripts/build/Build-OrtAmdgpuEpFromSource.ps1::001-node-compute-info-lifetime.patch` | required | deleting through OrtNodeComputeInfo is undefined behaviour at cleanup | filed; [onnxruntime/onnxruntime-ep-amdgpu#205](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/issues/205) open; PRs are for collaborators only; the fix branch is on our fork | ORT_AMDGPU_EP_COMMIT at the first commit with a virtual destructor | wait for a maintainer |
| [105](#104-to-107-amds-migraphx-plugin-ep) | onnxruntime/onnxruntime-ep-amdgpu | owning Ort::KernelRegistry under a mutex | `linux/scripts/03-media/build/onnxruntime/build/patches/002-kernel-registry-lifetime.patch`, `windows/scripts/build/Build-OrtAmdgpuEpFromSource.ps1::002-kernel-registry-lifetime.patch` | required | the kernel registry leaks and its creation races | filed; [onnxruntime/onnxruntime-ep-amdgpu#204](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/issues/204) open; PRs are for collaborators only; the fix branch is on our fork | ORT_AMDGPU_EP_COMMIT at the first commit owning its registry | wait for a maintainer |
| [106](#104-to-107-amds-migraphx-plugin-ep) | onnxruntime/onnxruntime-ep-amdgpu | `-D__HIP_PLATFORM_AMD__=1` in CXXFLAGS | `linux/scripts/03-media/build/onnxruntime/build/35-build-migraphx-plugin-ep.sh::-D__HIP_PLATFORM_AMD__=1` | workaround | HIP headers may miss the platform define | wont-file; upstream's scripts set it too | n/a: upstream's own scripts set the same flag | drop it after a build without it passes |
| [107](#104-to-107-amds-migraphx-plugin-ep) | onnxruntime/onnxruntime-ep-amdgpu | FetchContent deps pinned and seeded by hash | `linux/scripts/03-media/build/onnxruntime/build/35-build-migraphx-plugin-ep.sh::mgxep_seed_all`, `linux/scripts/03-media/build/onnxruntime/build/plugin-ep-seeds.txt` | policy | unhashed downloads enter the build | filed; [onnxruntime/onnxruntime-ep-amdgpu#203](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/issues/203) open; PRs are for collaborators only; the fix branch is on our fork | n/a: our seeds stay under the hash rule | wait for a maintainer |
| [108](#108-and-109-qualcomms-qnn-plugin-ep) | onnxruntime/onnxruntime-qnn | build.py run with python -S | `linux/scripts/03-media/build/onnxruntime/build/36-build-qnn-plugin-ep.sh::-S "${QNNEP_SRC}/tools/ci_build/build.py"` | workaround | build.py fails importing a missing helper when torch is importable | filed; [onnxruntime/onnxruntime-qnn#1327](https://github.com/onnxruntime/onnxruntime-qnn/issues/1327) open | ORT_QNN_EP_VERSION at the first release without the import | address review feedback |
| [109](#108-and-109-qualcomms-qnn-plugin-ep) | onnxruntime/onnxruntime-qnn | ort_core repointed to a local archive, SHA1 to SHA256 | `linux/scripts/03-media/build/onnxruntime/build/36-build-qnn-plugin-ep.sh::URL_HASH SHA256` | policy | the fork fetches ORT core unverified by our SHA256 rule | wont-file; SHA1 is the convention of the whole deps.txt | n/a: the one-ORT rule never retires | keep; move the anchor at the v2.9.0 bump |
| [110](#110-and-111-genai-and-llguidance) | microsoft/onnxruntime-genai | GenAI kept on the gil twin, no patch | `linux/scripts/03-media/free-threaded-twins.txt::onnxruntime-genai\|gil` | policy | a free-threaded GenAI could race in a C API that is not thread safe | wont-file; a feature issue saves nothing yet | ONNXRUNTIME_GENAI_VERSION at the first release declaring free-threading | none until upstream starts the work |
| [111](#110-and-111-genai-and-llguidance) | guidance-ai/llguidance | Cargo.lock bumps anyhow and crossbeam-epoch past two RustSec advisories | `shared/upstream/llguidance/patches/0001-cargo-lock-security-bumps.patch`, `linux/scripts/03-media/build/onnxruntime/build/lib/llguidance-lock.sh::0001-cargo-lock-security-bumps.patch`, `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::0001-cargo-lock` | required | the shipped GenAI links crates with known advisories | filed; [guidance-ai/llguidance#506](https://github.com/guidance-ai/llguidance/issues/506) open | ONNXRUNTIME_GENAI_VERSION once its deps.txt names a fixed llguidance | address review feedback; ask GenAI to re-pin after the merge |
| [112](#112-and-113-migraphx) | ROCm/AMDMIGraphX | explicit zero pads kept before MaxPool | `linux/scripts/patches/migraphx/001-preserve-zero-pad-maxpool.patch`, `shared/upstream/migraphx/patches/0001-preserve-zero-pad-maxpool.patch` | required | MaxPool after an explicit zero pad gives wrong results | fixed-upstream; [ROCm/AMDMIGraphX#5537](https://github.com/ROCm/AMDMIGraphX/issues/5537) merged; merged after the rocm-10.2 tag | ROCM_VERSION at the first release after rocm-10.2 with #5537 | drop at the ROCm bump; until then give the Windows copy the Linux test hunks |
| [113](#112-and-113-migraphx) | ROCm/AMDMIGraphX | PythonModules.cmake takes the pinned Python and pybind11 | `linux/scripts/patches/migraphx/002-select-pinned-python.patch` | policy | MIGraphX's scan may pick another Python than the pin | wont-file | n/a: pin policy, never retires | keep |
| [140](#140-onnxruntime-web-buildts-bundles-for-absent-wasm-variants) | microsoft/onnxruntime | onnxruntime-web build.ts drops the bundles of WASM variants we did not build | `linux/scripts/03-media/build/onnxruntime/build/50-build-js.sh::patch_web_build_targets` | workaround | the web bundle build fails on a missing asyncify or JSPI WASM | wont-file; upstream builds every variant | n/a: needed while those WASM variants are skipped | keep; an upstream skip option would be a feature request |
| [141](#141-cpuinfo-an-l2-cache-that-only-sysfs-knows) | pytorch/cpuinfo | the L2 count takes the size from sysfs, as the fill does, and both writes check the bounds | `linux/scripts/patches/onnxruntime/005-cpuinfo-l2-count.patch` | required | an arm64 app on the x86_64 Android emulator dies when it loads libonnxruntime.so, and arm64 Linux with a CPU missing from /proc/cpuinfo overwrites its heap | filed; [pytorch/cpuinfo#418](https://github.com/pytorch/cpuinfo/issues/418) open, [pytorch/cpuinfo#398](https://github.com/pytorch/cpuinfo/issues/398) open, [pytorch/cpuinfo#457](https://github.com/pytorch/cpuinfo/issues/457) open; someone else's PRs; ours is #457 without its test, and that carries #418 | ONNXRUNTIME_VERSION at the first release whose cpuinfo has the fix | none until cpuinfo merges one |

<!-- generated:patch-register.linux-onnxruntime:end -->

## 3. onnxruntime-genai: riscv64 is not a known target platform

`linux/scripts/patches/onnxruntime-genai/001-riscv64-target-platform.patch`, applied by
`03-media/build/onnxruntime/build/60-build-genai.sh`.

Two lines in `cmake/target_platform.cmake` add a `CMAKE_SYSTEM_PROCESSOR MATCHES "^riscv64.*"` arm
that sets `genai_target_platform` to `riscv64`. Without it configure stops at
`message(FATAL_ERROR "Unsupported architecture")`. It follows the shape of the `powerpc` arm above it
and cannot affect another architecture.

```
Add riscv64 to target_platform.cmake

CMAKE_SYSTEM_PROCESSOR is riscv64 on a riscv64 build and no branch matches it,
so configure stops at "Unsupported architecture". This adds the arm in the same
shape as the powerpc one above it.

Built and smoke-tested on riscv64.
```

Be ready to say what ran on riscv64. The evidence is the GEN1 lane under qemu-user; real silicon is
unproven ([GEN1](gen1-riscv64-genai.md)).

Checked upstream: `cmake/target_platform.cmake` still knows only arm64, x64 and powerpc on `main` and v0.20.0.
Filed as [onnxruntime-genai#3115](https://github.com/microsoft/onnxruntime-genai/pull/3115). Evidence: [onnxruntime-genai `target_platform.cmake:54`](https://github.com/microsoft/onnxruntime-genai/blob/271a99b/cmake/target_platform.cmake#L54-L64).

## 7. onnxruntime: Android Gradle Plugin 7.4.2 is too old for current tooling

`linux/scripts/patches/onnxruntime/001-android-gradle-agp8-compat.patch`, applied by
`03-media/build/onnxruntime/android/build-android.sh`. It moves
`com.android.tools.build:gradle` from 7.4.2 to 8.3.1 in two build files and adds the
`buildFeatures { buildConfig = true }` that AGP 8 needs.

The version number is a policy choice: upstream picks its own AGP and Gradle. File it as "AGP 8
compatibility" and let them choose. The `buildConfig` opt-in is the part every AGP 8 build needs.

```
java: build with Android Gradle Plugin 8

AGP 7.4.2 does not work with current Gradle/JDK combinations. This moves the
two build files to 8.3.1 and adds the buildFeatures { buildConfig = true } that
AGP 8 needs now that BuildConfig generation is opt-in.

Pick whichever 8.x you want to standardise on -- the buildConfig opt-in is
required either way.
```

Checked upstream: `main` still pins AGP 7.4.2 in both Gradle files without the `buildConfig` opt-in, and
nothing is filed. Evidence: [`build-android.gradle:76`](https://github.com/microsoft/onnxruntime/blob/034f51a/java/build-android.gradle#L76),
[`build.gradle:10`](https://github.com/microsoft/onnxruntime/blob/034f51a/java/src/test/android/build.gradle#L10).

## 23. onnxruntime-genai: ORT 1.31's model-package table (fixed upstream)

Retired with GenAI v0.19.0, whose `onnxruntime_inline.h` reads `OrtApi::GetModelPackageApi()` under
`ORT_API_VERSION >= 31` itself. The patch was deleted with that bump, on both lanes.

## 24 and 25. onnxruntime: the in-tree MIGraphX provider (retired)

`003-migraphx-gridsample.patch` added `GridSample` to the provider's op list, and
`004-migraphx-refuse-nonstandard-output.patch` refused a strided output instead of corrupting ORT's
dense buffer. Both left with the in-tree MIGraphX EP. The rocm image's only MIGraphX EP is AMD's plugin,
which lists every op `migraphx::get_onnx_operators()` returns and compiles with `standardize_outputs`.
Why neither was filed: [Linux upstream drafts](../linux/upstream/README.md#not-filed-and-why).

## 26. onnxruntime: joined CUDA standard options for sccache

`linux/scripts/patches/onnxruntime/003-cuda-standard-sccache.patch`. Both branches of
`cmake/onnxruntime_providers_cuda_plugin.cmake` use `SHELL:--std c++20`, and the pinned sccache parser
reads the value as a second input. The patch changes only those two options to `SHELL:-std=c++20`. A
postcondition refuses a missing, extra or remaining separated form before configure. The Windows
builder normalizes the same source through its patch API.

This is a cache-parser compatibility fix, not an nvcc defect. Unpatched, the CUDA build reports
uncached `multiple input files`; patched, its CUDA subcompilations hit the cache with no errors
([measured limits](build-cache-tiers.md#nvcc--hipcc)). The right upstream is sccache's nvcc argument
table, which has no `--std` entry: one entry there fixes every project. The branch `nvcc-long-std` on
our sccache fork adds it with a test. sccache wants the PR text in the contributor's own words.

Checked upstream: ORT still writes `SHELL:--std c++20`, and sccache's nvcc table still lacks `--std`. Evidence:
[`onnxruntime_providers_cuda_plugin.cmake:217`](https://github.com/microsoft/onnxruntime/blob/034f51a/cmake/onnxruntime_providers_cuda_plugin.cmake#L217),
[`nvcc.rs:1409`](https://github.com/mozilla/sccache/blob/14f2903/src/compiler/nvcc.rs#L1409).

## 27. onnxruntime: MatMulNBits marks unfolded 4-bit scales as packed

`linux/scripts/patches/onnxruntime/004-mlas-shared-prepack-scales-guard.patch`, applied through
`apply_ort_cpu_source_patches` on every arch.

In `matmul_nbits.cc`, `PrePack` folds 4-bit scales into packed B on a non-x86 target only when
`MlasQNBitGemmScalesPacked` says so (KleidiAI). `UseSharedPrePackedBuffers` checks that only under
`MLAS_TARGET_ARM64`. The session prepack pass calls it after every B `PrePack`. On riscv64 RVV a 4-bit
`CompInt8` node therefore sets `scales_are_packed_`, `Compute` passes a null `QuantBScale`, and the
RVV kernel faults on its first scale load. The patch gives the shared path PrePack's guard,
`!MLAS_TARGET_AMD64_IX86`. x86 and ARM64 compile to the same code, and LoongArch has the same bug.
`test-onnx-mlas-scale-guard.sh` checks that all three scale folds share one guard.

Checked upstream: the shared path still checks scale folding only under `MLAS_TARGET_ARM64`; #34516 covers only
x64. Filed as [onnxruntime#34749](https://github.com/microsoft/onnxruntime/pull/34749). Evidence: [`matmul_nbits.cc:1192`](https://github.com/microsoft/onnxruntime/blob/034f51a/onnxruntime/contrib_ops/cpu/quantization/matmul_nbits.cc#L1192).

## 99 to 103. ONNX Runtime build workarounds

- 99. `06-packaging/normalize-ort-run-paths.sh` strips empty `RUNPATH` entries from the ORT plugins; the core's
  go at build time ([final run path](ort-run-paths.md#the-core-leaves-the-build-with-its-final-run-path)).
  The official wheel has none, so the cause is ours: find the entry in our linker flags.
- 100. `linux/scripts/patches/onnxruntime/002-cuda-dynamic-sparse-attention-cstdint.patch` includes
  `<cstdint>` in `contrib_ops/cuda/bert/dynamic_sparse_attention_impl.h`, which names `uint32_t`. GCC
  16's `<string>` no longer pulls it in, so nvcc fails on Linux; MSVC's headers still include it.
  `main` and v1.32.0 still lack it.
- 101. The native, nvidia, GenAI and Android builds pass `--no_telemetry`, because telemetry stays off by policy. The
  GCC 16 `-Werror` failure in the SDK's vendored sqlite does not reproduce with v1.31.1.
- 102. Retired: the Dawn that ONNX Runtime v1.31.1 pins builds with GCC 16.2.0 without the two
  `invalid-constexpr` flags.
- 103. The chain's ORT prefix has no CMake package, so `35-build-migraphx-plugin-ep.sh` writes an
  `onnxruntimeConfig.cmake` for the plugin's `find_package`. ORT installs one, so the cause is our
  staging of the prefix.

Checked upstream:

- 99. The official 1.32.0 wheel has only `$ORIGIN` in `RUNPATH` (`readelf -d`), so the empty entry is ours.
- 100. Filed as [onnxruntime#34748](https://github.com/microsoft/onnxruntime/pull/34748). The header still names `uint32_t`
  without `<cstdint>`, and ORT merges such GCC fixes
  ([`dynamic_sparse_attention_impl.h:6`](https://github.com/microsoft/onnxruntime/blob/034f51a/onnxruntime/contrib_ops/cuda/bert/dynamic_sparse_attention_impl.h#L6),
  [onnxruntime#34637](https://github.com/microsoft/onnxruntime/pull/34637)).
- 101. Nothing to report: the sqlite warning does not reproduce with v1.31.1.
- 102. Without the captured diagnostic no Dawn defect can be named, and Dawn supports GCC only secondarily.
- 103. ORT installs `onnxruntimeConfig.cmake` through `install(EXPORT)`
  ([`CMakeLists.txt:2075`](https://github.com/microsoft/onnxruntime/blob/034f51a/cmake/CMakeLists.txt#L2075)).

## 104 to 107. AMD's MIGraphX plugin EP

`onnxruntime/onnxruntime-ep-amdgpu`, built by `35-build-migraphx-plugin-ep.sh` on Linux and by the
Windows lane from the same patch files. It takes pull requests from collaborators only, so file an
issue with the patch attached:

- 104. `build/patches/001-node-compute-info-lifetime.patch`: ORT's C `OrtNodeComputeInfo` has no
  virtual destructor, so deleting the plugin's derived type through it slices. The patch adds a base
  with a virtual destructor and casts in the callbacks.
- 105. `build/patches/002-kernel-registry-lifetime.patch`: the factory caches a raw
  `OrtKernelRegistry*`, which leaks and races. The patch holds an `Ort::KernelRegistry` under a mutex.
  Upstream's PR #9 changed a different file.
- 106. We add `-D__HIP_PLATFORM_AMD__=1` to `CXXFLAGS`; the plugin's CMake seems not to pass HIP's
  platform define. Verify before filing.
- 107. The plugin's `FetchContent_Declare` entries carry no `URL_HASH`. We pin and seed every one.

Checked upstream: `NodeComputeInfo` is still deleted through a base without a virtual destructor
([`mgx_ep.h:665`](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/blob/b2782b9/src/migraphx/mgx_ep.h#L665),
[`mgx_ep.cc:1832`](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/blob/b2782b9/src/migraphx/mgx_ep.cc#L1832)).
The factory still caches a raw, never-freed registry
([`mgx_factory.h:78`](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/blob/b2782b9/src/migraphx/mgx_factory.h#L78)).
[Issue #172](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/issues/172) asks how outsiders contribute.
Upstream's own scripts set the HIP define too
([`build_migraphx_ep_standalone.sh:84`](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/blob/b2782b9/scripts/build_migraphx_ep_standalone.sh#L84)),
so 106 has nothing to report. All eleven `FetchContent_Declare` entries still lack `URL_HASH`
([`CMakeLists.txt:24`](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/blob/b2782b9/src/CMakeLists.txt#L24)).

## 108 and 109. Qualcomm's QNN plugin EP

`36-build-qnn-plugin-ep.sh` builds `onnxruntime/onnxruntime-qnn`, an ORT fork that builds only the
plugin:

- 108. It runs `build.py` with `python -S`. `tools/python/util/__init__.py` imports
  `pytorch_export_helpers`, which the repository does not ship, whenever torch is importable.
- 109. A `sed` points `ort_core` at a local archive checked against the pinned commit and turns its
  `URL_HASH SHA1` into SHA256. The redirect is ours; the SHA1-only pin is worth an issue. Upstream's
  `main` moved the block to `cmake/external/onnxruntime_ort_core.cmake`, so our anchor will fail at
  the bump.

Checked upstream: the helper import is still there
([`__init__.py:19`](https://github.com/onnxruntime/onnxruntime-qnn/blob/48b5fee/tools/python/util/__init__.py#L19-L21)),
and [onnxruntime-qnn#1327](https://github.com/onnxruntime/onnxruntime-qnn/pull/1327)
removes it. SHA1 pins are the convention of the whole `deps.txt`
([`deps.txt:1`](https://github.com/onnxruntime/onnxruntime-qnn/blob/48b5fee/cmake/deps.txt#L1)), so 109 is not worth filing.

## 110 and 111. GenAI and llguidance

- 110. GenAI's `PYBIND11_MODULE` does not declare free-threading support, and the binding relies on
  the GIL to serialize a C API that is not thread safe. Our build marks GenAI `gil` in
  `03-media/free-threaded-twins.txt` and patches nothing. An issue draft waits for the owner
  (`BACKLOG.md`).
- 111. `shared/upstream/llguidance/patches/0001-cargo-lock-security-bumps.patch` moves anyhow and
  crossbeam-epoch in llguidance's `Cargo.lock` past two RustSec advisories. `check-cargo-lock.py` and
  `security-pins.txt` enforce them on both lanes. The lock bump is
  [llguidance#506](https://github.com/guidance-ai/llguidance/pull/506); ask GenAI to
  re-pin it after the merge.

Checked upstream: real free-threading needs thread-safety work in GenAI's C API that has not begun
([`python.cpp:590`](https://github.com/microsoft/onnxruntime-genai/blob/271a99b/src/python/python.cpp#L590)), so 110
files nothing. llguidance's `Cargo.lock` still locks anyhow 1.0.98 and crossbeam-epoch 0.9.18
([`Cargo.lock`](https://github.com/guidance-ai/llguidance/blob/4109929/Cargo.lock),
[RUSTSEC-2026-0190](https://github.com/rustsec/advisory-db/blob/main/crates/anyhow/RUSTSEC-2026-0190.md)).

## 112 and 113. MIGraphX

- 112. `linux/scripts/patches/migraphx/001-preserve-zero-pad-maxpool.patch` keeps explicit zero pads
  before MaxPool. Upstream merged it as ROCm/AMDMIGraphX#5537 after the `rocm-10.2` tag; drop it with
  the ROCm bump that carries it. The Windows page grades the shared copy
  ([MIGraphX zero pad](upstream-windows-native.md#rocm-migraphx-pytorch-llamacpp));
  the two copies differ in their test hunks, so unify them until then.
- 113. `002-select-pinned-python.patch` replaces MIGraphX's version scan in `PythonModules.cmake` with
  the pinned Python and pybind11. That is our pin policy.

## 140. onnxruntime-web: build.ts bundles for absent WASM variants

`patch_web_build_targets` in `03-media/build/onnxruntime/build/50-build-js.sh` cuts the `ort.webgpu` and
`ort.jspi` sections out of `js/web/script/build.ts` when the WASM build staged no asyncify or JSPI variant.
Upstream's script bundles every variant and fails on a missing one. The edit follows our WASM build, not an
upstream defect, so nothing is filed. A marker miss only warns, and the web build then fails on its own.

## 141. cpuinfo: an L2 cache that only sysfs knows

`linux/scripts/patches/onnxruntime/005-cpuinfo-l2-count.patch`, applied through `apply_ort_cpu_source_patches`
on every arch and by `03-media/build/onnxruntime/android/build-android.sh`.

`cpuinfo_arm_linux_init` walks the cores twice. The first walk counts the L2 caches that its table of ARM cores
knows. The second takes each size from `/sys/devices/system/cpu` and fills the list. A CPU that sysfs has and
`/proc/cpuinfo` does not list has no architecture. If the table does not know its core type either, the first walk
counts no L2 for it.

- **On the x86_64 Android emulator** an arm64 app reads a fixed `/proc/cpuinfo` with two cores
  (`/system/etc/cpuinfo.arm64.txt`). With four CPUs cpuinfo keeps the two that the file leaves out. The count is zero,
  and the second walk writes through a null pointer. ONNX Runtime asks cpuinfo in a static constructor, so the app
  dies as it loads the library. With `AVD_CORES=2` it does not.
- **On arm64 Linux** with a CPU missing from `/proc/cpuinfo` the list can be too short, and the walk writes past its end.

The patch adds one more step to ONNX Runtime's own cpuinfo patches. The first walk then reads sysfs too, and both
writes check the bounds, for a core that comes online between the walks. `test-onnx-cpuinfo-l2-count.sh` runs the
pinned walks without and with it. Measured 2026-12-22 on the image's emulator with four cores: the pinned cpuinfo and
the image's `libonnxruntime.so` die, the patched cpuinfo runs.

Checked upstream: cpuinfo's `main` still has the bug. The patch is [cpuinfo#457](https://github.com/pytorch/cpuinfo/pull/457)
on the pin, without its test. That PR carries [#418](https://github.com/pytorch/cpuinfo/pull/418) and adds the bounds
checks. [#398](https://github.com/pytorch/cpuinfo/pull/398) misses an L2 that several cores share.
LiteRT fetches a cpuinfo with the same bug: CON364 in [BACKLOG.md](../BACKLOG.md).
