<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Linux upstream patches: ONNX Runtime, GenAI and MIGraphX

Why each ONNX Runtime, plugin EP, GenAI, llguidance and MIGraphX row of the [Linux upstream
inventory](upstreamable-patches.md) exists, with the text to send where one is ready.

`apply_ort_cpu_source_patches` and `apply_ort_gpu_source_patches` in
`03-media/build/onnxruntime/build/lib/common.sh` apply the ONNX Runtime patches.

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
([measured limits](build-cache-tiers.md#nvcc--hipcc)). Before filing, decide which side to change:
teach sccache the long alias, or send ORT the simpler argument form.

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

## 99 to 103. ONNX Runtime build workarounds

- 99. `06-packaging/normalize-ort-run-paths.sh` strips empty `RUNPATH` entries from the ORT libraries.
  Find out whether ORT or our flags add them before filing anything.
- 100. `linux/scripts/patches/onnxruntime/002-cuda-dynamic-sparse-attention-cstdint.patch` includes
  `<cstdint>` in `contrib_ops/cuda/bert/dynamic_sparse_attention_impl.h`, which names `uint32_t`. GCC
  16's `<string>` no longer pulls it in, so nvcc fails on Linux; MSVC's headers still include it.
  `main` and v1.32.0 still lack it.
- 101. The native, nvidia, GenAI and Android builds pass `--no_telemetry`, because the 1DS telemetry
  SDK's vendored sqlite fails GCC 16's `-Werror`, which `--compile_no_warning_as_error` cannot reach.
  Telemetry stays off by policy; the sqlite warning is still worth a report to
  microsoft/cpp_client_telemetry once captured.
- 102. `build/lib/common.sh` sets `-Wno-error=invalid-constexpr` for Dawn under GCC 16. Capture the
  diagnostic and file it with Dawn.
- 103. The chain's ORT prefix installs no CMake package, so `35-build-migraphx-plugin-ep.sh` writes an
  `onnxruntimeConfig.cmake` for the plugin's `find_package`.

## 104 to 107. AMD's MIGraphX plugin EP

`onnxruntime/onnxruntime-ep-amdgpu`, built by `35-build-migraphx-plugin-ep.sh` on Linux and by the
Windows lane from the same patch files:

- 104. `build/patches/001-node-compute-info-lifetime.patch`: ORT's C `OrtNodeComputeInfo` has no
  virtual destructor, so deleting the plugin's derived type through it slices. The patch adds a base
  with a virtual destructor and casts in the callbacks.
- 105. `build/patches/002-kernel-registry-lifetime.patch`: the factory caches a raw
  `OrtKernelRegistry*`, which leaks and races. The patch holds an `Ort::KernelRegistry` under a mutex.
  Upstream's PR #9 changed a different file.
- 106. We add `-D__HIP_PLATFORM_AMD__=1` to `CXXFLAGS`; the plugin's CMake seems not to pass HIP's
  platform define. Verify before filing.
- 107. The plugin's `FetchContent_Declare` entries carry no `URL_HASH`. We pin and seed every one.

## 108 and 109. Qualcomm's QNN plugin EP

`36-build-qnn-plugin-ep.sh` builds `onnxruntime/onnxruntime-qnn`, an ORT fork that builds only the
plugin:

- 108. It runs `build.py` with `python -S`. `tools/python/util/__init__.py` imports
  `pytorch_export_helpers`, which the repository does not ship, whenever torch is importable.
- 109. A `sed` points `ort_core` at a local archive checked against the pinned commit and turns its
  `URL_HASH SHA1` into SHA256. The redirect is ours; the SHA1-only pin is worth an issue. Upstream's
  `main` moved the block to `cmake/external/onnxruntime_ort_core.cmake`, so our anchor will fail at
  the bump.

## 110 and 111. GenAI and llguidance

- 110. GenAI's `PYBIND11_MODULE` does not declare free-threading support, and the binding relies on
  the GIL to serialize a C API that is not thread safe. Our build marks GenAI `gil` in
  `03-media/free-threaded-twins.txt` and patches nothing. An issue draft waits for the owner
  (`BACKLOG.md`).
- 111. `shared/upstream/llguidance/patches/0001-cargo-lock-security-bumps.patch` moves anyhow and
  crossbeam-epoch in llguidance's `Cargo.lock` past two RustSec advisories. `check-cargo-lock.py` and
  `security-pins.txt` enforce them on both lanes. Send the lock bump to llguidance, then ask GenAI to
  re-pin it.

## 112 and 113. MIGraphX

- 112. `linux/scripts/patches/migraphx/001-preserve-zero-pad-maxpool.patch` keeps explicit zero pads
  before MaxPool. Upstream merged it as ROCm/AMDMIGraphX#5537 after the `rocm-10.2` tag; drop it with
  the ROCm bump that carries it. The Windows page grades the shared copy
  ([MIGraphX zero pad](upstream-windows-patches.md#migraphx-explicit-zero-padding-before-maxpool));
  the two copies differ in their test hunks, so unify them until then.
- 113. `002-select-pinned-python.patch` replaces MIGraphX's version scan in `PythonModules.cmake` with
  the pinned Python and pybind11. That is our pin policy.
