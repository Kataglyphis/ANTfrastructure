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
| [3](#3-onnxruntime-genai-riscv64-is-not-a-known-target-platform) | microsoft/onnxruntime-genai | riscv64 arm in cmake/target_platform.cmake | `linux/scripts/patches/onnxruntime-genai/001-riscv64-target-platform.patch` | required | configure stops at Unsupported architecture on riscv64 | fixed-upstream; [microsoft/onnxruntime-genai#3115](https://github.com/microsoft/onnxruntime-genai/issues/3115) merged; merged after v0.20.0 | ONNXRUNTIME_GENAI_VERSION at the first release after v0.20.0 | at the fixing GenAI release, drop only after a clean riscv64 configure/build and runtime smoke A/B |
| [7](#7-onnxruntime-android-gradle-plugin-742-is-too-old-for-current-tooling) | microsoft/onnxruntime | Android Gradle Plugin 7.4.2 to 8.3.1, buildConfig opt-in | `linux/scripts/patches/onnxruntime/001-android-gradle-agp8-compat.patch` | required | the Android AAR build fails with current Gradle and JDK | filed; [microsoft/onnxruntime#34772](https://github.com/microsoft/onnxruntime/issues/34772) open | ONNXRUNTIME_VERSION at the first release on AGP 8 | address review feedback |
| [26](#26-onnxruntime-joined-cuda-standard-options-for-sccache) | mozilla/sccache | ORT CUDA SHELL:--std c++20 normalized to -std=c++20 for sccache | `linux/scripts/patches/onnxruntime/003-cuda-standard-sccache.patch::SHELL:--std c++20`, `windows/scripts/build/Build-OnnxFromSource.ps1::ConvertTo-OrtCudaStandardText` | optimisation | nothing breaks; every CUDA compile misses the cache | filed; [mozilla/sccache#3307](https://github.com/mozilla/sccache/issues/3307) open; one normalization shared by both lanes; current d574a6d lacks #3307's separated parser entries and ORT v1.32.0 still emits both separated branches | SCCACHE_SOURCE_REV at the first commit with #3307; clean unnormalized cache A/B required | follow #3307; before removal run an unnormalized current-pin compile/cache A/B and verify hits without changing flags |
| [27](#27-onnxruntime-matmulnbits-marks-unfolded-4-bit-scales-as-packed) | microsoft/onnxruntime | MatMulNBits shared prepack takes PrePack's scale-fold guard | `linux/scripts/patches/onnxruntime/004-mlas-shared-prepack-scales-guard.patch` | required | riscv64 4-bit CompInt8 nodes fault on a null scale | filed; [microsoft/onnxruntime#34749](https://github.com/microsoft/onnxruntime/issues/34749) open; not built on `main`; #34516 covers only x64 | ONNXRUNTIME_VERSION at the first release with the guard | address review feedback |
| [99](#99-to-103-onnx-runtime-build-workarounds) | microsoft/onnxruntime | empty RUNPATH entries stripped from the plugins | `linux/scripts/06-packaging/normalize-ort-run-paths.sh` | policy | ld.so searches the working directory for the plugins' libraries | wont-file; synthetic clean all-plugin fixture: zero rewrites, identical bytes and no gate findings; no real image build | n/a: our own pass, gone after a clean all-plugin image build proves zero rewrites and all runtime gates | keep local; drop only after a clean all-plugin image build logs zero rewrites and readelf, check_ort_run_paths, provenance and runtime smoke pass |
| [100](#99-to-103-onnx-runtime-build-workarounds) | microsoft/onnxruntime | `<cstdint>` in dynamic_sparse_attention_impl.h | `linux/scripts/patches/onnxruntime/002-cuda-dynamic-sparse-attention-cstdint.patch` | required | nvcc fails under GCC 16 on uint32_t | fixed-upstream; [microsoft/onnxruntime#34748](https://github.com/microsoft/onnxruntime/issues/34748) merged; merged after v1.32.0 | ONNXRUNTIME_VERSION at the first release with #34748 | at the fixing ORT release, drop only after a clean GCC 16 CUDA build and artifact A/B |
| [101](#99-to-103-onnx-runtime-build-workarounds) | microsoft/cpp_client_telemetry | telemetry off | `linux/scripts/03-media/build/onnxruntime/build/30-build-native.sh::--no_telemetry`, `linux/scripts/03-media/build/onnxruntime/build/30-build-native-nvidia.sh::--no_telemetry`, `linux/scripts/03-media/build/onnxruntime/build/60-build-genai.sh::--no_telemetry`, `linux/scripts/03-media/build/onnxruntime/android/build-android.sh::--no_telemetry` | policy | telemetry stays off | wont-file; telemetry only; historical sqlite/GCC 16 claims are not current-pin proof | n/a: telemetry stays off by policy | keep local; capture any sqlite failure separately before assigning it an upstream record |
| [103](#99-to-103-onnx-runtime-build-workarounds) | microsoft/onnxruntime | onnxruntimeConfig.cmake written for the plugin builds | `linux/scripts/03-media/build/onnxruntime/build/35-build-migraphx-plugin-ep.sh::onnxruntimeConfig.cmake` | policy | the plugin EPs' find_package(onnxruntime) fails | wont-file; ORT v1.32.0 and main install a package through install(EXPORT); our prefix copies only headers and libraries, so no package reaches it | n/a: upstream installs one; our staging drops it | keep local; A/B one plugin against the official cmake --install package, including target and closure checks, before replacing the shim |
| [104](#104-to-107-amds-migraphx-plugin-ep) | onnxruntime/onnxruntime-ep-amdgpu | NodeComputeInfo base with a virtual destructor | `linux/scripts/03-media/build/onnxruntime/build/patches/001-node-compute-info-lifetime.patch`, `windows/scripts/build/Build-OrtAmdgpuEpFromSource.ps1::001-node-compute-info-lifetime.patch` | required | deleting through OrtNodeComputeInfo is undefined behaviour at cleanup | filed; [onnxruntime/onnxruntime-ep-amdgpu#205](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/issues/205) open; PRs are for collaborators only; the fix branch is on our fork | ORT_AMDGPU_EP_COMMIT at the first commit with a virtual destructor | wait for a maintainer |
| [105](#104-to-107-amds-migraphx-plugin-ep) | onnxruntime/onnxruntime-ep-amdgpu | owning Ort::KernelRegistry under a mutex | `linux/scripts/03-media/build/onnxruntime/build/patches/002-kernel-registry-lifetime.patch`, `windows/scripts/build/Build-OrtAmdgpuEpFromSource.ps1::002-kernel-registry-lifetime.patch` | required | the kernel registry leaks and its creation races | filed; [onnxruntime/onnxruntime-ep-amdgpu#204](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/issues/204) open; PRs are for collaborators only; the fix branch is on our fork | ORT_AMDGPU_EP_COMMIT at the first commit owning its registry | wait for a maintainer |
| [107](#104-to-107-amds-migraphx-plugin-ep) | onnxruntime/onnxruntime-ep-amdgpu | FetchContent deps pinned and seeded by hash | `linux/scripts/03-media/build/onnxruntime/build/35-build-migraphx-plugin-ep.sh::mgxep_seed_all`, `linux/scripts/03-media/build/onnxruntime/build/plugin-ep-seeds.txt` | policy | unhashed downloads enter the build | filed; [onnxruntime/onnxruntime-ep-amdgpu#203](https://github.com/onnxruntime/onnxruntime-ep-amdgpu/issues/203) open; PRs are for collaborators only; the fix branch is on our fork | n/a: our seeds stay under the hash rule | wait for a maintainer |
| [108](#108-and-109-qualcomms-qnn-plugin-ep) | onnxruntime/onnxruntime-qnn | build.py run with python -S | `linux/scripts/03-media/build/onnxruntime/build/36-build-qnn-plugin-ep.sh::-S "${QNNEP_SRC}/tools/ci_build/build.py"` | workaround | build.py fails importing a missing helper when torch is importable | filed; [onnxruntime/onnxruntime-qnn#1327](https://github.com/onnxruntime/onnxruntime-qnn/issues/1327) open | ORT_QNN_EP_VERSION at the first release without the import | address review feedback |
| [109](#108-and-109-qualcomms-qnn-plugin-ep) | onnxruntime/onnxruntime-qnn | ort_core repointed to a local archive, SHA1 to SHA256 | `linux/scripts/03-media/build/onnxruntime/build/36-build-qnn-plugin-ep.sh::URL_HASH SHA256` | policy | the fork fetches ORT core unverified by our SHA256 rule | wont-file; SHA1 is the convention of the whole deps.txt | n/a: the one-ORT rule never retires | keep; the anchor moves with the first release after v2.9.0 |
| [110](#110-and-111-genai-and-llguidance) | microsoft/onnxruntime-genai | GenAI kept on the gil twin, no patch | `linux/scripts/03-media/free-threaded-twins.txt::onnxruntime-genai\|gil` | policy | a free-threaded GenAI could race in a C API that is not thread safe | not-filed; owner-held issue and patch drafts exist outside the repo but are not posted; the local GIL policy remains necessary | ONNXRUNTIME_GENAI_VERSION at the first release declaring free-threading | owner reviews the held drafts and thread-safety audit before posting; keep GenAI on GIL until upstream declares support and twin tests pass |
| [111](#110-and-111-genai-and-llguidance) | guidance-ai/llguidance | Cargo.lock bumps anyhow and crossbeam-epoch past two RustSec advisories | `shared/upstream/llguidance/patches/0001-cargo-lock-security-bumps.patch`, `linux/scripts/03-media/build/onnxruntime/build/lib/llguidance-lock.sh::0001-cargo-lock-security-bumps.patch`, `windows/scripts/build/Build-OnnxGenaiFromSource.ps1::0001-cargo-lock` | required | the shipped GenAI links crates with known advisories | filed; [guidance-ai/llguidance#506](https://github.com/guidance-ai/llguidance/issues/506) open | ONNXRUNTIME_GENAI_VERSION once its deps.txt names a fixed llguidance | address review feedback; ask GenAI to re-pin after the merge |
| [112](#112-and-113-migraphx) | ROCm/AMDMIGraphX | explicit zero pads kept before MaxPool | `linux/scripts/patches/migraphx/001-preserve-zero-pad-maxpool.patch`, `shared/upstream/migraphx/patches/0001-preserve-zero-pad-maxpool.patch` | required | MaxPool after an explicit zero pad gives wrong results | fixed-upstream; [ROCm/AMDMIGraphX#5537](https://github.com/ROCm/AMDMIGraphX/issues/5537) merged; merged after the rocm-10.2 tag; the Linux and shared copies differ in comments, test structure and hunks | ROCM_VERSION at the first release after rocm-10.2 with #5537 | keep both copies at 10.2; compare their semantics and A/B both before aligning or dropping them at the ROCm bump, never by copying test hunks alone |
| [113](#112-and-113-migraphx) | ROCm/AMDMIGraphX | PythonModules.cmake takes the pinned Python and pybind11 | `linux/scripts/patches/migraphx/002-select-pinned-python.patch` | policy | MIGraphX's scan may pick another Python than the pin | wont-file | n/a: pin policy, never retires | keep |
| [141](#141-cpuinfo-an-l2-cache-that-only-sysfs-knows) | pytorch/cpuinfo | the L2 count takes the size from sysfs, as the fill does, both writes check the bounds, and two texts end inside their buffers | `linux/scripts/patches/onnxruntime/005-cpuinfo-l2-count.patch` | required | an arm64 app on the x86_64 Android emulator dies when it loads libonnxruntime.so, and arm64 Linux with a CPU missing from /proc/cpuinfo overwrites its heap | filed; [pytorch/cpuinfo#418](https://github.com/pytorch/cpuinfo/issues/418) open, [pytorch/cpuinfo#398](https://github.com/pytorch/cpuinfo/issues/398) open, [pytorch/cpuinfo#414](https://github.com/pytorch/cpuinfo/issues/414) merged, [pytorch/cpuinfo#457](https://github.com/pytorch/cpuinfo/issues/457) open; #457 is the complete count/fill+guards candidate; #418/#398 related; #438/commits partial; pin containment/A/B unproven | ONNXRUNTIME_VERSION with verified effective-pin count/fill+bounds/null guards, then clean ORT build + artifact + runtime A/B | keep local/follow #457; related merges insufficient; require verified effective-pin complete mechanism and clean ORT build + artifact + runtime A/B |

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

[onnxruntime-genai#3115](https://github.com/microsoft/onnxruntime-genai/pull/3115) merged the same arm to `main`.
v0.20.0 predates it; keep the patch until a later release and clean riscv64 configure/build plus runtime smoke A/B. Evidence before the merge: [onnxruntime-genai `target_platform.cmake:54`](https://github.com/microsoft/onnxruntime-genai/blob/271a99b/cmake/target_platform.cmake#L54-L64).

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

Checked upstream: `main` still pins AGP 7.4.2 in both Gradle files without the `buildConfig` opt-in.
[onnxruntime#34772](https://github.com/microsoft/onnxruntime/pull/34772) is open. Evidence: [`build-android.gradle:76`](https://github.com/microsoft/onnxruntime/blob/034f51a/java/build-android.gradle#L76),
[`build.gradle:10`](https://github.com/microsoft/onnxruntime/blob/034f51a/java/src/test/android/build.gradle#L10).

## 26. onnxruntime: joined CUDA standard options for sccache

ORT v1.32.0 emits `SHELL:--std c++20` in both CUDA plugin branches. Current sccache `d574a6d` lacks
the separated parser entries and can read `c++20` as another input. The patch changes only those two
options to `SHELL:-std=c++20`; Windows applies the same normalization through `Edit-SourceFile`.
This is cache-parser compatibility, not an nvcc defect.

[sccache#3307](https://github.com/mozilla/sccache/pull/3307) is open and adds separated `--std` and
`-std` entries with a parser test. Keep the normalization until it merges and a clean unnormalized
current-pin compile/cache A/B proves hits without changing the compilation flags. Earlier cache hits
are not current-pin removal proof. Evidence: [ORT v1.32.0](https://github.com/microsoft/onnxruntime/blob/v1.32.0/cmake/onnxruntime_providers_cuda_plugin.cmake),
[sccache d574a6d](https://github.com/mozilla/sccache/blob/d574a6d7df2c4a7949cb55b9ea401a195e89725b/src/compiler/nvcc.rs).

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
  The official wheel has none, so the cause is ours. A synthetic clean all-plugin fixture produced zero rewrites, preserved every byte and returned no gate findings. That is not image proof; keep the pass until a clean all-plugin image build also passes readelf, `check_ort_run_paths`, provenance and runtime smoke.
- 100. `linux/scripts/patches/onnxruntime/002-cuda-dynamic-sparse-attention-cstdint.patch` includes
  `<cstdint>` in `contrib_ops/cuda/bert/dynamic_sparse_attention_impl.h`, which names `uint32_t`. GCC
  16's `<string>` no longer pulls it in, so nvcc fails on Linux; MSVC's headers still include it.
  `main` and v1.32.0 still lack it.
- 101. The native, nvidia, GenAI and Android builds pass `--no_telemetry` because telemetry stays off
  by local policy. Historical GCC 16 sqlite claims are not current-pin proof; capture any failure
  separately before giving it an upstream record.
- 102. Retired: the Dawn that ONNX Runtime v1.31.1 pins builds with GCC 16.2.0 without the two
  `invalid-constexpr` flags.
- 103. The chain copies only ORT headers and libraries into its prefix, so the plugin's `find_package` gets a small imported-target config written by `35-build-migraphx-plugin-ep.sh`. ORT v1.32.0 installs an official package through `install(EXPORT)`; replacing the shim requires a core `cmake --install` and a plugin configure/link/closure A/B first.

Checked upstream:

- 99. The official 1.32.0 wheel has only `$ORIGIN` in `RUNPATH` (`readelf -d`). Ours comes from CMake:
  it ends a build-tree run path with an empty entry, and we copy plugins from the build tree. The OpenVINO
  plugin now comes from its own install rule, which leaves `$ORIGIN`.
- 100. Fixed by [onnxruntime#34748](https://github.com/microsoft/onnxruntime/pull/34748). Up to v1.32.0 the header names `uint32_t`
  without `<cstdint>`
  ([`dynamic_sparse_attention_impl.h:6`](https://github.com/microsoft/onnxruntime/blob/034f51a/onnxruntime/contrib_ops/cuda/bert/dynamic_sparse_attention_impl.h#L6),
  [onnxruntime#34637](https://github.com/microsoft/onnxruntime/pull/34637)).
- 101. Nothing to file from the old sqlite claim: it is not current-pin proof. Telemetry remains a
  local policy, and any new sqlite failure needs its own repro.
- 102. Without the captured diagnostic no Dawn defect can be named, and Dawn supports GCC only secondarily.
- 103. ORT v1.32.0 installs `onnxruntimeConfig.cmake` and its targets through `install(EXPORT)`
  ([`CMakeLists.txt:2047`](https://github.com/microsoft/onnxruntime/blob/v1.32.0/cmake/CMakeLists.txt#L2047-L2054)); `main` retains the rule. Our `copy_onnx_headers_to_output` and `copy_onnx_libraries_to_output` staging never installs that package, which is why the local shim exists.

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
- 106. Retired: `hip::host`, which the plugin links, already passes `-D__HIP_PLATFORM_AMD__=1`.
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
([`python.cpp:590`](https://github.com/microsoft/onnxruntime-genai/blob/271a99b/src/python/python.cpp#L590)).
No public issue is filed. The owner-held drafts outside the repo need review and the thread-safety audit
before posting; GenAI stays on GIL meanwhile. llguidance's `Cargo.lock` still locks anyhow 1.0.98 and crossbeam-epoch 0.9.18
([`Cargo.lock`](https://github.com/guidance-ai/llguidance/blob/4109929/Cargo.lock),
[RUSTSEC-2026-0190](https://github.com/rustsec/advisory-db/blob/main/crates/anyhow/RUSTSEC-2026-0190.md)).

## 112 and 113. MIGraphX

- 112. `linux/scripts/patches/migraphx/001-preserve-zero-pad-maxpool.patch` keeps explicit zero pads
  before MaxPool. Upstream merged it as ROCm/AMDMIGraphX#5537 after the `rocm-10.2` tag. The Windows
  page grades the shared copy
  ([MIGraphX zero pad](upstream-windows-native.md#rocm-migraphx-pytorch-llamacpp));
  the two copies differ in comments, test structure and hunks. Compare their semantics and A/B both
  before aligning or dropping them; copying test hunks alone is not proof.
- 113. `002-select-pinned-python.patch` replaces MIGraphX's version scan in `PythonModules.cmake` with
  the pinned Python and pybind11. That is our pin policy.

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
pinned walks without and with it. On the image's emulator with four cores, the pinned cpuinfo and the image's
`libonnxruntime.so` die; the patched cpuinfo runs.

The patch also takes the merged [cpuinfo#414](https://github.com/pytorch/cpuinfo/pull/414), which ends two texts of
`/proc/cpuinfo` inside their buffers.

Checked upstream: open [cpuinfo#457](https://github.com/pytorch/cpuinfo/pull/457) is the complete candidate; the local
patch mirrors it without its test. [#418](https://github.com/pytorch/cpuinfo/pull/418) and
[#398](https://github.com/pytorch/cpuinfo/pull/398) are related; merged #438 is partial. Removal needs a pin with both
changes and a clean ORT build + artifact + runtime A/B. LiteRT gets the same change from
[record 170](upstream-patches-ml-evidence.md#170).

