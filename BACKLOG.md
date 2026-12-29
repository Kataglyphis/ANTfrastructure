# Backlog — image gaps

Earlier dated notes (2026-10-23 to 2026-12-02) are archived in [docs/backlog-archive-2026-12-02.md](docs/backlog-archive-2026-12-02.md).

Every known gap in the images this hub publishes (`:latest`, `:winamd64`, the
`:winarm64` bundle) that a consumer lane hits or works around. The refactoring
registers stay in [`docs/refactoring-backlog.md`](docs/refactoring-backlog.md).
The CON1–CON6 prefix history is in
[`…-archive-2026-09-17.md`](docs/refactoring-backlog-archive-2026-09-17.md).

Earlier Windows and GPU measurements remain dated evidence in their individual entries.
Decisions and checked closures live in [`docs/image-decisions.md`](docs/image-decisions.md).
**Re-derive before acting; source completion, image publication and device execution are separate.**

## Protocol

The agentic loop's format (`docs/windows-agentic-loop.md`):

- `- [ ]` actionable — the planner may pick it up
- `- [b]` blocked — skipped, and excluded from the pending count
- `- [x]` completed — pruned on sight; the history lives in git

Effort S/M/L, impact ★ … ★★★, as in the refactoring backlog.

## Windows host maintenance portability

- [b] Accept the repaired real-host v2 inventory and hidden-task lookup. The
  original setup installed both tasks but failed the post-install image-name
  query; its normal-user preview refused an unknown hidden instance before any
  inventory or removal. Preserve both failures, install the reviewed correction
  and require a fresh preview/Apply GUID, raw scheduler/worker exits, identity
  preservation and measured capacity. Synthetic controls do not prove deployment.
      Blocked 2026-12-08: needs the owner's Windows host and real administrator runs; this build host is Linux.

- [b] Replay whole qualification with the isolated worker's pinned FT runtime.
  The `cc284e79` script command returned zero but its real free-threaded extension
  case printed a missing-interpreter skip. Preserve that limitation; prerequisite
  fixtures do not replace the completed native and Windows successor results.
      Blocked 2026-12-08: needs the owner's Windows host and real administrator runs; this build host is Linux.

- [b] Accept the complete successor qualification after the QNN fixture ordering
  correction. The `121e2b86` rootless script gate failed its unchanged 120-case
  receipt comparison on directory enumeration; its successful Windows quality
  proof remains scoped to that commit and platform. Preserve the original
  failure and require a new whole native result; targeted fixture checks do
  not replace it. See [the diagnosed discrepancy](docs/other-failures.md#qnn-query-receipts-differ-between-filesystems).
  Integrating newer develop changes requires complete native and Windows
  qualification of the resulting commit, including the isolated consumer-hook
  fixtures; no predecessor result transfers to that merged source.
      Blocked 2026-12-08: needs the owner's Windows host and real administrator runs; this build host is Linux.

- [b] Preserve an independent fresh-machine acceptance: real administrator
  setup, non-admin invocation, ACL/task readback, idle refusal, interrupted
  setup recovery, before/after identities and actual capacity. Cover an empty
  initial store and different mount counts. Existing-host success and synthetic
  task/daemon tests do not prove these facts for another machine.
      Blocked 2026-12-08: needs the owner's Windows host and real administrator runs; this build host is Linux.

## Windows resume after completed media branches

- [b] Verify the explicit `media-merge` boundary in a complete source-bound
  producer and retain its full ancestry and smoke receipts. At `859eb3b4`, the
  third CPU request completed all seven media exports, including TVM/IREE, then
  stopped before merge at 30.7 GiB against its unchanged 45-GiB floor. Replaying
  the whole fan-out would consume the recovered space again. Source now offers
  a separate merge selection with all reused-parent, cache and ROCm closure
  gates. The bounded case helpers passed full Windows qualification at
  `da7255e9` (353 suites/3,101 tests). Distinct parent-gate phase labels now
  preserve all three receipts and the final gate separately; the real old
  collision and a live rollback mutation are covered. Parent probes retain
  ordinary publication headroom, with real and mutated policy checks. Full qualification
  of this correction remains required. Functional fixtures and live mutants
  do not complete producer,
  hardware, hosted CI or publication acceptance. Preserve all earlier raw1
  outcomes and keep CON228 open.
      Blocked 2026-12-08: needs the owner's Windows host and real administrator runs; this build host is Linux.

## Windows copied-module bind mounts

- [b] Verify the module source-view correction in complete Windows lanes and
  after normal regular-cache maintenance. At private `b10ebe57`, four CPU
  requests ended raw `[1,1,1,1]`: two storage stops before merge and two
  required-module import failures before compilation. The latter recurred
  with 99.4 GiB free after cleanup had preserved 22 tags and all six current
  cache IDs. Source now gives all five copied module stages their own final
  view layer. Structural/mutation checks and isolated reads do not complete
  producer, hardware, hosted CI or publication acceptance. Keep CON228 open
  and retain the historical source-specific evidence. See the [diagnosis](docs/windows-stall-failures.md#a-bind-mount-of-a-branch-image-lists-its-files-but-opens-none).
      Blocked 2026-12-08: needs the owner's Windows host and real administrator runs; this build host is Linux.

## Next image build — GPU consumer findings

**Windows patch drift, 2026-11-16:** the complete local gate at private `3e83d0cc`
failed on the unmapped torchvision host-cache adapter. The correction maps its
`torch/utils/cpp_extension.py` target to PyTorch and the existing `PYTORCH_VERSION`
pin. The full upstream check, catalogue/pin accounting tests and three executable
mutations pass locally. Full corrected-source qualification, hosted CI and the
remaining product/device acceptance are still required; earlier image receipts
retain their original source. See the [patch catalogue](windows/scripts/patches/README.md).

**Private Windows qualification, 2026-11-16:** exact `20509448` passed all 42
gates and all 4,893 mutations, with 2,503 source blobs and modes verified. Its
full native Windows run records 3,085/3,087: the MSVC crash fixture could not
configure on this host, and torchvision lacked its own resolver declaration.
The entry now declares that resolver; the unchanged parity suite passes 6/6
and detects its deletion between positive controls. Complete corrected-source
qualification, hosted CI, new-source products and device acceptance remain open.
Original failures and source-bound receipts remain in `logs/g5-results.md`.

**Private Windows qualification, 2026-11-15, source `737eb44f`:** all four
software producers are audited. ROCm retains raw exits 1/1/0, all 18 labels,
2,496 source blobs before/after and the complete Media-to-Final layer ancestry.
Its Final manifest is
`3bc9fc481a5f8295345c8026f286c767916aa7caa6ce8b00b0a08baad81bb6ca`.
The 286/0/2 smoke summary and additional raw HIP-load skip remain distinct.
Four private AMD exports pass provenance checks; both native programs pass five
local CPU runs in one session each. The prepared portable replay also passes its
CPU mode with all 12,134 runtime files checked before/after. The AMD machine is
still under Linux; Windows AMD loading and inference remain unproved. ARM device22,
current publication, final-source integration and required hosted CI remain open.
Torchvision's measured zero-request compiler-cache gap also stays open; upstream's
pinned wrapper helper disables automatic wrapping for Windows/HIP. No cache fix
or new current-source CUDA repeat is implied. See the
[current producer/device scope](docs/windows-rocm.md#private-737-producer-and-amd-device-scope)
and [coordination report](https://github.com/Kataglyphis/ANTfrastructure/issues/249#issuecomment-6886786046).

**Qualification finding, 2026-11-14:** native preflight at private `2383a9fb`
was stopped after lifecycle mutation fixtures reached the real Linux BuildKit
prune client. The isolated correction disables both host prune permissions and
adds sentinel-engine coverage. Full qualification of the corrected commit remains
required; the separate Windows CUDA repeat retains its own unchanged source.

**Windows evidence, 2026-11-14, private source `d9f129af`:** the NVIDIA producer
passes its audited three-request chain (raw 1/1/0) and 319 smoke assertions with
two retained skips. Fresh image-bound CPU/CUDA/TensorRT MatMul and negative
Pad/MaxPool checks each pass five numerical/profile runs; canonical DirectML
and five strict NVIDIA-adapter runs separately reconcile the two smoke skips.
See [Issue249](https://github.com/Kataglyphis/ANTfrastructure/issues/249#issuecomment-6884427022)
and `logs/g5-results.md`. The separate complete d9 CUDA repeat now has actual
compiler hits, five verified exports and raw exit zero; its primary audit is
`955e332773ba261b220f1432082c820ca48576f48e30bea9c4a590e424073a88`.
The [resource page](docs/windows-build-resources.md#completed-d9-cuda-repeat-and-stage-coverage)
binds its stage coverage and limits. Other final-source lanes, device acceptance,
hosted CI and current ARM promotion remain separate requirements.
Local native Windows lint and strict complexity pass; the full suite retains
its failed result, including missing host MSVC for the real crash fixture.
The corrected general cleanup fixture still needs complete final-source CI.

**Windows evidence, 2026-11-12, frozen source `5bd443ea`:** the private CPU
producer passes 289 smoke assertions (two retained skips); ARM64 cross passes
152 (17 retained skips). NVIDIA passes 319 (two container hardware skips with
separate image-bound host evidence) through an audited normal full run plus
its documented Torch/final continuation; the disk-stopped parent's raw exit
remains 1. Its forced ONNX repeat records 6,304 typed compiler-cache hits,
zero misses/errors and 605 retained non-cacheable compilations. These are
compiler executions, distinct from reused image layers and cumulative counters.
ROCm now completes the audited three-part producer: raw exits 1/1/0 retain the
two ordinary disk stops; Final passes 286 assertions with two retained skips.
Its manifest is `fa4bc369a67ea33182e33b42c00e243f71a2c3faf372754fbe14494fcaf5b309`.
The additional HIP-load skip is outside that summary. The default ROCm spikes
compile a gfx1201 kernel and pass their checks; physical AMD inference is unproved.
The negative Pad/MaxPool CPU/NVIDIA controls and actual ARM ZIP transport pass,
while the reviewed Windows MIGraphX correction is integrated only in the local
source candidate. The ordinary ROCm runtime now has complete host hash verification;
its SDK-bound native probe passes five independently profiled CPU runs and rejects
five corrupt models plus three invalid settings. Its AMD invocation refuses with
HIP 100 on this host. Final-source CI/builds, Windows AMD inference, the newer private
ARM device22 and its digest-specific candidate/promotion remain open. No image tag moved.
See the dated receipts and scope in `logs/g5-results.md` and
[Issue249](https://github.com/Kataglyphis/ANTfrastructure/issues/249#issuecomment-6841287819).

**Windows evidence, 2026-11-11:** source `a4d31ea5` produced the private final
NVIDIA manifest `d66fe94e923422d2cf52da458f26f01276eb010c03e1368677e31a84174d87ef`.
All normal stages and publish gates passed: 319 smoke assertions, zero failures,
and two hardware skips subsequently reconciled by fresh image-bound host checks.
CPU, CUDA, TensorRT-plugin and DirectML each passed five numerical/profile runs;
strict GPU checks disabled CPU fallback and retained before/after native provenance.
All five source workflows and the full local preflight passed at this commit,
including every one of 4,703 mutations, with no skips or delegation.
No NVIDIA image was published. Other producer, device and publication receipts
remain separately recorded in `logs/g5-results.md`.

The older forced ONNX repeat at `536f92e5` recorded 6,304 typed cache hits, zero
misses and zero cache errors; its enclosing QNN RUN failed on the upstream SDK403.
The exact private SDK is now SHA256-verified and its canonical download-cache
fast path passes. Those partial counters do not prove a complete coupled repeat.
The Windows AMD EP requires the shared SDK lifetime corrections, with native
original-fails/fixed-passes controls
([mechanism and limits](docs/windows-rocm.md#migraphx-and-the-ort-plugin-ep-rocm-lane-spike)).
CON228 stays open and its text draft. Dated stage/cache and remaining acceptance
evidence lives in `logs/g5-results.md`.

The application-build investigation is tracked in the items below. Recheck the cited
image digests before implementing fixes and retain CPU-only support. The requested GPU
targets are Linux NVIDIA x64/arm64, Linux AMD x64, and Windows NVIDIA/AMD x64; Linux ARM
ROCm and Windows ARM GPU images are outside the requested matrix.

- **Linux GPU SDKs and execution:** CON31, CON78, CON129, CON172, CON176, CON196, CON198,
  CON202 and CON207 cover runtime selection, GTK/Vulkan headers, inference plugins,
  AMD model parity and the separate AMD GenAI investigation.
- **Windows GPU runtimes:** CON180–185 and CON201 cover DirectML/CUDA provenance,
  provider paths, media plugins, native DLL notices and Media Foundation availability.
- **Runtime provenance:** CON203–204 cover the Linux ROCm and NVIDIA library handoff.
- **Build tools:** CON145, CON177, CON179, CON187, CON194, CON197 and CON214
  cover tools, plugins, SDK inputs and Flutter/FRB generation.
- **CPU image and package handoff findings:** CON188, CON190 and CON191 cover DEB host-library
  versioning, auditwheel and the DNNL provider's oneDNN runtime. These also affect
  the CPU baseline that GPU consumers must continue to support.
- **CUDA architectures:** CON217 adds Turing, so RTX 20xx cards can run the NVIDIA packages.
- **Results on a GPU:** CON220 covers wrong DirectML output that the provider checks do not see.
- **GenAI threads:** CON218 (the default thread count on pinned CPUs) is done since 2026-11-19.
- **riscv64 ORT:** CON219 covers the 4-bit `MatMulNBits` crash on RVV.
- **Image readiness and capacity:** CON90 and CON174 track the ROCm Python rollout and
  measured disk requirements for GPU consumer builds.

## Next image build — Intel hardware and x86 CPU findings

Owner request 2026-11-10: the images shall run on the owner's Intel device (integrated GPU, Arc
discrete GPU, Core Ultra NPU), on Linux and on Windows, for ONNX Runtime inference, video decode
and encode, OpenCV on the GPU and PyTorch on the GPU. Everything below was read on `:latest` amd64
`a106e548…` (created 2026-11-06, hub `5d23fe5a`) on the build host, a Ryzen 9 9950X with an RX 9070 XT.
**That was the host's stale local copy:** the registry's `:latest` was already `ede5c3e0…` (2026-11-08,
hub `118c5425`). No Intel-area source changed between the two revisions; nothing was read again on
the newer index, so re-run the probes on it first.
**Nothing here has run on Intel hardware.** Package sizes are `apt-get install --assume-no` on that
image's Ubuntu 26.04.1; wheel sizes are the indexes' file sizes. All were read that day.

- **Where it ships:** the variant rule of 2026-09-22 puts CON258 to CON260 into `:latest` on amd64, as
  QNN is arm64-only: about 0.4 GB of packages plus OpenVINO. Only the XPU torch (CON261) replaces a
  default component and is multi-GB. `:amd64-intel` does not fit the tag grammar; the names are
  `:latest-intel` and `:winamd64-intel`.
- **Already open, and larger on every x86 CPU:** CON191 (`libdnnl.so.3`,
  still absent on `a106e548…`). An explicit WebGPU session on that image also falls back to the CPU
  provider (`DawnProcTable must be provided`); CON233's WebGPU work owns that.
- **The scratch probes** were lost with `logs/reports/intel-amd-cpu-20261110/`; CON257's tracked probe replaces them.
- **Owner decisions 2026-11-12:** Intel support ships in `:latest` amd64 (CON258 to CON260); the free VA
  driver; FFmpeg with `--enable-libvpl`; CON261 postponed indefinitely; CON263 is to be fixed; CON264 is
  raised to `x86-64-v3`. The owner's Intel machine is a CPU with integrated GPU and NPU, no Arc card:
  "the owner's device" below proves the iGPU and the NPU, and an Arc card stays unproven.

- [b] **CON257 — an Intel host baseline, and the probe as a preserved proof** [S, ★★]. **The probe is
      tracked and tested since 2026-12-07:** `linux/scripts/intel_accel_probe.py`, suite
      `test-intel-accel-probe.sh`, five mutation recipes
      ([§ The Intel probe](docs/linux-accelerator-images.md#the-intel-probe)). The scratch original was
      lost, so it was rewritten from this entry, never run unchanged on Intel. It adds the NPU: the
      `/dev/accel` nodes and the OpenVINO plugin EP's devices. The AMD host's 2026-11-10 numbers (both
      render nodes encode, `va` 13 elements, `qsv` none, OpenCL absent, WebGPU and DNNL fall back to
      the CPU provider) are a fixture, not re-read: the build host now carries an RTX 2080 and no AMD GPU.
      Re-read there 2026-12-07 inside `:latest` `abb3030d…`: the render node is `0660` and closed
      to the rootless user, so VA-API fails; Vulkan lists only llvmpipe; `va` and `qsv` 0 elements;
      OpenCL absent; ORT 1.31.1's DNNL and WebGPU sessions fall back to the CPU provider. Left: run
      `--expect intel` on the owner's Intel device, record the baseline here, and add its facts as a
      fixture.
      Blocked 2026-12-08: the baseline needs the owner's Intel device (`--expect intel`). The probe is in source.
- [ ] **CON258 — Intel video in `:latest` amd64: the VA driver and the QSV runtime** [S, ★★★]. In source:
      the package stage installs the free `intel-media-va-driver`, `libmfx-gen1.2` and
      `intel-opencl-icd` (amd64, owner 2026-11-12), and the smoke's `check_intel_gpu_userspace` fails an
      amd64 image without their files or FFmpeg's `h264_qsv`. Since 2026-12-07 FFmpeg links Intel's
      oneVPL dispatcher at `LIBVPL_VERSION` (2.17.0), built from source, static and PIC (`build-libvpl.sh`),
      instead of Ubuntu's 2.16 `libvpl-dev`; `libvpl.so.*` is denied in `so-package-map.txt`, and
      `--enable-libvpl` is fatal on amd64 when FFmpeg's own check fails. Remaining: a media-stage
      rebuild to ship it, then, on the owner's iGPU, a VA-API encode, `qsv` elements registered, and
      what the free driver cannot encode, read from `vainfo`.
- [b] **CON259 — an OpenCL and Level Zero runtime for Intel GPUs in `:latest` amd64** [S, ★★]. OpenCV is
      built with OpenCL and `ocl-icd-libopencl1` is installed, but `/etc/OpenCL/vendors` does not exist:
      `cv2.ocl.haveOpenCL()` is False on the AMD host too. `intel-opencl-icd` 26.05.37020.3,
      `libze-intel-gpu1` and `libze1` 1.28.2 are 73.8 MB to fetch and 322 MB installed, with `libigc2`
      and `libigdfcl2`. CON260's GPU device and CON261 need Level Zero. Whether the rocm and nvidia
      variants ship an OpenCL driver was not checked. With CON261 postponed, check whether
      `libze-intel-gpu1` still has a consumer; the NPU needs only the `libze1` loader. In the tree since
      2026-11-12, so in `:latest` `abb3030d…`, not read there: `intel-opencl-icd` alone, under the same gate; `libze1` waits for CON260 and
      `libze-intel-gpu1` for CON261. Simulated with `libze1`, the free set of CON258 and this entry is
      76.6 MB to fetch and 299 MB installed. Done when a T-API operation runs on the Intel GPU
      on the owner's device and the measured image-size delta is recorded.
      Blocked 2026-12-08: the T-API proof needs the Intel GPU on the owner's device. The Intel packages are in source.
- [ ] **CON260 — OpenVINO, its ORT provider as a chain-built plugin, and the NPU driver** [L, ★★★].
      In source since 2026-12-07, amd64 only
      ([linux-accelerator-images.md](docs/linux-accelerator-images.md#openvino-and-its-onnx-runtime-plugin)):
      1. OpenVINO `OPENVINO_VERSION` 2026.5.0 at `OPENVINO_COMMIT`, from source into `/opt/openvino` in a
         new `openvino` media stage, with system TBB and every CMake download off; `000-openvino.conf`.
      2. Intel's plugin EP `onnxruntime-ep-openvino` 1.9.0 (`38-build-openvino-plugin-ep.sh`) over the
         chain CPU prefix, in its own stage, with seeded GSL, nlohmann_json and googletest, G2, the
         census contract, the verify stage and `accel_openvino_plugin_verdict`; `ORT_OPENVINO_EP_ROOT`.
      3. FFmpeg's `--enable-libopenvino` against `/opt/openvino` only, fatal on amd64.
      4. The NPU user space: `linux-npu-driver` 1.39.1's `intel-level-zero-npu` and
         `intel-driver-compiler-npu` debs, sha256-pinned, in the package stage.

      Verified here: the suites `test-openvino-stack.sh` and `test-openvino-plugin-ep.sh`, their mutation
      recipes, and a host build of OpenVINO 2026.5.0 with the stage's CMake arguments (1h52 on 20 jobs)
      that installs, passes `openvino_verify_install`, links a C program through `openvino.pc` and lists
      CPU and GPU devices. That build found the JAX frontend named in `openvino.pc` but never installed;
      it is off now. Remaining:
      a chain run of the new stages (the plugin's `-Werror` under GCC 16 is unread), OpenVINO's Python
      bindings for cp315 (not built), and on the owner's device `verify_ort_profile.py` showing
      operators on the provider on the iGPU and the NPU.
- [b] **CON261 — PyTorch on Intel GPUs: a torch-only `-intel` tag** [M, ★★]. **Postponed indefinitely**
      (owner 2026-11-12): the approach below is approved, and it is built only if he gets an Intel GPU. `torch` 2.14.1+xpu for cp315 is 861 MB on Linux and 768 MB on Windows,
      against 196 MB and 126 MB for `+cpu`, plus 21 Intel runtime wheels of 1,022 MB (`mkl` 224,
      `intel-opencl-rt` 204, `intel-sycl-rt` 134, `impi-rt` 129); cp315t wheels exist too. It replaces the
      CPU torch, so it is the one piece the variant rule sends to its own tag. Nothing built in media
      depends on it: the proposal is a variant that differs only in the torch stage
      (`PYTORCH_EXTRA=pytorch-xpu`) and reuses the default android image, one runtime-lane build instead
      of a `gpu → media → android` chain. Today `CROSS_VARIANT` always inserts the `gpu` stage and Windows'
      `-Variant` re-tags every stage after base. It also needs a `pytorch-xpu` extra in OrchestrANT, its
      row in `venv-version-probe.py`, and CON259. Done when `torch.xpu` runs a model on the owner's device
      from `:latest-intel` and `:winamd64-intel`, and the default tags keep the CPU torch.
- [ ] **CON262 — Intel on the Windows lane** [M, ★★]. A Windows container gets no GPU, so this is
      app-package work, read from source only:
      1. **Done in source 2026-12-07:** the DXGI selector's README, its C test and `verify-dxgi-adapter.py --vendor intel`
         name Intel `0x8086`. No Intel adapter has run them.
      2. QSV is in source since 2026-12-07: every native amd64 FFmpeg links a pinned, source-built libvpl
         (`LIBVPL_VERSION`, `--enable-libvpl`), and the smoke gate checks the `h264_qsv`, `hevc_qsv` and `av1_qsv`
         listings. Still open: the next Windows chain's smoke, and an encode on an Intel GPU. What FFmpeg detects
         for D3D11VA and D3D12VA was not read.
      3. The OpenVINO provider for GPU and NPU belongs in the app bundles as a chain-built plugin (CON260).
      4. The XPU torch is CON261.

      Done when a packaged app runs DirectML on the Intel GPU and OpenVINO on the NPU on the owner's
      Windows device, with real provider profiles.
- [ ] **CON263 — torch's MKL does not use AVX-512 on AMD CPUs** [M, ★]. Measured 2026-11-10 on eight
      pinned cores of the 9950X, a 4096² multiply, best of seven: numpy on OpenBLAS 0.3.34 (`SkylakeX`
      kernels) 1,465 GFLOPS in float32 and 873 in float64; torch 2.14.1+cpu on MKL 2024.2 946 and 497, so
      65 % and 57 %; ORT's CPU provider 1,889 in float32. `MKL_VERBOSE` names the generic
      `Intel(R) Architecture processors` path. Matmul and `Linear` on the CPU pay it; convolutions run
      oneDNN 3.12 at `avx512_core`, and nothing through ORT is affected. A load of about 1.3 ran beside
      the benchmark, and Windows was not measured. Options: AMD's `zentorch` 2.14.1.0 matches this torch
      but has cp310 to cp314 wheels only; a source-built torch on OpenBLAS costs hours of chain, as on
      riscv64. Owner 2026-11-12: fix it with a source-built torch. That needs
      its own plan: riscv64's build switches oneDNN and OpenMP off and cannot be copied, OpenBLAS must be
      its OpenMP build, and consumers' locks must take the chain wheel. No cold build time is measured
      on this host. Done when the benchmark is repeated on a chain-built torch and convolutions do not
      regress.

      **2026-12-07:** in source, not built. `build-torch-rocm-wheels.sh`'s `openblas` flavor builds
      `torch`/`torchvision` `+openblas` on amd64 without a GPU stack: OpenMP OpenBLAS, oneDNN, OpenMP,
      a free-threaded twin. Build, wheel and smoke gates guard it
      (`docs/linux-accelerator-images.md` § The amd64 CPU torch runs on OpenMP OpenBLAS). Left:
      1. A chain that builds it, with its cold time.
      2. The benchmark above and a convolution check against the index torch.
      3. Consumer locks outside the wrapper still take download.pytorch.org's torch.
      4. Measure the new BLAS apart from the x86-64-v3 baseline; CON264 closed without its own numbers.

      **2026-12-08, owner:** measure torch 2.15.0 only, the version `versions.env` pins (`PYTORCH_VERSION`); the 2.14.1
      reference is dropped. Thresholds: matmul at least 90 % of numpy's OpenBLAS on the same host, in float32 and
      float64; convolutions within 5 % of the lock's torch, with matching outputs. The OpenBLAS switch is image-wide
      and is accepted once TVM and LiteRT pass a runtime check on it. The cold amd64 chain run is approved in principle; it runs after the benchmark script and the 2.15.0 reference. Feature set: upstream CPU defaults. Free-threaded twin: kept. Order: CON264 went first (closed 2026-12-10), then this item.
      Windows and arm64 are out of scope until the owner says otherwise. The win-arm64 bundle stays on 2.14.1,
      because upstream's torchvision 0.29.2 has no win_arm64 wheel.
      **In source 2026-12-08:** the harness `linux/scripts/local-proof/bench-torch-cpu.py` (unit tests in
      `linux/scripts/tests/bench_torch_cpu_guards_tests.py`) refuses a 1-minute load above 1.0 (owner 2026-12-09, was 0.5), unpinned cores,
      a thread count that is not the core count, and a torch that is not the pin; `--allow-busy-host` marks the
      record. Left: (a) the reference run on an idle host with torch 2.15.0, (b) the chain-torch run under its
      own label, (c) the compare step with the 90 % and 5 % thresholds.

- [ ] **CON265 — Windows x64: the source builds that get no CPU flag** [M, ★]. Read 2026-11-12, source only:
      the amd64 `SimdFlags` of `WindowsTargetArch.Common.psm1` (AVX2, FMA, SSE4.2) reach ONNX Runtime,
      OpenCV and LiteRT only; the scripts give FFmpeg, GStreamer, LLVM, CPython, IREE, TVM and the Rust
      crates no CPU flag, and the list lacks BMI, LZCNT and MOVBE. `TargetArch.Common.Tests.ps1` pins the
      string byte for byte, and ORT's ninja patch strips `/arch:`, so a raise is spelled
      `/clang:-march=x86-64-v3`. Done when the owner decides whether Windows follows the x86-64-v3 baseline (CON264, closed), and a raise
      is measured.
      **Owner decision 2026-11-17:** Windows follows the x86-64-v3 baseline (`/clang:-march=x86-64-v3` for every source build), prepared in source and built with the x86-64-v3 chain only on his go.
      **In source 2026-11-17:** `SimdFlags` amd64 is `/clang:-march=x86-64-v3`, `RustFlags` `-C target-cpu=x86-64-v3`;
      `Invoke-CmakeConfigure` passes it as `_FLAGS_INIT` to every clang-cl configure, and ORT, OpenCV, GenAI, TVM,
      LLVM, GStreamer, gst-plugins-rs, FFmpeg and its codecs, CPython, LiteRT and LiteRT-LM name
      it ([`amd64-x86-64-v3-baseline.md` § Windows x64](docs/amd64-x86-64-v3-baseline.md#windows-x64)). Not
      covered: the ROCm lane (PyTorch, llama.cpp HIP, MIGraphX) and OxidANT's MSIX cargo build. Left: build and
      measure with the x86-64-v3 chain; the owner gave the go on 2026-12-07.
      **2026-11-18 compatibility fix:** the first NVIDIA attempt failed in CPython zlib-ng because
      global v3 suppressed per-file AVX512. Late per-item v3/v4 selection preserves dispatch;
      native MSBuild/ClangCL controls reproduce the old failure and compile all four corrected cases.
      Full producer acceptance and CPU measurements remain open.
      **Owner 2026-11-18:** he records the "before" numbers on the 5950X at the next lab session, with the new lab
      baselines, and then gives the go.

- [ ] **CON266 — language models on the Intel GPU and NPU** [M, ★★]. Owner request 2026-11-12. Nothing was
      read for it: after CON260, choose between OpenVINO GenAI and ONNX Runtime GenAI over the OpenVINO
      provider, and size the models against the device's memory. Done when one model answers from the
      iGPU and from the NPU on the owner's device, with provider evidence.
- [ ] **CON267 — Intel DL Streamer** [M, ★]. Owner request 2026-11-12: Intel's counterpart to DeepStream,
      GStreamer elements over OpenVINO. Read 2026-12-07: `open-edge-platform/dlstreamer` v2026.2.0, MIT
      (repo 378 MB with history). Linux ships no binary; Intel's Ubuntu 24 Dockerfile builds its own
      GStreamer 1.28.2 with patches, OpenCV 4.13.0 and OpenVINO 2026.2 under `/opt/intel/dlstreamer`.
      Route here: build its `src/` against the chain's `/opt/gstreamer`, `/opt/opencv5` and
      `/opt/openvino` in the gstreamer stage, after reading whether its GStreamer patches are required.
      Needs CON260's stage in a chain first. Done when it builds against the chain and a pipeline runs
      on the iGPU.
- [ ] **CON268 — an Intel host: setup page, acceptance by hand, the Vulkan driver** [S, ★★]. Found
      2026-11-12:
      1. `docs/linux-host-setup.md` has no Intel section: kernel driver, GPU and NPU firmware on the
         host, `--device` flags and render-node permissions.
      2. No Intel machine runs in CI, so CON257 to CON260 are accepted by hand on the owner's device, as
         on the Jetson; each page has to say so.
      3. Intel's Vulkan driver is in the image: the local `:latest` lists `intel_icd.json` and
         `intel_hasvk_icd.json` from `mesa-vulkan-drivers` (read 2026-11-12). That a WebGPU session
         reaches it on Intel hardware is not shown.

      Done when the page has the section and the probe of CON257 reports an Intel Vulkan device.

## Open — getting fixes to consumers

- [ ] **CON79 — the cp315t chain twins reach the published images, and phase 2** [L, ★★]. Linux native
      **riscv64 torch twin, 2026-11-27:** proved in the published `:latest` `abb3030d…`: the cp315t torch wheel loads
      its `_C` with the GIL off under qemu-riscv64, and FT-STORE passed on all three arches. It had shipped without
      `_C` since the CMake 4.4.5 bump, because scikit-build-core's `Python_FIND_ABI` made the cross FindPython miss
      Development.Module (`097ceb94`). The free-threaded WebGPU factory proof passes on arm64 and riscv64 since
      `98529b3e`, which keeps ORT's qemu stderr warning out of the proof row.
      **arm64 twin, 2026-11-05:** chain `20261105-024512` failed `Assert-NinjaFreeThreadedDefine`, because ORT's CMake only prints that it enables free-threading and a cross configure got no define.
      `007-pybind-free-threaded-define.patch` sets it on the pybind target, unproved until an arm64 chain builds it.
      and Windows amd64 are in source since 2026-10-07 (CHANGELOG). Open:
      1. **Prove in full image builds**: Linux — FT-STORE is green on the published `:latest` amd64
         (2026-10-09, hub 36e996a7) with the cp314t twins of av 19.0.1, iree_base_compiler/runtime 3.12.0
         and apache_tvm_ffi 0.1.14.post0 loaded with the GIL off. Also proved on that image (index
         sha256:af7252a0, 2026-10-09): the `onnxruntime_dnnl` 1.30.0 cp314t twin is in the store and FT-STORE;
         `PYTHON_WHEELS_CP314T=/opt/wheels-cp314t` passes FT-STORE (chain run 20261009-022859); the ORT census
         grades the twin's four members against `ort-provenance-cp314t.sha256` with chain roots and passes; and a
         3.14t venv holding PyPI onnxruntime 1.31.0 is reconciled by `uv_reconcile_chain_ort` onto the twin
         (venv census PASS, `import onnxruntime` with the GIL off, 8 threads run one session). **The GPU ORT
         twins are proved in the published images** (2026-10-11 CHANGELOG): `:latest-rocm` (index sha256:a5d68fbe, run
         20261009-152508) and `:latest-nvidia` (index sha256:810f36b3, run 20261011-040056, media from 20261010-202726)
         each pass FT-STORE with `onnxruntime_migraphx` / `onnxruntime_gpu` 1.30.0 cp314t and `onnxruntime_dnnl` loaded with
         the GIL off, and the ORT census; both twin passes rebuilt no CUDA/HIP object. Each next nvidia and rocm chain re-reads: the twin pass rebuilds no CUDA/HIP
         object (`.cu.o`/HIP count 0 between `free-threaded: build venv` and `rebuilt for`), and FT-STORE ends on
         `onnxruntime` among the families with the flavour's own twin proved. FT-STORE on arm64 is green since the cross `:latest` of 2026-10-10 (1b). **Windows is proved:** the published `:winamd64` (`e96203a8…`) carries all five twins, and smoke section 20
         holds its cp314t store to exactly that set and loads each twin with the GIL off (run 2026-10-11, again in
         chain 20261011-222153). Optional: keep the GIL interpreter in IREE's VM ISA genrule for
         the Windows twin, as `Set-OrtNinjaCommandPython` does for ORT (56 of its 137 edges go away).
      1b. **Linux cross twins: done** (CHANGELOG 2026-10-09..12). The published `:latest` of 2026-10-11 (index
         sha256:b52f8c34, run 20261011-125540) passes `FT-STORE` on all three arches; riscv64 proves
         `torch-2.14.1a0+git5c48869-cp314-cp314t-linux_riscv64.whl: 1 compiled module(s) of torch loaded on free-threaded
         3.14.8; the GIL stayed disabled` and ends on `apache-tvm-ffi av iree-base-runtime onnxruntime torch`.
         **numpy** keeps its row (`twin:FT_TORCH_TWIN`) without a chain build; torchvision stays `none`.
      2. **arm64 cross twins (Windows): done.** Chain bk-20261016-211745 built them on 3.15, `:winarm64`
         `e78fa8c3…` published them on 2026-10-17, and on `windows-11-arm` hub run 39200278761 loaded every
         `cp315t` twin (apache_tvm_ffi, av, iree_base_runtime, onnxruntime 1.31.0) with the GIL off.
      3. **The ROCm torch twin: in source 2026-12-07.** The torch RUN of `Dockerfile.torch` builds the `cp315t` twin
         in the warm tree while `ARG FT_TORCH_TWIN` is `1` (the table row `twin:FT_TORCH_TWIN`, mounted per file).
         `Py_GIL_DISABLED=1` reaches `Python::Module`'s interface through a deferred `CMAKE_PROJECT_INCLUDE`, so only
         the Python targets recompile; the gates are `BUILD_PYTHON`, the define on `build.ninja` lines, the wheel's
         tags and imports, and `import torch` with the GIL off
         ([windows-rocm.md](docs/windows-rocm.md#the-free-threaded-torch-twin)). Left: a rocm chain that builds it (the
         compile, the import and the twin's cost are unproved). **Shipping, in source 2026-12-07 (owner decision
         that day: ship it, as Linux does):** `rocm-1` mounts the twin and `Install-TorchRocm.ps1` stores the one
         wheel of the GIL torch's version in `PYTHON_WHEELS_FREE_THREADED`; smoke section 20 expects a knob twin
         while `FT_TORCH_TWIN` is `1` and the app venv took that distribution from a chain wheel. Left: a rocm chain
         whose smoke section 20 loads the stored torch twin with the GIL off.
      5. **Upstream**: IREE's bare-`python3` genrule (`runtime/src/iree/vm/bytecode/isa/CMakeLists.txt`) and its
         Windows `cpython-NNt` SOABI detection (`CMakeLists.txt:782-791`); onnxruntime-genai's
         `PYBIND11_MODULE` (`src/python/python.cpp:468`) plus a thread-safety audit of its global log callback.
         **Drafts written 2026-10-12, not posted** (owner reviews first; `~/upstream-drafts/2026-10-12/` on the build
         host): none of the three is reported or fixed upstream. IREE: a 13-line `iree_genrule.cmake` fix that swaps a
         leading `python3` for `${Python3_EXECUTABLE}` in all five genrules, and a 4-line SOABI fix (cosmetic today).
         onnxruntime-genai: `py::mod_gil_not_used()` alone is not safe (the binding leans on the GIL to serialise a C API
         documented as not thread safe); the issue lists what needs a lock, and the patch locks the log callback only.

- [ ] **CON97 — Linux packages that start on Debian 13 and Ubuntu 24.04** [L, ★★★]. Owner OK
      2026-10-16. Step 1 is in (`kataglyphis_install_linux_closure`, the
      `clean-host-package-check` action on `ubuntu-26.04`; linux-build-basics.md § Linux packages
      that run outside the image): the packages start on the image's base and newer. The image's
      loader and glibc travel with `LOADER` since 2026-10-17: AccelerANTgine's `.deb`, tarball and
      AppImage start on the Pi's Debian 13, and so does OmniAccelerANT's app through
      `bundle-loader.sh --beside` (a window drawn on Debian 13, its flatpak started by the lane),
      OrchestrANT's Python app packages, whose interpreter carries the launcher (2026-10-18,
      their clean hosts start them), and BeschleunigerBallett's 1.5.2 tarball, through its bundled
      loader (`--version`; its engine renders there with the `SV_VulkanVertexID` shaders of
      `dc8ba245`, 2026-10-18). Left: AccelerANTgine's `kataglyphis_inference` wheels, the
      same closure through auditwheel.

      Done when those wheels install and import on the Pi's Debian 13 and in the clean-host job.

- [ ] **CON101 — the dartdoc guide renderer's parser comes from the image** [S, ★★]. Since
      2026-10-19 `dartdoc_build_prepare_python_env` (`linux/scripts/lib/dartdoc-build.sh`) uses
      `python3` when it imports `markdown-it-py` at the version `quality/dartdoc/uv.lock`
      pins, and fails in CI or inside the image rather than download it; only a workstation
      without the image still builds a uv venv
      ([`shared-script-libraries.md`](docs/shared-script-libraries.md#the-renderers-python)).
      `:latest` has markdown-it-py 4.2.0 in `/opt/venv`, but only as myst-parser's dependency from
      OrchestrANT's `docs` extra, so no pin holds it at the renderer's version (read 2026-10-19).
      1. Pin it in the image from that one lock, and assert the version in the smoke.
         In source 2026-11-28: `setup-torch-venv.sh install_dartdoc_guide_parser` installs it into
         `/opt/venv` with `--require-hashes` after the app's extras, fails the `RUN` when that
         breaks a requirer such as myst-parser, and the runtime smoke's `DARTDOC-PARSER` row
         asserts the pin. Left: the next chain's `:latest` passes that row.
      2. Done: jotrockenmitlocken (a591954) and ANThology (c3615ca) run `dartdoc_build_main` with
         their `docs/` guides; their `build-docs.yml` runs 39382562942 and 39382416312 (2026-10-20)
         took `/opt/venv`'s markdown-it-py 4.2.0 and uploaded `guide-*.html` (two and one).

      Done when a docs build in `:latest` renders the guides on the pinned parser.

- [ ] **CON112 — why one ModelANT export differed: an investigation (owner, 2026-11-04)** [M, ★★].
      In ModelANT since 2026-10-20 (038ca50): `build.sh` runs only in the image and the hub's ORT census must pass first.
      Tag `deim_dfine_n_coco-v2` was released by run 41498847541 with `SHA256SUMS`; its log shows CPython 3.15.0 and
      `ORT-CENSUS PASS` on `onnxruntime_dnnl-1.31.0-cp315`. The `.onnx` hash `0bf16e85…` is in the `models.lock` of
      OrchestrANT, OxidANT and AccelerANTgine. Left: why one export differed. Rebuild 41511367119 gave `0bf16e85…`, but
      candidate run 41431013995 gave `0c7b4141…`: the same graph, with 136 of 342 initializers differing in their bytes.
      The cause is unknown. The DirectML parity of 2026-11-02 passed on the candidate.
      2026-12-07: `scripts/export_deim.py` and `onnx_compat.py` are identical at b28747ed and 15b5119d; only a test
      hook moved. Both runs took the image by the mutable `:latest` tag (`CI_IMAGE_LINUX_TAG`), and their logs have
      expired. Two candidates remain: a re-pushed `:latest` between 10:42 and 19:35, or a runner CPU whose kernels fold
      the constants (`do_constant_folding=True`) to other bits. Next: record the image digest and `lscpu` in the release
      log, then export twice on one digest on two CPUs.

- [ ] **CON126 — every hub pipeline runs at the host's parallelism, never one step at a time** [L, ★★★].
      Owner directive 2026-10-20: "alles innerhalb von ANTfrastructure massiv parallel (soviel wie
      möglich)". Measured on that day's 3-arch `:latest` rebuild: the cross stages already run two
      arches at a time (`--parallel-archs`), but the **runtime lane serialises per arch** — amd64
      finished at 13:45 and riscv64 did not start while arm64's ~20 GB push streamed, so each arch
      leaves ~1.2 h of idle upload at the measured 5 MiB/s (3 arches ≈ 2–3 h of wall clock). Work:
      start an arch's successor as soon as that arch's **build** ends, not its push (a push needs no
      CPU); make `MAX_PARALLEL_ARCHS=3` usable by sizing the memory divisor and the disk gate for it
      rather than by refusing; and keep every push off the critical path of the next build. Done when
      a 3-arch run shows the next arch's `RUN` lines while the previous arch's `nerdctl push` is
      still streaming, and the wall clock drops by roughly the summed upload time.
      **Measured 2026-10-21** over three runtime runs' resource samples (32 cores): mean CPU 6–10 %,
      and 87–94 % of the samples under 15 % CPU at a load of 1–3, so one thread works (push, layer
      export, compression) while 31 cores wait. Also in scope: the wrapper-smoke gate (amd64 821–898 s,
      arm64 1150–1265 s) runs before the wrapper build although neither reads the other, so the two
      can overlap and the push wait for both.

      **Survey 2026-10-21** (serial spot → cost → fix, in payoff order; the serial path stays behind
      a switch in each):
      1. Runtime lane: each wrapper push blocks its arch (~1.2 h/arch, above) → a FIFO background
         pusher; the index waits for it (`RUNTIME_ASYNC_PUSH`, 0 = inline).
      2. Runtime lane: content gates and smokes run one arch at a time, after every push (two 30 GB
         rootfs exports per content gate, ~100 container runs per smoke, mostly under QEMU;
         unmeasured) → all arches at once while the pushes stream (`RUNTIME_GATE_JOBS`, 1 = in turn).
      3. `run-tests.sh`: 227 suites in turn, 25+ min in `:latest` on 32 cores → N at a time,
         output printed per suite in order (`RUN_TESTS_JOBS`, 1 = in turn). Feeds preflight and CI.
      4. `lint-shell.sh`: one shellcheck per file, two passes over 545 files (~105 s) → `xargs -P`.
      5. `preflight.sh`: 39 slugs in turn (secret scan ~170 s alone) → read-only slugs side by side,
         tree-writing ones (gersemi's venv) first and alone (`PREFLIGHT_JOBS`, 1 = in turn).
      6. Mutation gate: mirrors copied one at a time before any shard starts, entries dealt
         round-robin, pre-push at `--jobs 4` → copies in parallel, a shared work queue, the gate's
         default in the hook.
      7. Windows tests: `Invoke-Tests.ps1` runs 179 files in turn (305-404 s in CI);
         `Invoke-Lint.ps1` analyses 379 files in turn (68-134 s) → process shards with summed
         results (the 797-test floor holds), `ForEach-Object -Parallel` for the analyzer.
      8. Windows chain: variants run one after another, each ending in `final-push` (amd64
         2700-4950 s; four push-only runs on 2026-10-17 took ~2.6 h in turn) → the push leaves the
         next variant's critical path. `-ConcurrentAux` (litert ‖ tvm, ~960 s/chain) exists but
         never ran; litert and tvm need nothing from media-core, hailo and genai nothing from
         ffmpeg/opencv (Dockerfile work, re-keys the media phase).
      9. Runtime lane builds in turn: after 1 the lane's floor is the first build plus the summed
         upload, so parallel wrapper builds pay only where builds outlast uploads; they need a
         `BUILD_MEM_DIVISOR` in the package/torch compile steps (hailo) and a disk gate that sizes
         the concurrency (120 GB each) instead of refusing.
      10. Cross stages join every arch between stages, so a fast arch idles until the slowest one
          has pushed (PAR5: hours at media) → CON169.
      11. Docs: Sphinx without `-j`, the sidebar check one page × viewport at a time, the site link
          gate and the dartdoc nav rewrite one page at a time; `run-lint-gates.sh` runs gitleaks per
          top-level entry in turn.

      **Status 2026-10-21** (each knob `1`/`0` restores the serial path):
      1. Done, 31887ce1: a FIFO background pusher per lane (`RUNTIME_ASYNC_PUSH`); the manifest
         waits for it. Proved against a throwaway local registry, both paths and a failing push.
      2. Done, 31887ce1: content gates and smokes run every arch at once (`RUNTIME_GATE_JOBS`),
         beside the pushes. 93cf530c: the wrapper-smoke gate runs beside the wrapper build
         (`RUNTIME_SMOKE_OVERLAP`); the push waits for both.
      3.–5. Done, 84b4870a: `run-tests.sh` 754 → ~106 s, `preflight.sh` without mutations
         1125 → 123 s, `lint-shell.sh` 77 → 14 s in `:latest` on 32 cores (`RUN_TESTS_JOBS`,
         `PREFLIGHT_JOBS`, `LINT_SHELL_JOBS`). 2ffd3f2c: the suites prove overlap by a rendezvous
         (`tests/meet.sh`); wall-time comparisons and a queue race went red in 5 of 13 side-by-side
         runs, the new ones in none of 5. Once, unexplained: `test-smoke-arch-parity.sh`
         (`FAILURES=1`, not reproduced in 10 runs or 32 copies at once).
      6. Done, f73b8335: one work queue, mirrors copied inside the pool, default every CPU capped by
         temp space; the hook takes it.
      7. Done, 14867ace: one `pwsh` per test file (317 → 65 s, 2097 tests) and child processes for
         PSScriptAnalyzer, which is not runspace-safe (50 → 32 s).
      11. Sidebar check done, b8b4b376 (`CHECK_DOCS_SIDEBARS_JOBS`, 4 Chromes: 66 → 18 s). 2026-11-03: the
          site link gate parses in a process pool (`SITE_LINK_JOBS`) and `run-lint-gates.sh` runs gitleaks per
          entry side by side (`LINT_GATES_SECRET_JOBS`, 27 entries: 27 → 5 s). 2026-12-07: Sphinx `-j auto` in both
          docs builds (hub 67.6 → 58.3 s; Exhale and Breathe declare themselves parallel safe, `-W` fails one that
          does not) and the dartdoc nav rewrite in forked processes (`DARTDOC_GUIDES_JOBS`, 6002 pages 2.20 → 1.12 s).
          Open: the first AccelerANTgine or BeschleunigerBallett docs run with Exhale under `-j auto`.
      Open: 8 (in source, opt-in: `Invoke-BkVariantChain.ps1 -ConcurrentPush`, proved with fake builds only; the next multi-variant chain must show `final` and its gates as
      cache hits in the push child's log, and `-ConcurrentAux` still never ran),
      9 (in source 2026-12-07, opt-in: `RUNTIME_BUILD_JOBS=N`; the runtime disk gate sizes it, one more
      `CROSS_DISK_GUARD_GB` per build past the first, and wrapper builds get `BUILD_MEM_DIVISOR`. Open: a 3-arch run
      with `RUNTIME_BUILD_JOBS=3` that logs `wrapper build(s) at once` above 1, two arches' `RUN` lines interleaved,
      no OOM in hailort, and a wall clock that says whether builds outlast uploads enough to make it the default). 10 is in source, opt-in: CON169. **Shown by the 3-arch runtime run of
      2026-11-06** (default, run 20261106-180139): `[runtime-push] arch=amd64 start` at 18:35 UTC before arm64's
      `step=base` and the `[smoke arm64]` lines, `[runtime-push] arch=amd64 done` after them (two attempts, the
      first lost its connection after 33 min), `queue drained: 3 push(es), waited 511s`, and both gates
      `3 arch(es), 3 at a time`. The proof asked for: `[runtime-push] arch=amd64
      start` before arm64's `step=base` and `RUN` lines, `[runtime-push] arch=amd64 done` after
      them, `[runtime-push] queue drained: 3 push(es), waited N s` (the residual upload),
      `[runtime-gates] … 3 arch(es), 3 at a time`, `[smoke <arch>]` lines among the wrapper
      build's and `step=smoke-wait`, and a wall clock down by about the summed upload plus
      min(smoke, wrapper) per arch. Tick 1–2 on that run.

- [ ] **CON139 — a failed arch re-runs alone; prove it on the build host** [M, ★★★].
      In source since 2026-10-26 ([`linux-cross-builds.md` § A failed arch re-runs alone](docs/linux-cross-builds.md#a-failed-arch-re-runs-alone)):
      each wrapper carries `org.kataglyphis.build-key`, and a published child whose key matches joins the
      index by digest after every gate read it (`RUNTIME_REUSE_CHILDREN=0` restores the same-run index).
      All three children of `:latest` `7d4d4129…` carry the key. Done when a
      follow-up `--target-arches riscv64 --from-stage runtime` logs `[runtime-reuse] amd64: reusing …` and
      the same for arm64, builds riscv64 only, gates all three, and publishes a 3-child `:latest` that
      passes freshness.

- [ ] **CON150 — the uncaught `postMessage` TypeError on jonasheinle.de's landingPage and error404** [S, ★★].
      Found 2026-10-21, when jotrockenmitlocken 1.4.1 went to main: the live check saw one
      `Uncaught TypeError: Cannot read properties of undefined (reading 'postMessage')` on
      `/#/landingPage` and `/#/error404` at 1280x800, once per run. Phone widths, the reruns and
      all 128 files were clean. The gate now retries such a route once and logs the first failure
      as `flaky:` (`check-live-site.js`, `checkRouteTwice`), so the run stays green and the log
      keeps it. Not found in the sources: jotrockenmitlocken's `lib/`, `web/` and the shared shell
      (`web/javascript/`), nor ANThology's `lib/`, and the minified `main.dart.js` is the only
      place left. Next: search the Flutter web packages the app resolves (`url_launcher_web`,
      any iframe or `window.parent` caller) and the engine's `flutter.js` for a call on a property
      that is undefined before the page's listeners attach. Both pages render ANThology's
      navigation and cookie notice, so reproduce by loading `/#/landingPage` 50 times at 1280x800
      with the console captured. Done when the cause is named and fixed in its own repo, and the
      retry logs no `flaky:` line on 50 consecutive runs.
      **Cause named 2026-11-20:** a skwasm web worker throws it (`Log.entryAdded` source `worker`,
      `canvaskit/skwasm.js:33`, the `S` send `C[l].postMessage` with no worker `l` in that context); the site is
      cross-origin isolated (COOP/COEP in jotrockenmitlocken's `web/.htaccess`), so skwasm runs multi-threaded, and
      Flutter 3.50.1 fixes that path (flutter/flutter#196127, merged 2026-11-18). Reproduced 8 times in 13 cold
      loads on the Pi with the live check's own settings. Owner decision: workaround first, then the upgrade.
      jotrockenmitlocken 80f5716 set `forceSingleThreadedSkwasm: true`; its CHANGELOG of 2026-11-28 drops it again
      on the image's Flutter 3.50.1. Left: 50 consecutive clean runs on the main domain.
      **Transition rows dropped 2026-11-28:** the published `:latest` (`abb3030d…`) runs Flutter 3.50.1, so
      `fallback-fonts.lock` lost its `# transition:` line and `fallback-fonts-flutter-3.47.9.lock` is gone.
      `fetch-fallback-fonts.py` takes the lock's own rows only, `--print-generations` prints that one set, and
      the smoke test needs it whole; the transition cases and recipes went with the code.
      **3.50.1 exports an unwinder (2026-11-27):** its engine exports 31 of LLVM libunwind's symbols (3.47.9 none),
      so a Linux runner that loads it ahead of libgcc_s aborts at its first C++ exception or Rust panic
      (develop-red #408 x64, #411 arm64; fixed in OmniAccelerANT 0393907c and d53bf654). The hub's
      `cmake/KataglyphisFlutterUnwinder.cmake` and `05-frameworks/flutter/check-flutter-unwinder-order.sh` set and
      gate the order ([the failure](docs/linux-cross-failures.md#a-flutter-350-linux-app-aborts-at-its-first-c-exception)).
      Upstream fixed it on master only (flutter/flutter#196451); the cherry-pick request in
      `linux/upstream/flutter-unwinder-cherry-pick/` is posted and waits for the `cp:` labels.
      jotrockenmitlocken's `linux/CMakeLists.txt` calls `kataglyphis_flutter_unwinder_first` since 2026-11-27; no lane
      of it builds the Linux app, so the gate is not wired there. OmniAccelerANT's `lane-native-linux.sh` runs the
      hub's gate. Keep both until a stable release exports no `_Unwind_*`; libgcc_s first stays harmless after that.
  Owner 2026-12-08: beobachten. Ten live-check runs of `/#/landingPage` and `/#/error404` at 1280x800 showed no `postMessage` error (2026-12-08).

- [ ] **CON236 — the Windows publish dispatches the consumers' lanes too** [S, ★★]. Owner decision 2026-11-13:
      after each publish every consumer's lanes run once on the new image. `build-runtime-manifest.sh`
      calls `dispatch-consumer-lanes.sh --tag <tag>` after a promotion; since 2026-11-14
      `windows/Build-Buildkit.ps1 -PushRef` calls it too after its final push, through
      `Invoke-BkConsumerDispatch` and Git Bash (owner decision that day: the existing script, not a
      PowerShell copy); a failure warns and the push stands
      ([`image-acceptance.md` § After a publish …](docs/image-acceptance.md#after-a-publish-the-consumers-lanes-run-on-it)).
      `BuildKit.ConsumerDispatch.Tests.ps1` is a harness suite since 2026-11-15, so the Linux shards run
      it, and the recipes `buildkit.push-tag-takes-the-repository` and `buildkit.dispatch-without-tag-runs`
      guard it (CON273 done). Since 2026-12-07 a `-PushRef` run checks both at launch and warns
      (`Get-BkConsumerDispatchProblem`). Left: done when a Windows publish shows one run per consumer lane on the new
      digest, which needs that host's `gh` login and `python3` on Git Bash's `PATH`.

## Open — Flet clients for OrchestrANT's UIs

Owner decisions 2026-10-19: OrchestrANT's UIs are Flet (OrchestrANT 2aa1da8, the benchmark viewer;
d954e86, `yolo-monitor`'s viewer and the camera stream page), and Flet's clients are built from
Flet's `client/` sources on this hub's `FLUTTER_VERSION`, not on Flet's own pin (3.44.8); the
owner carries the breakage that costs.

- [ ] **CON102 — Flet's desktop and web client, built in the images on `FLUTTER_VERSION`** [L, ★★★].
      **Linux in source 2026-12-07:** `06-packaging/install-flet-client.sh` builds Flet's `client/` at
      `FLET_BUILD_VERSION` in the package stage, all extensions dropped, its pub packages locked by
      `flet-client.pubspec.lock`, on amd64 and arm64. `FLET_VIEW_PATH` and `FLET_WEB_PATH` name it, and
      contract row `flet-client` checks it. Run by hand on `:latest` amd64 (Flutter 3.50.1): both builds,
      a 37 MB desktop client, and a Flet 1.1.4 app connected to it under xvfb. The chain of 2026-12-22 built both on
      all three arches, and row `flet-client` passed on each; arm64's step took 12 min under QEMU. Left:
      1. Windows x64 in `:winamd64` is in source (PR #640, 2026-12-09): `windows/Dockerfile` runs `Install-FletClient.ps1` for amd64, and its 15 unit cases pass on Linux. The published `:winamd64` of 2026-12-14 carries the client; no app has started it there yet.
         Windows arm64 is CON378.
- [ ] **CON378 — Flet's desktop client for Windows arm64** [M, ★★★]. Owner request 2026-12-29. It is the last platform of
      OrchestrANT's packages without the client: the arm64 MSI, MSIX and zip open OpenCV's window. Flet has none to take
      either: the one `flet-windows.zip` of its release 1.2.0 is x64, which arm64 would run under emulation.
      1. Build it with `Install-FletClient.ps1 -Arch arm64` on `windows-11-arm`, since Flutter has no cross build
         (flutter/flutter#62597). OmniAccelerANT's `windows-arm64.yml` already installs the pinned Flutter there
         (`Install-PinnedFlutter.ps1`) and compiles without `cl`. This path has never run.
      2. Decide how the client reaches the bundle: `:winarm64` is cross-built and cannot build it, so it comes from the
         runner's lane as an artifact pinned by digest.
      3. `New-PythonAppBundle.ps1` takes it: `flet_client` learns `windows-arm64`, `true` stops refusing arm64, and
         `Test-TargetArch.ps1` reads the client, because an x64 one would run there without a word.
      4. OrchestrANT: `flet_client` in `packaging/app.json`, the marker of the `app` extra, the notice's rows.
      Done when OrchestrANT's arm64 package reports `"window": "flet"` in its self-test and the window opens on a device.
- [ ] **CON104 — the app bundles ship the Flet client** [M, ★★]. Done for Linux x64 and arm64 and Windows x64 on 2026-12-29
      (#1176, OrchestrANT #108): the packages carry the client and their self-test reports `"window": "flet"`. The window
      was seen only on Linux x64, from the installed `.deb`. Windows arm64 is CON378. The plan was:
      1. A `packaging/app.json` key that copies the client into the bundle and sets
         `FLET_VIEW_PATH` in the launchers (`docs/python-app-bundles.md`). Not flet_desktop's own
         lookup: it starts any `.exe` under `<cwd>/build/windows` (or `build/linux`) before
         `FLET_VIEW_PATH`, and unpacks an archive in its `bin` dir into `~/.flet/client`.
      2. `flet[desktop]` joins OrchestrANT's `app` extra (consumer side).
      3. `Test-TargetArch.ps1` over the client in the Windows arm64 bundle (an x64 client would
         run there under emulation without a word), and a self-test line that the client is
         present, with no display.
      4. The deb and AppImage runtime dependencies of the core-only client: GTK 3 ships in the
         bundle (owner decision 2026-12-08), and whether `libsecret-1-0` is still needed once the
         secure-storage extension is gone (CON105).
         **In source 2026-12-08:** item 1, and the GTK 3 closure of item 4 with its LGPL-2, LGPL-2.1 and
         LGPL-3 texts, its GPL-2 and GPL-3 texts, the GCC Runtime Library Exception 3.1 that libgcc_s and
         libatomic name, and the four GSettings schemas. Open: gdk-pixbuf loaders (images decode only through
         the target's own gdk-pixbuf). Owner decision 2026-12-08:
         a bare GPL mention with no version is refused, as a bare LGPL is. On this host that refuses `libao4`,
         `libarchive13t64` and `libcrypt1`; a bundle that ships one of them stops until its version is decided.
         Open: the start of the window on Windows x64 and on Linux arm64.
- [ ] **CON105 — `:latest` lacks the runtime library Flet's stock Linux client needs** [S, ★].
      Measured 2026-10-19 on `:latest` amd64: the client flet_desktop downloads (1.0.4, light)
      stops at start with `libsecret-1.so.0: cannot open shared object file`; with `libsecret-1-0`
      installed it runs under xvfb, frames at about 30 fps. This matters for anyone running
      OrchestrANT's viewers in the image before CON102 lands (dev containers, xvfb UI checks).
      Building Flet's full client needs `libsecret-1-dev` and `libmpv-dev` too, and
      `audioplayers_linux` links `-lgstreamer-1.0` without pkg-config's `-L`, so
      `/opt/gstreamer/lib/x86_64-linux-gnu` has to be on `LIBRARY_PATH` (or the plugin's CMake
      **In source 2026-12-07, unproved in an image:** `select_dev_packages` asks for `libsecret-1-0` by name on every
      arch, and contract row `libsecret` loads `libsecret-1.so.0` as uid 1001. Left: the next chain's runtime smoke prints
      `OK libsecret` on all three arches.
- [ ] **CON106 — the app venv's `frontend` extra in `:winamd64`** [S, ★]. Owner decision 2026-10-26.
      **In source 2026-12-07:** every verify of the app venv fails without flet and flet-desktop and prints their
      installed versions (`Assert-TorchAppFrontendExtra`); the extra's markers keep flet-web and FastAPI off Windows.
      Linux proven on the 2026-10-27 index `7d4d4129…`: APP-PARITY passes with flet, flet-desktop, flet-web
      and FastAPI on amd64 and arm64, absent by decision on riscv64. The published `:winamd64` (`3189832e…`, revision
      c9ef6ccc) predates the gate. Done when a default-lane torch stage prints `frontend extra installed: flet …,
      flet-desktop …`.
- [ ] **CON109 — OrchestrANT's packages open the window with ANThology's widgets** [M, ★★★]. Owner decision 2026-12-29: the
      package build makes the Flet client, not the image, because ANThology changes often. The hub part is in source:
      `flet_anthology` in `packaging/app.json` ([docs](docs/python-app-flet.md)). Left:
      1. OrchestrANT: ANThology as a submodule, the key, its notice for client 1.2.0 with the libraries that are new in it
         (`libfile_saver_plugin.so`, `libfile_selector_linux_plugin.so`), and a README picture of the installed window. The
         packages change, so its GPU candidates need their hand runs.
      2. OrchestrANT's pages for a photo, the assistant, the devices and the owner, with `chain_genai` in its `app.json`.
      The image's client gets the widgets with the next regular rebuild; nothing waits for it.
      Done when OrchestrANT's installed packages for Linux and Windows x64 open the new window.

## Open — language AI in the images

Owner goal 2026-10-30: text, LLM and speech apps in the four code repositories on the chain's
GenAI. The plan, the contract and every `LAI-*` ID: [`docs/language-ai.md`](docs/language-ai.md).

- [ ] **CON301 — ship GenieX in the ANTfrastructure ARM64 runtime images** [L, ★★]. Owner request
      2026-11-22. Install the [Qualcomm GenieX CLI](https://github.com/qualcomm/GenieX) in the existing
      Linux and Windows ARM64 image builds. Pin one release and the SHA256 of each platform's
      artifact, and record its licence and shipped notices. Start `geniex serve` from the self-built
      Linux ARM64 image in the [existing Compose stack](linux/llm-stack/docker-compose.gateway.yml)
      and route APISIX to it. Done when both finished images pass an ARM64 CLI smoke, the Compose
      endpoint returns a real model response, and any claimed NPU path is verified on supported
      hardware. Test the Windows image under its Windows container engine and record its
      Snapdragon device access separately. See [the current GenieX setup](docs/geniex-local-ai-setup.md).
      **In source 2026-12-08, Linux part (CPU build):** GenieX CLI 0.12.2 is installed in the arm64 wrapper image
      from a sha256-pinned release asset (`install-geniex-cli.sh`), with its licence record. Left: the arm64
      rebuild, which must prove the `--version` format the installer expects (inferred from the binary, not
      observed); the llama.cpp and ggml notice texts, which need an upstream pin; the full NPU build, which bundles Qualcomm QAIRT files (owner decision 2026-12-09: ship it, with its licence record and notices); Windows ARM64; the Compose proof.
- [ ] **LAI-H6 — GenAI for Android** [L, ★★]. Milestone 1 is done, so nothing blocks it
      ([`docs/language-ai.md` § Roadmap](docs/language-ai.md#roadmap)). ORT is built for Android
      (`03-media/build/onnxruntime/android/build-android.sh`, `Dockerfile.android:125`). Since 2026-12-07 the
      android-onnx stage builds GenAI with llguidance against it (`build-genai-android.sh`). Left: a chain that builds
      it, and OxidANT's decode on the emulator (OxidANT TP-W2.4).


- [ ] **LAI-F4 — speech to text with Whisper base, CPU proof of concept first** [L, ★★★]. Owner 2026-12-09:
      the engine is candle (pure Rust, one codebase for native and WASM). The core is a crate in OxidANT; the app
      integration is in OmniAccelerANT, with the Flutter package `record` for the microphone. Targets in order:
      Linux (proof of concept on this host, CPU), Windows, Web, Android. Done when the owner's dictated sentence is
      transcribed correctly on Linux, then on each further target. Left: the owner's recording; the Windows, Web
      and Android runs.
## Open — Linux image (all arches)

- [ ] **CON379 — the images stop exporting `TARGET_ARCH`** [S, ★★★]. Owner request 2026-12-29. **In source since
      2026-12-29, not in an image yet.** GNU make puts a variable of this name into its built-in compile rule, so
      `make a.o` ran `cc amd64 -c -o a.o a.c`. It broke zstd's Makefile in the Android Python build.
      `Dockerfile.torch` now empties it after the last build step, and `TARGETARCH` stays. The android and esp add-ons inherit
      that, and the hub's scripts take `TARGETARCH` or `dpkg`'s answer when it is empty.
      Open: the next image rebuild, on the owner's go. Done when the contract row `make-cc` passes in every published image.
- [ ] **CON382 — `ansible.yml` runs in `:latest-gates`** [S, ★★]. Owner decision 2026-12-29: Ansible and ansible-lint go
      into the gates image only. **In source since 2026-12-29, built locally for amd64, not published.** The lane and the image
      run the same `linux/ansible/scripts/check-playbooks.sh`. Open: the first publish of `:latest-slim` and `:latest-gates`
      (CON223), then the three steps in [gates-image.md](docs/gates-image.md#not-yet). Done when that job is green in the
      image, without an `installing requirements.lock` line in its log and without a skipped suite.
- [ ] **CON353 — make the Linux image tool contract explicit and prove it on every arch** [M, ★★].
      Found 2026-12-20 while qualifying the local gates. Keep the two image surfaces distinct.
      The full `:latest` needs its build toolchain (GCC/G++, Clang/LLVM, Cargo/rustc,
      CMake/Ninja and pkg-config), sccache, the Rust code-generation tools, and the
      package inspectors (binutils/readelf, patchelf, auditwheel, squashfs-tools with
      mksquashfs/unsquashfs and appimage-inspect). `:latest-gates` intentionally carries
      only the fast lint tools: no pwsh, compiler, Rust, Node or Chrome
      ([gates-image.md](docs/gates-image.md)).
      The Windows-cross fixtures also name llvm-rc, lld-link, llvm-readobj, clang-cl and
      pwsh. Assign those explicitly to the bare runner or the full image; do not add them
      to `:latest-gates` by accident. nerdctl, BuildKit and QEMU are host-lane tools, and
      the GL dispatch libraries remain at the host driver boundary (CON175), not new
      image packages by default.
      At qualification time the local `:latest` lacked squashfs-tools; the WSL host also
      lacked cargo/rustc/clang/sccache/llvm-rc, which is not evidence about the image.
      Done when an inventory derived from the Dockerfiles and contract rows names each
      required tool and the next chain proves it on amd64, arm64 and riscv64. CON197,
      CON214 and CON222 keep their own acceptance criteria.


- [b] **Re-enable Samsung Exynos dispatch once LiteCore is reachable or mirrored** [S, ★].
      Since 2026-12-15 Samsung's portal answers HTTP 403 for AI LiteCore v1.2.0, even to the
      owner logged in, and neither this host nor the asset mirror holds a copy, so
      `LITERT_SAMSUNG_DISPATCH=0` (owner exception, 2026-12-15) builds the android LiteRT without
      the Samsung dispatch. Blocked on the archive: mirror it under `LITECORE_SHA256` or wait for
      Samsung, then set the switch to 1
      ([how](docs/qnn-linux.md#the-samsung-exynos-dispatch-is-off)).
- [b] **CON44 — `LP_NATIVE_VECTOR_WIDTH=256` in the image** [S, ★★]. Mesa 26.0.8's lavapipe
      compiles its BVH radix sort for 8-lane subgroups, but llvmpipe's subgroup is its vector
      width / 32: 4 lanes on arm64 NEON and riscv64, where every acceleration-structure build
      SEGVs (BeschleunigerBallett run 36746313937; detail in `docs/failure-modes.md`). The
      image sets `ENV LP_NATIVE_VECTOR_WIDTH=256`, and the `:latest` published 2026-10-01
      proves it in all three children (`check_lavapipe_subgroup`: 8 lanes on amd64, arm64 and
      riscv64), and BeschleunigerBallett's `run-ctest.sh` no longer exports its own. Open:
      - Retire the `ENV` once the image's Mesa has upstream ebcfbe60 (2026-08-22), which
        deletes that sort. **No Mesa release carries it yet** (checked 2026-10-12 against the
        tags: 26.2.4, the newest, lacks it), so it arrives with 26.3, and in the image only
        when Ubuntu's `mesa-vulkan-drivers` moves to it. Owner decision 2026-11-03: this stays
        blocked until Ubuntu's Mesa reaches 26.3, with no source-built lavapipe before that.
      - **Its cost on arm64, seen 2026-10-05:** at 256 bits, llvmpipe's LLVM 21.1.8 on
        AArch64 sometimes fails instruction selection and aborts the process. The error is
        `LLVM ERROR: Cannot select: v4f32 = bitcast … extract_subvector … In function:
        fs_variant_partial`. That reds OxidANT's arm64 renderer tests intermittently:
        `forward_ambient` in run 37354297722, `headless` in run 37005853556. 82b3677 passed
        on the same image three hours before the first of those, and no amd64 run has
        shown it. Until ebcfbe60 lands, check that the
        crash is gone before calling a red arm64 renderer test a regression. A narrower
        `ENV` (only the BVH build needs the 8-lane subgroup) would also avoid it. The consumers
        that build no BVH narrow it themselves since 2026-10-06: OxidANT's
        `ci-container-steps.sh` (580e097) and BeschleunigerBallett's `run-cargo-tests.sh`
        export 128 on aarch64. Four of about twenty OxidANT arm64 runs since 2026-10-05 had
        died on it, one as a SIGSEGV in `forward_ambient` rather than an `LLVM ERROR`.
      - **The Windows lane pins 256 too** (`Install-LavapipeHost.ps1`, `Dockerfile.media-merge-builder`,
        `Test-Arm64Bundle.ps1`), and BeschleunigerBallett's arm64 GPU suites crash intermittently
        with `0xC0000005` on a worker thread in the cloud passes (its #97, from 2026-10-16), the
        prime suspect being the same JIT. Its suites now link `kataglyphis_add_crash_dump`, so the
        next crash shows whether the frame is JIT code (no module) or `vulkan_lvp.dll`. The fix:
        when mmozeiko/build-mesa publishes 26.3.x (26.2.5 is its newest on 2026-10-28; ebcfbe60 is
        in `26.3.0-rc2`), move `LAVAPIPE_VERSION` and drop the 256 pin on arm64 on both lanes.
      Re-checked 2026-12-07: Ubuntu 26.04 (resolute) carries mesa 26.2.4; still blocked.

- [b] **CON57 — mold in the image, only once it earns it** [S, ★]. `KATAGLYPHIS_LINKER=mold`
      (2026-10-05, `lib/linker-select.sh`) fetches the pinned mold 3.0.0 on first use. Baking
      it in (an `install_mold_pinned` beside `install_sccache_pinned`, apt's 2.40.4 cannot link
      AccelerANTgine) is open on two conditions. 3.x must have had a point release: 3.0.0 is
      the Rust rewrite, published the day the switch landed. And some build must link
      faster with it than with lld: none measured did (`docs/shared-script-libraries.md`
      § *linker-select.sh*), BeschleunigerBallett included (2026-10-06: 0.32 s against
      lld's 0.20 s for its `commitTestSuite` Debug relink). Re-checked 2026-10-12: rui314/mold's
      newest release is still v3.0.0 (2026-10-05).
      Re-checked 2026-12-07: still v3.0.0, so still blocked.

- [ ] **CON90 — finish the Python 3.15 rollout and remaining measurements** [L, ★★★].
      The default-image and x64 consumer rollout is recorded under
      [`image-decisions.md`](docs/image-decisions.md); do not repeat the old 3.14 blocker.
      The 2026-10-22 arm64/riscv64 observations also proved that `/usr/local/bin/python3.15`
      runs and its sysconfig `AR` exists. Left:
      1. `:latest-rocm` `05518138…` is on 3.15.0: OrchestrANT run 41491524238's x64 job pulled that digest and installed
         `onnxruntime_migraphx-1.31.0-cp315` with `ORT-CENSUS PASS`. Left: relocation. That job still takes the standalone
         Python (`app-python-runtime` in OrchestrANT's `linux-gpu-inventory.yml`); prove the image's interpreter
         relocates by the normal consumer bundle path, and recheck OrchestrANT's notice inventory against its native
         closure. Do not suppress the notice check. That job turns the free-threaded wheel off, so it does not read the twins.
      2. Retain explicit per-ABI wheel/store verdicts on foreign arches; the x64 consumer runs
         do not prove every arm64/riscv64 wheel or free-threaded leg.
      3. PGO on arm64 needs a native arm64 toolchain build; cross arches currently get LTO alone.
         Measure the toolchain's CPython time on a four-core CI runner; 25–40 minutes remains
         an estimate. Keep the single-pin contract in [`python-ci.md`](docs/python-ci.md).
      Read 2026-12-07: nothing of this is left in the hub's source. Item 1 is OrchestrANT's workflow (the hub's
      `python-ci-linux.yml` already defaults to the image runtime); items 2 and 3 need a chain or an arm64 host.

- [ ] **CON99 — measure, then maybe publish `:latest` with zstd layers** [M, ★★]. Every Linux CI
      job pulls the whole image: `:latest` amd64 is 72 layers, 12.84 GB, all `tar+gzip`
      (manifest read 2026-10-17). In OmniAccelerANT's Linux x64 run 39041777817 the background
      pull ran 14:41:48 → 14:48:53, 7 of the job's 16 min: ~30 MB/s for 12.84 GB, far under a
      hosted runner's ghcr bandwidth, so serial unpacking is the likely cap. The runner image has
      pigz 2.8, which dockerd may already use, but unpigz decompresses mostly on one thread. The
      cross stages already push `compression=zstd` (PUSH1); the final publish does not. Measure
      before switching, without the build host: on a hosted runner `skopeo copy
      --dest-compress-format zstd` the tag into a scratch package, then `time docker pull` the gzip
      and the zstd tag in two fresh jobs, and delete the scratch package. The cost is one full re-push of every layer per arch at the build host's
      ~4.5 MB/s uplink, and every consumer re-downloading once; Docker 23+, containerd and podman
      all read zstd layers.
      **Probe in source since 2026-11-20 (owner OK for the scratch package):** `zstd-pull-probe.yml`, dispatch only,
      copies `:latest`'s amd64 image to `ghcr.io/kataglyphis/antfrastructure-zstd-probe` with zstd layers, times a
      serial `docker pull` of each on a fresh runner (the prepare action's `pull-seconds`), and deletes the package with
      `GHCR_TOKEN` even when a leg fails. The first run (44812697921) took the tag's index digest for the amd64 image
      and stopped before the pulls; the cleanup deleted the package (HTTP 204).
      **Measured 2026-11-20/21** (runs 44819010521, 44841105460, 44841117978; amd64 manifest `a39f8779`, 79 layers,
      12.93 GB as published, already partly zstd from the cross stages; 11.98 GB all zstd, recompressed in 180-209 s;
      docker 29.4.2 with containerd's overlayfs snapshotter): a fresh runner pulled gzip in 387, 515 and 235 s and
      zstd in 290, 227 and 294 s, median 387 against 290 s (-25 %), and zstd's spread is a quarter of gzip's. Docker's
      containerd store names an image by its manifest digest, so the two legs' ids differ; the copy's source digest
      ties them. **Owner 2026-11-21: zstd from the next chain.** In source the same day: `runtime_push_tag` converts
      each runtime tag's gzip layers with `nerdctl image convert --zstd --oci` before the push (`CROSS_LAYER_COMPRESSION`,
      default `zstd`), proven in place on a scratch image here and by `test-runtime-push.sh` with two recipes.
      **First chain, 2026-11-27:** the in-place convert lost the wrapper's manifest under nerdctl 2.4 (the scratch proof
      had a second image holding its content), so `5f16a9ff` converts to `<tag>-zstd` and retags. `:latest`
      `abb3030d…` and `:latest-rocm` `4de019ad…` list only `tar+zstd` layers, 86 per arch. First re-push at the
      build host's ~4-5 MB/s: amd64 11.7 GB in 2,497 s, arm64 6.2 GB in about 1,100-1,230 s, riscv64 4.3 GB in
      923 s, rocm amd64 26.1 GB in 7,452 s over three attempts (GHCR closed two 7-8 GB layer uploads mid-transfer).
      Left: a probe run against the published image.
- [ ] **CON123 — Linux app bundles carry the image's own CPython; prove on arm64** [M, ★★].
      In source since 2026-10-26 ([`python-app-bundles.md`](docs/python-app-bundles.md#the-relocated-image-cpython)):
      `python-relocate.py` stages a relocated copy of `/usr/local`'s CPython at bundle time (no new image
      tree; `--python-runtime standalone` keeps the download), and the smoke's `RELOCATABLE-PY` row passed on
      the published amd64, arm64 and riscv64 children. An amd64 bundle built under `--network none` and its
      moved copy passed the self-test. Left: an arm64 consumer bundle (the closure now copies the distro's
      libssl, sqlite, libffi into `runtime/lib`), and OrchestrANT's release logging no `Downloading cpython`.
      `import readline` is absent in bundles on purpose (GPL-3).

- [b] **CON129 — finish GTK 4 validation on foreign arches and GPU variants** [M, ★★★].
      The mandatory `gui_unix` feature is enabled in OxidANT. On the recorded `3c558d88` index,
      its x64 run `39865676735` passed 728 normal and 728 instrumented tests with real Xvfb/GTK;
      all GUI coverage floors passed. That closes the x64 consumer blocker, not every image lane.
      Left, using [`consumer-image-contract.md` § GTK 4 for
      gtk4-rs](docs/consumer-image-contract.md#gtk-4-for-gtk4-rs):
      1. Record the package-stage `verify_gtk4_dev_surface` and runtime `gtk4-dev` verdicts for
         all three default children and the next nvidia/rocm builds. Preserve riscv64's GLib
         handoff, plugin health and SHIPPED-TRUTH D checks.
      2. Prove the mandatory GUI build in OxidANT's arm64 lane and its riscv64 sysroot test.
      **GPU consumers (2026-11-04):** the owner keeps `libgtk-4-dev` out of the amd64 GPU images. On `:latest-rocm`
      `05518138…` and `:latest-nvidia` `70bc45db…`, without it, as uid 1001, `cargo build --locked -p kataglyphis_cli` links
      against `/opt/gstreamer`'s GTK 4, so OxidANT's GPU lanes dropped their install. Left: a GPU lane run of the owner's
      that proves those lanes, and the NVIDIA arm64 child's native GUI build: its `pkg-config --exists gtk4` passed only
      under emulation. SHIPPED-TRUTH D reads `/opt/gstreamer/lib/multiarch` too since 2026-12-07 (fixture-tested); the
      next amd64 smoke records its verdict on GTK 4.
      Blocked 2026-12-08: the GPU lane runs and the arm64 native GUI build need the owner's hardware; the `libgtk-4-dev` decision for the GPU images is the owner's.
- [ ] **CON137 — Playwright in `:latest`, so the Flutter web console capture runs in a lane** [S, ★★].
      Found 2026-10-21, sharing OmniAccelerANT's web side with jotrockenmitlocken.
      `linux/webserver/scripts/flutter_capture_console_errors.py` needs the Python `playwright`
      package. `:latest` ships Chrome for Testing (`CHROME_EXECUTABLE`) but not that package, so
      the capture is hand-run, and neither app's web lane runs it. Proved by hand in a throwaway
      container of `:latest` `b52f8c34`: playwright pip-installed into `/tmp`, then
      jotrockenmitlocken's wasm build over 21 routes gave 38 passed, 0 failed, no console errors.
      Next: the image installs `playwright` into its venv, without its browser download (the
      script launches `CHROME_EXECUTABLE`). Then jotrockenmitlocken's `web.yml` smoke step and
      **In source 2026-12-07, unproved in an image:** `PY_PLAYWRIGHT_VERSION=1.65.3` in `/opt/venv` on amd64 and arm64
      (no riscv64 wheel, exempt). Contract row `playwright` launches Chromium through `CHROME_EXECUTABLE` and Firefox.
      Left: the next chain's `OK playwright`, then the two web lanes' capture steps.
- [ ] **CON147 — the web engine's fallback fonts in `:latest`, so a web build downloads none** [S, ★].
      Found 2026-10-21 with jotrockenmitlocken's emoji fix. `fetch-fallback-fonts.py` puts the 18
      files of `fallback-fonts.lock` (Noto Color Emoji and Noto Sans Symbols 2, 2.3 MiB) into each
      web build, from fonts.gstatic.com through a cache that dies with the container, so every CI
      build downloads them. Next: the SDK stage fetches them into a read-only directory beside
      Flutter, and the fetcher reads it before its writable cache (today `cache_lock` opens
      `<cache>/.lock`, which a read-only layer refuses). Done when a build with fonts.gstatic.com
      unreachable places all 18, and a Flutter bump re-pins the lock in the same change.
      Status 2026-10-21: implemented (store in `linux/Dockerfile.sdk`, read-first in the fetcher, 21 test
      assertions under WSL); open until a family image build shows the 18 placed without a download.

- [ ] **CON162 — step labels in the published images** [S, ★★]. In source since 2026-10-26: a
      `LABEL kataglyphis.step=<name>` before each of the 104 RUNs in `linux/Dockerfile.*`, graded by
      `verify_dockerfile_step_labels.py`, and `layer-audit.py` prints each layer's step. Done when
      `nerdctl history` of the next `:latest` names every step and `layer-audit.py` names the Android SDK
      layer `step=android-sdk`, with already-built layers still `CACHED` across each stage handoff.
      The 2026-10-27 amd64 child's history carries 17 `kataglyphis.step` labels (package and torch);
      left: `layer-audit.py` on `:latest` and the `CACHED` check.
- [ ] **CON163 — every Linux compile reaches sccache; prove it on a chain** [S, ★★★]. In source since 2026-10-26
      ([`build-cache-tiers.md`](docs/build-cache-tiers.md#a-subproject-that-forces-its-own-launcher)): the Vulkan
      SDK RUN mounts both caches and pins its launcher, and ONNX Runtime, LiteRT and the riscv64 torch wheel pin
      `CCACHE_BINARY` against pthreadpool's FORCE, gated by `cmake_assert_compiler_cache_pin`. Done when a second
      chain's `sdk-arm64`/`sdk-riscv64` dependency step and ONNX Runtime's `onnxruntime 2/9` step log
      `sccache-stats|` hits above 90 % of their compiles, and the Vulkan step drops below 10 min. Measured
      2026-11-06 (default arm64 media, `media-arm64.log` of run 20261106-161650): `onnxruntime 2/9` logged
      `sccache-stats| 2922 requests, 2885 hits` (98.7 %), the largest step 6230 of 6230; DeepStream's step on the
      nvidia arm64 media of 2026-11-06 logged 109 of 156. On the cold three-arch media of 2026-11-07
      `onnxruntime 2/9` logged 3040 of 3073 (amd64), 2885 of 2922 (arm64) and 2276 of 2312 (riscv64) hits, each with
      about 35 `errors` (configure-time probes). The sdk stage was not rebuilt in either round, so its dependency
      step and the Vulkan step stay unmeasured.

- [ ] **CON169 — prove one pipeline per arch on a chain, then decide its default** [M, ★★★]. In source since
      2026-11-03, opt-in ([`linux-cross-builds.md` § One pipeline per arch](docs/linux-cross-builds.md#one-pipeline-per-arch)):
      `CROSS_ARCH_PIPELINE=1` runs each arch through its stages, with a per-lane disk guard scoped to finished arches.
      Proved by `test-arch-pipeline.sh` (rendezvous, stub stage runner, the real driver's dry run). Done when a chain
      logs an arch's `stage=android start` while another arch's `stage=media` runs, no image removal lands under a
      running build, and the lanes' overlapping disk use fits; then make it the default or record why not.
      **Proved 2026-11-07** (default chain, `--from-stage media --to-stage android`, three arches, cold media after
      the versions.env merge, run 20261107-124836): amd64's `stage=android start` at 15:12:45 while arm64's media ran
      to 15:13:43 and riscv64's to 15:14:50; no image removal during the run (471G free at the join); media 84 min
      and android 20-40 min per arch, chain 2 h 06 min; the cache-size cap then LRU-pruned two nvidia export slugs
      (106G), as designed. The same run measured CON163 (ORT 98-99 % hits), CON165 (ORT `-j3` per arch, IREE's
      host LLVM 24 min, peak 34 compilers, 26 GB free, no OOM) and CON168 (arm64 compiled the IREE host, riscv64
      reused it), which closed the latter two. Left, the owner's decision on the default: the overlap here was two
      minutes because the three cold media stages finished together; the 2 h gain of 2026-10-27 needs unequal
      stages, and the per-lane disk guard has not run under pressure yet. **Owner decision 2026-11-07: stays
      opt-in** until a pipeline run has reclaimed under real disk pressure; then decide again.
      **Owner decision 2026-11-17:** it becomes the default after one more full chain shows the disk guards hold; until then it stays opt-in.

- [ ] **CON171 — a stopped chain leaves BuildKit records in use** [S, ★]. In source (CHANGELOG 2026-11-03,
      `_disk_guard_release_stale_records`), tested with stubs only. Done when the next chain resumed after a stop
      logs `left by a stopped chain: restarting buildkitd` and reclaims without a hand restart.

- [ ] **CON172 — the sdk stage points the target multiarch `libstdc++.so` at the host's; prove the fix on an sdk rebuild** [S, ★★].
      Found 2026-10-29 on the first arm64 nvidia media build: `vulkan.sh`'s `_vulkan_setup_gcc_runtime` linked
      `libstdc++.so` and `libgcc_s.so` from every `LIBRARY_PATH` dir (the HOST's `/opt/gcc-16.2.0/lib64`) into
      `/usr/lib/<target triplet>`, so the cross media images carry an x86-64 `libstdc++.so` there; lld rejects it
      on any link line with an explicit `-lstdc++` (OpenCV's CUDA line), bfd only skips it. In source since
      2026-10-30: `_vulkan_lib_fits_dir` reads each candidate's ELF machine and refuses one that is not the dir's
      arch (`test-vulkan-gcc-runtime-links.sh`); ffmpeg, GStreamer and OpenCV keep their repins until the published
      sdk is rebuilt. Done when `file -L /usr/lib/aarch64-linux-gnu/libstdc++.so` in a fresh `cross-sdk-arm64`
      says AArch64 and the three repins can go.

- [ ] **CON174 — measure GPU image disk needs for consumer workflows** [M, ★★]. On
      2026-10-30 the locally cached amd64 NVIDIA and ROCm images reported 53.24 GB and
      74.75 GB respectively in `nerdctl images`. OxidANT's GPU build also needs compiler
      targets and package output, so image size alone cannot establish whether a hosted runner
      has enough space. Measure pull, unpack, build and artifact peaks for both variants on
      their intended runners, including cleanup and cache behavior. Establish a supported
      runner/storage configuration; retain measured image digests and do not claim a hosted lane
      works until it has completed. The early space check exists: `prepare-linux-ci-host`'s `min-free-gb`.
      Probe 2026-12-09 (OrchestrANT run 48414256444, branch `probe/disk-peak-orchestrant`,
      commit 6690ac016): no disk peak measured. The x64 job failed at `Python static analysis`,
      before tests and packaging: uv found no `cp315` wheel for `torch==2.14.1`. That branch
      predates develop's pin fix (b7c6b4a36, on develop via OrchestrANT PR #52 on 2026-12-10),
      which moved torch and torchvision to the hub's `PYTORCH_VERSION` and `TORCHVISION_VERSION`.
      The runner's disk cleanup went from 58 GB used to 24 GB, of 145 GB.
      Open: develop pins `torchvision` 0.29.2, which has no Linux `cp315` wheel on PyPI, the
      pytorch CPU, cu130, cu132, cu134 or rocm7.14 indexes. The probe cannot pass until one exists.
      On 2026-10-30 the pinned NVIDIA arm64 child
      `sha256:6cc1a6744b88cb0e4e031c79e1a0e8bcf9d7e0277f8fac63686b5a59368f5d11`
      reported 36.12 GB image size and 17.22 GB compressed blobs in nerdctl. This is not a
      measurement of build or runner peak disk use.
      **2026-11-02:** the GPU lanes of all four consumers completed on hosted runners in their release
      dry runs (AccelerANTgine 41443288812, OmniAccelerANT 41482481579, OrchestrANT 41491524238,
      OxidANT 41502007839). AccelerANTgine's Linux x64 job in the first failed during the image pull,
      apparently out of disk (the log message was cut off), and passed on rerun. OmniAccelerANT's AMD
      job hit the 180-minute timeout once (41417020203); it did not recur and its cause is unknown.
      The `:latest-rocm` pull took about 9 minutes (41517659698). Peak disk use is still not measured.

- [ ] **CON176 — verify the Vulkan development surface in GPU consumer images** [S, ★★].
      The cached `:latest-nvidia` and `:latest-rocm` of 2026-10-30 seemed to lack `vulkan.h` and `pkg-config vulkan`.
      Measured 2026-12-07 as uid 1001 in a login shell: local `:latest-nvidia` (`70bc45db`) and `:latest-rocm`
      (`05518138`) resolve `vulkan` 1.4.363 from `/opt/vulkan/active/lib/VulkanLoader/lib/pkgconfig`, and the rocm
      image links a `vulkan.h` program with those flags. **In source 2026-12-07:** contract row `vulkan-dev` (all
      images, all arches) asserts the SDK's `vulkan.pc` wins over Ubuntu's, at `VULKAN_VERSION`, and that the program
      links. The arm64 nvidia child `6cc1a674…` resolved `vulkan` 1.4.341 (2026-10-30), a version our SDK is not, so
      the row may go red there first. Left: the next chain's `OK vulkan-dev` on `:latest`, `-nvidia` (amd64, arm64) and
      `-rocm`, then OmniAccelerANT's CUDA build without its `libvulkan-dev` install.

- [ ] **CON177 — verify ShellCheck in the ROCm consumer image** [S, ★★]. The cached amd64
      `:latest-rocm` (`a5d68fbe…`) had no `shellcheck` on 2026-10-30. `Dockerfile.torch`'s `lint-tools` step is
      unconditional, and the `lint-tools` contract row runs on every variant image. Local `:latest-rocm` (`05518138`)
      has `/usr/local/bin/shellcheck` 0.11.0 (2026-12-07), older than the `SHELLCHECK_VERSION` pin, which that row
      would fail. Left: the next published ROCm image's `OK lint-tools`, then the consumer's shell lint with no
      ad hoc install.

- [ ] **CON179 — check optional libcamera GStreamer plugin in consumer images** [S, ★★].
      The amd64 `:latest` (`3c558d88…`) and `:latest-nvidia` (`0e9dec34…`) gave an OrchestrANT bundle no
      `libcamera` plugin; the cross-built NVIDIA arm64 child (`6cc1a674…`) did, from `/opt/libcamera/lib/gstreamer-1.0`.
      **Cause, read from source 2026-12-07:** meson on Debian installs a native build under `lib/<triplet>` and a
      cross build under `lib`, and `GST_PLUGIN_PATH`, `000-libcamera.conf` and `gstreamer-bundle.sh` read only `lib`.
      **In source:** `build-libcamera.sh` passes `--libdir=lib`, and `smoke-media.sh` fails an image without
      `/opt/libcamera/lib/gstreamer-1.0/libgstlibcamera.so` (`test-libcamera-libdir.sh`, three recipes).
      Left: the next amd64 chain's smoke verdict, then an OrchestrANT bundle on the new `:latest`, `:latest-nvidia`
      and `:latest-rocm` digests that copies the plugin. A copied plugin does not prove a camera works.

- [ ] **CON180 — record DirectML redistributable provenance and license in Windows images** [M, ★★★].
      **In source 2026-11-04, unproved in an image.** The ORT stage checks the nuget against `DIRECTML_NUPKG_SHA256`, compares `DirectML.dll`
      with the package's bytes, and stages `LICENSE.txt`, `LICENSE-CODE.txt` and `ThirdPartyNotices.txt` under `licenses\directml`, with
      `provenance\directml.json`. Left: a chain, then Windows candidate packaging against it.
      AccelerANTgine's existing native inventory says the image does not carry the Microsoft
      DirectML license text. This is a repository statement, not a fresh inspection of a
      cached or current GPU image: the NVIDIA digest `b472f91b…` was later pulled locally on
      2026-10-30, but its DirectML redistributable source and original license text have not
      yet been established. Its chain `DirectML.dll` reports version 1.15.4 and matches the
      DirectML file in the image's ORT 1.31.0 wheel and a finished AccelerANTgine NVIDIA ZIP.
      Inspect the published `:winamd64`, `:winamd64-nvidia` and `:winamd64-rocm` digests;
      record the source NuGet package/version, redistribution terms and original license text,
      and prove that the installed `DirectML.dll` matches that source. Provide a stable
      image path and consumer verification contract for both bytes and license, then rerun
      Windows candidate packaging against the next images. Do not infer GPU hardware support
      from a DLL or infer today's mutable tag contents from older observations.

- [ ] **CON181 — document and harmonize Windows GPU ORT provider paths** [S, ★★].
      **In source 2026-11-04, unproved in an image.** The ORT stage moves every provider DLL to `bin` beside the core, the smoke fails one left
      in `lib`, `docs/consumer-image-contract.md` states the layout, and `docs/windows-build-invariants.md` makes it a rule (2026-12-09). `:winamd64-nvidia` `ae107fbf…` (2026-11-25) is
      built from that source. Left, both waiting for the next image rebuild: a consumer session on it (Windows GPU host), and proof that `Assert-OrtWheelProviders` passes on it.
      The published `:winamd64-nvidia` image digest `b472f91ba9553937a1c62f476ef6d01a878db4d44c754091ece08fb21ba11777`
      was inspected locally on 2026-10-30: `onnxruntime.dll` and its shared provider bridge
      are in `ONNX_ROOT\bin`, while `onnxruntime_providers_cuda.dll` is in `ONNX_ROOT\lib`.
      The installed ORT 1.31.0 wheel contains the CUDA provider and shared bridge, and Python reports CUDA,
      DirectML and CPU as available. This is a split-layout mismatch, not a missing CUDA SDK
      or proof of GPU inference. Document a stable consumer contract and either stage the
      provider consistently beside the core or test the split location across NVIDIA images
      and consumers before the next image publication. Verify source and wheel bytes match.

- [ ] **CON182 — publish CUDA/cuDNN runtime license and origin metadata for Windows consumers** [M, ★★★].
      **In source 2026-11-04, unproved in an image.** `Copy-CudaRuntime.ps1` ships only names on Attachment A of the CUDA EULA or in cuDNN's
      terms, fails on a new name, and writes `C:\runtime\cuda-runtime\provenance.json` beside the original licenses. `nvfatbin_130_0.dll` is
      on no list (the web EULA is v13.5; re-read the image's 13.4 LICENSE), so it left the image; the arch gate's import walk fails if anything
      imports it. Left: an nvidia chain, and the runtime set real GPU inference needs, which only a GPU run can show.
      The cached `:winamd64-nvidia` image digest `b472f91ba9553937a1c62f476ef6d01a878db4d44c754091ece08fb21ba11777`
      was inspected on 2026-10-30. Its chain OpenCV Python import closure includes 13
      CUDA and cuDNN DLLs from `C:\runtime\cuda-runtime\bin`; that runtime directory contains
      no license text or origin manifest. Their bytes matched the CUDA 13.4 toolkit and
      cuDNN 9.27.0.42 installs in the same image; their original `LICENSE` files reside under
      the respective SDK install roots. All 31 flattened DLLs match one SDK source each;
      [the digest-specific evidence](docs/windows-nvidia-runtime-evidence-2026-10-30.md)
      records each file's SHA-256, SDK origin and both license hashes. Clarify the
      redistribution status of `nvfatbin_130_0.dll` and define the runtime set needed by
      real GPU inference before shipping the image's flattened directory as-is. Provide a
      stable runtime-side license/provenance handoff with exact version and file hashes, and
      verify those texts and DLLs during the next NVIDIA image build. Check the current
      mutable tag and supported architectures separately; this observation is for the
      cached digest, not later images.

- [ ] **CON183 — restore Windows GPU image VP8 GStreamer capability** [M, ★★★].
      **In source 2026-11-04.** Cause: wrap provisioning deletes each git wrap it extracts, and gst-plugins-good finds vpx only through
      `vpx.wrap`'s `[provide]`, so `auto` skipped the plugin. A hash-pinned wrap-file (`LIBVPX_MESON_*` in `tool-pins.env`) replaces it,
      `002-libvpx-clangcl-simd-flags.patch` keeps the per-file SIMD flags under clang-cl, and `vpx` is the contract's fourteenth plugin on both
      lanes. Proved in a throwaway `:winamd64` with simplified meson flags: `gstvpx.dll` builds, and `vp8enc` and `vp9enc` round trips exit 0.
      On arm64 only the four `-march` forms were compiled, with a no-flag control failing. Left: a chain's smoke on both lanes, a full arm64
      libvpx build, and AccelerANTgine's capability check on that image.
      **2026-11-12:** a published `:winamd64` carries `gstvpx.dll`; OmniAccelerANT's Windows x64 package picked it up (run 43214335515; the image's digest was not read). VP8 through `webrtcsink` does not decode there: CON241.
      On 2026-10-30 the cached `:winamd64-nvidia` digest
      `b472f91ba9553937a1c62f476ef6d01a878db4d44c754091ece08fb21ba11777` had
      no `gstvpx.dll`, and its own `gst-inspect-1.0 vp8enc` reported no such element.
      The cached `:winamd64-rocm` digest `774af209a9282b8e8439653eb55756228a6ebdd219076ddc54a1e012e550c99c` also lacks
      `gstvpx.dll` and reports no `vp8enc`.
      The cached CPU image `:winamd64` digest
      `bec12ad0afe6a5f0a90ae7c58ac06e605ee64b2a06c555842019bb1f00062927` also reports no `vp8enc`.
      The cached `:winarm64` CPU digest
      `d265a950d502f49462ad378e4fd062ba416c6f2f304567a00b16a8fd4c5e6b54` also lacks `gstvpx.dll` (file inspection only).
      Its WebRTC, Rust WebRTC and OpenH264 plugin DLLs were present. Restore or provide
      the VP8 encoder plugin and its runtime dependencies, verify `vp8enc` and VP9 if
      promised, and record the plugin's original license and provenance in the image.
      Check the current NVIDIA and AMD Windows image digests and CPU images independently;
      the cached digest does not establish the contents of today's mutable tags. A local
      AccelerANTgine package using this image cannot pass its required VP8 capability check.

- [ ] **CON184 - provide provenance and license texts for Windows GStreamer runtime dependencies** [M].
      **In source 2026-11-04, unproved in an image.** `WindowsNativeProvenance.Common.psm1` writes
      `C:\runtime\share\native-provenance\gstreamer.json` from meson's records before cleanup, and the merge and smoke gates fail on a
      mismatch or an unlisted DLL in the plugins' import closure. A real `meson setup` of 1.29.2 mapped 275 DLLs to 34 sources, each with a
      notice file (`sqlite3` has only the wrap's `LICENSE.build`). Left: a chain, then AccelerANTgine's notice gate reading this manifest.
      It does not cover what a Rust plugin links statically. On arm64 the MSVC runtime's notice is Visual Studio's `Redist.txt`, a pointer to `https://aka.ms/vs/18/redistribution.lic`, not the terms themselves.
      Cached `:winamd64-nvidia` digest `b472f91ba9553937a1c62f476ef6d01a878db4d44c754091ece08fb21ba11777`
      ships GStreamer plugins whose PE closure includes `jpeg-8.3.2.dll`, `libcrypto-4-x64.dll`,
      `libssl-4-x64.dll`, `openh264-7.dll`, `png16-16.dll`, `srtp2-1.dll`, and `z-1.dll`;
      the runtime share tree has no corresponding license texts or source provenance.
      Cached `:winamd64-rocm` digest `774af209a9282b8e8439653eb55756228a6ebdd219076ddc54a1e012e550c99c` also has
      all seven DLLs and no corresponding texts under `C:\runtime\share`. Image pkg-config
      identifies libjpeg 3.1.4.1, libpng 1.6.58, libsrtp 2.8.0, OpenH264 2.6.0, and zlib 1.3.2;
      the OpenSSL DLL file metadata reports 4.1.0. A fresh inspection of that NVIDIA digest found that
      both runtime OpenSSL DLLs match the Scoop OpenSSL 4.1.0 `current\bin` copies byte for byte:
      `libcrypto-4-x64.dll` SHA-256 `40b607fc33bab7d3e8b0cec53d20bbb2d9a6928c807b7b2ab0778982eb914cfa`,
      `libssl-4-x64.dll` SHA-256 `1c817fa1968bb3d38f5b2c936c9972464ee7b761b97fe3f3a9069990e137c54d`.
      That Scoop install has `license.txt` (SHA-256 `ed72ce2b51ee58f117e5a021e2e04af158857f40269fbc03491f0b2a99dbcc96`).
      The runtime `z-1.dll` does not match Scoop's `zlib.dll`; pkg-config versions alone do not
      establish the source or license of the remaining five runtime DLLs. Preserve each actual binary's source, version, license
      texts and a verifiable association with the installed DLL (including transitive/static notices),
      and expose these to consumers. Check CPU and AMD/ARM images independently. Until then the
      AccelerANTgine install-time third-party notice gate correctly rejects this closure.
      Implement an image-owned native-DLL provenance manifest before GStreamer's source cleanup:
      record each selected installed DLL's SHA-256, exact source identity and hash, and the original
      license/notice paths and hashes. Verify the manifest after image-stage merges and again when
      staging the consumer's PE import closure; reject unknown DLLs, mismatched bytes, missing texts,
      duplicate entries and unsafe paths. ORT's wheel-specific license handoff remains separate and
      is not evidence for these native media dependencies.
      A prospective AccelerANTgine install from the NVIDIA image reached this notice gate and
      rejected all seven DLLs, so it produced no installer; see
      `_implementation/accelerant-win-prospective3-20261031-build.log`.

- [ ] **CON185 - provide Windows GStreamer tensor inference elements** [M].
      **Mostly a consumer fix (checked 2026-11-04).** `tensor_transform` and `tensor_decoder` are NNStreamer's, and no `onnxruntime` element
      registers in `:winamd64`. The image has `onnxinference`, `tfliteinference` and `tensordecodebin`. But `onnxinference` failed every Windows session,
      reading the model path as UTF-16, behind a smoke that only checked registration; `003-onnxinference-wide-model-path.patch` fixes that and both gates now
      run real frames through a tiny model. AccelerANTgine's branch `con185-gst-inference` moves to `onnxinference`, unbuilt. Left: a chain, a `<model>.modelinfo`
      for each of its models, and its own test on a real model. Output values are not checked.
      ARM64 device run42521429496 at d63c982d still crashed: gstonnx requested API31,
      but loaded ORT1.17.1/API17. The export now stages the chain DLLs beside its
      executables; native ZIP hashes and portable PE/mutation checks cover transport.
      The later cb2b8db6 device run42525202720 passes onnxinference;21/22 steps pass,
      with only the older published IREE twin failing. The digest acceptance workflow
      graded the new image before tag promotion: run 42579941215 at `7c575e34` passed 22/22,
      including real ONNX frames and the cp315t IREE twin. The approved `:winarm64`
      publication now uses digest `9ee61e2f...ac137`; the complete identity and acceptance
      receipt are recorded in [windows-cross-builds.md](docs/windows-cross-builds.md).
      Native public replay 43154553839 on 2026-11-12 again passes 22/22 and real ONNX
      frames, with the same digest/config. Its workflow source is `d66d3909`, while
      the image stays `7c575e34`. DirectML reports NoAdapter, so its conditional
      check supplies no GPU proof. Newer private/final-source ARM acceptance,
      consumer model outputs and actual GPU execution remain separate open work.
      Cached `:winamd64-nvidia` image digest
      `b472f91ba9553937a1c62f476ef6d01a878db4d44c754091ece08fb21ba11777` reports no
      `tensor_transform`, `onnxruntime`, or `tensor_decoder` via `gst-inspect-1.0`.
      Cached `:winamd64-rocm` digest `774af209a9282b8e8439653eb55756228a6ebdd219076ddc54a1e012e550c99c` likewise
      reports all three elements missing.
      AccelerANTgine's `Src/gstreamer_pipeline.cpp` constructs its inference pipeline using
      these elements. Add the compatible plugins and runtime dependencies, their source and
      license provenance, and image checks for the elements; verify other Windows image variants
      independently. Until then that pipeline is unavailable in this image.

- [ ] **CON187 — make the Linux GPU image's sccache log writable and honor disabled caching** [S, ★★].
      Source done. `sccache-launcher.sh` runs the compiler alone under `SCCACHE_DISABLE=1` and falls back to
      `${TMPDIR:-/tmp}/sccache-<uid>.log`; `Dockerfile.torch` removes `/tmp/sccache.log` before `USER kataglyphis`;
      the drain and both local-proof capture tools read the per-user log. Since 2026-12-09 the shared resolver starts
      no server under `SCCACHE_DISABLE=1` (`compiler_cache_sccache_ready`, `setup_sccache`). The launcher, resolver,
      drain and capture suites pass as root and uid 1001 in the family image
      ([`build-cache-tiers.md`](docs/build-cache-tiers.md#disabled-caching-and-the-error-log)).
      **Left for the next chain (a chain build and the GPU digests; not run here):** run `:latest-rocm` and the other
      GPU digests and arches as uid 1001. Check that none ships `/tmp/sccache.log`, that an enabled build reaches the
      cache, and that a `USE_SCCACHE=0` build starts no server. Owner decision 2026-12-09: the GPU build sets `USE_SCCACHE=0`; `SCCACHE_DISABLE=1` stays the resolver guard only.

- [ ] **CON188 — derive versioned host-library dependencies for Python DEBs** [L, ★★★].
      **2026-12-08, image:** the media and package stages did not ship `python_app_deb_dynsym.py`, so the scanner
      failed on import there since 2026-12-07. Shipped now; `test-image-script-imports.sh` checks every sibling
      import of a copied or mounted script. The loader-scope model (branch `wip/con188-interpreter`, commit
      `d10659271`) is not on develop: its refusal of a bundled module that a non-interpreter program loads also
      refuses GStreamer's tools and the Flet client. Owner decision 2026-12-08: the rule stays off develop until GStreamer and the Flet client are modelled.
      **Version nodes are done** (2026-11-03, [`python-app-bundles.md`](docs/python-app-bundles.md#versioned-host-dependencies)):
      `GLIBCXX_3.4.32` gives `libstdc++6 (>= 13.1)` from the installed symbols file. **Per-symbol minimums are in
      source** (2026-12-07, `python_app_deb_dynsym.py`): unversioned references are tied to the first host library
      that exports them, and each symbol's own symbols-file line raises the bound; compiled fixtures and the host's
      real GLib prove it. **Strict since 2026-12-07:** an unversioned host symbol with no symbols-file line fails the
      scan, also when the package has no symbols file or no entry for the soname; `regex` and `c++`
      patterns count as the line. **Left:** a fresh AMD and CPU package build that passes the strict scan
      (since CON175 GLib travels, so its bound no longer applies), and the loader's global scope (a
      bundled exporter earlier in it is not modelled). On 2026-10-30 the retained OrchestrANT AMD candidate's
      bundled `libgstreamer-1.0.so.0` used the host's `libgobject-2.0.so.0` and `libglib-2.0.so.0`, whose exports are
      unversioned; Debian's symbol metadata derived `libglib2.0-0t64 (>= 2.81.1)` and the scanner still declares it
      unversioned. This needs the ELF's undefined symbols, the loader-visible export check and the scope findings
      below. On 2026-10-30 `debian:13` (`sha256:913f6706…`) showed why a bound matters: dpkg configured an
      unversioned DEB whose fixture needs `GLIBCXX_3.4.34`, and loading it failed; `libstdc++6 (>= 15)` made dpkg refuse.
      Do not simply merge `dpkg-shlibdeps` output: a real CPU preload fixture loaded its
      bundled libz through both launcher paths, yet the tool reported host `zlib1g`, and
      a copied AMD MIGraphX provider caused it to report bundled C++ runtimes as host
      dependencies. It also exits successfully after warning about an unresolved host
      symbol, while intentionally waived GPU symbols produce similar warnings.
      Debian's `Dpkg::Shlibs::Objdump` also injects version-node pseudo-symbols and
      does not match an unversioned reference to a default-versioned export. A real
      MIGraphX provider imports unversioned `Provider_GetHost`, supplied by the separately
      loaded bundled `libonnxruntime_providers_shared.so` as `@@VERS_1.0`. The workspace
      `default-export-proof.sh` reproduces successful loader binding and a false unresolved
      result from that API; version needs and the actual global loading scope matter.
      Isolated 2026-10-30 prototypes covered `readelf`'s required imports and exports on all
      250 AMD candidate ELFs and 328 Linux ARM NVIDIA candidate ELFs. For the AMD bundle,
      matching the exact host's symbols/shlibs metadata produced GLib `>= 2.81.1`, ICE
      `>= 1:1.0.0` and SM `>= 2:1.2.6`; a missing GLib symbol, missing symbol metadata and
      a waived HIP provider removed from the candidate cache were rejected. A CPU fixture
      loaded bundled zlib, GCC and C++ runtimes through both glibc paths. Separate loader
      fixtures reject missing, reversed and wrong-SONAME preloads and show standalone
      executables do not inherit Python's
      preloads. These are experiments in `_implementation/deb-depends-audit-20261030`, not
      a production scanner or proof of GPU execution. A separate ABI-aware owner lookup in
      `_implementation/deb-owner-prototype` rejects ambiguous or hwcaps cache entries.
      Later prototypes reject an unloaded-libpython symbol and an ORT provider lookalike,
      compare version nodes with the named provider, and preserve Debian's private-symbol and
      unversioned metadata templates. A test-only AMD DEB using the derived bounds installs
      and runs CPU inference on the image baseline in both glibc modes. That does not prove
      compatibility on older hosts or establish all process-global and plugin scopes.
      The x64 NVIDIA prototype checks 326 ELFs using the image's CUDA stub solely as
      evidence for the waived `libcuda.so.1` symbol, without shipping or running that stub;
      hiding it rejects the unresolved symbol. An emulated ARM NVIDIA scan also checked 328
      ELFs with no unresolved symbols using that image's same-SONAME stub as evidence only;
      native-device execution remains unproved. An inherited-RPATH fixture
      shows that a standalone launcher's legacy RPATH can resolve a dlopened plugin's
      dependency. The production scanner now rejects dynamic-entry, string and version-needs
      sections that disagree with loader-mapped bytes; this does not solve symbol binding.
      A standalone GPU executable fixture loaded host zlib without the Python launcher's
      library path; production discovery now retains `zlib1g` unless detected executables
      have generated wrappers. SONAME-bearing shared objects in `runtime/lib` are treated
      as libraries, so intentionally executing one directly is outside that guard's proof.
      A wrapped standalone executable can also load a site-package DSO without Python
      preloads; a fixture observes host zlib in that process, but the current production
      scanner can omit it. Legacy inherited RPATH can also precede the wrapper's library
      path. GPU x64 bundles contain `libtcl9tk9.0.so` and `libtcl9.0.so` with legacy
      `/tools/deps/lib` RPATH. A stricter experimental guard rejects those and the real CPU
      bundle's wrapped GStreamer executable, so it was not integrated. In disposable tests,
      removing those TCL RPATHs passed GPU scans, and CPU runtime-path wrappers passed CPU
      inference on both glibc modes; fresh package builds and complete loader ancestry still
      need proof. Experimental scanner and fixtures are in
      `_implementation/deb-depends-audit-20261030`.
      Further 2026-10-31 loader fixtures in `_implementation/loader-scope-con188` show the
      scanner omitted host zlib when an earlier host RPATH or RUNPATH won over a later
      bundled path. Production discovery now rejects that direct-path ambiguity and distinguishes
      legacy RPATH from RUNPATH when assessing launcher library paths. The scanner can still omit
      host zlib when a program first loads it before a plugin with a purely
      bundled RUNPATH. The latter proves a possible dynamic-load scope, not that a retained
      bundle exercises it. A third fixture shows a local library with the wrong ELF machine
      is skipped by the loader; the scanner now checks the class, byte order and machine of
      bundled dependency candidates against the importer and records the host package in
      that case. This is not a complete architecture-specific loader compatibility check.
      A real loader fixture also rejects matching-architecture ET_EXEC and ET_DYN PIE files
      masquerading as shared libraries; production discovery now rejects those candidates
      rather than incorrectly considering them bundled. Other load failures remain unproved.
      An independent
      global-interposition fixture shows both unversioned and versioned plugin references
      binding to a previously global different-SONAME host library while the named bundled
      dependency is mapped; even its unversioned export can satisfy the versioned reference.
      These are synthetic process scopes, not demonstrated real-bundle behavior. The exact-symbol
      prototype also rejected 58 unresolved DNNL and
      OpenMP symbols in the retained CPU ORT provider; the simpler CPU fixture is not full
      CPU-provider proof. In `_implementation/deb-metadata-review`, zeroing a GNU-hash bloom
      filter leaves the prototype claiming an export that the real loader cannot find, and
      malformed Debian symbols metadata can emit a parse warning while the prototype reports
      success. Integration must validate loader-visible hash lookup and reject metadata parse
      warnings as well as failures.
      Blanket preloading by SONAME is not a safe substitute for that scope analysis: the
      retained NVIDIA bundle has different OpenCV and Pillow `libXau-154567c4.so.6.0.0`
      copies, both referenced by bundled libxcb libraries. Importing cv2 before PIL.ImageGrab
      maps the OpenCV copy; reversing the order maps the Pillow copy instead. Reproduce with
      `_implementation/loader-scope-con188/import-order.sh`; equivalence of the two copies
      and GPU hardware execution were not established.
      An all-DT_NEEDED host-package superset also needs a proven process context. In
      `_implementation/loader-scope-con188/slashed-needed.sh`, a previously global host
      plugin with a different SONAME interposes a symbol even when an explicit bundled
      `$ORIGIN` dependency is mapped; an unowned RPATH shadow is another possible provider.
      The retained CPU bundle has 108 distinct needs, of which 60 are absent from the build
      image cache and 11 have ambiguous or unpackaged candidates; rejecting all such cases
      would reject the bundle. The NVIDIA bundle includes libv4l2 but mapping every image
      candidate adds `libv4l-0t64`, while Debian 11/12 use `libv4l-0`. Debian 12 also runs
      a bundled-zlib fixture but rejects it when the image's newer installed zlib version
      is imposed as a host minimum. This does not prove a symbol-derived minimum fails.
      Reproduce with `all-host-inventory.py` in the loader-scope directory and
      `conservative-build.sh` / `conservative-debian12.sh` in `deb-metadata-review`.
      A separate valid packed-relative-relocation fixture requires `GLIBC_ABI_DT_RELR`; the
      former numeric-only scanner reported `libc6 (>= 2.17)` although Debian metadata derives
      `libc6 (>= 2.36)`. Reproduce with `_implementation/deb-metadata-review/glibc-relr.sh`.
      The scanner now applies the 2.36 bound to that marker and DT_RELR, and rejects unknown
      `GLIBC_ABI_` markers when glibc is not bundled; this targeted correction does not
      establish bounds for the other host packages or resolve bundled loader scope.
      A gzip fixture in `_implementation/deb-relr-fix-20261031` confirmed the boundary:
      offline Debian 11 index `sha256:6f519a81440354a85eb592c5f32109ab80605f6b892455983a6f618bf87fabe9`
      configured the old `>= 2.17` package with libc6 2.31 but its binary could not load;
      `>= 2.36` refused configuration. Debian 12 index
      `sha256:d74df7598108a173a621eda4d58a2adbf850b2d9a9d81bc2cca1a6c21174a880`
      installed and ran the corrected fixture. The independent metadata audit also found
      that a symbols lookup can return an entry tagged for the wrong target architecture;
      validate that tag rather than assuming installed metadata was prefiltered.
      A later strict metadata prototype in `_implementation/deb-metadata-review` completed
      retained AMD x64 (251 ELFs), NVIDIA x64 (250 ELFs), and emulated NVIDIA ARM (328 ELFs)
      scans with no unresolved symbols; the CUDA stub was waiver evidence only. The CPU scan
      still fails closed on 58 unclassified oneDNN-provider symbols. It rejects some valid
      pattern/include and duplicate metadata; its experimental classifier skips libc metadata
      and does not use the separate strict package-control query helper. These results do not
      establish actual loader scope or GPU execution.
      Derive and verify minimum versions against the exact host-resolved library's Debian
      symbols or shlibs metadata, fail closed on unmapped required host symbols, and
      distinguish proven GPU waivers from other unresolved symbols. Verify real and
      mutated CPU/GPU bundles, private RPATHs, Python preloads, both glibc launcher paths,
      native architectures, and a clean host with an older incompatible package; retain
      no false dependency for bundled or waived libraries. The versioned fixture above
      must refuse configuration on that older image while a compatible host can load it.
      Integration still needs a validated dynamic-symbol count and section/segment mappings,
      architecture-aware loader search and actual process scopes, recursive ordered preload
      closure, bundled-glibc resolution, Debian metadata alternatives and copied-script
      wiring. The current scanner rejects unowned or multiply owned host libraries and bounds version nodes;
      unversioned symbols and per-symbol minimums have no bound yet.

- [ ] **CON190 — provide auditwheel for the Linux CPU image's Python wheels** [S, ★★].
      On 2026-10-30 the cached x64 CPU `:latest` registry digest
      `sha256:3c558d8828553ea2e3feedb97c99e15bb89a0820c6a056813876da4cd968d92c`
      had no `auditwheel` on PATH and `python3.15` could not locate its module as uid
      1001. In an isolated OrchestrANT CPU build using its recorded hub pin and app extra,
      the packaging driver found no `auditwheel` in its binary packaging venv either and
      warned that `orchestrant-0.0.32-cp315-cp315-linux_x86_64.whl` would be shipped
      unrepaired; the app bundle build continued. Add a compatible pinned auditwheel to
      the image, then verify wheel repair and its resulting platform tags and dependencies
      with a real consumer build. This observation does not establish that the app bundle
      **In source 2026-12-07, unproved in an image:** `install_image_python_tools` (`setup-torch-venv.sh`) puts
      `auditwheel` `PY_AUDITWHEEL_VERSION` and `patchelf` `PY_PATCHELF_VERSION` into `/opt/venv` on every arch; contract
      row `auditwheel` checks both versions and runs both CLIs. Left: the next chain's `OK auditwheel`, then an
      OrchestrANT bundle build that repairs its wheel (platform tag and grafted libraries).

- [ ] **CON191 — ship the matching oneDNN runtime and its license in the Linux image** [S, ★★]. Owner decision
      2026-11-03. Chain work. The chain ORT lists `DnnlExecutionProvider` on amd64, but `libonnxruntime_providers_dnnl.so`
      needs `libdnnl.so.3`, and no path in `:latest` holds it (`3c558d88…`, read 2026-10-30). An explicit DNNL session
      falls back to `CPUExecutionProvider`, and on 2026-11-02 `--perf-host` reported the DNNL rows of AccelerANTgine
      and OxidANT as `ProviderUnavailable`. Ship the `libdnnl.so.3` that provider was built against, with its
      redistributable license and a row in `docs/third-party-licenses.md`. Done when a bundle on a clean host runs an
      explicit DNNL session with its operators on that provider, which is also the AI-fleet goal's open DNNL proof on
      amd64. Listing the provider proves nothing; arm64 does not build it.
      Scripts ready 2026-12-01 (`lib/dnnl-runtime.sh`). The amd64 image of 2026-12-22 holds `libdnnl.so.3`, but a C++ program
      could not load the provider and crashed after it. The package stage fixes both
      ([why](docs/ort-run-paths.md#the-openmp-runtime-stays-loaded)), and AccelerANTgine's two DNNL tests pass. Left: the bundle on
      a clean host, and oneDNN linked with `-z nodelete` at the next media build.

- [ ] **CON194 — eliminate build-directory TCL RPATHs from Python runtimes used in GPU images** [M, ★★].
      **In source 2026-12-07** ([python-app-bundles.md](docs/python-app-bundles.md#build-host-run-paths)):
      `python-relocate.py scrub` drops every non-`$ORIGIN` run path entry from a standalone runtime right after
      the copy, and `elf-closure.sh --relocatable` drops dead entries from patchable files and fails on a dead
      DT_RPATH in a protected one. Compiled fixtures prove both.
      **Local 2026-12-09, in the family images, no source change:** the two CON194 suites pass in `:latest`. `scrub`
      on a copy of a real uv-managed python-build-standalone 3.15.2 tree removes the RUNPATH `/tools/deps/lib` from
      `libtcl9.0.so` and `libtcl9tk9.0.so`; no ELF in it names `/tools/deps` afterwards, and `_tkinter` still imports.
      No ELF under `/opt`, `/usr/local`, `/usr/lib` or `/lib` names `/tools/deps` in `:latest` or `:latest-rocm` (the
      one text hit is a copied BACKLOG.md), so the image's CPython does not supply the path; the standalone download
      does. The chain ORT wheels (the DNNL CPU wheel and the CUDA GPU wheel in the NVIDIA stage image) and the ROCm
      MIGraphX plugin carry no DT_RPATH, so the protected-file refusal does not fire on them. Their dead DT_RUNPATH
      entries stay as shipped.
      **Owner decision 2026-12-09:** the proof counts run paths in the libraries only, not plain-text mentions of `/tools/deps` (PBS sysconfigdata, terminfo).
      **Left, for the next image rebuild:** fresh CPU and GPU bundles in both glibc modes on native arches, showing no
      `/tools/deps/lib` run path and a green closure, and proof that no external build-directory RPATH remains. The GPU
      bundle needs the rebuilt GPU image; arm64 needs an arm64 host. The check counts run paths (`readelf -d`); plain-text
      `/tools/deps` mentions in the standalone tree (sysconfigdata, Makefile, terminfo) are not run paths.
      On 2026-10-30, retained OrchestrANT GPU x64 bundles built with cached NVIDIA index
      `sha256:0e9dec3401f012fe6a5e4e47798aacbd7c2447ba5d8f6308635a3238db79f5cc` and ROCm
      index `sha256:a5d68fbe64e579de09473290489b6953b5bce9aeb7644c18b86d6969bf37ace8`
      contained `runtime/lib/libtcl9.0.so` and `libtcl9tk9.0.so` with legacy absolute
      `/tools/deps/lib` RPATH. Their builds downloaded python-build-standalone 3.15.0 and
      3.14.4 respectively; the provenance of those individual libraries is not yet proven.
      Legacy RPATH can take precedence over a bundle's `LD_LIBRARY_PATH` and affect inherited
      dependency lookup. Removing just these two paths in disposable GPU copies allowed their dependency
      scans to pass, but is not a fresh image or application build proof.
- [ ] **CON196 — select the GPU ONNX Runtime reliably in consumer images** [M, ★★★].
      On 2026-10-30 both cached GPU images exported `ORT_LIB_LOCATION` pointing at
      `/usr/local/lib/onnxruntime-cpu/lib`, even though the CUDA or MIGraphX runtime was at
      `/usr/local/lib/onnxruntime-gpu/lib`. That CPU default is intentional. In a local
      AccelerANTgine probe the image's library search path could also resolve OpenCV's ORT
      ahead of the requested GPU core despite the executable's RPATH. Provide and document an
      explicit provider-specific setup for builds and runtime loading without changing the CPU
      default. Before the next GPU image publication, prove on each published child that a
      consumer links and loads the requested chain GPU core and matching provider, with no
      foreign or stale ORT; exercise the CPU setup too and make a missing provider fail clearly.
      An actual GPU inference and operator-placement profile remains a separate hardware check.
      On 2026-10-30 the NVIDIA arm64 child
      `sha256:6cc1a6744b88cb0e4e031c79e1a0e8bcf9d7e0277f8fac63686b5a59368f5d11`
      passed the shared unstripped wheel check for its aarch64 GPU ORT core, shared bridge and
      CUDA provider under user-mode QEMU. The image's Python ORT also ran its bundled sigmoid
      sample using CPU, while advertising CUDA; the image retains the CPU default. These checks
      do not prove requested consumer linking, chain runtime selection or GPU execution.
      **2026-11-02:** the consumers choose it themselves until then: AccelerANTgine's
      `scripts/linux/ci-gpu-candidate.sh` and the `ORT_LIB_LOCATION` in OmniAccelerANT's `linux-gpu-candidates.yml`.

- [ ] **CON197 — provide cargo-expand for Flutter Rust Bridge code generation in Linux images** [S, ★★].
      On 2026-10-31, an isolated OmniAccelerANT/OxidANT code-generation check in the Linux
      amd64 CPU registry image `sha256:3c558d8828553ea2e3feedb97c99e15bb89a0820c6a056813876da4cd968d92c`
      found `cargo expand` missing; `flutter_rust_bridge_codegen generate` attempted to
      install it from the network. The existing code-quality documentation also records this
      first-use install. Pin and install a cargo-expand release compatible with the image's
      Rust toolchain and Flutter Rust Bridge generator (OxidANT's `frb-codegen.sh` pins and verifies
      1.0.127 since 2026-11-01 and can drop that install once the image carries it), record its
      licence and source, and verify a generation run in a fresh image. Check Linux ARM and the NVIDIA and
      AMD image variants separately; this observation does not establish their contents.
      FRB 2.13.0 also invokes full Cargo metadata, including dependencies for other target
      platforms. When that failed, it failed silently and the generated Dart loader stem became
      `UNKNOWN`, breaking normal application startup even though Linux compilation succeeded.
      OxidANT's `scripts/linux/verify-frb-bindings.py` now rejects such a stem.
      **In source 2026-12-07, unproved in an image:** `CARGO_EXPAND_VERSION=1.0.129` (`tool-pins.env`), built natively on
      every arch by `install_rust_codegen_tools` through the gated, cached web-lane path (no upstream binary exists).
      Contract row `rust-codegen` runs `cargo expand` on a crate. Left: the next chain's `OK rust-codegen` on three arches
      (riscv64 compiles under QEMU once, then hits the cache), an FRB generation run in the image, and the variants.
- [ ] **CON198 — assess Linux GStreamer tensor inference dependencies** [M]. On 2026-10-31,
      `gst-inspect-1.0` in the cached x64 images `:latest` (digest
      `3c558d8828553ea2e3feedb97c99e15bb89a0820c6a056813876da4cd968d92c`),
      `:latest-nvidia` (`0e9dec3401f012fe6a5e4e47798aacbd7c2447ba5d8f6308635a3238db79f5cc`), and
      `:latest-rocm` (`a5d68fbe64e579de09473290489b6953b5bce9aeb7644c18b86d6969bf37ace8`)
      reported no `tensor_transform`, `tensor_filter`, `tensor_decoder`, or `onnxruntime`
      elements; `vp8enc` was present. AccelerANTgine constructs a pipeline using several
      of these names. Determine a supported CPU and GPU inference integration with the
      consumer, supply its required plugins and dependencies with source and license
      provenance, and test the actual model pipeline on each supported architecture and
      vendor. NNStreamer's ONNX Runtime integration is a `tensor_filter` backend rather
      than an `onnxruntime` element and its [upstream source](https://github.com/nnstreamer/nnstreamer/blob/main/ext/nnstreamer/tensor_filter/tensor_filter_onnxruntime.cc)
      describes that backend as CPU-only, so installing it alone does not establish this
      pipeline or GPU support.
      These observations apply to the cached x64 digests only; inspect current image tags
      and ARM independently.
      **In source 2026-12-08, CPU leg:** `06-packaging/smoke-onnxinference.sh` pushes real frames through the
      enabled `onnxinference` element on the local amd64 `:latest`: 3 of 3 frames out. It proves model load and
      frame flow, not tensor values. Left: the GPU vendor runs; AccelerANTgine's move to `onnxinference`
      (consumer repo); the build-gate wiring, which waits for the chain run (owner decision 2026-12-08).
      **Consumer side, 2026-11-12:** AccelerANTgine keeps six exported `tensor_transform ! onnxruntime` pipeline
      builders that only two tests call, and its keep-or-delete answer waits on this row and CON185. On the
      day the elements arrive, its test that expects them missing skips, which the Linux no-skip rule fails.
      **Read from source 2026-12-07:** Linux builds `onnx` (`onnxinference`) and `tflite` (`tfliteinference`) as
      `=enabled`, and `smoke-media.sh` fails an image where either plugin does not load. The NNStreamer names stay
      out, as on Windows ([contract](docs/consumer-image-contract.md)). Left: AccelerANTgine's move to `onnxinference`
      (its `con185-gst-inference` branch), and a Linux smoke that runs real frames through it, as Windows does.

- [ ] **CON201 — check Media Foundation in the next Windows image** [M, ★★]. Owner decision 2026-11-03.
      **In source 2026-11-04.** `ServerMediaFoundation` is disabled, not removed, in Server Core. Enabling it in a throwaway `:winamd64` took 60 s
      and `gst-inspect-1.0 mfvideosrc` then found the element. `windows/Dockerfile` enables it on the amd64 payload, and both the smoke and
      `Test-Arm64Bundle.ps1` check it. Left: the step under BuildKit and its layer size, which the probe could not read. No camera was used.
      `:winamd64-rocm` `774af209…` (2026-10-31) carries `C:\runtime\lib\gstreamer-1.0\gstmediafoundation.dll`, but a
      fresh container could not load it and `gst-inspect-1.0 mfvideosrc` found no such element. The plugin imports
      `MFPlat.dll`, `MF.dll` and `MFReadWrite.dll`, none of them in `System32` or `C:\runtime\bin`. In the next image,
      provide Media Foundation in a supported Windows container configuration, record its prerequisites and
      provenance, and verify the plugin and `mfvideosrc` in a fresh container on CPU, NVIDIA, ROCm and ARM. This may end with
      "not possible in a container": record that in `docs/image-decisions.md` and remove the entry. It says nothing
      about host cameras or GPUs.

- [b] **CON202 — investigate locked detector failure on WSL gfx1036 with MIGraphX** [L, ★★★].
      On 2026-10-31 the cached Linux x64 `:latest-rocm` image digest
      `sha256:a5d68fbe64e579de09473290489b6953b5bce9aeb7644c18b86d6969bf37ace8`
      exposed the WSL integrated Radeon `gfx1036` through `/dev/dxg` and a render node.
      Running as root with the WSL driver libraries, both the image's ONNX Runtime 1.30.0
      and a retained OrchestrANT AMD candidate's matching-version runtime failed while
      compiling the locked DEIM detector model
      (SHA-256 `225f612fc879d604b79a569648f274672090070a07dcbdef469796df956f8392`)
      with `adaptive_topk_benchmark: all candidates failed to run`.
      The retained package's CPU model self-test passed; small Relu and four TopK graphs
      ran with profiled MIGraphX operators through both runtimes. MIOpen also warned that
      `libMIOpenCKGroupedConv_gfx1036.so` could not be opened; inspection found other
      architecture variants under `/opt/rocm` but not this one in `/opt/rocm` or `/opt/venv`.
      An independently built AccelerANTgine AMD x64 TAR (SHA-256
      `c1accbf341de3de8e7bfbfbe2c0966648e067dccc749c8926a71434aff23fee1`) reproduced
      the same warning and full-model MIGraphX compilation failure on `gfx1036` using that
      image; its CPU fallback passed, but GPU profiling stopped at the TAR and did not test
      the AppImage. The local log is `_implementation/accelerant-rocm-hardware-profile-20261031/gpu-profile.log`.
      A fresh prospective OmniAccelerANT AMD x64 TAR (SHA-256
      `585cf4a3373003fa4f900be42494f341a7f1ff4058ff93289b61e0f329940cc6`)
      reproduced the same default-settings `adaptive_topk_benchmark: all candidates
      failed to run` during locked-model compilation, along with the missing gfx1036
      MIOpen-library warning. This was a no-network WSL run on the sole HIP-visible
      integrated Radeon `gfx1036` at PCI `0000:18:00.0`; the CPU detector profile
      passed first. The disabled RX 9070 XT was not used. No MIGraphX tuning
      workaround was applied, and this observation does not establish either message's
      cause or the discrete GPU's behavior. It stopped at the TAR, without a successful
      GPU profile or parity result. Logs and source/image limitations are in
      `_implementation/omni-amd-prospective-build-20261031/VALIDATION.md` and
      `_implementation/omni-amd-prospective-build-20261031/gpu-integrated-profile.log`.
      Repeating the same package and device with the documented process-only
      `MIGRAPHX_BENCHMARKING_USE_SIMPLE=1` option exposed a specific kernel launch failure:
      the image's MIGraphX reports it was not built for `gfx1036` and recommends adding that
      target. Investigate whether the next image can include `gfx1036` in MIGraphX's
      `GPU_TARGETS` while preserving its existing targets, then re-run full-model GPU
      profiling and CPU/small-graph controls. This does not establish why the default
      adaptive benchmark failed or whether the MIOpen warning is causal. The diagnostic
      log is `_implementation/accelerant-rocm-profile-simple-benchmark-20261031/gpu-profile.log`.
      An image-ORT control with the same locked detector and deterministic random input
      failed CPU/MIGraphX output parity with `MIGRAPHX_SKIP_BENCHMARKING=1`: at
      `rtol=atol=0.001`, 1,785 of 1,800 elements differed. Optimal row matching found no
      strict matches; 30 of 300 matched at exact class, IoU >= 0.9 and score delta <= 0.01.
      Both outputs were finite. Neither produced detections above score 0.25 on this
      synthetic input, so it is not a real-world accuracy benchmark. Investigate and
      require output parity before treating the workaround as a verified GPU path. Saved
      inputs, outputs, profiles and matching results: `_implementation/accelerant-rocm-parity-20261031/`.
      A separate control used the MIT-licensed `two_cats.jpg` fixture and a Python
      reimplementation of the application's stretch/nearest-neighbor RGB preprocessing,
      checked against all four ModelANT preprocessing contract cases. The resulting input
      SHA-256 was `d44fc999b2ddcb98ecd7cea18df7b39a74298b46937a04298e20fd5828f3dede`.
      With image ORT 1.30.0, the same model, device and image digest above, a no-network
      root container, `MIGRAPHX_SKIP_BENCHMARKING=1` and no cache-path override, 1,767
      of 1,800 finite output elements differed at `rtol=atol=0.001`. Applying the app's
      confidence threshold 0.25 and per-class NMS IoU 0.45 yielded four CPU and three
      MIGraphX detections; none matched at equal class, IoU >= 0.9 and score delta <= 0.01.
      This is a provider comparison, not a ground-truth accuracy measurement. See
      `_implementation/accelerant-rocm-cats-parity-20261031/` for preprocessing provenance,
      raw outputs, per-detection matching and profiles.
      Repeated CPU inference was bit-identical. A separate three-call MIGraphX session on
      the same input showed a maximum first-versus-second output difference of 552.2444;
      each input hash stayed unchanged and outputs copied immediately after calls did not
      share memory. The profile recorded 15 MIGraphX operator events across the three calls.
      These observations do not establish the cause, default-setting behavior, native GPU
      behavior or numerical correctness. Retain parity as a release gate while investigating
      the image, runtime and device combination. Raw outputs, logs and checks are in
      `_implementation/accelerant-rocm-cats-repeat-20261031/` and
      `_implementation/accelerant-rocm-cats-alias-control-20261031/`.
      A later no-network control used the same image digest and integrated WSL GPU, a
      rebuilt AccelerANTgine TAR (SHA-256
      `583039f26baf779c404064f481d6b188b43ef2fe58a4f1db98808f6ad8e0d873`), the same
      locked detector and two-cats fixture, and two detector calls per session. With
      `MIGRAPHX_SKIP_BENCHMARKING=1` plus either `MIGRAPHX_SET_GEMM_PROVIDER=rocblas`
      or `MIGRAPHX_DISABLE_MLIR=1`, each CPU call returned four detections, each GPU call
      returned three, and the two GPU outputs differed. Both GPU traces had a verified
      non-copy MIGraphX model operator in each run. Neither setting passed detector parity.
      A test adding `MIGRAPHX_GPU_DISABLE_NONTEMPORAL_LOADS=1` also failed parity, but the
      installed image files did not establish that the switch was supported; its effect is
      unknown. `ORT_MIGRAPHX_EXHAUSTIVE_TUNE=1` without skip-benchmarking was still searching
      MIOpen kernels at the 240-second timeout and produced no GPU inference result. These
      are bounded diagnostics, not verified fixes or proof of the failure's cause. Inputs,
      exact output hashes, per-run profiles and logs are under
      `_implementation/accelerant-rocm-tuning-20261031/`.
      A separate non-packaged OxidANT CLI test used the same image, WSL device, locked
      model and two-cats JPEG (SHA-256
      `6d375ac20fadfd400b3033084f8b0581dcc145f7c14e3b24b97975e379c52999`), with root,
      no network, the WSL driver libraries, four ORT
      threads and process-only `MIGRAPHX_SKIP_BENCHMARKING=1`. The legacy Rust provider
      registration first failed at the literal `""/…` cache path. A local generic-API
      registration with explicit device and memory options created the session without
      that path error. Its same-binary CPU and MIGraphX traces recorded 787 CPU operators
      and 5 MIGraphX plus 19 CPU operators respectively; the detector reported five CPU
      detections and three MIGraphX detections. The dominant cat scores were approximately
      0.891 and 0.651. The strict detector comparator rejected the different counts.
      Retain this mismatch as a release blocker; it does not identify the cause or prove
      default-setting, packaged, native-device or other-architecture behavior. The CLI
      logs, JSON detections and profiles are in
      `_implementation/oxidant-detector-parity-cpu-20261031/results/`.
      A later non-packaged CLI test on the same WSL `gfx1036`, image, model and fixture
      repeated inference twice per session with the same benchmarking workaround. The
      two CPU outputs were identical with five detections; both GPU outputs had three
      detections and failed CPU parity. The leading cat scores were 0.8907 on CPU,
      0.6511 on the first GPU call and 0.3383 on the second. One profile recorded
      MIGraphX operators in both GPU runs (10 MIGraphX and 38 CPU operator events total).
      This demonstrates failure under the diagnostic override, not its cause or behavior
      at default settings. Logs, outputs and profiles are in
      `_implementation/oxidant-repeat-session-linux-20261031/results/`.
      A separate finished OxidANT AMD x64 TAR (SHA-256
      `dbec28967642de1692c5c5c619f6fa65b34b0c2a168773bf92f444d8e864d9a2`),
      using the same image digest and two-cats fixture hash above on WSL `gfx1036`,
      stopped at MIGraphX model compilation with `adaptive_topk_benchmark: all candidates
      failed to run`; it also warned that `libMIOpenCKGroupedConv_gfx1036.so` was absent.
      The gate rejected the package and did not establish the cause of either message or
      the behavior of another GPU. The package-specific log is
      `_implementation/oxidant-amd-package-parity-20261031/hardware-gate.log`.
      With the nondefault process-only `MIGRAPHX_SKIP_BENCHMARKING=1`, that TAR's
      bundled runtime and model ran 787 CPU operators and 5 MIGraphX plus 19 CPU
      operators in clean-environment profiles. Detector parity still failed: the CPU
      produced five detections versus three on the GPU, with leading cat scores of
      0.8907 versus 0.6511. See the same directory's `diagnostic-clean.log`, JSON and
      profiles. This workaround is diagnostic and does not make the package verified.
      With the process-only `MIGRAPHX_SKIP_BENCHMARKING=1`, compilation completed but ORT
      then failed to save its compiled model under a literal `""/…` cache path. Setting
      `ORT_MIGRAPHX_MODEL_CACHE_PATH=/tmp` in the disposable container allowed the same
      TAR's model inference to finish with 21 MIGraphX and 19 CPU operators in its verified
      trace. Its subsequent video check did not complete before the 300-second timeout, so
      the whole profile failed and the AppImage was not tested. Investigate the cache-path
      behavior and video timeout; do not infer default-setting behavior or numerical parity
      from this diagnostic. Log and trace: `_implementation/accelerant-rocm-profile-skip-with-cache-20261031/`.
      A prospective current-source OrchestrANT AMD x64 TAR (SHA-256
      `e7a3856d5e053c47fb1b5f009431b4b9b60d20d21aac2bbddd8385781637db98`)
      repeated the real-image test using the same image, model, fixture and WSL GPU.
      Two CPU calls in one session passed the shared detector comparator and profiled
      1,574 CPU operator events. Default MIGraphX initialization failed with the same
      adaptive TopK compilation error after the missing gfx1036 MIOpen library warning;
      no GPU detections were written, and the shared profile verifier rejected its
      initialization-only trace. The package uses a separate newer hub overlay because
      the recorded consumer pin does not yet support this AMD packaging path, so it is
      prospective evidence, not a successful current workflow or verified release.
      Logs and results: `_implementation/orchestrant-detector-amd-prospective-20261031/`.
      In a separate non-release experiment on that same TAR, explicitly enabling
      `MIGRAPHX_SKIP_BENCHMARKING=1` allowed two calls in one GPU session. Both had
      profiled MIGraphX operators (10 MIGraphX and 38 CPU events total), but neither
      matched the CPU result: CPU returned six detections, the GPU calls returned three
      and two, and their leading cat scores were 0.6573 and 0.3335 versus 0.9090 on CPU.
      This override is diagnostic only and does not establish a supported workaround.
      The warning does not establish the compilation failure's cause. Determine whether
      this WSL integrated GPU configuration is supported, investigate the missing device
      library and full-model error, and verify the locked model with operator profiling on
      a supported native Linux AMD GPU in the next image. Retain CPU and small-graph
      controls; do not infer native-device, non-root, or other-architecture behavior from
      this observation. Reproduction and controls: `_implementation/orchestrant-rocm-wsl-hardware-20261031/VALIDATION.md`.
      Separately, when the disabled Radeon RX 9070 XT is available to WSL, identify its
      exposed GPU and explicitly select it for a default-settings test of the published
      ROCm image; keep the integrated `gfx1036` results separate. Require the locked
      detector's CPU baseline, repeated same-session output parity and a MIGraphX model
      operator in every GPU run. Record the device, driver and image digest, and do not
      treat benchmark-skip or other diagnostic overrides as a passing image gate.
      **2026-11-02:** `deim_dfine_n_coco-v2` (`0bf16e85…`) rewrites a MatMul for DirectML and has not run on this
      device with MIGraphX. Use it for the next attempt.
      **2026-11-03, the RX 9070 XT:** `rocminfo` in the WSL container lists it as `gfx1201`, next to `gfx1036`, and
      `HIP_VISIBLE_DEVICES=1` or `ROCR_VISIBLE_DEVICES=1` selects it. On the cached `:latest-rocm` `a5d68fbe…`, not
      the current `05518138…`, MIGraphX compilation does not finish there. OxidANT's Linux AMD TAR from run 41583483219
      with `deim_dfine_n_coco-v2` passed on the CPU and stopped at the 1,800-second limit with default settings, and at
      600 seconds with `MIGRAPHX_SKIP_BENCHMARKING=1` and `ORT_MIGRAPHX_MODEL_CACHE_PATH=/tmp`. No detection, no
      profile. `_implementation/orchestrant-rocm-wsl-hardware-20261031/minimal-ort.py`'s one-node Relu, with the
      image's ORT 1.30.0, compiled on `gfx1036` in under 2 seconds with its operator on MIGraphX, and on `gfx1201`
      stopped at the 150-second limit after `Model Compile: Begin`: one thread used a full core, the other 65 slept.
      The image holds 835 `gfx1201` files, including `libMIOpenCKGroupedConv_gfx1201.so`, so the target is not simply
      missing. The package's launcher defaults to `migraphx`, so on this setup it hangs and does not reach the CPU.
      OxidANT's was the only package run.
      **Later on 2026-11-03, on `05518138…` with ORT 1.31.0:** the Relu behaves the same, and with
      `MIGRAPHX_TRACE_COMPILE=1` it reaches `relu_kernel`'s code object before it stops. The first stop is below
      MIGraphX: a plain HIP program with no ORT and no MIGraphX, built with `hipcc --offload-arch=gfx1036,gfx1201`,
      returns 42 on `gfx1036`. On `gfx1201` `hipGetDeviceProperties` and `hipMalloc` pass and the first host-to-device
      `hipMemcpy` does not return within 45 seconds, with 99% of its samples in
      `rocr::core::BusyWaitSignal::WaitRelaxed` in `libhsa-runtime64`. `HSA_ENABLE_SDMA=0`, `HSA_ENABLE_INTERRUPT=0`,
      both together, `HSA_ENABLE_PEER_SDMA=0`, `HIP_FORCE_DEV_KERNARG=0`, `DEBUG_HIP_DYNAMIC_QUEUES=0`,
      `GPU_MAX_HW_QUEUES=1` and `HIP_HOST_COHERENT=1` change nothing. Windows driver `32.0.32015.7029`, reached over
      Remote Desktop. OxidANT `921d8e8`, AccelerANTgine `5e89bb7` and OrchestrANT
      `fcb936f` turn the hang into an error after 30 seconds, with one copy in a child process; `auto` in OrchestrANT and
      OxidANT moves on to the CPU. AccelerANTgine and OrchestrANT copy to the selected device index, OxidANT to device 0,
      which is the only index it gives MIGraphX. All three were run on the card. Omni `6e2738cb` pins both.
      On `gfx1036` a Relu model runs with real MIGraphX inference through AccelerANTgine's engine. The full model still
      fails at the load with `adaptive_topk_benchmark` (ORT says `Failed to call function`), with or without the check and
      with `/opt/rocm/extras-10/lib/migraphx/lib` on the search path; without that directory even Relu cannot load
      `libmigraphx_gpu.so`. The owner runs the packages under Ubuntu on this machine.
      Inside the image, `ORT_DYLIB_PATH` points at `/usr/local/lib/onnxruntime-cpu`, which a package then loads instead
      of its own (`MIGraphXExecutionProvider is absent`). Unset it for any package check in the image.
      **2026-12-25:** the hang was AMD's `librocdxg`, which mapped system memory for the first adapter only. Rebuilt
      with AMD's fix, the plain HIP program returns 42 on `gfx1201` too, and the image now carries it
      ([§ the rebuilt librocdxg](docs/linux-amd-wsl.md#the-rebuilt-librocdxg)). Left: the published image,
      and the full model on `gfx1036`.
      **2026-12-26:** OmniAccelerANT's package passed its check on the RX 9070 XT under WSL with that library.
      `gpu_hand_run.py` does the same steps ([how](docs/gpu-hand-receipts.md#under-wsl)), but has not run on a card yet.
      Blocked 2026-12-08: needs the WSL host with the gfx1036 GPU.

- [ ] **CON203 — preserve Linux ROCm runtime provenance and notice handoff** [M, ★★★].
      In source: the package stage records the AMD packages from the artifact's dpkg database
      under `/usr/share/doc/kataglyphis-gpu-runtime/amd`, and the smoke gate re-hashes it
      ([§ GPU runtime provenance](docs/third-party-licenses.md#gpu-runtime-provenance)).
      **Since 2026-12-07** each package's `.deb` SHA256 is recorded too (`debs.tsv`): `gpu_vendor_debs.py`
      reads it from the signed index before the GPU layer drops its repos, and the smoke gate fails a package
      without one. A chain still has to show it in a shipped image.
      `pristine=no` marks a package file the MIGraphX build changed. Still to prove on a rocm
      chain: that the amdrocm packages own notice texts (the package stage fails if not), and the
      record's size. Files the MIGraphX source build adds belong to no package, so their notices
      stay with that build's own source contract. Closure and rights stay open as below.
      On 2026-10-31, the cached Linux x64 `:latest-rocm` image digest
      `sha256:a5d68fbe64e579de09473290489b6953b5bce9aeb7644c18b86d6969bf37ace8`
      identified ROCm 10.1.0 and MIGraphX 2.18.0. Its MIGraphX ONNX Runtime provider's
      dynamic closure includes MIGraphX, HIP, HSA, COMGR and ROCm LLVM libraries. Component
      license files for MIGraphX, HIP, ROCR, COMGR, MIOpen and rocBLAS exist under their
      respective `share/doc` trees, but `dpkg-query -S` could not associate the six inspected
      MIGraphX, HIP, HSA, COMGR, LLVM and Clang shared objects with installed packages.
      Within `/opt/rocm/core-10.1/lib/llvm`, the only filename matching license, notice or
      copyright was the 303-byte `include/llvm/Support/LICENSE.TXT`, which refers readers to
      the LLVM license website. The COMGR license contains Apache and LLVM exception text,
      but its applicability and completeness for the separately copied LLVM binaries and
      other transitive or dynamically loaded components have not been established.
      A later comparison verified current AMD repository `InRelease` signatures with
      the image-build-pinned key and checked the signed package-index hashes. Selected
      files from the signed `amdrocm10-migraphx 2.18.0-1`, `amdrocm-runtime10.1`,
      `amdrocm-llvm10.1`, `amdrocm-blas-host10.1`, and `amdrocm-dnn-host10.1`
      (all four ROCm packages `10.1.0-3`) match the image's corresponding MIGraphX,
      HIP, HSA, COMGR, LLVM, Clang, rocBLAS, hipBLASLt and MIOpen shared objects;
      the checked MIGraphX, HIP, COMGR, rocBLAS and hipBLASLt notice files also match.
      This proves only those selected current-archive bytes, not the image's original
      package transaction, all dynamic resources or complete applicable notices. Scoped
      signed index, archive hashes, file lists, comparisons and unresolved notice
      observations: `_implementation/rocm-official-package-audit-20261031/VALIDATION.md`.
      The matched AMD clang executable reports LLVM source revision
      `d6f6cb691863e9258034ab48c1dfce21689d5606`, the LLVM gitlink in AMD's
      `therock-10.1` source tag. The matched MIOpen binary embeds version
      `3.6.1.39d8d603`; that short revision agrees with the tag's ROCm-libraries
      gitlink, and the image's MIOpen notice is byte-identical to that pinned source
      licence. Exact-revision LLVM and Clang source licence files were retained and
      verified against their source blob IDs. These associations do not establish the
      image's complete build inputs, all third-party notices or redistribution rights.
      Reproduce the scoped checks and private-test plan:
      `_implementation/rocm-official-package-audit-20261031/SOURCE-NOTICES.md`.
      A read-only follow-up against the same image found that its ORT MIGraphX
      provider directly imports `libmigraphx_c.so.3` and `libamdhip64.so.7`;
      the two retained OxidANT and AccelerANTgine AMD DEBs examined declare no
      package-manager dependency that installs either ROCm or MIGraphX. Their
      documented host-runtime design therefore needs a separately provisioned,
      compatible vendor runtime; this observation does not establish that the
      packages or GPU inference were run. A separately installed prospective Omni
      AMD DEB in an isolated Ubuntu 26.04 rootfs, with no vendor runtime or GPU
      passed through, rejected explicit MIGraphX execution because
      `libmigraphx_c.so.3` was absent. Carry this clean-host failure case into the
      image-to-consumer handoff and verify the resulting closure on supported AMD
      hardware; it does not establish GPU execution. Evidence:
      `_implementation/omni-clean-rootfs-20261031/VALIDATION.md`.
      The image returned no installed
      `amdrocm*` entries from `dpkg-query`, while the image build's source installs
      AMD packages before copying the ROCm tree. Record the signed build-stage
      package identities, versions, source hashes and component notices in the
      future image so consumers can assess host provisioning or a self-contained
      userspace sidecar without guessing. Direct ELF dependencies do not cover
      dynamically loaded libraries, target kernels, or other runtime resources.
      Scoped commands, candidate hashes and AMD documentation:
      `_implementation/rocm-runtime-delivery-audit-20261031/VALIDATION.md`.
      For any future self-contained GPU runtime artifact, preserve a verifiable association
      of each shipped binary and resource to its exact source/version and original applicable
      license and notice texts; include and verify those texts in the image and consumer
      artifacts. Verify the complete runtime closure and driver boundary on supported hardware.
      This is an image-to-consumer provenance handoff gap, not a conclusion about redistribution
      rights or proof that the existing host-runtime artifact is broken. Evidence and scoped
      commands: `_implementation/rocm-bundled-provenance-20261031/VALIDATION.md`.

- [ ] **CON204 — preserve Linux NVIDIA runtime provenance and notice handoff** [M, ★★★].
      In source: the package stage records the NVIDIA packages from the artifact's dpkg
      database (version, source, the hash of each shared object it ships, a copy of each notice
      text) under `/usr/share/doc/kataglyphis-gpu-runtime/nvidia`, and the smoke gate re-hashes it
      ([§ GPU runtime provenance](docs/third-party-licenses.md#gpu-runtime-provenance)).
      **Since 2026-12-07** each package's `.deb` SHA256 is recorded too (`debs.tsv`): `gpu_vendor_debs.py`
      reads it from the signed index before the GPU layer drops its repos, and the smoke gate fails a package
      without one. A chain still has to show it in a shipped image. A run
      against this host's CUDA 13.2 packages found 94 packages, 550 libraries and 88 notice texts.
      Still to prove on an nvidia chain: the record in a shipped image, and the cross arm64 case,
      whose staged sbsa runtime is outside dpkg and so outside the record. Runtime closure, driver boundary and redistribution rights stay open as below.
      On 2026-10-31, the cached Linux ARM NVIDIA image child
      `sha256:6cc1a6744b88cb0e4e031c79e1a0e8bcf9d7e0277f8fac63686b5a59368f5d11`
      contained CUDA 13.4 and cuDNN 9.27. Its chain CUDA ONNX Runtime provider directly
      needs `libcudart.so.13`, `libcublas.so.13`, `libcublasLt.so.13`, `libcurand.so.10`
      and host driver `libcuda.so.1`. `dpkg-query -S` found no installed package for
      `/usr/local/cuda-13.4/targets/sbsa-linux/lib/libcublas.so.13.8.0.4` or
      `/usr/lib/aarch64-linux-gnu/libcudnn.so.9.27.0`, while it did identify `/usr/bin/bash`.
      A targeted license-name search to depth three in `/usr/local/cuda-13.4`,
      `/usr/share/doc`, `/usr/share/licenses` and `/opt/nvidia` found no matching files;
      this does not establish whether notices exist elsewhere. For a future self-contained
      CUDA artifact, preserve each shipped library and dynamically loaded resource's exact
      source, version, applicable license and notices in a verifiable image-to-consumer
      handoff. Determine the runtime closure and driver boundary and test on supported GPU
      hardware. On 2026-10-31, a separate read-only, network-free inspection of the cached
      Linux x64 NVIDIA image (repository digest `sha256:70bc45db5e2032cad3042b88b2f9a1c06cf4c4ddbbfc91251fbc0c9a2cba233d`,
      image ID `sha256:613b7fdc50efe39df3f71b2d2ef4ec4d77516afa9bae6e2efc27e3c3c7ddee54`)
      found CUDA 13.4.3 and the same provider SONAMEs; `dpkg-query -S` did not identify
      owners for the five inspected canonical cudart, cuBLAS, cuBLASLt, cuRAND and cuDNN files.
      NVIDIA's official CUDA 13.4.3 manifest identifies their matching cudart, cuBLAS and
      cuRAND versions. The small, hash-verified official cudart 13.4.92 x64 archive's
      extracted library exactly matched the image file, and its license text was retained.
      A later check downloaded the manifest-listed x64 cuBLAS, cuRAND, NVRTC and cuDNN
      archives and verified their declared sizes and SHA-256 values. The image's cuBLAS,
      cuBLASLt, cuRAND, NVRTC, NVRTC builtins and all ten versioned cuDNN runtime files
      matched their respective archive bytes; the original CUDA and cuDNN license texts
      were retained. In an isolated, unreleased bundle prototype, these files let the CUDA
      provider resolve its four direct CUDA library dependencies from the bundle on a
      CPU development image; the intentionally unbundled host `libcuda.so.1` remained
      missing, and CPU detector parity passed. NVIDIA's cuDNN documentation also identifies
      dynamically loaded cuBLASLt and NVRTC for some engines. These checks do not prove
      complete runtime-resource closure, legal compliance, a clean-host installation or
      physical GPU execution; retain each as a separate gate before any self-contained
      release. See `_implementation/nvidia-x64-redistrib-verification-20261031/VALIDATION.md`
      and the earlier `_implementation/nvidia-linux-x64-provenance-20261031/VALIDATION.md`.
      An installed prospective Omni NVIDIA DEB in an isolated Ubuntu 26.04 rootfs,
      with no vendor runtime or GPU passed through, rejected explicit CUDA execution
      because `libcublasLt.so.13` was absent. This tests the candidate's failure path,
      not the image's CUDA installation or execution on a supported GPU. Carry this
      clean-host case into the future image-to-consumer handoff and verify the resulting
      runtime closure on a supported host. Evidence: `_implementation/omni-clean-rootfs-20261031/VALIDATION.md`.
      Check newer mutable image tags independently. This observation
      concerns provenance and notice handoff, not redistribution rights or a defect in the
      existing host-runtime artifact. Offline QEMU inventory and commands:
      `_implementation/nvidia-linux-inventory-20261031/arm-inventory.log` and `probe.sh`.

- [ ] **CON207 — investigate Linux AMD GPU support for GenAI** [M, ★★]. The cached
      `:latest-rocm` amd64 image contains the vision ONNX Runtime MIGraphX provider, but its
      GenAI tree has only the generic library and llguidance; `60-build-genai.sh` builds GenAI
      against the CPU ORT unless NVIDIA is enabled. The NVIDIA image separately carries the
      GenAI CUDA library. Determine whether the pinned upstream GenAI and AMD stack support a
      viable GPU build, then define the build and image smoke for a future image. Verify provider
      initialization and actual model execution on supported AMD hardware, and resolve runtime
      provenance and redistribution before claiming support. This is separate from the existing
      vision MIGraphX provider and from applications choosing whether to bundle GenAI. No AMD
      GenAI GPU execution or upstream compatibility is established by the file inspection.

- [ ] **CON217 — build CUDA compute capability 7.5, so RTX 20xx cards run the NVIDIA packages** [M, ★★].
      Owner decision 2026-11-02, **in source 2026-11-07**: `75` (Turing: T4, RTX 20xx) joins `CUDA_ARCHITECTURES`,
      now `75;86;87;89;120`, in every place AGENTS.md's "To add or remove one" names. `:latest-nvidia` `d5d72bea…`
      (revision `b224ed00`, 2026-11-28) is built with it; its build time and size are not recorded here. Found 2026-11-02 on an RTX 2080 (driver 595.58.03) with OxidANT's Linux x64
      NVIDIA package (run 41415056257): the package runs on the CPU, and CUDA stops with
      `cudaErrorNoKernelImageForDevice`, so that card gets a named failure or, on `auto`, the CPU
      ([§ A card without a CUDA kernel](docs/linux-accelerator-images.md#a-card-without-a-cuda-kernel)).
      There is no PTX to fall back on, and no other entry reaches major 7. Edit the five places in AGENTS.md's "To add or remove one" together. Each entry
      compiles every ONNX Runtime and OpenCV CUDA kernel once more, so record the build time and
      image size of the rebuild. Done when a package from the new NVIDIA image, on that RTX 2080,
      passes `shared/python/compare_detector_parity.py` against the CPU with its operators on
      `CUDAExecutionProvider`. Check Windows `:winamd64-nvidia` on such a card separately; the Linux
      run says nothing about it.

- [ ] **CON219 — ORT reads a null scale pointer in 4-bit `MatMulNBits` on riscv64 RVV; prove the patch on a chain** [M, ★★★].
      Found 2026-11-02 with OxidANT's SmolLM2-135M contract test under QEMU: a fault on `flw fa5, 0x0(s10)`, `s10=0x1f80`.
      Cause, read from the pinned v1.31.1 source: `UseSharedPrePackedBuffers` guards its 4-bit scale fold with
      `MLAS_TARGET_ARM64` while `PrePack` uses `!MLAS_TARGET_AMD64_IX86`, so riscv64 marks unfolded scales packed and
      `Compute` passes a null `QuantBScale`. In source since 2026-12-07:
      `linux/scripts/patches/onnxruntime/004-mlas-shared-prepack-scales-guard.patch`, applied by the CPU build of every
      arch, checked against the pinned file by `test-onnx-mlas-scale-guard.sh`
      ([upstream-patches-onnxruntime.md § 27](docs/upstream-patches-onnxruntime.md#27-onnxruntime-matmulnbits-marks-unfolded-4-bit-scales-as-packed)).
      OxidANT's lane still forces scalar MLAS for that one test (`63828b5`). Done when a riscv64 media build with the
      patch passes the test on RVV and OxidANT drops the override; an image chain is an owner decision.

- [ ] **CON220 — the Windows image checks do not see wrong DirectML results** [M, ★★★].
      **Cause found and patched in source 2026-11-04, patched build unproved.** The same wrong result reproduces on an RTX 2080 (onnxruntime-directml
      1.24.4: `[6, 15, 24, 33]` against the CPU's `[321, 654, 987, 1320]`), so it is not one vendor's. ORT's provider gives a 1-D right-hand input stride 0
      ([§ DirectML's wrong MatMul](docs/windows-build-matrix.md#directmls-wrong-matmul)); `006-dml-matmul-1d-rhs.patch` fixes that, and DirectML 1.15.4 is the newest
      nuget. Both gates grade the shape, and the graded path returned `Wrong` on that card. Left: a patched image passing on a GPU, and reporting it upstream.
      Found 2026-11-02 on an RX 9070 XT with DirectML 1.15.4, the DLL in AccelerANTgine's and
      OmniAccelerANT's AMD packages: `deim_dfine_n_coco-v1` ran with every profiled operator on
      `DmlExecutionProvider` and returned no detection, where the CPU finds two cats. MatMul of a
      matrix by a 1-D vector computes wrongly. ModelANT's `deim_dfine_n_coco-v2` (8b08b7e) rewrites it
      through Unsqueeze/MatMul/Squeeze, so that model runs; any other graph of this shape still fails
      silently. `Assert-OrtDmlProviderSmoke` in `Test-Container.ps1` only asks whether the provider is
      available. Not known: whether DirectML or ORT's provider is at fault, and whether NVIDIA cards
      show it. Add a small MatMul graph compared against the CPU wherever a DirectML adapter exists,
      try a newer DirectML, and report it upstream. Done when an image check fails on this shape on
      that card, or a shipped DirectML passes it.

- [b] **CON224 — run the GPU packages on the cards no hosted runner has** [M, ★★★]. Owner decision: the
      owner runs these, and no release to `main` until they pass. Blocked on that hardware. Hosted CI builds
      all nine GPU workflows but tests on the CPU only. Windows AMD passed on 2026-11-03/04 on an RX 9070 XT
      (unpacked ZIP and MSIX, not the MSI). Still open, for OxidANT, OrchestrANT, AccelerANTgine and OmniAccelerANT:
      1. Linux AMD, in a native Ubuntu boot on the RX 9070 XT: **ran 2026-11-04, all four packages red**
         (runs 41738311741, 41738330472, 41738320553, 41755043524; host ROCm 10.1 / MIGraphX 2.18.0 from TheRock).
         Every package loads the provider and runs the detector on MIGraphX, then `compare_detector_parity.py`
         fails with `detection counts differ`: one ORT bug, CON225. OrchestrANT's `profile-gpu-candidate.sh`
         reported `ok` because it counts operators and compares no detections; give it the parity check.
         Host setup the page did not say: `libmigraphx_c.so.3` comes only from AMD's `amdrocm10-migraphx`
         (Ubuntu 26.04's own ROCm 7.1 has no MIGraphX), `/opt/rocm/core-10.1/lib` and `extras-10/lib` go on the
         loader path, and OmniAccelerANT needs `xvfb-run`. Rerun after CON225 ships. **CON225 is in the image
         since 2026-11-05** (`:latest-rocm` republished 2026-11-07 00:24 UTC, amd64 `sha256:1dc71c8d3dfb…`).
         **Passed 2026-11-07** on the packages rebuilt on it (runs 42353535648, 42353537377, 42353538989,
         42353540607): OxidANT, AccelerANTgine, OrchestrANT and OmniAccelerANT's tarball and DEB pass
         `compare_detector_parity.py` on MIGraphX against the CPU; the AppImage first hit the 180 s launch
         timeout (a cold kernel compile, [failure-modes](docs/linux-cross-failures.md#an-appimage-gpu-profile-times-out-while-the-deb-passes))
         and passes with OmniAccelerANT 179d532's 900 s budget. Runner: `~/gpu/run-con224-linux-amd.sh` with
         `LD_LIBRARY_PATH=/opt/rocm/core-10.1/lib:/opt/rocm/extras-10/lib`.
      2. Linux NVIDIA, on a machine with a supported card (not the RTX 2080 until CON217).
      3. Windows NVIDIA, on that machine. OrchestrANT's package uses DirectML there.
      Steps: [§ A package on your own GPU](docs/gpu-artifact-receipts.md#a-package-on-your-own-gpu). The Linux
      scripts have never run outside their tests. Done when each package passes `compare_detector_parity.py`
      against the CPU with its operators on the provider. Failures on gfx1036 belong to CON202.

- [ ] **CON231 — move the Linux rocm variant to AMD's plugin MIGraphX EP** [M, ★★★]. Owner decision 2026-11-07
      ("switch to it"). microsoft/onnxruntime's built-in MIGraphX EP is unmaintained (AMD on onnxruntime#32571,
      2026-09-24: "Changes to this code are not maintained anymore. Please move to the plugin EP repo"); the
      successor is `onnxruntime/onnxruntime-ep-amdgpu` (plugin ABI, ORT ≥ 1.24), which takes its op list from
      `migraphx::get_onnx_operators()` (`GridSample` included) and compiles with `standardize_outputs`, refusing a
      non-standard output loudly where MIGraphX ignores the option (MIGraphX standardizes GPU outputs since
      ROCm/AMDMIGraphX#5345, 2026-10-01, which ROCm 10.1's 2.18.0 predates). **Spike 2026-11-07:** built inside
      `:latest-rocm` against its ORT 1.31 and MIGraphX 2.18.0 in 59 s; on the RX 9070 XT the DEIM detector ran
      through the plugin in 4 ms per frame with detector parity to the CPU (five detections, IoU ≥ 0.9), so the
      move does not wait for a newer ROCm. **Step 1 (in source 2026-11-07):** the media stage builds it, the
      wrapper ships `/usr/local/lib/onnxruntime-ep-amdgpu/lib/libmigraphx-ep.so` and sets `ORT_AMDGPU_EP_ROOT`,
      the gates check it ([accelerator page](docs/linux-accelerator-images.md#amds-plugin-migraphx-ep),
      [contract](docs/consumer-image-contract.md#amds-plugin-migraphx-ep)). **Proved in the published image
      2026-11-08:** `:latest-rocm` = wrapper `sha256:796e6abed4d3…` (sixth proof chain, run 20261107-214614, hub
      3f70ce2e) carries `libmigraphx-ep.so` with both exports, the chain-only stamp and the correct source sha256;
      runtime smoke 0 failures, acceptance receipt passed for all six consumers, promoted by the manifest-only
      replay after the chain's own acceptance had refused a dirty hub tree
      ([failure-modes](docs/linux-cross-failures.md#a-chain-passes-every-gate-and-then-stops-at-image-acceptance-commit-the-hub-tooling-before-creating-an-acceptance-receipt)).
      The six gaps the proof chains found are each held by a suite case and a recipe. **On the card 2026-11-08:** the
      module extracted from that wrapper ran the DEIM detector on the RX 9070 XT through the plugin with `max|cpu-gpu| = 0`
      on the whole output tensor and detector parity PASS (five detections, identical boxes, scores and classes). **Windows needs no image step:** `:winamd64-rocm` has built `migraphx-ep.dll` into `C:\runtime\lib\onnxruntime-ep-amdgpu`
      (`ORT_AMDGPU_EP_ROOT`, same `ORT_AMDGPU_EP_COMMIT`) since 2026-10-07 ([windows-rocm.md](docs/windows-rocm.md#migraphx-and-the-ort-plugin-ep-rocm-lane-spike)),
      and its ORT never carried the built-in MIGraphX EP, so step 3 is Linux-only; what Windows lacks is the on-card
      proof (the smoke is GPU-less) and the consumer registration below, which reads the same variable on both
      lanes. **Step 2:** each consumer registers the plugin where `ORT_AMDGPU_EP_ROOT` is set, in this order
      (owner, 2026-11-12: OxidANT first): OxidANT (Rust, `ort` rc.13 `Environment::register_ep_library`),
      AccelerANTgine (C++, `Env::RegisterExecutionProviderLibrary`), OrchestrANT (Python,
      `register_execution_provider_library`), OmniAccelerANT (Dart over the native bridge), all under the name
      `MIGraphX` (owner, 2026-11-12), which `verify_ort_profile.py --device migraphx` requires since that day; in
      work in the consumers since then, and what that day left open on the hub side is CON256; each change passes CON224 item 1's parity run with the plugin's
      operators in the profile. **Linux step 2 progress 2026-11-10:** shared Python/native helpers are in source.
      The standalone SDK rebuild with [node and registry ownership fixes](docs/linux-accelerator-images.md#node-compute-info-ownership)
      passes G2 and ASan/LSan on CPU plus two real plugin GPU tiny-model sessions. Full consumer builds,
      finished packages and their detector parity/operator profiles remain open; this is not image promotion.

      **Isolated-worker clock follow-up 2026-11-20:** the shared C supervisor preserves clock errors
      before launch and during supervision, including `EIO` when failure leaves errno zero. Five real
      clock/timeout cases pass under GCC 16.2 `-O3 -Werror`; all seven new guard mutations are caught.
      Consumer mirror updates, complete source qualification and helper-bearing finished packages remain open.
      The shared release driver also prepares separate optional workspace and CLI JSON streams, retaining
      both original builds and alias boundaries. Strict helper staging, the actual new release and consumer
      integration remain open; protocol fixtures are not a finished-package or Root-FFI proof.


**Step 2 landed on every consumer's develop 2026-11-25** (owner: hub helper first, ask before each consumer
      commit). The hub helpers gained `reuse_existing` (Rust d65f00cb, Python fbf3f6d0). OxidANT 02f7c97 and
      AccelerANTgine 783eff5 pass detector parity on an RX 9070 XT; OrchestrANT ca227f1 (+ ruff fix bd78587)
      runs MIGraphX operators and matches the CPU tensors within 9.3e-4, detector parity still open (CON224).
      OmniAccelerANT 74e3fde registers through OxidANT 02f7c97 and needed hub 35f6c889/ccc834c4
      (`bundle-loader.sh --gcc-unwinder`): Flutter's exported `_Unwind_*` ended ROCm's internal
      `filesystem_error` in `std::terminate`. A release bundle then passed `profile-gpu-candidate.sh` on the card.
      Still open: Omni's packaged TAR/DEB/AppImage on the card (local packaging lacked libwayland inventory rows).
      Omni's docs job no longer waits on Flutter: `:latest` runs 3.50.1 since 2026-11-27.

**Native packaging source follow-up 2026-11-11:** AccelerANTgine's prepared CPack source selects the CPU core
      and separate image plugin, preserves its full license tree and requires the shared plugin-safe AppImage
      patcher. The actual install/proof blocks pass fixture and mutation checks. The prepared finished-package
      verifier now checks the plugin, full license tree and executable HIP companions in all three formats;
      source fixtures do not establish an actual DEB/TAR/AppImage or packaged detector proof.
      Prepared native profile checks now require the shared `migraphx-plugin` choice and actual `MIGraphX`
      operators in both complete runs; old helper refusal precedes evidence/extraction. A real source CPU
      DEIM repeat passed, but the GPU attempt timed out with empty results. Its surviving container was
      stopped and retained. Shared owned-container cleanup now passes real killed-starter controls for
      removal and retained/PID0 state, plus raw success/failure checks; actual packaged GPU parity remains open.
      **Rust source follow-up:** the exact shared Rust policy and prepared OxidANT V2 adapter replace the
      legacy provider/options. The pinned crate sources match both Cargo.lock checksums. Fake policy
      tests and an API24 typecheck of the actual adapter/provider modules pass; this is not the
      complete locked consumer graph. The actual locked inference crate now builds, compiles its test
      targets, passes Clippy with warnings denied and executes all 65 CPU tests without ignored or
      filtered cases. The prepared Linux Cargo integration now replaces the in-process HIP child with
      the shared C/Rust transport and an OUT_DIR-built native executable. A separate exact-source run
      executes79 library and6 build-output cases;14 integration cases pass with the pinned model required,
      including real ORT/tract CPU inference and XNNPACK. Its earlier model-free green skipped bodies
      and is not runtime acceptance. All 14 workspace members and 3 vendored path dependencies build;
      all-target Clippy and formatting pass. The preserved 11 November complete canonical workspace replay
      passes 912 cases across 64 summaries, with zero failed, ignored or filtered cases. It includes
      40 headless and 43 root ABI/compiler cases, required CPU models, GenAI, GTK, GStreamer, lavapipe
      and post-test ORT/tract/XNNPACK photograph parity. Its raw log hash, cleanup and independent
      container-absence proof are rechecked. The newer 955-file prepared package snapshot matches the
      recorded 953-file inventory's declared Rust/Cargo/native/shader hashes; 17 docs/script/test paths
      differ. Seven historic docs/test files no longer match the old inventory, so retain that root as
      evidence and do not silently reuse it as an unchanged current source. Recorded Hub-pin integration,
      fresh-image workspace checks, finished helper/package profiles and actual finished GPU acceptance
      remain required. Local C/C++ cache hits are measured;
      the existing Rust wrapper opt-out remains explicit.
      The prepared isolated worker transport now passes12 real process cases and an actual Dart FFI
      matrix:64 retained worker statuses despite25 external supervisor reaps; the original runner loses64.
      These are source-only transport checks. Native HIP, Cargo/consumer wiring, package delivery and
      mutation-registry checks remain open; no installed-bridge or finished-package proof follows.
      Nine native executable/fake-HIP checks now prove expected cleanup/error exits and a17-byte
      LSan negative control through the real worker wait, with all controls inside the live Dart scope.
      This proves no real HIP/GPU. The actual default-seccomp VM probe passes, and the report-gate
      mutation bites against a green suite. Shared pinned Dart/cache preparation is now wired to
      both source-CI jobs and isolated bootstrap; existing PE tools already supply Rust/Cargo.
      Fresh provisioning/hosted-CI proof is still required before claiming the complete CI closure.
      **Rust packaging replay 2026-11-11:** prepared shared plugin/license and Cargo-helper proofs,
      original plus loader-renamed helper protection and explicit launcher-path G6 now produce actual
      TAR, DEB and AppImage in accepted ROCm index `4e76aa2a75e1…`. Finished verification remains red:
      native core `0083593fe853…` matches that image's CPU wheel only after target stripping, while
      GPU packages require the wheel's original bytes. No stripped-core exception or GPU result is
      claimed for that initial attempt. The follow-up replay restores uniquely matched original wheel
      bytes (`4178745408d1…`) and passes the unchanged strict checks for actual TAR, DEB and AppImage:
      original core/notices, image-identical plugin/full license tree, exact Cargo helper and locked model.
      The finished TAR's CPU zero-image smoke passes; this is not cats/GPU parity, clean-host installation
      or an image-acceptance receipt. Those checks and default-tip integration remain open.
      The complete older `eb3ca33d` source replay also remains red: 4844 of 5020 mutations bite,
      176 unmutated baselines and 11 script suites fail; focused follow-ups do not replace a full replay.
      **Tensor diagnosis 2026-11-12:** the prepared Rust CLI records each actual model input and
      first output before detection postprocessing. On the RX9070XT all four CPU/MIGraphX inputs
      are byte-identical (`1x3x640x640`, SHA256 `a7a7689f3ab4bd52ef0169387a3ac97a8d757d9bda9d252f149c490724ffacad`);
      both providers repeat their raw output bytes, and each GPU run has a MIGraphX operator.
      CPU/GPU output already differs before postprocessing, and the unchanged strict detector
      comparator stays red. The reusable tensor summary validates evidence/input identity and
      grants no numerical or provider acceptance. This diagnostic replaces only the executable
      in a preserved package closure; internal operator cause, finished-package and full consumer
      acceptance remain open. Direct array errors include row reordering and are not box displacement.
      Direct native C-API replay now consumes that saved input without Rust or detector postprocessing.
      Old and new explicit core/plugin pairs produce identical CPU outputs and identical GPU outputs
      under the same new-package loader/library closure and host ROCm. Each pair completes two runs
      per provider with per-run operators; class-15 score delta remains `0.06410074234008789`, above
      the unchanged `0.05`. This does not replay an entire old image, identify an internal operator
      or grant parity. The preserved native builder shares SDK lifetime/cache/toolchain helpers;
      SDK-free transport tests and tiny-model controls do not replace actual finished consumers.
      Intermediate-tensor preparation now inventories the original model and can expose one known
      float output in a separately hashed diagnostic copy, retaining original outputs and exact node
      and initializer bytes. Schema-double tests do not prove ONNX parsing or inference. Exposed
      outputs can alter fusion; actual intermediate probes do not replace original-model parity,
      and an internal operator cause remains unproved.
      A reusable host tensor-pair driver now replaces inline CPU/GPU/profile/summary loops,
      retaining explicit loader arguments, raw failures and per-run profiles. Protocol fixtures
      prove transport only; they do not establish numerical or finished-consumer acceptance.
      **Padding diagnosis:** an independent negative-input zero-Pad/MaxPool case with the Pad also
      exposed gives correct CPU values but incorrect default MIGraphX border values; disabling only
      eliminate_pad restores the GPU result. The same explicit diagnostic control restores the
      original model's failing raw confidence near the CPU value, with operators in both GPU runs.
      The narrow MaxPool guard compiles against the real SDK: the original numerical case fails,
      and all six patched upstream tests pass. Selectively loading that compiled source on the
      actual GPU restores the tiny result and the unchanged original model's failing raw score
      (delta 0.00003954768180847168), with repeated bytes and per-run operators. This explicit
      preload is a diagnosis, not the shipped backend. The normal Linux GPU producer now retains
      the apt SDK and invokes the complete corrected source stack with selected Python/pybind11,
      fresh narrow imports, compiler/source caches and shared source-first runtime publication.
      A real producer rebuild, selected-byte loader proof, complete binary licence review and
      all ordinary finished-consumer/image receipts remain open.
      Full source-backend preparation now verifies the upstream-required rocm-cmake pin,
      selects the source-built LLVM explicitly and keeps every GPU feature enabled.
      An early SDK development-package check now preserves CK host/rocMLIR version requirements
      and fails on missing selected package metadata; this is not binary ABI or inference proof.
      Its normal producer wiring and real full backend compilation remain open.
      A preserved Linux parser-dependency builder now plans pinned static/PIC Abseil then Protobuf,
      with source/compiler/cache and original-notice controls. Its genuine isolated build/install and
      byte-identical warm replay now pass; backend configuration/normal producer wiring
      and all ordinary finished-consumer/final-image receipts remain open.
      Actual preparation now installs the required CMake tools and msgpack exports,
      selects source LLVM and HIP, then refuses missing Protobuf development files.
      No full backend configuration, backend installation or image acceptance has passed.
      **Step 3 (in source 2026-11-08, owner: "sofort komplett, inklusive Entfernen"):**
      `30-build-native-amd.sh`, `--use_migraphx`, the `onnxruntime-migraphx` wheel and the two MIGraphX patches are
      gone; the rocm variant has no ORT GPU build, the plugin builds over the CPU prefix, the wrapper's app venv
      takes the CPU `onnxruntime` wheel, and the runtime smoke fails an image with `libonnxruntime_providers_migraphx.so`.
      AMD Python bundles carry the plugin beside the chain core (`capi/libmigraphx-ep.so`, proved against the image's
      module) and require `MIGraphX` in the self-test's `registered_plugin_eps`
      ([python-app-bundles.md](docs/python-app-bundles.md#linux-gpu-bundles)). **Proof attempt 2026-11-08:**
      `rebuild-sequence-36`, run `20261108-161535-562db2ce`, passed media and android, then failed the wrapper
      at its stale in-tree `MIGraphXExecutionProvider` assertion. The app-venv probe now loads the selected plugin
      and checks both factory exports; registration and inference are separate hardware checks. **Removal proved
      2026-11-09:** runtime run `20261109-081137-973f29cc`, clean hub
      `7f97f31c122241a6eea8ba62229bbbc56c00444c`, built amd64 wrapper
      `sha256:e9fc824e6129670a06a4e81980676e4d7a1effb3013726f844cd12d5d097c55f`.
      Its index `sha256:4e76aa2a75e104570794be965034bcc3276bb5ba78c98ab863659ed6630ca8de`
      passed all six default consumers (`linux/amd64`), receipt
      `logs/image-acceptance/20261109-081137-973f29cc/receipt.json`; all log hashes match and an independent
      post-run engine query found none of its acceptance containers. The exact index is now `:latest-rocm`,
      with its amd64 platform retained. This fresh proof supersedes the older plugin-plus-in-tree wrapper
      for the removal; it does not prove new hardware inference. Done when the four AMD packages pass
      parity on the plugin (step 2).

**Owner follow-up, queued for after normal rebuilt-backend and finished-app parity validation:**
Check current upstream for existing fixes, then prepare a focused ROCm/AMDMIGraphX PR for
`001-preserve-zero-pad-maxpool.patch` with a minimal reproducer, expected/actual results and
regression test. Prepare separate onnxruntime/onnxruntime-ep-amdgpu PRs for the node-compute-info
and kernel-registry lifetime fixes, each with its relevant evidence. The Python-selection patch
needs a general upstream design; project build/cache/pinning scripts stay local. Remove local
patches only after verified upstream fixes reach the selected version. This queued work does not
interrupt active builds, replace CON231/CON233, or change publication approvals and holds.

- [ ] **CON232 — move the QNN EP to Qualcomm's plugin EP (`onnxruntime-qnn`)** [M, ★★]. Owner decision
      2026-11-08: now, both lanes. **Linux in source 2026-11-08:** arm64 builds the fork at v2.7.0 from its pinned
      tarball with `--ort_home` over the chain prefix, ships `/usr/local/lib/onnxruntime-ep-qnn` (module, QAIRT
      backends, licences, provenance), sets `ORT_QNN_EP_ROOT` on arm64 only, drops the in-tree EP from the ORT CPU
      build and GenAI, and gates it (verify stage, census root, runtime probe; [qnn-linux.md](docs/qnn-linux.md#the-plugin-ep)).
      **Proved in the published image 2026-11-08:** `:latest` arm64 = `sha256:19b99d3f4d02…` (seventh proof chain, run
      20261108-131033, hub 118c5425) carries `/usr/local/lib/onnxruntime-ep-qnn/lib/libonnxruntime_providers_qnn.so`
      (4.4 MB, fork v2.7.0, QAIRT 2.51.1, 48 backend libraries) with `ORT_QNN_EP_ROOT` set and no in-tree QNN provider in
      the CPU prefix; runtime smokes passed on all three arches, and the acceptance receipt passed for all six
      consumers on `linux/amd64` only (the default plan). It does not prove arm64 or riscv64 consumer checks. Still done
      only when the Windows arm64 bundle ships `onnxruntime_providers_qnn.dll` the same way
      (Windows session, after its `:winarm64` publish), and the consumers register it through CON231 step 2's code
      path. **Not proven on hardware** on Linux (no Qualcomm Linux device in the fleet); the Windows side has the
      Snapdragon X for the on-card parity run.
      **Windows in source 2026-11-08:** amd64 and arm64 build the same fork in the ORT RUN (`Build-OrtQnnEpFromSource.ps1`,
      `-Donnxruntime_ORT_HOME` over the chain DLLs), ship `C:\runtime\lib\onnxruntime-ep-qnn` with `ORT_QNN_EP_ROOT`, drop
      the in-tree EP from ORT and GenAI, and gate it (foreign-core and export checks, census root and reference dir,
      smoke file contract; [windows-cross-builds.md](docs/windows-cross-builds.md#the-qnn-plugin-ep)). `:winarm64` ships it
      since 2026-12-15, and on 2026-12-27 its detector session ran on a Snapdragon X's NPU. Left: the consumers.

- [ ] **CON233 — move every EP with a plugin to it, CUDA and TensorRT included** [L, ★★].
  - The LLVM/FT source descendant `a4741df7` retains the original historical GPU-profile hashes and validates the later package fixture; targeted20/all26/normal2 pass, and its complete6573/all42 source run remains open. The separate GNU_UNIQUE compiler-planning profile checks this exact lineage, compiler6 reference fingerprints, all seven input deltas and unchanged GNU closure. New and earlier profile controls and actual mutations pass; HOST qualification, actual compiler/SDK/descendant rebuilds, all lanes/full FINAL/Rust-first finished GPU and complete licences remain required.
  - The isolated host selector now targets runtime `2aa1a778` and its own 6,512-entry/all-default-groups source proof; an older wheel-context receipt cannot qualify the smoke-export repair. Original Android8c/native108/Media86, exact app, normal disk admission and cleanup remain required. A targeted host receipt proves no runtime/FINAL or finished GPU result. Runtime6 and Runtime7 failed on final unpack after base/package/serial smoke passed; retain both failures and E30. The successor host profile requires max(300 GiB, parent plan bytes) before allocation and records that selected requirement; qualification and sufficient fresh headroom remain necessary before another attempt. All six lanes, Rust-first finished GPU checks, other consumers and full binary licences remain open.
  - **Runtime5, 2026-11-15:** Base 244 s/status 0 and package 938 s/status 0; concurrent smoke and wrapper both failed after 310 s with explicit ENOSPC in separate native context materialization. Six actual autonomous keep-100 receipts survive; the third recovered 63,756,185,600 bytes while the producer was live, before package completion. All actual cleanup/query verdicts and resource logs remain preserved. Terminal idle cleanup recovered 93,190,426,624 bytes with every cachemount and image held. The next host profile adds the existing full serial-smoke choice and fixes failed/PID0 guardian sealing; a bounded complete FINAL consumer launcher and persistent recipe generator have independent source controls, with exact source qualification/normal hooks still required before use. The failed old seal remains failed evidence. No Runtime6 or actual FINAL receipt yet; all six lanes, finished Rust-first four-app parity/profiles, original 0.05 tolerance and complete binary licence closure remain required.
  - **2026-11-15:** Actual Runtime4 completed base (251 s, status 0), then package import failed (762 s, status 1) with explicit `no space left on device` extracting the GCC AArch64 `lto-dump`; the final wrapper never started. Full logs, resource samples and successful invocation-owned cleanup/independent absence are retained. Large regular-layer reclamation occurred after failure and proves no successful import. A new bounded storage guardian has synthetic lifecycle/type-scope controls and actual gate mutations; source qualification and a real later run must establish its operational result. Authorized idle cleanup of two obsolete published Android copies reclaimed 32,855,150,592 bytes with every cachemount and unselected image preserved, restoring the normal reserve. Runtime5 has not started. Fresh admission, actual FINAL six-consumer receipts for all six lanes, finished Rust-first application parity/profiles and complete binary licence closure remain open.
  - Repair `ec3be185` passes its complete 6,507-mutation/all-42-group/623-suite source proof. Actual Runtime3 through qualified host `cab2d209` completed base (280 s, status 0), then failed package import (791 s, status 1) during layer extraction; the clipped error does not prove ENOSPC. Its wrapper never started. Producer cleanup and an independent absence query passed; terminal idle cleanup restored the normal disk reserve while retaining all 42 compiler/source cachemounts and 49 image identities. The prepared local FINAL mode retains all six canonical consumers and exact completed-producer/image bindings; its fixtures are not actual acceptance. Runtime/FINAL, the other Linux lanes, finished GPU apps and complete binary licences remain open.
  - Runtime2 from original `8c4e13b0` completed base/package but failed because the digest-qualified wheel-context key reached the registry. The qualified runtime-source selector requires repair `ec3be185` and its own complete source proof, preserving original Android source and native ancestry separately. Both tiny real BuildKit comparisons remain unaccepted because their original-source controls hit mirror HTTP429; candidate marker copies do not close runtime/FINAL acceptance. An ordinary runtime independently grades the actual wheel delivery through all normal gates.
  - The ordinary ROCm amd64 source `8c4e13b0` passed its complete 6,246-mutation/all-42-group source proof and completed GPU, Media and Android. Media's actual native/GIL/FT and both Asyncify+JSPI factory replays passed; its native export matches all 43 GPU ancestors. Android manifest `16166523443a…` completed and its sealed native export matches all 86 Media ancestors across 108 layers. These are component proofs, not FINAL or hardware acceptance. The first runtime launch refused an unsupported bare-manifest tag source before starting a unit; the isolated host selector follow-up retains independent immutable checks. Ordinary runtime/FINAL six-consumer acceptance, all other Linux lanes, complete binary licences and finished Rust-first/four-consumer parity and profiles remain open.
  - The exact SQLite-loader production source `8c4e13b0` now passes all 6,246 actual mutations, all 42 default preflight groups and 617 suites/32,480 assertions. Its complete receipt is sealed/stopped with cleanup and independent container absence. Separate host tools `158daf7f` pass 122 affected mutations, 26 quality groups and 16 normal-hook controls, plus the actual read-only GPU4 selector check. The owner then authorized autonomous local container cleanup: four obsolete published SDK/NVIDIA-Android copies were removed only after exact immutable registry/config readback, freeing 121,229,893,632 bytes while retaining all 12 cachemount IDs and all 46 unselected image records. Fresh ordinary admission passes at 292,339,486,720 bytes against the unchanged 193,273,528,320-byte floor, and the single repaired ordinary GPU5 now completes from exact production `8c4e13b0` and original compiler6/SDK4, including all seven real entry-library loads. Its local manifest is `sha256:a28498addfac…`; the native OCI receipt rehashes all 43 layers and matches all 41 SDK descriptors/diffIDs with raw export/extractor statuses zero and stopped unit. The reader retains the complete outer RUN's zero-byte log; final cache counters are 5,244 hits, one miss and eleven unclassified errors. Subsequent authorized idle regular-layer cleanup frees another 58,852,618,240 bytes while preserving all 12 cachemounts and 47 image identities. The single normal ROCm Media unit is now running with both required Wasm flags after fresh 235,083,415,552-byte admission. Native/GIL/FT, both actual Wasm modes, final images and finished consumers are still unaccepted. Preserve the failed original GPU4, E30 and every existing receipt; a successful source proof or cleanup does not close the remaining build/runtime criteria. All six runtime lanes, both actual Wasm modes, full binary licences and finished-consumer parity/profiles remain open. See [current loader evidence](docs/linux-accelerator-images.md#source-backend-entry-library-loads).
  - The preserved GPU-to-Media host tools now use the immutable local manifest ID that the actual Docker-loaded GPU image resolves, independently checking its config and manifest against the tag lookup. The real read-only GPU4 selector replay passes; no native GPU export or Media build follows from it. The repaired production source remains separate, and native blob/SDK ancestry, mandatory disk admission, original licences, both actual Wasm modes and final consumer/hardware acceptance remain required. See [local selector resolution](docs/failure-modes.md#local-docker-loaded-gpu-image-does-not-resolve-by-repositorydigest).
  - Ordinary local GPU4 completed from `7a7b23d2` after its complete 6,231-mutation/all-42-group source proof, but its actual core load fails on an existing, unregistered `librocm_sysdeps_sqlite3.so`. The isolated repair adds that exact directory discovery and requires all seven selected entry libraries to load after publication/ldconfig. A genuine unchanged-image control fails and a disposable corrected-publisher replay passes, with independent cold core/GPU mappings matching the original install hashes. The original GPU4 image remains unchanged and unaccepted. The later qualified GPU5 rebuild and verified native export are recorded above; full licences, all six Media/runtime lanes, both actual Wasm modes and finished-consumer parity/profiles remain open. See [the loader failure](docs/failure-modes.md#migraphx-core-cannot-find-rocm-sqlite) and [gate scope](docs/linux-accelerator-images.md#source-backend-entry-library-loads).
  - Ordinary ROCm GPU3 on 2026-11-14 passed the real offline HIP gate, all rocMLIR targets and all 736 backend build/install steps, then failed staging on repeated CMake manifest rows. The isolated repair coalesces exact rows and validates public/private library layouts, preserving file/ELF/notice gates and source-first loading. No GPU image or consumer acceptance passed; all six Media/runtime lanes, both actual Wasm modes, full binary licence closure and finished-consumer/profile proofs remain open. Terminal logs/counters and the sealed read-only reader are under `logs/test-results/webgpu-registration-20261110/hip-object-format-20261114/gpu-rebuild-1/`.
  - Genuine isolated Linux Abseil/Protobuf builds now pass: 975 installed files, 94 static archives and original Abseil/Protobuf/utf8_range notices. The repeat has 651 compiler-cache hits, zero misses and one classified negative C++20 feature-probe cache error; every installed byte matches the first run. External target/API checks, rocMLIR/full-backend builds and ordinary image/consumer acceptance remain open.
  - Actual parser component builds have a bounded launcher mode with two readonly original archives, the canonical disk probe and an exact 180GiB byte floor before freezing. Transport/negative controls do not prove a successful vendor build, ordinary Docker/runtime integration or finished consumer/image acceptance.
  - One preserved source-stack entry now resolves all seven pinned archives, rechecks cache hits and orders parsers, CK/API, rocMLIR, SDK and the full backend. The real retained archive cache has seven verified hits without fetching; actual vendor builds, Dockerfile/runtime-prefix wiring and ordinary finished-consumer/final-image acceptance remain required.
  - CK host source builder now follows the exact MIGraphX requirements pin and codegen project, with original notice and shared ROCm-CMake/cache transport; actual CK/rocmlirTriton/full-backend integration and ordinary final-image/consumer proofs remain required.
  - The full rocMLIR package builder now compiles the genuine pinned vendor target and validates its cache plan. Cold/warm installs retain 2,272 identical files and 44 original notices; the real external host C API passes. Warm cache: 3,169 hits, one successful coverage-probe miss, seven classified negative-header errors and two negative compiler checks. Full backend, binary licence review and ordinary final acceptance remain open.
  - The external rocMLIR CMake/C-API probe passes against both real vendor installs, requiring exact API6, selected original headers, MIGraphX dialect, migraphx-to-tosa pipeline and unchanged inputs. Its fixtures remain separate; GPU execution and normal final acceptance remain open.
  - The repaired base source 8e79becb passes its complete Linux preflight: 593 suites, 32,093 assertions and all 5,620 actual mutation IDs, with cleanup and independent container-absence proof. Later source-image integration still needs its own validated delta and real image/consumer evidence.
  - The complete MIGraphX stack is now called by the normal AMD GPU producer after exact selected-Python pybind11 setup. The declared host-prepared 76-file context shares its core selection with the SDK; deterministic staging and the shared GPU/runtime publisher retain cache drains and raw failures. Environments prefer the source prefix; actual BuildKit cache isolation remains to measure. Actual backend/image construction, selected-byte precedence, complete binary licence review and ordinary finished-consumer/final-image acceptance remain open.
  - The permanent selected-context cache probe passes all six actual SDK/AMD solves on clean local2006ae77: cold execution, unselected-change cache reuse and exact new bytes after an equal-length selected edit. Full receipt-SHA/files namespaces, validated host key forwarding and exact production selectors retain deterministic zero mtimes and raw phase statuses. Source QA passes229methods/135affected actual mutants/26qualitygroups; all5782anchors apply. This proves selected-script transport only. The original flat actual-2 remains RED: its SDK cold/unselected steps passed, but selected delivery read the old5081-byte receipt; AMD was not reached. Preserve both runs. The ordinary new base now builds successfully and its exact native OCI export is checked. Its corrected actual bootstrap cache probe passes4compiles/2hits/2misses with zero uncached labels and a matched actual container manifest; the old contradictory diagnostic remains retained. Counter fixc148de3d passes229methods/7counterassertions/all5affected actual mutants/26qualitygroups and unchanged normal hooks. The compiler admission correction below now owns the current SDK prerequisite; normal backend, binary licence and finished GPU/final acceptance stay open.
  - The ordinary compiler completed and its native OCI ancestry matches the checked base, but actual defaults exposed distro Clang23.1.6 instead of source23.1.5. Fixed source `b7fab2ed` passes297Pythonmethods/all75affectedmutations(20new)/26qualitygroups/16normal-hook samples. An actual digest-bound replay selects23.1.5 for bothClangaliases while all4GNUaliases retain16.2.0/v3/generic. The corrected normal compiler solve reuses both expensive source RUNs; fresh image qualification, SDK and full backend remain open. Its complete frozen-source preflight passes all42groups/all5844mutations and602suites/32207assertions; this predates the later native-loader correction. Preserve the failed default-selection image and receipts. Actual previous source GNU/LLVM cache hits were2873/585; GNU186cacheerrors remain unclassified despite zero failed S3 writes. The original GNU RUN configures its error-log path under disposable /tmp; whether it created a file is unproved, and the preserved compiler2 image has no log. Phase diagnostics were not retained, so their cause stays open. Preserve raw counters/error evidence before the next naturally executed media RUN exits; do not force a cached compiler rebuild to relabel old counters.
  - The rebuilt b7 compiler passes six compiler aliases but still selects 153 of 157 native LLVM utilities elsewhere; default llvm-config reports23.1.6 instead of source23.1.5. Local source c215635d moves the complete native bin tree behind Python/GNU after the expensive builds and adds a baked host-native gate. Source304methods/47actualmutations(14new)/26qualitygroups and16normal-hook controls pass. The real original gate fails1; an explicit candidatePATH selects all157tools/config23.1.5 and preserves allGNUdefaults. This is replay, not new-image admission. All150boundfiles and Dockerfile bytes through GNU/LLVM/Rust/Python match b7; the next canonical solve still needs actual cache evidence and the unchanged180GiB admission. At that checkpoint the owner was asked to free disk; the later standing authorization permits canonical regular-layer cleanup while retaining the original admission floor. Corrected image/OCI/SDK/full-backend and finishedGPU/final acceptance remain open.
  - Source6412e572 additionally fixes global LLVM loader precedence through the shared late native/runtime publisher. The schema2 gate reads each real ELF SONAME rather than assuming the llvm-config linker alias is a cache key. Source309methods/all102affectedmutations(20new)/all26qualitygroups and16normal-hook controls pass; the committed patch exactly matches the tested snapshot. Actual digest-bound replay over f435 first fails the gate and loads distro LLVM, then passes157native tools/sixcompiler defaults and loads the source library with its exact SHA256. This is a disposable replay, not rebuilt-image/SDK acceptance. All150expensive bound inputs remain equal to b7; actual next solve cache evidence is still required. The complete frozen6412 source preflight now passes all42defaultgroups/all5878actualmutations and603suites/32234assertions. Its successful LOADED terminal was saved before stop; raw0, canonicalcleanup0 and independent successful enginequery/ownedabsence are preserved. The later ordinary compiler and first SDK outcomes are recorded next; its complete source proof remains distinct from image and consumer acceptance. Fresh all-lane factory/final-image and finished-consumer GPU receipts remain open.
  - The ordinary 6412 compiler now completes as local manifest `sha256:c377f2c1e55b03c610b5b4140fd30f216bb8b615bdcc465f3abcbc06449a0227`; actual default and SDK-login qualification passes all157 native tools, six compiler aliases and bare-soname source LLVM loading. Its exact native OCI rehashes all26 layers and matches the original12 base layers and diffIDs. GNU/LLVM RUNs execute: actual hits12389/11108, misses2129/5272, errors186/0 and zero failed S3 writes; GNU errors remain unclassified, and Rust/Python have no final cache-stats proof. The first ordinary amd64 SDK then fails raw1 because materialization deletes the native LLVM prefix, leaving clang unreachable. The isolated repair e7ca4436 restores selected-prefix aliases and retains foreign-target build-host tools; 67 filesystem assertions, all24affected actual mutants(8new), all26qualitygroups and16normal-hook controls pass, with exact tested/committed patch equality. Three real disposable C377-parent replays for amd64/arm64/riscv64 preserve original target/host Clang hashes and pass the native157tools/sixcompiler defaults/sourceLLVM loading in default and SDK-login shells; all three cleanup and independent-absence receipts pass. These are materializer replays, not completed SDK or target ABI acceptance. The exact e7ca complete5886 preflight now passes all42groups and604suites/32301assertions, with strict exact-ID sealing, successful loaded terminal before stop, cleanup0 and independent owned-container absence. Fresh repaired SDK/full backend, all-lane final runtime and finished-consumer acceptance remain open. Standing permission covers canonical regular-layer cleanup only; cachemounts/images and the180GiB guard remain protected.
  - Actual SDK2 passes the repaired materializer and Vulkan install, then fails raw1/inner127 because the architecture wrapper selects `/usr/bin/clang-23`, whose LLVM symbols do not match the source loader winner. The parent compiler's native-tool/default/loader proof remains at its declared scope. Isolated repair publishes wrappers after source building, selects the existing native source prefix before the versioned bootstrap and refuses incomplete prefixes; native LLVM includes the host plus configured cross CPU backends, while foreign target-native trees remain narrow. Both Clang wrapper drivers now receive exact-version and real target object/link/QEMU smokes. The c486 fixture49assertions and24newactualmutants cover source selection, backend lists, wrapper dispatch, installation order and raw failures; a follow-up adds explicit build-host wrapper dispatch outside the foreign-target loop (fixture50assertions and one additional mutant); new-source full validation, fresh compiler/image/OCI and ordinary SDK/full-backend/finishedGPU acceptance remain open. Canonical keep95 cleanup ran only while idle and preserved75cachemount IDs/all40image identities; the100GB mid-build knob minimum and exact180GiB build floor stay unchanged.
  - A separate AMD GPU environment follow-up retains the qualified inherited GNU/source-LLVM PATH before distro/vendor compilers while keeping source MIGraphX first and HIP tools available. The existing AMD ENV would reintroduce the distro LLVM directory after SDK qualification. Exact-expression executable fixtures and mutations cover this boundary; the3154 compiler/SDK producer stays frozen, and the GPU source still requires its own complete proof and actual image/consumer acceptance.
  - Linux Python discovery now selects the pinned interpreter/config/headers and extension ABI rather than stopping at 3.14; the plugin resolves HIP independently of the source prefix. Original-selection refusal and a real tiny 3.15.2 binding are proved separately; full backend, production wiring and ordinary GPU/image acceptance remain open.
  - Genuine rocmlirTriton cold/warm builds complete offline with vendored LLVM/MLIR/LLD/Triton; 44 original source texts match policy and source. Selected-target binary licence review, normal source-backend integration and final consumer/image acceptance remain open.
  - An external CK CMake target now links and its real GetHeaders API returns the exact selected original header. Normal SDK integration, rocmlirTriton/full backend and ordinary finished-consumer/final-image evidence remain open.


      **Owner decision 2026-11-08, superseding the triggers below:** every EP that has a plugin moves, at its newest
      version, and the in-tree paths go. Second decision the same day ("sofort komplett, inklusive Entfernen", both
      lanes): no consumer-first order; the removals land now and consumers lose their GPU EP until they register.
      **Linux in source 2026-11-08:** the ORT GPU build adds `onnxruntime_BUILD_CUDA_EP_AS_PLUGIN=ON` and asserts the
      module's exports; the TensorRT EP is the plugin (`37-build-tensorrt-plugin-ep.sh`, `ORT_TENSORRT_EP_ROOT`, four
      seeded git dependencies, G2 + census + runtime verdicts; built in the nvidia android image in 97 s); the in-tree
      TensorRT and MIGraphX EPs are gone (CON231 step 3). The Python packaging lane drops the venv TensorRT provider
      ([accelerator page](docs/linux-accelerator-images.md#the-cuda-plugin-ep),
      [contract](docs/consumer-image-contract.md#nvidias-plugin-tensorrt-ep)). **Open on Linux:** the WebGPU EP as
      `onnxruntime_WEBGPU_STATIC_PLUGIN` (re-keys every CPU ORT build, so every media stage on three arches: its own
      chain), and detector parity on `TensorRTPluginExecutionProvider` on a card.
      **Source preparation 2026-11-10:** native CPU/NVIDIA and their free-threaded wheels select the pinned
      `--use_webgpu static_plugin` mode with external Dawn and require the actual configured flags. Asyncify
      and JSPI select the same plugin ABI with Emscripten's integrated Dawn, check their configured modes
      and use shared artifact cache epoch `-wgpu4`. These are source/fixture gates; actual builds and runtime
      registration for native and Python linker products, all affected default/ROCm/NVIDIA media stages
      and new acceptance are still open. Native/GIL and FT build boundaries now preserve separate
      configured-mode/product hashes in `ort-webgpu-build.json`; canonical wheel repair adds checked delivery
      mappings while preserving compiled code/data and dynamic symbol identity. These are source/fixture
      proofs. A preserved Python gate now checks the imported GIL/FT extension against a completed delivery
      and probes factory unregistration with its precise negative control; the image smoke and actual FT-store
      interpreter invoke it. The native C API probe is now compiled per CPU/NVIDIA prefix with the core's
      configured target compiler and shared cache helpers; its runtime phase checks each core directly,
      rejects legacy WebGPU and retains registration/negative/cleanup controls. Fixtures use stub Python
      bindings and a fake C ABI; actual native/Python factory registration in the image matrix and image
      delivery remain open. A prepared reusable media replay selects collected wheels through completed
      receipts, keeps isolated native/GIL/FT processes and retained raw logs, and refuses incomplete verdicts;
      its synthetic controls are separate from actual image execution. The 2026-11-12 local default-amd64
      media replay (index `b6b654b62f92`) passes native/GIL/FT factory and precise negative controls,
      including disabled-GIL checks; other products and final consumer acceptance remain open.
      An actual FT-store replay exposed a missing NumPy dependency and default discovery selecting an
      unbuilt GPU tree. Runtime discovery now shares the strict delivery predicate; FT dependency
      provisioning now has a prepared separate pinned offline NumPy pool; source-build/target execution
      and full final-image replay remain open, with both failed controls preserved.
      WASM source now prepares per-flavor configured/product receipts, checked shared-cache source/configuration,
      direct-recipe and full-payload identities, and strict failure propagation through ORT_WEB_REQUIRED=1.
      A linked-core mode now reuses the native C API controls in each actual WASM target, with a deferred
      CMake hook, strict Node driver, source/product/loader-bound factory receipts and a fresh two-flavor
      replay command. Cache epoch `-wgpu4` preserves the older pool. Host fake-ABI/loader fixtures prove
      refusal and transport policies only. Source commit `031569f5` passes 280 Python methods, all 131
      affected actual mutations (39 new), 26 normal quality groups and the unchanged normal hook's 16
      actual samples. The clean source's full 42-group/5824-mutation preflight now passes600suites
      and32176assertions, with successful terminal and independent cleanup sealed. Actual instrumented builds remain open. Native and WASM probe products also retain
      the Hub's exact original MIT notice, with missing/altered/linked destinations rejected.
      The historical ROCm amd64 Media build at `8c4e13b0` rebuilt both Wasm flavors and passes all five factory
      phases against one ORT revision. The retained default-amd64 Media digest passes the combined offline
      gate using the same Wasm and loader bytes. The [digest-specific evidence](docs/linux-accelerator-images.md#combined-media-factory-acceptance)
      leaves the new six-lane build and runtime matrix and hardware acceptance open. Before that rebuild, preserve the
      OpenCV FindCUDA cache repair: its bounded SBSA replay records twelve forced-repeat hits and no misses;
      the complete stage, non-x86 Torch wrapper policy and consumer Rust cache wiring remain follow-ups
      ([cache scope](docs/build-cache-tiers.md#nvcc--hipcc)).
      Windows is this hub's Windows session. DirectML has no plugin and stays. The WASM JSEP web build of WebGPU
      has no plugin, never ships and stays in-tree (exception recorded 2026-12-08). The evidence, with links to every
      plugin: the 2026-11-08 deep research.
      **ORT Web for OmniAccelerANT's browser port, 2026-11-27:** `linux/scripts/lib/stage-ort-web.py` stages
      JSPI, Asyncify and CPU (JSEP on request) under `ort/<version>-<build hash>/` with a manifest; it takes the
      WebGPU builds' hashes from `ort-webgpu-wasm.json` and refuses a mismatch
      ([docs-sites.md](docs/docs-sites.md#staging-ort-web-for-an-app)). In source for the next media build: the
      collector drops the loaders' `*.mjs.bak`, and ORT's `LICENSE` and `ThirdPartyNotices.txt` go beside the
      wasm. The CPU and JSEP receipts are in source (CON306). The real staging with the `ort.*.mjs` bundles runs in an amd64
      job; the Pi run had none (`--no-js-bundles`).
      **Original handoff:** `rebuild-sequence-37` passed amd64 media/android, then exited 1 on
      arm64 at 2026-11-09T08:04:35Z; the repaired recovery below supersedes that failed run.
      **Linux proof 2026-11-10 (hub `9f4e6bd2`):** the complete isolated preflight and all
      required exact-source CI passed; source and cleanup evidence is retained in
      `logs/test-results/plugin-proof-nvidia-arm64-media-2/source-proof.json`.
      Corrected ARM64 media/android recovery `20261109-194812-1056be49` completed both
      stages with actual publication at 2026-11-10T01:16:07Z. Both CUDA Python modes,
      QNN's module/export/HTP checks and the TensorRT plugin checks passed; the compiled
      free-threaded module also loaded under QEMU with the GIL disabled.
      Both local runtime wrappers, shipped-content gates and runtime-image smokes passed
      in `20261110-013045-b0a6f8cb`. The accepted index, now `:latest-nvidia`, is
      `sha256:d2df9e170fadc7f2abbc22e004b615a7f8a4f41ee9c810c4f06ad7229ecace70`;
      its remote wrappers are amd64
      `sha256:3b9cf1c6a211d5b6b9e317da4081e3510b963fd1fb94cd33326716b307b73268`
      and arm64 `sha256:33b92fa2e4e1f926fbdbd09e446ed4449f51b41376daf9ad2cf815c036565af7`.
      All six amd64 consumers passed in `logs/image-acceptance/20261110-013045-b0a6f8cb/receipt.json`;
      log/lock hashes, checked cleanup and exact remote children were independently verified.
      The unchanged ARM check compiled its first consumer, then failed GoogleTest discovery
      at 05:58Z with LeakSanitizer's fatal QEMU error; no consumer tests ran. Its failed receipt
      is `logs/image-acceptance/20261110-013045-b0a6f8cb-arm64/receipt.json`.
      **Native ARM proof:** [run 42781812889, attempt 1](https://github.com/Kataglyphis/ANTfrastructure/actions/runs/42781812889/job/129713397881) passed all six consumers
      on `ubuntu-26.04-arm` using the same immutable image, producer hub and complete original plan.
      The preserved original receipt is
      `logs/image-acceptance/20261110-013045-b0a6f8cb-arm64-native-42781812889-1/receipt.json`
      (SHA-256 `273d04ddb2ad00c0aeada936a969682cb85c14dcaaa002be5b520a08b6469359`). Artifact 13747964666
      matches `sha256:065c3aee5798015d690ff29cbe69215515a585c0af45ca690484bf90dc6ecf1d`; source snapshots, log/lock hashes,
      all twelve checked cleanup records and the final empty remote engine query were audited.
      Actual logs prove 215 C++ tests with no skips, 875 Rust tests with none ignored/filtered,
      all three Flutter consumers and the WebDavClient contract. Canonical promotion and
      independent public readback at 2026-11-10T09:09:51Z preserve amd64 and arm64.
      The failed QEMU receipt remains diagnostic evidence; [diagnosis](docs/failure-modes.md#arm64-ctest-discovery-ends-with-leaksanitizer-has-encountered-a-fatal-error).
      No physical GPU inference is established. The earlier failures and compiler/cache
      regression controls remain in CHANGELOG and `logs/test-results/plugin-proof-nvidia-arm64-media-1/`.
      **Windows, owner 2026-11-08 ("Windows sofort komplett"): steps 2 and 4 landed in source together.** CUDA is the
      plugin build, the in-tree TensorRT EP is gone, and `Build-OrtTensorRtEpFromSource.ps1` builds the TensorRT plugin
      with SHA256-pinned seeds ([windows-cross-builds.md](docs/windows-cross-builds.md#the-cuda-and-tensorrt-plugin-eps)).
      **Windows evidence 2026-11-11:** the complete default NVIDIA chain at `a4d31ea5` passes all normal stages,
      publish gates and 319 smoke assertions without image publication. Fresh checks of that exact private image
      prove five correct runs each through CPU, CUDA and the TensorRT plugin, with matching provider profiles,
      CPU fallback disabled for GPU checks and unchanged runtime hashes. DirectML separately passes five runs
      on the independently checked NVIDIA adapter, with matching image-wheel/DLL provenance before and after.
      This supersedes the failed `6737933a` TensorRT attempt; its comment-preserving repair and negative controls
      remain in source. **Open on Windows:** consumer adoption through the step-3 helpers and each consumer's
      own model/device acceptance. The host probe covers its numerical fixture and exported runtime, not every
      model or supported GPU ([host and runtime limits](docs/windows-build-resources.md#gpu-acceleration-in-containers-directml-on-the-host-gpu)).
      The precedent is complete for TensorRT RTX: NVIDIA's plugin
      ([NVIDIA/TensorRT-RTX-EP-ABI](https://github.com/NVIDIA/TensorRT-RTX-EP-ABI), since ORT 1.23), the ORT docs
      deprecate the built-in EP, and microsoft/onnxruntime#32276 (merged 2026-10-28) removed it from `main`; eight
      releases from plugin to deletion. We never built TRT RTX (GenAI `USE_TRT_RTX=OFF`), so nothing to do there. The
      classic TensorRT EP we build in-tree (`30-build-native-nvidia.sh --use_cuda --use_tensorrt`, Windows
      `Build-OnnxFromSource.ps1 -Donnxruntime_USE_TENSORRT=ON`) is NOT deprecated as of 2026-11-08: `--use_tensorrt`
      carries no warning in `build.py`, the 1.30/1.31 notes mention TensorRT only in fixes, and the plugin
      ([onnxruntime/onnxruntime-ep-tensorrt](https://github.com/onnxruntime/onnxruntime-ep-tensorrt), "migrated from
      the in-tree EP", ORT >= 1.23, TensorRT 10/11, Linux and Windows) has no release and lives in the ONNX Runtime
      org, not NVIDIA's. CUDA stays in-tree with a parallel "CUDA Plugin EP" release from the same tree (v0.3.0 with
      1.31). **Start when** one of: the TensorRT plugin publishes a release or moves into NVIDIA's organization;
      `--use_tensorrt` or `--use_cuda` gets a deprecation warning or a release note deprecates the in-tree EP; the
      CUDA plugin EP becomes the only CUDA provider shipped. **Do:** as CON231 (pinned source build with seeds, G2
      gate, census entry, `ORT_TENSORRT_EP_ROOT`), against the image's TensorRT 11 runtime files only
      ([TensorRT 11](docs/linux-accelerator-images.md#tensorrt-11)), on the five `CUDA_ARCHITECTURES`; prove with the
      detector parity on `TensorrtExecutionProvider` on a card of each supported major; then drop `--use_tensorrt`
      and, if the CUDA plugin is the only CUDA provider by then, `--use_cuda`. Consumers already register plugins
      after CON231 step 2.

- [ ] **CON239 — mingw and the `x86_64-pc-windows-gnu` target in `:latest`, for a Windows type check on a push** [S, ★].
      `gcc-mingw-w64-x86-64` was declined on 2026-11-03, as about 600 MB in every image
      for one lint step ([`image-decisions.md` § Deliberate — not gaps](docs/image-decisions.md#deliberate--not-gaps)).
      New since then, from the audit of 2026-11-12: OxidANT's `scripts/linux/clippy-windows.sh` is no
      drop-in lane step, because it installs mingw with apt and adds the target as root, and the lane
      container runs as uid 1001. Of 43 OxidANT commits to Windows-lane paths since 2026-10-16, 24 carried
      no Windows token and were built on Windows by a later commit, about a day later in the median. The
      step itself is a type check on the GNU target, not proof of the MSVC lane, and costs about 5 minutes
      a package. If the answer changes: the package and the Rust target in the package stage, a smoke line
      for each, and one `clippy-windows` step in OxidANT with its minutes measured.
      **Owner decision 2026-11-17: take it.** mingw (`gcc-mingw-w64-x86-64`) and the `x86_64-pc-windows-gnu` Rust target go into `:latest` amd64, and OxidANT's push type-checks that target (about 5 min a package). Update `docs/image-decisions.md` § Deliberate — not gaps in the same change.
      **In source 2026-11-17:** `select_dev_packages` asks for `gcc-mingw-w64-x86-64` by name on amd64, and
      `install-rust.sh` adds `x86_64-pc-windows-gnu` there; `docs/image-decisions.md` says so. The published
      `:latest` `abb3030d…` (revision `8634dbd6`) is built from it. Left: OxidANT's push runs `clippy-windows.sh`
      without installing (it still calls apt when mingw is missing; its uid-1001 container has no apt).
      **Smoke row in source 2026-12-07:** contract row `mingw` builds a PE with `x86_64-w64-mingw32-gcc` and runs
      `rustc --target x86_64-pc-windows-gnu` on amd64 (arm64 and riscv64 exempt). Left: the next chain's `OK mingw`.
  Owner 2026-12-08: umsetzen. In source since 2026-11-17 (`setup-package-image.sh` adds `gcc-mingw-w64-x86-64` to the amd64 image); proof is the next amd64 image build.

- [ ] **CON256 — the plugin move's open points on the hub side** [M, ★★★]. Found 2026-11-12, when the consumers
      began CON231 step 2. Read at hub d66d3909 and in AMD's source at `ORT_AMDGPU_EP_COMMIT`; nothing here was run
      on a card or in the x64 rocm image.
      (a) **A builder without a card.** `docs/python-app-bundles.md` (140-145) and `AGENTS.md` (line 110) say the
      app self-test's registration "permits a build without GPU hardware"; `docs/failure-modes.md` (2867-2869),
      `docs/linux-accelerator-images.md` (1138-1139) and `AGENTS.md` (line 111) say registration fails with HIP
      error 100 without a device, and AMD's factory does call `hipGetDeviceCount` when ORT asks for its devices. If
      the second holds, `--require-registered-plugin MIGraphX` cannot pass on a hosted runner and OrchestrANT's AMD
      bundle lane is red by design. **Seen 2026-11-13, the second holds:** in `:latest-rocm` on a hosted runner a
      packaged OxidANT registered the packaged module and got `HIP failure 100: no ROCm-capable device is detected`
      from `mgx_factory.cc:114` (run 43345664993); the request by name was refused with that text, `auto` ran on the
      CPU, and nothing hung or crashed. So the bundle gate needs another proof on a builder without a card (the
      module found, loaded and refused for that reason), and the two pages must say so.
      (b) **Which module a package loads.** The contract says `ORT_AMDGPU_EP_ROOT` first, then the bundled copy;
      `python-app-bundle.sh` (line 249) says the bundled copy "when ORT_AMDGPU_EP_ROOT is unset". In the rocm image
      the variable is set, so a package check there runs the image's module, not the packaged one, the trap the
      contract already names for `ORT_DYLIB_PATH`; in every other image it is set and empty. No order is written
      for the native packages. The consumers take a non-empty value with the file present, then the copy beside
      the core. **Written 2026-11-28:** the contract's
      [Which module a package loads](docs/consumer-image-contract.md#which-module-a-package-loads) gives the order
      the three shared helpers implement: a non-empty root alone (a missing module there is an error, never a fall
      back), else the copy beside the core in use, else no registration; a package check in the rocm image starts
      with `ORT_AMDGPU_EP_ROOT=`. A consumer resolver that falls back on a missing file differs and aligns when it
      moves to the shared helper. `python-app-selftest.py` starts every bundle and package self-test with
      `ORT_AMDGPU_EP_ROOT=`, so the hub's own checks in the rocm image register the packaged copy.
      (c) **The module's notices.** `stage_ort_runtime` copies the module alone ("the caller verifies provenance and
      licenses"), `stage-ort-wheel-licenses.py` cannot take the plugin, and no helper copies `<root>/licenses/**`
      and `provenance.txt` into a package; `docs/third-party-licenses.md` lists the plugin and its static
      dependencies for Windows only. Four consumers would each write that step. **Fixed 2026-11-28:**
      `stage_plugin_ep_notices`/`verify_plugin_ep_notices` (`ort-runtime-bundle.sh`) copy any plugin root's
      `licenses/` and `provenance.txt` to `DIR/licenses` and `DIR/provenance.txt` and prove them byte for byte, no
      link and nothing extra ([third-party-licenses.md](docs/third-party-licenses.md#a-plugin-eps-own-texts)). It is
      the one layout of every package. `ort_package_verify_gpu_tree` adds the module and containment checks; the
      older pair for native packages had no caller and is gone (2026-12-22). `python-app-bundle.sh` stages the AMD texts to
      `licenses/onnxruntime-ep-amdgpu/`, which `verify-python-gpu-package.py` proves against the image's root since 2026-12-07. The Linux module
      has its row in `docs/third-party-licenses.md`. Proved on a fixture root and on the real QNN root of the local
      `:latest` (`abb3030d…`); not run in a rocm image.
      (d) **What the card run records.** The two card records of CON231 name no placement check, and a tensor
      identical to the CPU's is also what a silent CPU fallback gives. The rerun records the profile, checked by
      `verify_ort_profile.py --device migraphx`, beside the parity result.
      (e) **Windows. Settled 2026-12-07 (CON314):** Windows consumers register `migraphx-ep.dll` beside DirectML, under
      the name `MIGraphX`, at `<root>\migraphx-ep.dll`; the contract's Windows column and `docs/windows-rocm.md` say so.
      (f) **NVIDIA.** The contract says the classic CUDA append is gone for C++ and Rust on the new image. The
      published `:latest-nvidia` is `d5d72bea…` (revision `b224ed00`, 2026-11-28), whose ORT builds CUDA as the
      plugin. Owner, 2026-11-12: the consumers move CUDA when that image is published; each has a BACKLOG entry and
      builds its registration so that CUDA is one more row. OxidANT registers it since its #191. The shared C++ and
      Rust helpers name it since 2026-12-25, which AccelerANTgine's C++ needs for its own move.
      (g) **The runner. Settled 2026-12-25:** no repository waits for one. The by-hand run is the acceptance and
      files a receipt ([how](docs/gpu-hand-receipts.md)).
      (h) **Stale text.** `docs/linux-accelerator-images.md` 322-330 still has the runtime gate checking that ORT
      lists `MIGraphXExecutionProvider` and `TensorrtExecutionProvider`, and its line 189 uses `${ORT_GPU_DIR}`,
      which nothing defines; `docs/consumer-image-contract.md` 1114-1116 points every GPU consumer at
      `onnxruntime-gpu/lib`, which rocm no longer has; `AGENTS.md` 1243-1244 says the verify stages fail an in-tree
      MIGraphX provider, which only the runtime smoke does; CON233 names per-language registration helpers that
      `shared/` does not hold. **Fixed 2026-11-20:** the accelerator page names `/usr/local/lib/onnxruntime-gpu` and
      the runtime gate's real plugin-EP checks (root, module, both exports, closure), the contract sends only NVIDIA
      consumers to `onnxruntime-gpu/lib`, `AGENTS.md` says the verify stage fails the in-tree TensorRT provider and the
      smoke both; CON233 no longer names such helpers.
      (j) **The Python bundle's library closure, seen 2026-11-13.** OrchestrANT's first AMD bundle on the
      plugin-only image (run 43409294907, job *inventory (amd, x64, latest-rocm)*, hub pin ed3d170) stops in
      `elf-closure.sh`: `runtime/lib/python3.15/site-packages/onnxruntime/capi/libmigraphx-ep.so: libonnxruntime.so.1`
      resolves "neither inside the bundle nor to the system allowlist". `python-app-bundle.sh` (line 253) copies the
      module beside the wheel's core, the module has no run path, and the closure does not count the core that
      loads it as the answer to that name. It is the Python twin of the census fault under (i), and it comes
      before (a): with it fixed the lane reaches the registration gate that cannot pass without a card. Not
      looked at: under which file name the wheel holds its core, and whether `--allow-unresolved` or a rule for
      a library's own loader is the right answer. **Fixed in source 2026-11-27 (develop-red #276, owner decision
      of that day):** `ort_stage_plugin_core` copies `/usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1` to
      `capi/libonnxruntime.so.1` with a sha256 check against the chain's and never over a wheel file; the
      launchers put `capi` on both glibc paths (`bundle-loader.sh --library-path`), and the closure and G6 take
      the same path (`elf-closure.sh --library-path`, `check-ort-provenance.sh --library-path`); the DEB scan and
      `verify-python-gpu-package.py` know the copy. Gate first: neither `:latest-rocm` module
      (`c69589860128…` from OxidANT run 46023889038, index `4de019ad`; `d54388c3…` from AccelerANTgine run
      45987755762, index `4e76aa2a`) imports any of the core's three exports, `OrtGetApiBase` included, so two
      cores in one process stay apart. The wheel's core is the CMake `TARGET_FILE`, `libonnxruntime.so.1.<v>`.
      Not yet run in a rocm image: OrchestrANT's next AMD inventory is the proof, and then it meets (a).
      (i) **Seen in `:latest-rocm`, 2026-11-12** (OxidANT's AMD candidate lane, the first consumer build on the
      plugin-only image). Run 43303579930 stopped at the wheel proof (`expected one wheel matching every native
      library; found 0`): the image strips the CPU core, so `stage-ort-wheel-licenses.py --require-unstripped`
      holds for the NVIDIA prefix only. Since 2026-11-26 `ort_wheel_proof_args` compares AMD after the image's strip.
      Run 43314831939 then built and tested and stopped at the bundle census: `UNRESOLVED /lib/libmigraphx-ep.so --
      no libonnxruntime.so.1 on its ld.so search path`. The image's module has no run path, and
      `ort_assert_plugin_module` forbids a package to patch one in. Owner, 2026-11-12: the census takes the
      launcher's library path; no per-consumer exemption, no image rebuild. Closed 2026-11-13 for native
      packages: `check-ort-provenance.sh --library-path`
      ([contract](docs/consumer-image-contract.md#prove-your-bundle-ships-the-images-onnx-runtime)). The Python
      half (`python-app-bundle.sh` passed no path, its module sat in `capi`, which no launcher path named, and
      its closure stopped first) is fixed in source 2026-11-27 under (j). With the option the census passed on the real package
      (`ORT census PASS ... (library path lib/glibc:lib)`, run 43345664993).
      (k) **An empty RUNPATH entry in AMD's module, seen 2026-11-27.** Both modules above end their RUNPATH with
      `:` (`…:/usr/local/lib/onnxruntime-cpu/lib:/opt/rocm/core/lib:`); glibc reads an empty entry as the current
      directory, ahead of the ld.so cache, for `libmigraphx_c.so.3` and `libamdhip64.so.7` on a host whose ROCm is
      not under the named paths. **Owner decision 2026-12-09: fix it in the plugin build.** A package may not patch
      the module. **Fixed in source 2026-12-09:** `35-build-migraphx-plugin-ep.sh` configures the build tree with
      `CMAKE_BUILD_WITH_INSTALL_RPATH=ON` and `CMAKE_INSTALL_RPATH_USE_LINK_PATH=ON`, which keeps the same directories
      without CMake's install padding; proved on fixtures through the real `mgxep_compile` with CMake 4.4.5 and 4.5.1,
      and by `test-migraphx-plugin-ep.sh`, with no ROCm build. **Open, the chain proof only:** the next
      `:latest-rocm` module's RUNPATH (`readelf -d`) has no empty entry.
      First step: (a), in the rocm image on a machine without a card: register the module from Python and write
      the result into `docs/failure-modes.md`, then make the two pages agree and settle the gate. Done when each
      letter is fixed or decided and one consumer's AMD package passes parity with `MIGraphX` nodes in its profile.



- [ ] **CON275 — GCC's modules drop `__m64_u`'s `aligned(1)` under UBSan** [S, ★]. Found 2026-11-15 by
      AccelerANTgine's GCC Debug lane (run 43707801504) in nlohmann's `copy_plain_halves`. Reduced 2026-12-07: the
      headers are right, and a plain TU passes; only a module importer that inlines the load is checked at 8 bytes,
      on GCC 15.2 and 16.2 alike ([failure mode](docs/linux-cross-failures.md#ubsan-calls-_mm_loadl_epi64-misaligned-in-a-gcc-module-importer)).
      AccelerANTgine d66ef9d keeps `JSON_NO_SIMD` under GCC with UBSan. Left: paste
      [the report text](docs/linux-cross-failures.md#gcc-bugzilla-report-text-con275) into GCC's Bugzilla (owner account),
      and drop the workaround once the image's GCC passes it.

- [ ] **CON282 — GNU `time` in the Linux image** [S, ★]. `/usr/bin/time` is missing on every arch, so a peak-RSS
      measurement inside the image needs a Python `getrusage(RUSAGE_CHILDREN)` wrapper (BB's I13 measurement,
      2026-11-19). Done when `/usr/bin/time -v true` prints `Maximum resident set size` in `:latest`.
      **In source 2026-11-28, unproved in an image.** `select_dev_packages` asks for `time` by name on every arch,
      and contract row `gnu-time` runs `/usr/bin/time -v true` as uid 1001
      ([§ GNU time measures peak RSS](docs/consumer-image-contract.md#gnu-time-measures-peak-rss)). The row is red in
      local `:latest` `abb3030d` and green in the same container once `time` is installed (CHANGELOG 2026-11-28).
      Left: the next chain, whose runtime smoke must print `OK gnu-time` on amd64, arm64 and riscv64.

- [ ] **CON287 — a slangc newer than the Vulkan SDK's** [S, ★]. Found 2026-11-20 from OxidANT's BACKLOG: the
      SDK's slangc emits `Texture2D t[64]` as an `array<texture_2d<f32>, 64>` WGSL forbids. **In source:**
      `SLANG_VERSION` (now in `versions.env`) installs Slang's release on amd64 and arm64; riscv64 builds it from
      source at `SLANG_SOURCE_COMMIT` in `Dockerfile.android`'s `slang-source` stage (owner decision 2026-12-07), and
      its contract exemption is gone. `slang-compile.sh` resolves `$SLANGC` first. Left: the next chain's
      `OK slangc` on all three arches (the riscv64 cross build of Slang has never run), and OxidANT's bindless
      `forward.slang` through naga in the image.


- [ ] **CON306 — receipts for the CPU and JSEP web builds; prove them on a media build** [S, ★★]. In source since
      2026-12-07: `40-build-wasm.sh` records the CPU and JSEP passes in the schema 3 `ort-webgpu-wasm.json` (flags,
      CMake cache hash, wasm and loader, no factory probe), the proof and the cache seal require both, and
      `stage-ort-web.py` refuses a build without its receipt ([docs-sites.md](docs/docs-sites.md#staging-ort-web-for-an-app)).
      The media stage re-keys. Done when the next amd64 media build's web output passes `--verify-delivery` and the
      stager stages all four builds from it.
      **In source 2026-12-08:** the stager also refuses an asyncify or jspi build without its runtime receipt,
      and a cpu or jsep build whose receipt names one. The mutants `docs-site.ort-web-runtime-required` and
      `docs-site.ort-web-core-no-runtime` hold both rules. Left: the amd64 media build above. Develop-red #592 (ORT Web parity) clears when `:latest` is republished with the schema 3 receipt.

- [ ] **CON364 — LiteRT's cpuinfo writes past its L2 list too** [S, ★]. Found 2026-12-22: `tflite/tools/cmake/modules/cpuinfo.cmake`
      fetches cpuinfo 783a616b, which has the bug of [patch 141](docs/upstream-patches-onnxruntime.md#141-cpuinfo-an-l2-cache-that-only-sysfs-knows).
      An arm64 app that opens a CPU interpreter from `LITERT_ROOT_ANDROID` on the x86_64 emulator should die; no consumer
      does that today. `l2_cache_count.patch` applies to that revision unchanged, and the source then passes four mock
      cases. Give that module a patch step under `linux/scripts/patches/litert/`, applied by `litert/build-litert.sh` and
      `litert/android/build-android.sh`. Done when both configure runs fetch the patched source and a suite proves it.

- [ ] **CON307 — GenAI's run path is relative** [S, ★★]. Seen 2026-11-27 in `:latest` `abb3030d` (arm64):
      `/usr/local/lib/onnxruntime-genai/lib/libonnxruntime-genai.so` has `RUNPATH usr/local/lib/onnxruntime-cpu/lib:`.
      The leading slash is missing and the list ends in an empty entry, so the loader searches the working directory
      for its dependencies. Probes showed no crash from it (`OgaCreateConfig` on a missing directory returns a clean
      error). Find where `60-build-genai.sh` or GenAI's CMake builds that value, make it absolute without an empty
      entry, and have the runtime smoke refuse a relative or empty run path on any shipped ORT library. Re-keys the
      media image.
      **In source since 2026-11-28:** `60-build-genai.sh` makes the run path absolute in GenAI's lib dir and inside
      its wheel, which embeds the same build-tree file (`genai_fix_run_paths`, `genai_fix_wheel_run_paths`). The
      runtime smoke's `check_ort_run_paths` refuses a relative or empty entry on every library under
      `/usr/local/lib/onnxruntime-*` and the venv's `onnxruntime*` packages. On `abb3030d` (arm64) it fails four
      entries, two in each GenAI copy; every other ORT, QNN and GenAI library there names only `$ORIGIN` or nothing.
      Probed 2026-12-09 on the amd64 platform of that index (the gate's own function, run through `nerdctl run`):
      six entries fail. The two GenAI copies are the ones the 2026-11-28 fix clears. Four are ORT's own libraries,
      `libonnxruntime.so.1.31.1` and `libonnxruntime_providers_dnnl.so`, in `/usr/local/lib/onnxruntime-cpu/lib` and
      the venv's `onnxruntime/capi`. Their `$ORIGIN:<oneDNN build dir>:` ends in an empty entry, and no fix reaches
      them. `:latest-rocm` (built 2026-11-27) fails seven, adding `libmigraphx-ep.so`.
      The packaging pass `normalize-ort-run-paths.sh` (2026-12-09) rewrote the core after its proof: on 0bdd398's
      amd64 chain (2026-12-18) one dropped byte failed the WebGPU receipt and five `ort-provenance` stamps. The
      2026-12-16 oneDNN `$ORIGIN` rewrite never fired, because `lib/common.sh` sets `IFS` to newline and tab and the
      rewrite split readelf's row with `read`. Owner decision of 2026-12-18 ("fix at build time"): the media build's
      install tail now leaves the core and its siblings final, and the pass refuses a dirty library beside a chain
      core instead of rewriting it (fix branch `fix/ort-runpath-at-build-time`).
      **Left:** (1) prove on the next chain's `:latest` on all three arches and on `:latest-nvidia`: the pass rewrites
      only plugins (amd64: the OpenVINO plugin's `/opt/openvino/runtime/lib/intel64:`), and the WebGPU receipt and
      stamps hold. (2) Drop the OpenVINO plugin's empty entry at its build in `38-build-openvino-plugin-ep.sh`, so the
      pass has nothing left to change.

- [ ] **CON365 — the Android add-on ships build scripts that cannot start** [S, ★]. Found 2026-12-22:
      `Dockerfile.android-addon` copies the GStreamer, LiteRT, ONNX Runtime and OpenCV scripts, but not
      `03-media/android-build-preamble.sh`, which each of them sources first, nor `linux/scripts/patches`. Copy both,
      or stop shipping the scripts. Read from the sources; `:latest-android` is not published yet.
- [ ] **CON366 — `/opt/android/litert` is no SDK** [M, ★]. Found 2026-12-22 in the cross image: `ninja install` puts four
      command-line tools there and no library or header, so an app cannot link LiteRT through `LITERT_ROOT_ANDROID`. The
      smoke test asks only for the directory. Done when the tree holds what an app links, or the name goes.
- [ ] **CON369 — `riscv64-sysroot.sh` stops rewriting the std module map** [S, ★]. Opened 2026-12-23: `rebase_module_maps`
  repairs a map that the published riscv64 image links into GCC's libsubdir. Done when a `:latest` built with the
  corrected `swap-native-gcc.sh` is promoted, and the function is gone with its tests and recipes.
- [ ] **CON367 — cpuinfo ends two `/proc/cpuinfo` texts one byte too late** [S, ★]. Found 2026-12-22: ONNX Runtime's pinned
      cpuinfo writes past its buffer for a `Hardware` value of 64 or a `Revision` of 9 characters. The fix is
      `pytorch/cpuinfo#414`, still open. No board of ours has such a value; take it with the next cpuinfo patch or pin.

## Open — Linux arm64 and riscv64

SpacemiT K3 (owner request 2026-12-23): its eight A100 cores run AI models faster than the eight X100 cores that `:latest`
uses today. All numbers are from the owner's board:
[k3-benchmarks.md](https://github.com/Kataglyphis/OmniAccelerANT/blob/develop/docs/source/k3-benchmarks.md) and
[camera-performance.md](https://github.com/Kataglyphis/OmniAccelerANT/blob/develop/docs/source/camera-performance.md).

- [ ] **CON370 — SpacemiT's ONNX Runtime plugin: the published image and the consumers** [M, ★★★].
      The media stage `onnxruntime-ep-spacemit` builds
      [the plugin](docs/riscv64-rva23-baseline.md#the-onnx-runtime-plugin-for-the-k3s-ai-cores) since 2026-12-25. The
      owner decided that day to ship it with SpacemiT's finished `libspert.so.1`, off by default. A hand build of the same
      commit takes the DEIM detector from 236 ms on the X100 cores to 59 ms, and to 43 ms with the board's
      `libspine_tcm.so`, at the same accuracy. Left:
      1. A chain run that publishes the image.
      2. A `spacemit` device in OxidANT, so ObservANT can choose it. The day of full load it needs before it is a default passed on
         2026-12-26.
      Done when the image's own plugin and ONNX Runtime give the detector's X100 results on a K3 in under 60 ms.
- [ ] **CON372 — llama.cpp in the riscv64 image: the published image and the consumer** [S, ★★].
      The media stage `llama-cpp` builds it since 2026-12-25, by the owner's decision of that day. Left: a chain run that
      publishes it, a run of `/opt/llama-cpp/bin/llama-server` from that image on a K3, and OmniAccelerANT's `k3-llama.sh`
      taking the image's programs instead of building its own.
- [ ] **CON374 — more speed on the K3 without the plugin** [M, ★★].
      ONNX Runtime's `onnxruntime_USE_RVV_ZVFH` is off in our build. Measure the half-precision detector on the X100 cores
      with it. Also open: an 8-bit detector with its accuracy on 500 COCO pictures, and both kinds of cores at once.

- [ ] **CON375 — the K3's video encoder in the riscv64 image** [S, ★★].
      ObservANT encodes each viewer's video in software. With three GStreamer patches `webrtcsink` uses the K3's video unit
      instead, and a viewer costs 0.3 of a core instead of 0.9 (measured with the patched plugin in the published image,
      [records 146 to 148](docs/upstream-patches-gstreamer.md#146-to-148-gstreamer-the-video-unit-of-a-spacemit-k3)).
      Next: a chain run publishes the image. Then OmniAccelerANT's `viewer.sh` measures ObservANT's package on a K3. The two
      unfiled patches stay ours: GStreamer refuses merge requests and texts written with AI, so only the owner can propose
      them there, in their own words. Done when that package shows the lower cost.

- [ ] **arm64 chain waits for Ports (riscv64 libgcc)** [owner]. The compiler stage builds riscv64 cross-LLVM too. `cross_pin_foreign_libgcc` (`linux/scripts/01-core/cross-apt.sh`) pins riscv64's `libgcc-s1` and `gcc-16-base` to the host's `16-20260322-1ubuntu1.1`, but Ports publishes only `16-20260322-1ubuntu1` for riscv64 in `resolute`, and nothing in `resolute-updates` or `resolute-security` (checked 2026-12-12). A run before that fails at the same apt step. Owner decision 2026-12-12: wait for Ports.

- [ ] **CON70 — a riscv64 Flutter engine, for OmniAccelerANT's and Flet's riscv64 lanes** [L, ★].
      Owner decisions: riscv64 ships Flutter and Flet's client like the other arches, without an exemption, and
      `:latest` waits for them (2026-12-22). riscv64 uses Flutter main until a stable release holds the engine
      (flutter/flutter#178712, merged 2026-11-07 as `6c68490f`); the other arches stay on `FLUTTER_VERSION`
      (2026-12-07). `bump_versions.py`'s report row says when. Media and android keep `sdk` as their parent (2026-12-08).
      In source since 2026-12-22 (CHANGELOG): the engine stage, the SDK and store in the package stage, riscv64's Flet
      lock and the smoke gate on the real package. How it works:
      [the riscv64 Flutter engine](docs/consumer-image-contract.md#the-riscv64-flutter-engine). Riscv64's image passed
      the final gates on 2026-12-23. Left:
      1. OmniAccelerANT's riscv64 lane.
      2. Then lift riscv64's `frontend` extra exemption (OrchestrANT's markers, APP-PARITY, VENV-SET).
      3. Add `verify_engine_deps_pins.py` to preflight. It passes on the real snapshot.

- [ ] **CON110 — OrchestrANT's riscv64 free-threaded leg needs a seeded cache** [M, ★]. The seed's second pass on X.Yt
      and the torch stage's `ar` fix are in source since 2026-10-20 (CHANGELOG); from that seed OrchestrANT de144d10's `3.14t`
      leg under QEMU built no dependency and passed (2529 tests in 62 min). `:latest` `7d4d4129…` (hub 8119595e) is built
      from that source; this assumes the seed carried, and nobody read its X.Yt wheels. OrchestrANT's
      `linux-riscv64.yml:24` asks for `pinned pinnedt` since 2026-11-20. Left: a dispatched run passes both legs
      inside 360 min.

      The seed covers the lock at `APP_REF`; a lock that moved since rebuilds what moved, once per leg.

      The riscv64 lane is red for another reason: in `:latest` every C link fails with `cannot find
      -lgcc_s_asneeded` and `-latomic_asneeded` (OrchestrANT 31fcdd0, `fix_cmake_link`). GCC 16.2 asks for those
      linker scripts and the image has none. The fix is in the image, and only a rebuild proves it.

- [ ] **CON145 — `cxxbridge` in the Linux and Windows images** [S, ★★]. Found 2026-10-21 with
      BeschleunigerBallett 7f54642c, whose configure ran an unpinned `cargo install cxxbridge-cmd` at build time.
      `CXXBRIDGE_CMD_VERSION` follows the `cxx` in OxidANT's lock (`spec_cxxbridge`). **Windows:** `:winamd64`, `:winarm64`,
      `:winamd64-nvidia` and `:winamd64-rocm` of 2026-10-28/29 carry that ARG in their history, and
      `Test-Container.ps1:455` asserts the binary. **BB deleted that helper on 2026-11-19:** nothing read its result, and
      Corrosion takes a `cxxbridge` at the lock's `cxx` version or builds exactly that one. Left:
      - `:latest` (web-lane tools, three arches) and the NVIDIA and ROCm variants: no Linux script installs it, so every
        fresh Linux or riscv64 BB build directory compiles `cxxbridge` 1.0.205 through Corrosion. An AccelerANTgine GPU
        package check had to compile it in its container, and an OmniAccelerANT CUDA build failed installing it from an
        incomplete offline Cargo cache. Verify the pinned binary before publication.
        **In source 2026-12-07, unproved in an image:** `install_rust_codegen_tools` builds `cxxbridge` from crate
        `cxxbridge-cmd` `CXXBRIDGE_CMD_VERSION` on every arch through the gated web-lane path; contract row
        `rust-codegen` runs `cxxbridge --header` on a bridge. Left: the next chain's `OK rust-codegen` and the variants.

## Open — Windows `:winamd64`

- [b] **CON27 — MSVC STL 14.51 breaks `find`/`count`/`remove` on odd-sized structs
      under clang-cl** [S, ★]. Fixed upstream: microsoft/STL#6294 closed and its fix #6298 merged
      on 2026-10-18. Checked 2026-12-07: STL's changelog lists it under MSVC Build Tools 14.53 Preview;
      the newest GA, 14.52 (VS 18.12), lacks it.
      The toolset is VS 18's stable channel, not a pin that could move.
      BeschleunigerBallett's `find_if` stands (c2237c0f). Never set
      `_USE_STD_VECTOR_ALGORITHMS=0` image-wide: it turns every vectorized algorithm off.
      Close when a production toolset ships #6298.
- [b] **CON54 — Let the litert-lm CMake superbuild consume the already-built LiteRT
      install** [M, ★★]. The hub flow builds LiteRT (bazel, `LITERT_VERSION=v2.2.0` =
      145c7523, 2026-08-06; v2.3.0 = 4352e261, 2026-10-07, since 2026-10-13) and then
      litert-lm's superbuild builds LiteRT a SECOND time
      from `litert.cmake`'s `GIT_TAG main` — two different copies in one product, both
      floating (v0.17.1's WORKSPACE pins 9fe5be45, 2026-08-27, 3 weeks NEWER than the
      v2.2.0 prebuilt, 6 weeks older than v2.3.0). The harness already sends `CMAKE_PREFIX_PATH=C:\runtime\lib\litert`
      but the lane has no consumer for it: the top-level orchestrator is LANGUAGES NONE,
      and litert.cmake defines litert_external unconditionally (its "already installed"
      message prints on every path; the only skip fallback sits behind a FATAL_ERROR
      else-branch). Upstream-PR-shaped feature: a `LITERTLM_LITERT_PROVIDER=installed`
      (or honored prefix) that keys the aggregate/target-map/include-paths at the
      installed tree instead of the EP build dir. Side value: it removes the litert EP
      from the graph — the chunk where google-ai-edge/LiteRT#tensor/examples
      (gemma3's find_package(Protobuf REQUIRED)) fires, and the largest slice of the
      superbuild's wall time. The direct-consumption build is also the sharpest
      API-skew probe: if the pinned LiteRT lacks what litert-lm's sources use, the compile fails
      with the missing member visible. Repro: litertlm-harness runs 1-19, Oct 4 2026.
      Still blocked 2026-12-07: upstream `main`'s `cmake/packages/litert/litert.cmake` still defines
      `litert_external` unconditionally and has no installed-LiteRT switch.
- [b] **CON86 — find why a bind of a branch image opens none of its files** [M, ★]. Since
      2026-10-09 the media fan-in binds `media-core-view` and `media-tvm-view`, which add one
      empty `RUN` layer over each branch image ([failure mode](docs/windows-stall-failures.md#a-bind-mount-of-a-branch-image-lists-its-files-but-opens-none)).
      A `RUN --mount=type=bind,from=<media-tvm image>` lists the image's site-packages, but
      `cython.py` "does not exist" there. A view stage reads it, and so does a RUN on the image.
      The fault survived a no-cache rebuild of media-tvm and a restart of containerd and
      buildkitd. The RX 9070 XT was disabled throughout, so the RDNA4 lock is ruled out. The
      first activation of the MIGraphX stage's fresh `migraphxmods` COPY layer failed with the
      same 0x20, and there the driver's retry read it. So did the llama stage's first RUN in the rocm
      chain of 2026-10-11 (`hcsshim::ActivateLayer` on snapshot 9950, process isolation, GPU disabled). Defender's exclusions were not checked
      (admin only). Find the cause, then drop the two views when a bind of the image reads again.
      **2026-10-11, a direct-bind probe** (`buildctl`, no view, one `--mount=type=bind,from=<image>` per run):
      - `bk-windows-media-tvm` (2026-10-08) and `-rocm` (2026-10-09): `site-packages` lists 49 entries and opens
        none. In the same images `Lib\json` opens 7 of 7, and a RUN on the image reads `cython.py` (661 bytes).
      - `bk-windows-media-tvm-nvidia` (2026-10-10) opens 49 of 49, and every `media-core` variant 43 of 43.
      - A RUN on the image before the bind did not help, so the layer's activation is not it. It is one
        directory of particular images, reproducible on every run, which argues against Defender.
      - Next, admin only: compare that directory's node in the top layers of the default and the nvidia
        `media-tvm` (`ctr -n buildkit`, then its reparse and attribute flags).
      Blocked 2026-12-08: needs Windows administrator checks of the image layers on the Windows build host.

- [ ] **CON93 — the torch venv's sdists compile with VS's `cl` and cannot link against the in-tree CPython**
      **In source 2026-11-04.** `WindowsSdistCompiler.Common.psm1` shares the shim, and a sync fails on a distribution uv built with MSVC's Rich header. Proved in a
      throwaway `:winamd64` on 3.14 with import libs staged by hand: psutil and markupsafe, the gate red on a VS build, and OrchestrANT's wheel with 64 `.pyd` files and none
      MSVC-linked. Left: a green `python-ci-windows.yml` on the next image, on 3.15, free-threaded included.
      [S, ★★]. Found 2026-10-12 by probe P13 on the 3.15 toolchain image. line-profiler 5.0.2 and pyyaml 6.0.3 have no
      cp315 wheel, so `uv sync` builds them with setuptools.
      - setuptools takes VS's `HostX86\x64\cl.exe` and `link.exe`, against the clang-cl rule.
      - The link fails `LNK1104 python315.lib`: setuptools looks in `sys.base_exec_prefix\libs`, which the in-tree
        build lacks, and in the venv's `PCbuild\amd64`.
      - Fixed in source: the toolchain copies the GIL import libs into `C:\temp\cpython\libs`. The torch stage syncs
        under a clang-cl/lld-link/llvm-lib shim (`DISTUTILS_USE_SDK`), and a Rich-header gate checks what uv built.
        Smoke section 2 checks the libs.
      - **Proven by chain bk-20261013-004816 (2026-10-13):** the toolchain staged `python315.lib` and `python3.lib` in
        `C:\temp\cpython\libs`. The torch stage built antlr4-python3-runtime, line-profiler, orchestrant and pyyaml from
        source under the shim and passed the Rich-header gate. Smoke section 2 passed the libs check.
      - **Left:** the x64 consumer lanes (`Invoke-PythonCiBuild.ps1` since 2026-10-19, `Invoke-CiPackaging.ps1`)
        still build third-party sdists with VS's `cl` (`Invoke-PythonTestLegs.ps1` went with CON113). OrchestrANT's own `setup.py` switches to clang-cl but links with
        `link.exe`, so moving those lanes onto the shim changes its linker too and needs its own proof.
- [b] **CON95 — finish ORT 1.31.0's ROCm rollout and consumer API update** [M, ★★].
      Every image carries chain ORT 1.31.0, `:latest-rocm` `05518138…` included (`ONNXRUNTIME_VERSION=v1.31.0` in its
      history; OrchestrANT run 41491524238 installed its MIGraphX wheel, census PASS). Left:
      A real consumer session on the right device: the GPU core and provider on an AMD GPU, not the CPU twin's
      version. Nothing in source is left; the consumer API update landed in OxidANT f76b7f9.

      ORT configure still builds onnx from source: v1.31.0 fails on a found ONNX package with a different protobuf.
      Blocked 2026-12-08: needs a real consumer session on the AMD device.
- [ ] **CON96 — the arm64 and riscv64 children without the x86_64 host payload** [S, ★★]. Owner request
      2026-10-13 (CI prologue measures, item 5). `prune-host-payload.sh` empties `/opt/android-sdk`, `/opt/android` and
      the builder's rustup in `artifact-source` for every arch outside `HOST_PAYLOAD_ARCHES` (default `amd64`). Index
      `7d4d4129…` shows it: arm64 6.72 GB compressed (was 10.11), riscv64 4.96 GB (was 8.51), and `ANDROID_HOME` empty on
      both. Left:
      - Read the package log lines in [`build-watch-list.md` § The host payload](docs/build-watch-list.md#the-host-payload-con96-new-2026-10-13)
        and the smoke's lines on arm64 and riscv64: `SKIP android-home`, the ABI gate's `SKIP`, ARCH-PARITY still finding
        `android` and `android-sdk`.
      - Time one arm64 consumer pull against the 4.19 min median: about 1.1-1.3 min less is expected.

- [ ] **CON241 — VP8 through `webrtcsink` does not decode in `:winamd64`** [M, ★★★]. Found 2026-11-12 in
      OmniAccelerANT run 43214335515, job 131178764652 ("web / ObservANT package (windows x64)"), on an
      image that carries `gstvpx.dll` (CON183). The packaged camera service and a `gst-launch-1.0` `webrtcsrc`
      viewer from the same image negotiate VP8 (`encoding-name=VP8`). `rtpvp8depay` gives `video/x-vp8`
      640x480, `vp8dec` gets its sink caps and never sets src caps, neither side logs a warning, and the
      viewer gets no 60 frames in 90 s. With H.264 only, before the image had the plugin, the same test
      passed nine times. Consumer workaround in work: OxidANT offers H.264 first on Windows.
      **Cause: found, chain proof pending.** The stream-start gap in `rtpvp8depay2` (gst-plugins-rs) is real and patched (`001-vp8depay-keyframe-first.patch`).
      A default of `request-keyframe=true` was tried and the chain (`cpu-chain-console-20261212-011721.txt`) still failed the
      smoke test, so it is not the cause. Suspects: the sender (`webrtcsink`, `keyframe-mode=disabled`, `keyframe-max-dist=2000`,
      CBR at a 150 ms buffer) and the DISCONT flag after each reset. Sender experiment `Test-Vp8SenderKeyframe.ps1` (vp8enc `keyframe-mode=auto`, `keyframe-max-dist=60`): both loopback variants still time out, so periodic sender keyframes alone do not end the stall; whether the encoder emitted them was not measured. DISCONT experiment `Test-Vp8DiscontExperiment.ps1` (depayloader never sets DISCONT): the Rust consumer still stalls in "Waiting for start of picture" with receive-queue overruns from about 38 s, the same pattern, so DISCONT is not the cause. Retransmission experiment `Test-Vp8NoRetransmit.ps1` (webrtcsink `do-retransmission=false`, baseline image): still times out. The baseline trace shows about 6100 `RTX timer` lines from the receiver's jitter buffer, but turning the sender's retransmission off does not end the stall, so it is a symptom or a second path. Loss timeline `Test-Vp8LossTimeline.ps1` (baseline image, one run): decoding runs at 36 to 40 frames a second for 3 s, then stops. Missing packets (RTX timers) come at about 45 a second from the start and never stop, and no frame completes after 3 s. The receive-queue overruns only start at 55 s, 52 s after the stop, so the queue is not the trigger. The producer's packet count is not logged, so the loss ratio is unknown. UDP counters `Test-Vp8UdpCounters.ps1` (one run): 14 datagrams sent and 163 received in about 90 s, 52 to closed ports, no receive errors. The sent count is too low for 30 fps video, so these counters may not cover the loopback path; do not use them as proof. ICE `Test-Vp8ConsentTimeline.ps1`: both sides reach ICE connected and completed by 1 s, with no later state change or consent revocation. Sender `Test-Vp8SenderTimeline.ps1`: vp8enc finishes 30 frames a second for the whole run (88 s), bitrate lines stop at 19 s, and no warnings after 1 s. So the encoder does not stop; the packets are lost between the sender's send path and the receiver, and the 52 datagrams to closed ports point at a candidate pair that does not reach the receiver's socket (unproven). ICE candidates `Test-Vp8IcePair.ps1`: both sides add host candidates on the container IP (172.21.46.48) and server-reflexive candidates on the public address, with the same host IP on both sides. No selected or nominated pair is logged at level 6, so the pair that carries the media is still unknown. At `nice:9`, `webrtcbin:9` and `NICE_DEBUG`/`G_MESSAGES_DEBUG`, this build logs no libnice line at all, so the pair cannot be read from the logs. Stats probe `Test-Vp8IcePairStats.ps1` (webrtcbin `get-stats` at each ICE state change, probe patch in webrtcsink, not shipped): the selected candidate pair at ICE connected (0.73 s) is IPv6 link-local on both ends, `fe80::9cd9:fcbd:ac1d:248c` ports 54124 and 54126. A link-local address needs a scope (interface index) to route; without it, datagrams can go to the wrong place or nowhere. This is the strongest lead, not yet proven: the pair choice is shown, the drop is not. IPv4-only probe `Test-Vp8IcePairV4Only.ps1` (IPv6 candidates dropped on sink and consumer, one run, probe image bk-windows-media): 3 IPv6 candidates dropped per side; the selected pair is now IPv4 host 172.21.36.37 on both ends, and the loopback still times out (`consumer exit -1, timed out True`). So the IPv6 link-local pair is not the cause of the stall. Packet count `Test-Vp8PacketCount.ps1` (webrtcbin `get-stats` once a second on both sides, one run, bk-windows-media; two earlier attempts crashed on a glib timer called from a tokio thread, fixed with a std thread): the sender's packets-sent and the consumer's packets-received match at every second (8316 on both sides at about 50 s), the consumer's packets-lost is 0 for the whole run, and the loopback still times out. So the transport delivers what is sent. The RTX timers in the jitter buffer contradict a clean transport, so the jitter-buffer probe `Test-Vp8JitterBuffer.ps1` (buffer probe on webrtcbin's source pad, one run): the output keeps flowing for the whole 89 s, the sequence numbers run without a break (seq-breaks=0), so the jitter buffer hands every packet on. The stall is downstream of the jitter buffer, in the depayloader or after it. Next: `Test-Vp8DepayProbe.ps1` (shipped depayloader patch plus drop and frame counters) gave: 30 frames a second out of the depayloader for the whole run, no drop lines, so the depayloader is not the stall. The consumer log (`Test-Vp8DepayProbe.ps1`, decoder and queue lines) shows the chain: at 0.49 s vp8dec0 sends a reconfigure event upstream; decodebin3 reconfigures output video_0 to multiqueue0 and reuses vp8dec0; multiqueue0:queue_0 reports overruns at 0.53 to 0.62 s; at 2.15 s vp8dec0 returns `flow error eos`; from then on multiqueue0 drops every buffer as an EOS buffer. The stall is an EOS in decodebin3's path, triggered by the reconfigure at 0.49 s. the caps and negotiation lines (0.3 to 0.5 s) show the reconfigure is normal decodebin3 setup after the first caps, not an error. The 60-frame EOS is by design (`identity eos-after=60`, Test-Vp8LoopbackDecode): vp8dec gets `flow error eos` at 2.15 s, exactly at frame 60. The consumer still does not finish: the run timed out in one case and exited 1 in another (the run-to-run result varies). Exit 1 came from an upstream assertion in rtpvp8depay2 (`assert!(state.pending_frame.is_empty())`, imp.rs line 324 at HEAD) reached at 21.5 s, right before an ICE transport error (nicesrc). So the depayloader can panic on a frame start after a loss. Done: the assert is now a drop of the incomplete frame, in the shipped patch 001, with the regression test `test_vp8_new_frame_start_drops_incomplete_frame` (red without, green with) and mutation `gst.webrtc-vp8-incomplete-frame-drop`. The CPU chain did not start: the host preflight disk gate stopped it (C: 30.2 GB free, gate 40 GB). `Clear-DiskSpace.ps1` report-only finds 0 GB on its allowlist; the 113 GB `C:\ProgramData\Docker.bak-20260821-171434` husk is skipped as unsafe, and the container layers need an elevated `-Apply`. The chain then ran (`cpu-chain-console-20261212-193700.txt`): smoke Passed 297, Failed 1, Skipped 2, the same VP8 test. EOS probes on that image, one run each: `Test-EosIdentityBus.ps1` (no WebRTC) shows `identity eos-after=60` posts EOS on the bus, also in the consumer's shape. `Test-EosWebRtcPath.ps1`: H.264 posts EOS and exits 0; VP8 times out while `multiqueue0:queue_0` logs "Dropping EOS buffer" 3455 times. `Test-EosConsumerShapes.ps1`: no consumer end posts EOS on VP8. `Test-EosProducerEnds.ps1`: a producer that ends after 60 frames tears the session down (signalling error, stream error, exit 1). `Test-EosSigintConsumer.ps1`: the smoke shape passes with the C `rtpvp8depay` (`rtpvp8depay2` ranked 0: exit 0, EOS) and times out with the Rust `rtpvp8depay2`. A console Ctrl+C ends no `webrtcsrc` consumer, H.264 included, so it does not separate the codecs. The depayloader decides the result. Proven in code: `RtpBaseDepay2::finish_pending_buffers` logs a failed push and returns `Ok`, so `rtpjitterbuffer` never sees the downstream EOS ([windows-failures.md](docs/windows-media-failures.md#the-vp8-smoke-consumer-never-ends-rtpbasedepay2-swallows-the-downstream-eos)). Fixed by `002-basedepay-return-push-error.patch`, red without and green with it in `Test-GstRsPatchUnit.ps1` (193 lib tests). **2026-12-13, chain proof:** `cpu-chain-console-20261213-122223.txt`, resumed at media-merge, exited 0 with the smoke gate green (298 assertions, 2 skipped), `[PASS] WebRTC loopback: webrtcsink -> webrtcsrc decodes 60 VP8 frames`. The same smoke log still carried CON68's teardown `ERROR:` inside a `[WARN]`. `003-signaller-queue-before-stop.patch` fixes that race in the signaller, and the gate no longer excuses it (CHANGELOG 2026-12-13). Next: the chain `cpu-chain-console-20261213-132859.txt` with no `ERROR:` in its smoke log, then `Test-Vp8DepayLoss.ps1` on the new image. Then close.
      The arm64 bundle gate does not run either VP8 check.

## Open — the Windows arm64 bundle and unpublished variants

- [b] **CON30 — The `:winarm64` bundle** [L, ★]. Blocked on hardware and owner
      decisions.
      - The aarch64 ASan runtime ships in the bundle since 2026-10-03: VS 2026's MSVC
        toolset carries clang_rt.asan_dynamic-aarch64.dll (+ the dbg twin), the merge
        stage stages both into C:\runtime\bin, the arch gate machine-checks them and
        Test-Arm64Bundle.ps1 asserts the runtime on the device.
      - The CUDA payload now also stages nvrtc and cupti (13.4.92, SHA-pinned, 2026-10-03)
        for consumers that compile kernels at run time or profile; nvtx is header-only on
        windows-arm64, so there is nothing to stage for it. The payload still needs an
        arm64 CUDA device to prove it runs.
      - No LiteRT QNN dispatch (#155: five upstream defects, documented 2026-08-31 at the
        pinned v2.2.0; upstream main still fetches QAIRT unhashed, so a pin bump alone
        would not fix it).
      - Absent by construction: the TVM/IREE compilers, the torch
        stage (its cp313 win-arm64 wheel stack - torch 2.14.0+cpu, torchvision,
        the first-touch deps - ships in the wheel store since 2026-10-03, SHA-
        pinned; upstream builds no cp314 wheel the bundle's own interpreter
        could use), Flutter, classic TensorRT, TAPPAS.
      - The bundle EXECUTES on hardware since 2026-10-03 (Snapdragon X, win-1; the
        gate is `windows/scripts/build/Test-Arm64Bundle.ps1`, nine steps then, eighteen and floor eighteen since 2026-10-12):
        HailoRT-CLI 5.4.0, GStreamer 1.29.2 (`gst-inspect` + a videotestsrc->fakesink
        pipeline), `iree-run-module`, and the bundle's own Python 3.14.7 importing
        numpy 2.5.3, onnxruntime 1.30.0 (DmlExecutionProvider + CPUExecutionProvider),
        av 18.1.0 and cv2 5.0.0 - the wheels installed offline from its store.
      - The gate runs in the hub's `windows-arm64.yml` since 2026-10-11, daily and on a push to its files: a
        `windows-2025` job packs the published image's `C:\runtime` and a `windows-11-arm` job runs
        `Test-Arm64Bundle.ps1` over it ([`docs/windows-cross-builds.md`](docs/windows-cross-builds.md) - Verification).
        BeschleunigerBallett's cross lane hosted it from 2026-10-03 until then.
      - An inference runs on the device since 2026-10-12: the gate's ORT step builds a session over
        Test-Container.ps1's 63-byte Identity model and asserts Identity(42.0) = 42.0 on the CPU EP.
        DirectML is tried first and printed, never graded, since a runner has no adapter (in `:winamd64`
        it falls back with `No devices detected that match the filter criteria`).
      - Still unproven on a device: a camera pipeline and a GPU execution provider. No `windows-11-arm`
        runner has either; the Snapdragon X's DirectML is the one adapter in reach.

- [b] **CON31 — the native arm64 nvidia route (phases A/B) and two device runs; the variants are published** [L, ★]. `:latest-nvidia`
      (amd64 + arm64, one index) and `:latest-rocm` (amd64) are published with passed acceptance receipts: amd64 on
      2026-10-28, arm64 on 2026-10-29 through the CROSS route from this amd64 host (phases C, D and E of
      `logs/research/nvidia-arm64-native-and-cross.md`, local; `CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=1`,
      `docs/linux-accelerator-images.md` § Cross from the amd64 host). What is left of the owner's 2026-10-28 decision
      ("natively AND cross") is the NATIVE route: phase A (an arm64 host builds gpu..runtime first-class, the tag and
      refusal changes G1-G12 of the plan) and phase B (the merge of a native child into the published index). Blocked
      on an arm64 build host (Orin or another arm64 box); the cross route is the default owner of the arm64 child.
      Published manifests do not themselves prove GPU execution on the consumer's device; recheck the relevant
      image digest and run the device-specific inference gate before claiming acceleration. Also left, each on its own
      hardware:
      - `:latest-nvidia` on the RTX 2080 host: CON226.
      - `:latest-rocm` on a native Linux host with an AMD GPU, as uid 1001 with the documented run line: `rocminfo` listing
        the GPU, a `hipcc`-built program running, the Add graph through MIGraphX, and torch `cuda.is_available()` with a
        tensor op; without `--group-add`, the entrypoint's warning.
      - The arm64 child's contents and device execution: CON173.

      Sources: `docs/linux-accelerator-images.md` and `docs/windows-rocm.md`.
- [b] **CON42 — DeepStream in `:latest-nvidia`: what is left after the publish** [M, ★]. **Done:** DeepStream 9.1
      ships in every amd64 nvidia build (owner 2026-10-07, full TensorRT 10), published 2026-10-11 (`:latest-nvidia`
      index `810f36b3…`, amd64 `23e3cc9e…`). **The GPU run on the published image passed on 2026-10-12** (RTX 2080,
      sm_75, driver 595.58.03, CDI; `docs/linux-accelerator-images.md` § The GPU run on the published image): an sm_75
      engine build, 1442 frames with 30214 objects through `nvdsosd`, the NvDCF tracker over two sources, demux,
      `nvurisrcbin`, all again as uid 1001. Phase 8's contract is in `docs/consumer-image-contract.md` § DeepStream in
      `:latest-nvidia`. Of the prebuilt plugins, only `nvblender` reads `GstMapInfo` after unmap like the legacy mux
      (every blend drops its buffer; with two inputs it also hangs, on GStreamer 1.24.2 too); 14 others reached EOS with
      correct output. Left:
      - OmniAccelerANT's `nvinfer` path: later, by owner decision (2026-10-12).
      - `nvblender` upstream: a forum draft (both defects, with the RTX 2080's repro) waits for the owner's review in
        `~/upstream-drafts/2026-10-12/nvidia-deepstream/` on the build host; nothing is posted.
      - **Phase 7 (arm64): proved 2026-11-06.** The nvidia arm64 package stage passed the DeepStream gates and
        `:latest-nvidia` (published 2026-11-06 16:14 UTC) carries the arm64 child `sha256:5da325d78f3d…` beside
        amd64 `sha256:308346ff945e…`, after the fix trail e8307eb9, 2e7ad352, 1e12dfbf and fe7506ce (RUNPATHs,
        `$ORIGIN`, TensorRT 10, the CUDA SONAMEs from the host toolkit). The nine elements register from the
        cross-compiled tree. Left for arm64: a GPU run on a Jetson or an SBSA host, as phase 8 did on amd64.
        What phase 7 ships: the Jetson runtime `.deb` plus the three Tegra
        libraries only NVIDIA's SBSA container ships (`/usr/lib/aarch64-linux-gnu/tegra`), staged by hand through
        `stage-deepstream-sbsa.sh` and pinned by digest and sha256; TensorRT 10 from the repo's `sbsa` path; the
        components cross-compiled with the gpu stage's CUDA cross target ([§ DeepStream on arm64 (SBSA)](docs/linux-accelerator-images.md#deepstream-on-arm64-sbsa)).
        Done when an nvidia arm64 chain's package stage passes the DeepStream gates and the published arm64 child
        carries the tree; the owner approved staging the libraries on 2026-11-04.
      Renovate reports `DEEPSTREAM_VERSION` (github-releases, report-only); the pin stays on 9.1.0.
- [b] **CON108 — the Windows arm64 device runs OrchestrANT's Flet tests** [S, ★].
      `test_view.py`, `test_flet_viewer.py` and `test_streaming.py` skipped on the device because `:winarm64`'s
      `PYTHON_WHEELS` had no Flet. The store carries the closure as `PYTEST_WINDOWS_ARM64_*`: `:winarm64` `f0a860fa…`
      (revision `946c1637e`) has flet and flet-desktop 1.0.5 and msgpack 1.2.4. OrchestrANT's `Stage-Arm64Tests.ps1`
      installs `flet flet-desktop`. **Pins moved 2026-12-02** to flet 1.1.4 (CON321), the version OrchestrANT's lock
      holds. `test-flet-client.sh` holds the store's flet wheels at `FLET_VERSION`, the release the
      image's client is built from. Left: a `:winarm64` carrying 1.1.4 and a device run without those skips.
      Blocked 2026-12-08: needs the Windows arm64 device.

- [ ] **CON136 — the GPU images ship TensorRT's runtime files only** [M, ★★]. Owner decision
      2026-10-21 ("Rausnehmen"). The Linux nvidia and rocm chains ran on 2026-10-28/29 with the gates in the revision
      (`check-gpu-runtime.sh:135`, `deepstream-verify.sh:155`). The owner's actions are done (tags deleted 2026-11-24). Left:
      - Windows `-Gpu` with a zip staged in `windows/downloads/`, not yet read on `:winamd64-nvidia` `b472f91b…` (revision
        0aef805d): `Copy-TensorrtRuntime.ps1`'s `ships 11 runtime DLLs` line, `bk-windows-tensorrt-sdk-nvidia` tagged, the
        ORT RUN's `TensorRT detected at C:\tensorrt-sdk\current`, and the smoke's `TensorRT ships only its runtime DLLs`
        and `ORT TensorRT EP finds every TensorRT DLL it loads` passing with `cuda=1 trt=1`; zip-less, both pass on the
        empty root.
      - **For the owner: check the private package.** nvidia's `gpu`, `media` and `android` stages push to
        `ghcr.io/kataglyphis/kataglyphis_beschleuniger-stages`. The package page
        (`github.com/users/Kataglyphis/packages/container/package/kataglyphis_beschleuniger-stages`) says
        Private (never switch it: a public package cannot be made private again); `curl -s -o /dev/null -w
        '%{http_code}\n' 'https://ghcr.io/token?scope=repository:kataglyphis/kataglyphis_beschleuniger-stages:pull'`
        prints `401` (read 2026-11-04; the public package prints `200`, a missing one `403`); `DOCKER_CONFIG="$(mktemp -d)"
        nerdctl pull ghcr.io/kataglyphis/kataglyphis_beschleuniger-stages:cross-media-nvidia-amd64` fails `denied`, while
        a logged-in `nerdctl manifest inspect` of it succeeds.
      - Done (owner approval 2026-11-24): the three old public stage tags are deleted. A dry run first selected
        exactly these three versions; afterwards all three tags answer 404, and `:winarm64` and `:latest-nvidia`
        resolve unchanged. The legacy packages `kataglyphis_beschleuniger_windows2025` and `_test` went the same day.
        The digests, kept for a 30-day restore:
        `cross-toolchain-nvidia-amd64` `sha256:af3245773499e0287ccded76d35aefa3560d34c217635e9ae8fedc8d20c7dffd`,
        `cross-media-nvidia-amd64` `sha256:d2d11dbbb50bc5eb8cb070b7597761428c9123786cd7f42d15ebdfeb02935ce6`,
        `cross-android-nvidia-amd64` `sha256:e495e70dd62456f68f07f92ae2ef409e3ca1a869f609093295b8fa649c2b0e70`.
        Their untagged predecessors go with the weekly `ghcr-cleanup.yml` prune once 14 days old.
      - Done (owner decision 2026-11-24): `ghcr-cleanup.yml` also prunes `-stages`, with `MIN_TAGS=3`. A local dry run
        planned 30 of 36 versions for deletion and kept the 6 tagged ones.
  Owner 2026-12-08: automatisch, keine Datei von Hand. The pinned zip is public: anonymous HEAD returns 200 on `developer.download.nvidia.com` (checked 2026-12-08). `Install-Tensorrt.ps1` downloads it when none is staged, so the 'fails without it' line in `versions.env` is stale. Left: a real Windows `-Gpu` run without a staged zip.
- [ ] **CON173 — reconcile and prove the GPU image architecture matrix** [L, ★★★]. A live
      registry manifest check on 2026-10-30 found `:latest-nvidia` has Linux amd64 and arm64
      entries; `:latest-rocm` has amd64 only, and `:latest-rocm-arm64`, `:winarm64-nvidia`
      and `:winarm64-rocm` returned not found. The Windows x64 NVIDIA and ROCm tags existed.
      **Owner matrix, 2026-10-30:** use the images in
      `ghcr.io/kataglyphis/kataglyphis_beschleuniger`: Linux NVIDIA on amd64 and arm64 from
      `:latest-nvidia`, Linux AMD on amd64 from `:latest-rocm`, and Windows NVIDIA and AMD
      on x64 from `:winamd64-nvidia` and `:winamd64-rocm`. Skip Linux arm64 ROCm and Windows
      arm64 NVIDIA and ROCm GPU builds; do not create image routes or artifact lanes for them.
      CPU-only Linux and Windows builds, including their existing arm64 lanes, remain supported
      using the registry's CPU images. Windows x64 DirectML may use the registry's `:winamd64`
      image where that provider is appropriate.
      A manifest entry does not prove its SDK, provider or device works. Reconcile CON31 and
      `docs/linux-accelerator-images.md` with the published NVIDIA arm64 entry; inspect its
      digest, SDK and ORT provider and run an arm64 consumer build. Before publishing each
      supported route, prove its architecture, provider and dependency closure, and record
      inference on suitable hardware; keep CPU images and tags independent.
- [ ] **CON226 — `:latest-nvidia` on the RTX 2080 host** [S, ★★]. Split from CON31 (owner, 2026-11-04), which waits on an
      arm64 host; this needs none. The owner boots the machine into Linux for it. Done when a session over the smoke's Add
      graph with `TensorrtExecutionProvider` builds an sm_75 engine and returns `[[11, 22, 33, 44]]`, and the DeepStream
      gate pipeline still passes.

## Open — shared C++ gates from the BeschleunigerBallett comparison

The owner's decisions of 2026-11-21 on the comparison of BeschleunigerBallett's C++ setup with AccelerANTgine's and
OmniAccelerANT's (D1 to D12, all as recommended). Pieces two or more repos call land here first; each consumer then
moves its pin. The consumer steps are in the three repos' BACKLOGs.

- [ ] **CON293 — one `::error` line per failed gate, and the named-parts pattern** [S, ★; owner D7]. **In source
      since 2026-11-21:** `gates.sh` writes `::error title=<batch>: <gate>::` and, where `$GITHUB_STEP_SUMMARY` is
      writable, a summary row for each failed gate (`test-gates-annotations.sh`, two recipes); the container action
      passes `GATES_GITHUB_ANNOTATIONS=1`, because `GITHUB_ACTIONS` would also change the tools' own behaviour inside.
      No reusable Linux C++ lane: `shared-script-libraries.md` describes BeschleunigerBallett's pattern (one step per
      part, `if: !cancelled()` plus the part's own build outcome, uploads guarded with `hashFiles`). Left: a red
      consumer run that shows the annotation.
- [b] **CON296 — a bridge import helper for the first consumer bridge** [S-M; owner D4]. `kataglyphis_import_bridge_crate`
      beside `kataglyphis_configure_corrosion_target`: imports LOCKED, uses an unwinding profile outside Debug and
      checks that at configure time (a runtime test cannot, `cargo test` always unwinds), and lets a superproject
      override MANIFEST; plus `CARGO_TEST_ARGS` in `cargo_test.sh` and a `tsan-aslr` input on
      `prepare-linux-ci-host`. Blocked until AccelerANTgine's text pilot nears its bridge.

## Open — hub tooling and the dev host

- [ ] **CON359 — the duplicate scanner reads `CmakeProductBuild.Tests.ps1` as one unit** [S, ★]. Found 2026-12-21:
      `ps_units` in `verify_code_dupes.py` misreads the nested quotes of `ConvertTo-CmakeProductPsd1`
      (`"'$($Value.Replace("'", "''"))'"`), so every line from 14 to the end is one 570-line unit, and a new test there
      raises the shingles that unit shares with unrelated files. Writing that line as concatenation splits the file
      into 45 units and reveals a 26-shingle pair of its two plan tests. Done when the masker reads the quotes and that
      pair is folded or allowed with a reason, with a recipe for the masker.
- [ ] **CON354 — no assertion-free suite may pass as a test** [S, ★★]. Found 2026-12-20:
      `linux/scripts/tests/test-workspace-fixture.sh` matches the suite discovery glob but only defines
      `t_fixture_workspace_init`; the runner prints its name and counts a green suite with no assertion.
      Done when the helper keeps its frozen path with real fixture assertions or moves after the consumer
      inventory, and `run-tests.sh` refuses a discovered suite that proves nothing. Mutation-test the new
      guard with an empty suite.
- [ ] **CON355 — every prerequisite probe checks every named tool** [S, ★★]. Found 2026-12-20:
      `test-install-playwright-browsers.sh` uses `command -v unzip zip`; Bash returns success when only
      the first name exists, so a missing `zip` became a cascade of fixture failures instead of one clear
      prerequisite failure. Done when each required tool is probed separately and the missing-`zip`
      mutation fails with one named prerequisite, not downstream `cp` errors.
- [ ] **CON356 — the wheel-smoke compiled fixture works on every pinned interpreter** [S, ★].
      Found 2026-12-20: `test-wheel-smoke.sh` searches for `xxsubtype.*.so`; uv CPython 3.15.2 has no such
      module, while the canonical Actions CPython 3.15.3 and Ubuntu's 3.14 provide it. An empty search
      result currently becomes downstream `cp` and compiled-module failures. Done when the fixture uses a
      compiled module present on every supported interpreter, or names its interpreter requirement and
      fails immediately with one clear prerequisite message.
- [ ] **CON357 — reproduce and classify the loaded ORT Rust suite outlier** [M, ★]. Found 2026-12-20:
      one pre-push selection rejected `test-ort-plugin-rust.sh`; the full bare run and an isolated rerun
      passed 16/16, and the hook removed its temporary log before classification. Done when repeated loaded
      runs preserve the failing suite log and identify the root cause, or the suite is proved stable under
      the same parallelism and host load with its timeout and cache behavior recorded.
- [ ] **CON358 — lifted-module cleanup must preserve pre-existing nested exports** [M, ★★]. Found 2026-12-20:
      `Invoke-WithFunctionModule` removes a lifted root with `Remove-Module -Force`; a prelude that imports
      `WindowsStevedoreDelegation.Security.psm1` also removes `WindowsScripts.Shared` exports. On pwsh 7.6
      the next `New-TestDir` then has neither the shared function nor the 7.7 cmdlet; pwsh 7.7 masked the
      module-lifetime bug. `New-TestDir` is now self-contained, but the cleanup still drops exports other
      suites may read. Done when cleanup removes only the lifted root and preserves every pre-existing
      module's exports and state, with a two-lift regression that checks the second lift's command lookup
      on pwsh 7.6 and 7.7; mutation-test the preservation guard.
- [ ] **CON359 — let a web build write WOFF2: brotli in `/opt/venv`** [S, ★]. Found 2026-12-21: fontTools 4.66
      in `/opt/venv` stops at "No module named brotli" when it saves a WOFF2, so jotrockenmitlocken cannot subset
      the engine's Noto Color Emoji chunks and ships them whole, 739 KB on a page with a few emoji.
      **In source 2026-12-21, unproved in an image:** `install_image_python_tools` builds `brotli`
      `PY_BROTLI_VERSION` against the venv's pinned setuptools (no cp315 wheel); contract row `woff2` checks the
      version and saves and reopens a WOFF2. Left: the next chain's `OK woff2` on every arch, then the
      jotrockenmitlocken build that subsets its emoji chunks.
- [ ] **CON362 — Dartdoc's lock reader tolerates CRLF checkouts** [S, ★]. Found 2026-12-21:
      `test-dartdoc-python.sh` reads `quality/dartdoc/uv.lock` with an LF-only `sed` anchor; a Windows
      checkout with `core.autocrlf=true` returns an empty pin and fails 1/52 before any test double.
      Done when lock readers accept LF and CRLF without changing the parsed pin, with both line-ending
      fixtures and a mutation that restores the LF-only read.
- [ ] **CON363 — browser suites diagnose a long TMPDIR before Chrome aborts** [S, ★]. Found 2026-12-21:
      Chrome exits with `FATAL: ... Socket path too long` when the nested suite TMPDIR and its
      `org.chromium.Chromium.* /SingletonSocket` path exceed the AF_UNIX limit; Node then waits for a
      DevTools endpoint that never appears. Done when browser launch uses a bounded short socket root or
      refuses the path immediately with its length, covered by a long-TMPDIR regression and mutation;
      a suite timeout is not an acceptable diagnostic.

- [b] **CON62 — the privileged lanes under `wslc` on a Windows host** [M, ★★]. Blocked
      upstream. The owner retired Rancher Desktop for `wslc` on Windows on 2026-12-14
      (Linux hosts keep nerdctl-full). wslc has no `--privileged`, `--platform` or `--device`, so
      the native and web lanes, emulated arm64, cameras and `/dev/kvm` run only on a Linux host
      ([`docs/linux-containers-on-windows.md` § What wslc cannot run](docs/linux-containers-on-windows.md#what-wslc-cannot-run)).
      Re-evaluate when microsoft/WSL#41545 (privileged/cap-add), #41123 (multi-platform) and #40988
      (devices) land, and pass `--secret-file` through wslc then.

- [ ] **CON142 — the resource monitor names every runtime-lane phase** [S, ★]. In source: `runtime_step_phase`
      and per-arch gate markers name every phase after the arch loop
      ([`build-resource-monitoring.md`](docs/build-resource-monitoring.md)). Left: read the next chain's
      runtime summary. Done when it has no `stage=?`.

- [ ] **CON146 — TVM's cross sysconfig export lags the wheelhouse's** [S, ★]. Found 2026-10-21 with
      CON114: `_tvm_target_python_sysconfig_export` (`tvm-python.sh`) took its triplet from `cross_target_triplet` and put the module's own dir on `PYTHONPATH`, the two things ab61b9e0 and fc5386eb took out of the wheelhouse's export. PR #656 (2026-12-09) ports those fixes; the sysconfig suite passes 25/25. (a host-shaped tag; the target stdlib shadowing the
      pinned interpreter's when the module sits in `lib/python3.X/`, not `lib-dynload/`). Left: check the tvm-ffi wheels of the next arm64 and riscv64 media chain for a target tag; if one comes out
      host-tagged or withdrawn, give TVM the wheelhouse's copy-and-synthesise export.

- [ ] **CON175 — prove Linux package system-library dependencies on a clean host** [M, ★★].
      On 2026-10-30 an AccelerANTgine AMD CPack prototype failed on clean Ubuntu 26.04 because
      `libgobject-2.0.so.0` was absent: the closure's default system list left GLib to the host, and
      the package declared only `libc6` and `libegl1`. **In source 2026-12-07** (owner decision: bundle):
      the default list is glibc and the GL dispatch libraries only, so GLib, GObject, gthread, X11, Xext,
      Xrender, ICE and SM travel ([linux-build-basics.md § The default system list](docs/linux-build-basics.md#the-default-system-list)).
      `test-elf-closure.sh` starts a GLib program with the host's GLib masked under `bwrap`.
      **Left:** rebuild the recorded CPU and GPU consumer packages and start their tar, deb and AppImage,
      with inference, on a clean Ubuntu 26.04 without GLib (the `clean-host-package-check` runner has it
      installed, so it does not prove this). **Owner decision 2026-12-07:** the GL dispatch libraries
      (`libGL`, `libEGL`, `libGLX`, `libOpenGL`) stay with the host as the driver boundary and are not
      bundled. A `.deb` declares their packages (`test-python-deb-depends.py` proves the scanner emits
      `libegl1`, `libgl1`, `libglx0` and `libopengl0`); a tarball or AppImage needs them installed on the
      host ([python-app-bundles.md § Packages](docs/python-app-bundles.md#packages)).


- [ ] **CON214 — SquashFS tools for non-executing AppImage inspection** [S, ★★]. Evaluated in throwaway
      `:latest` containers on 2026-11-03: Ubuntu's `squashfs-tools` 1:4.7.5-1 installs on amd64 and riscv64 and is in
      the arm64 ports index, 599 kB. `unsquashfs -o <offset> -lln` lists a payload without executing the candidate and
      shows symlink targets, `-d` extraction keeps absolute links as links, and `ulimit -f` stops a 300 MB payload at
      its cap with status 153. It has no size cap of its own. Left, at a planned rebuild: add the package to the
      package stage; a shared helper that finds the offset, lists first, refuses absolute, `..` and escaping symlink
      entries, then extracts under `ulimit -f`, with a crafted-image test. This does not establish provenance or GPU
      readiness.
      **In source 2026-12-07, unproved in an image:** `squashfs-tools` on every arch, `appimage-inspect`
      (`linux/scripts/06-packaging/appimage-inspect.sh`, on `PATH`) with `test-appimage-inspect.sh` crafting good and hostile
      images, and contract row `appimage-inspect`. Left: the next chain's `OK appimage-inspect` on three arches.
- [ ] **CON222 — evaluate offline gitleaks availability in consumer images** [S, ★★].
      On 2026-11-01, the cached Linux amd64 CPU image at registry digest
      `sha256:3c558d8828553ea2e3feedb97c99e15bb89a0820c6a056813876da4cd968d92c`
      had no `gitleaks` on PATH or in its selected bootstrap cache for its default user.
      With networking disabled, the shared lint gate attempted its pinned 8.30.1 download
      and failed before it could run its secret-scan self-test. Decide whether offline
      consumer linting belongs to the image contract; if so, include the pinned tool in
      the next image and verify the secret-scan gate without network access on each
      supported image architecture. This observation does not establish that the online
      bootstrap fails or describe the current mutable registry tag.
      **Owner decision 2026-11-20:** yes, offline linting is part of the contract. In source the same day:
      `install-lint-tools.sh` installs gitleaks at the pin on amd64 and arm64 (a real arm64 run reported 8.30.1 and
      found its planted token), the smoke's `FACT lint-tools` and the contract row carry it. The published `:latest`
      `abb3030d…` (revision `8634dbd6`) is built from it. Left: the secret-scan gate with networking off on amd64 and
      arm64.
- [ ] **CON223 — a smaller Linux image for lanes that need no toolchain** [L, ★★]. Chain work. `:latest` is 38 GB unpacked
      (12.5 GB of layers, measured 2026-11-27), and a pull takes about twice that on disk, so a 72 GB `ubuntu-26.04` runner cannot hold it and a job: WebDavClient run 41731774668 and
      OmniAccelerANT's docs run 41731757638 ran out of disk. Done when docs and pure-Python lanes pull an image that
      fits that runner with its job, gated like `:latest`.
      **In source 2026-12-07, not built:** `:latest-slim` (`docs/slim-image.md`). `linux/Dockerfile.slim` takes the
      relocated CPython and `uv` from each arch's child of the published `:latest` index, by digest, and the distro
      packages `slim-closure.py` reads from `ldd`. `build-slim-image.sh` gates it with the `slim-smoke` target (ten
      rows, `test-slim-image.sh`) and pushes the index without shrinking it; the chain runs it with
      `CROSS_SLIM_IMAGE=1`. Left: the first build on three arches and its size; then the docs and
      pure-Python lanes switched with the container actions' `addon: slim` (`docs/addon-images.md`). **Owner 2026-12-07:** no Flutter in the slim image; dartdoc sites
      (OmniAccelerANT's docs run) stay on `:latest`.
- [ ] **CON229 — every Windows compile through a cache** [M, ★★★]. Owner requirement (2026-11-05: everything is cached). The hub's sccache build (0.19.0+965c019.pr2809) carries the #2862 fix, so ORT's `onnxruntime_providers_cuda_llm` no longer runs nvcc bare.
  Later measurement, 2026-11-15: the complete `d9f129af` CUDA repeat has 6,304
  primary hits, including 605 NVCC hits, zero misses/cache errors/compiler failures
  and 605 unclassified non-cacheable compilations. Its five exports, all parent
  chains, 2,492 unchanged source files and six cache identities are audited. The
  same-source full producer supplies HailoRT 246 and GenAI 207 C/C++ hits; GenAI
  still runs CUDA directly. These dated receipts close the required G2 repeat,
  while the uncached paths and unexplained GStreamer counters keep CON229 open.
  The `a7ba976b` standalone HailoRT pass exports successfully but has no aggregate
  cache counters. Its shared session start, advanced stderr snapshot and upload
  drain are now explicit; a new product-build measurement is still required.
  The `0a822337` ROCm TVM/IREE RUN ends with a 9,995-hit WebDAV snapshot and zero
  misses/cache errors; earlier 3,323 and 9,914 checkpoints are not added. Native
  and Python CPU gates, ROCm code-object generation and both IREE GIL-disabled
  imports pass, but the image export fails on import/disk-full retries.
  The extracted multi-platform QNN SDK was still in that layer. Its required
  in-layer scrub now has regression and mutation coverage. The `6235d8b4`
  retry actually exports TVM/IREE with 9,995 cumulative C/C++ hits and zero
  misses/cache errors/compile failures, then stops before merge at 30.8/45 GiB.
  Its native TVM-FFI metadata is incorrectly labelled `0.1.dev1`; the scoped
  version correction and real metadata gate need new product-build receipts.
  The later `ee49f2dd` prefix passes all 11 images through media merge: TVM-FFI
  metadata is `0.1.14.post0` in both installations, and TVM retains 9,995 C/C++
  hits with zero misses/errors/failures. GStreamer reports 4,892 hits, 18 misses,
  103 cache errors and 32 compilation failures, whose causes remain unclassified.
  Standalone OpenCV plugin stats/stop wiring needs a new producer receipt; the
  original full trace was lost by a diagnostic `--no-cache` export. Retained
  log exports must consume an ARG nonce instead, including read-only mounts.
  Final-source CI, all complete lanes and device acceptance remain open.
  The full `93019e36` NVIDIA retry records 1,656 C/C++ hits but rejects all 605 CUDA calls on the separated `--std c++20` value. The working repair joins that option without changing C++20, warnings or architectures; a local actual-argv replay now records typed CUDA/PTX/CUBIN/device-code hits. The complete plugin and remote-cache repeat remain open.
  The later `6737933a` ONNX pass compiles and stages the CUDA plugin, with 299 CUDA and 616 CUBIN hits, zero non-cacheable calls and zero cache/compile errors. Both cache levels report 3,733 writes without failure. Its full product run then stops at the protobuf comment defect; a normal full retry and forced CUDA repeat are still required. The [resource page](docs/windows-build-resources.md#persistent-compile-cache-sccache) separates each stage and the retained raw-counter limits.
      Done 2026-11-06: the `cuda_llm` exemption is gone (CHANGELOG). The nvidia chain of 2026-11-06 compiled ORT's CUDA RUN through sccache, MoE kernels included: 4937 compilations, 0 failures, 4330 WebDAV writes; 1663 hits (25 %) on a freshly rebuilt toolchain. `Test-CudaCache.ps1` passed on that toolchain (4 misses, then 4 hits). The warm reruns of 2026-11-07 hit: ORT's CUDA RUN 5993 hits, 0 misses (PTX, CUBIN and nvcc 100 %, 30:26 against 2:00:39 cold), OpenCV's 3355 hits, 1 miss. Still open: 289 failed S3 writes in the cold RUN.
      Checked 2026-11-09: #2862 remains open and #2809 is merged; the pin is unchanged. The ARM64 goal at `7c575e34`
      rebuilt GStreamer with real compiler hits; after the disk refusal and selected cleanup, the full retry
      passed local smoke and publish gates. Native ARM64 device acceptance remains separate. The
      [resource page](docs/windows-build-resources.md#persistent-compile-cache-sccache) records the counters and limits.
      The source `5bd443ea` forced ONNX repeat now supplies real typed CUDA-plugin configuration hits:
      6,304 hits, zero misses/errors/failures, with 605 non-cacheable compilations retained.
      The audited full NVIDIA continuation reaches the final image; its disk-stopped parent
      still has raw exit 1. These counters do not close the per-stage uncached gaps below.
      What still compiles outside sccache, from the chain logs of 2026-11-05/06 (rocm, nvidia, arm64), longest first:

      | Stage | Step | Uncached share | Reason | Possible fix |
      |---|---|---|---|---|
      | merge (GStreamer) | meson setup probes | 382-385 s amd64, 1028 s arm64 | compile-and-link probes (`/Fe`) | not sccache's: fewer probes or a cached meson configure |
      | toolchain | host CPython, GIL and free-threaded | 237 s | MSBuild `build.bat`, and the RUN has no sccache mounts | mounts plus an sccache `cl` for MSBuild (`CLToolExe`), untested |
      | media-core (arm64) | target CPython | 204 s | same as host CPython | same |
      | merge (GStreamer) | gst-plugins-rs cargo | 177-190 s | cdylibs, which sccache cannot cache (documented) | a cargo target-dir cache mount or a version-keyed stage |
      | torch (rocm) | torchvision | 44 s, 0 requests | `BuildExtension` calls the compilers directly | an sccache shim on PATH, untested |
      | merge (arm64) | psutil sdist | 24 s | no sccache mounts; the shim copies clang-cl | sccache shim plus mounts |
      | base | `cargo install` tools, vcpkg zlib | not measured (cache hits) | sccache is not installed yet in that stage | low value |

      Not sccache, but cached: the LiteRT wheel uses Bazel's own remote cache (WebDAV only, no S3 level).
      In source 2026-12-07, proven by `SourceBuild.CompileCacheRouting.Tests.ps1` and its mutations, not yet by a chain:
      GenAI's `.cu` files (the CUDA launcher every configure gets), llguidance's cargo (`RUSTC_WRAPPER`; its own cdylib stays uncached),
      dav1d and x264 (the meson shim), PyAV and its twin (a `cl.exe` shim under `DISTUTILS_USE_SDK`), apache-tvm-ffi and
      its twin (Ninja plus the launchers), and the arm64 Vulkan validation layers' session, counters and drain. HailoRT
      and the OpenCV GStreamer plugin already start, report and drain in source. The next Windows chain must show each
      of these with requests and hits in its counters; until then they stay here.
      Open questions: the 569 "non-cacheable" nvcc runs in ORT's nvidia stats, and the rocm ORT run that lost its S3 level to a 10 s server-start timeout.
- [ ] **CON230 — Windows arm64 TensorRT** [S, ★]. Owner decision 2026-12-07: the plugin EP in the arm64 bundle,
      as on amd64. In source the same day: `Install-Tensorrt.ps1` fetches the 11.5.0.63 `Windows-arm64` zip, pinned by
      `TENSORRT_WINDOWS_ARM64_ZIP_SHA256` (measured from NVIDIA's download, every DLL `0xAA64` and self-contained).
      The cross lane builds the plugin against the arm64 cudart and stages the runtime set beside it with its notice
      and provenance ([§ TensorRT on the arm64 bundle](docs/windows-cross-builds.md#the-cuda-and-tensorrt-plugin-eps)).
      The image holds no second copy, and `bump_versions.py` hashes both arches' zips with `TENSORRT_VERSION`.
      Left: a `-Gpu -TargetArch arm64` chain that links the plugin and passes the arch gate, then a session on an
      arm64 NVIDIA device.

- [ ] **CON253 — Home Assistant keeps the cameras' model time, and warns when it rises** [S, ★★]. Found by the
      audit of 2026-11-12: no performance budget covers the Pi-class boards the cameras run on, as the
      perf-host baselines are for one desktop CPU. ObservANT's `/healthz` already reports `model_ms`,
      `capture_fps` and `cpu_percent`, and `linux/homeassistant/config/configuration.yaml` polls each of the
      three cameras' `/healthz` every 30 s and reads none of the three. The cameras run the installed
      release, so this watches the field after the fact; it is no gate.
      First step: three sensors per camera with a `state_class`, so the recorder keeps long-term statistics;
      an alert when the daily median of `model_ms` rises by about 25 %; and `model_ms` in the 21:00 summary
      (`catcam_evening_summary` in `automations.yaml`).
      Later, once ObservANT's `/healthz` names its `backend` and `execution_provider`, which is OxidANT's
      change: a sensor for each, so a silent fall back to tract shows (not double-checked).
      **In source 2026-11-19:** three sensors per cam, the day and week medians and `catcam_model_time_rise` in
      `packages/catcam_performance.yaml`, `model_ms` in the 21:00 summary, the README rows; Home Assistant's
      `check_config` passes it. Deployed to the live instance on 2026-11-19 (owner's leave that day, applied as a
      patch over its uncommitted lines; all 16 entities registered). Left: from 2026-11-26, a week of `model_ms` per
      camera, then fire `catcam_model_time_rise` once with a test value (Developer tools, set a day median).
      Done when `linux/homeassistant/README.md` lists the sensors under "The cat cams", the live instance has
      kept a week of `model_ms` for each camera, and the alert has fired once on a test value.

- [ ] **CON280 — the ORT-family source fetch when github.com/microsoft answers 404** [S, ★★]. From about 2026-11-17
      the repositories `onnxruntime`, `onnxruntime-genai` and `onnxruntime-extensions` answered 404. Every ORT
      source fetch checks the pinned commit and falls back by commit
      ([§ Source pins and fork fallback](docs/onnxruntime-single-source.md#source-pins-and-fork-fallback)).
      **In source (2026-12-07, owner decision):** `tool-pins.env` names three public mirrors
      (`ONNXRUNTIME_MIRROR_REPO`, `ONNXRUNTIME_GENAI_MIRROR_REPO`, `ONNXRUNTIME_EXTENSIONS_MIRROR_REPO`). They are
      tried after Microsoft and before the forks on Linux (`source-pins.txt`, derived by `sync_versions.py`), on
      Windows (`Get-OrtSourceFallbackRepoUrl`, passed by the driver) and, for ORT, in `Test-PatchesApplyClean.ps1`.
      Done 2026-12-08, on the owner's request: the three mirrors hold their pins; `Kataglyphis/onnxruntime` has
      `v1.31.1` at `6af1a932`, a tag made by hand that the owner kept.
      **Checked 2026-12-09 from this host (no build):** all three upstreams answer 200 again and serve their pins.
      A live run of `ort_source_fetch` with a missing primary fell back to the mirror for ORT, GenAI and extensions
      and verified each commit. Two gaps: the ORT mirror now has tag `v1.29.0` (pushed 2026-12-09; the QNN `ort_core` commit
      `2e2543fb` that ROCm and intel serve is in it); and the Windows probe
      `windows/scripts/diagnostics/Test-OnnxTuReplay.ps1` still clones upstream by tag, with no commit check and no
      fallback. Left: (a) done 2026-12-09 on the owner's decision: the mirror has `v1.29.0`, and a weekly sync job that pushes
      missing upstream tags is in PR #10 of `Kataglyphis/onnxruntime` (not merged yet; the token and the source while
      upstream is down are not yet proven; [§ Our mirrors](docs/onnxruntime-single-source.md#our-mirrors)); (b) a Windows host: port the probe
      to `Invoke-OrtSourceClone` and run it in the probe image; (c) a chain and a `patch-drift` run that log
      `verified from https://github.com/Kataglyphis/…`.

- [ ] **CON302 — NSIS setup beside MSI and MSIX** [L, ★★]. Owner decisions 2026-11-24. Today only AccelerANTgine
      and BeschleunigerBallett ship an NSIS setup, built by CPack with whatever makensis the Windows image floats to.
      OxidANT, OrchestrANT and OmniAccelerANT ship MSI and MSIX only, and no gate reads an NSIS setup.
      Decided:
      - Build in the Windows container beside WiX and makeappx. OmniAccelerANT packages its app on the host
        runners, so it needs a pinned NSIS there as well.
      - Test-sign now with a per-build test certificate, the setup and its uninstaller both. Use a real certificate
        with a cloud-HSM key before shipping to end users. The PFX password stays in the environment, never in the
        `!finalize` command line.
      - End-user apps only: OxidANT first as the pilot, then OrchestrANT CPU, OmniAccelerANT with ObservANT, then the
        CMake repos. No libraries (WebDavClient, ModelANT), no GPU variant until it is measured, and
        jotrockenmitlocken only once it has a Windows lane.
      - Defaults: an x86 stub on both architectures with an architecture check; per-machine; a setup that finds an
        MSI install of the same product stops with a message (non-zero exit when silent); the file is
        `<stem>-setup.exe`; a licence page (LICENSE plus the MSVC notice); CMake repos stay on CPack.
      - Releases already publish only after every lane is green (`release.yml` needs every lane); the setup joins
        through the collect pattern.
      - The x64 setup refuses to run on ARM64. It stops with a message that names the arm64 setup, and a silent
        run exits nonzero.
      - Test-signed setups go into GitHub Releases at once; the owner chose this against the recommendation to wait
        for the real certificate. The release collect step takes the test-signed `-setup.exe` too, and the release
        notes say the publisher is a test certificate until the real one exists.
      - The compressor is zlib. LZMA's stub code is CPL-1.0, so it ships only once a source-availability notice
        exists.
      - No PATH entry for the pilot.
      - OxidANT's Start-menu shortcut starts `gui` in NSIS, and in MSI and MSIX as well.
      Found 2026-11-25: the released setups AccelerANTgine v0.0.3 and BeschleunigerBallett v1.6.0 were built with
      NSIS 3.13, so both CVEs were already fixed there. But both ship the LZMA stub (7-Zip: `Method = LZMA:23`,
      `SubType = NSIS-3 Unicode`), CPack's default. Owner decision: switch to zlib and release again.
      `kataglyphis_cpack_common` now sets `CPACK_NSIS_COMPRESSOR` to `zlib` (92aba7707). AccelerANTgine's setup reads
      `Method = Deflate` since its pin moved (its run 45809448365); BeschleunigerBallett's v1.7.x setups were not
      read.
      Steps, in order:
      1. Phase 0, measure in Windows CI (owner: the Windows session, after its four Windows lanes have proven their
         final commit). The Windows lanes start only on `workflow_dispatch` or `workflow_call`, so
         dispatch on purpose. Measure the image's makensis version, how 7-Zip lists a setup, whether makensis takes
         the one-frame PNG `.ico`, time, RAM and size of zlib on OrchestrANT's 0.56 GB bundle (and of `/SOLID lzma`
         for the day it has its notice), the NVIDIA
         DirectML bundle size, and whether Start-menu shortcuts work in a Server Core container.
         The probe is `windows-nsis-probe.yml` with `Measure-NsisSetup.ps1` (2026-11-25); it measures everything above
         except the NVIDIA DirectML bundle size, which needs a released NVIDIA bundle and stays open.
         First run (2026-11-25, run 45669420315): the image carries makensis v3.13 and it takes the one-frame PNG
         `.ico`. Both compressors failed on OrchestrANT's bundle: makensis is not long-path aware and could not open
         a `hydra\test_utils` file past 260 characters under a long temp root, so a packager must build from a
         short root and check the bundle's longest path. Without `SetShellVarContext all` the shortcut went into the
         user's Start menu. Rerun 45678590167 from the short root `C:\np` (longest path 205 characters) passed:
         the 525 MB bundle packs with zlib to a 190 MB setup in 61 s at 52 MB peak RAM, which 7-Zip lists as
         `Deflate`, not solid. `/SOLID lzma` gives 127 MB in 173 s at 135 MB (`LZMA:23`, solid). With
         `SetShellVarContext all` a silent install in Server Core creates the all-users shortcut and the
         uninstaller removes it. Open: the NVIDIA DirectML bundle size.
      2. Pin makensis at 3.12 or later (owner: the Windows session, after the same proof; it changes
         the Windows image files and `versions.env`): 3.11 fixes CVE-2025-43715, 3.12 fixes CVE-2026-42171, Scoop ships 3.13.
         First read which NSIS built the setups AccelerANTgine and BeschleunigerBallett already released; below
         3.12 makes this a security fix, and those setups are rebuilt and released again. The pin goes in
         `versions.env` with a SHA256 and is installed in the final stage of `windows/Dockerfile`, so a bump
         rebuilds one stage. Record it in the toolchain manifest, give Renovate a custom datasource (the tags are
         `v313`, not semver), add a `bump_tools.py` spec, and list the stub's licences (zlib, bzip2, CPL-1.0 for
         LZMA) in `deps.json` and `license_obligations.py`. Pin or record 7-Zip too: the licence reader needs it.
         Done in the source on 2026-11-25, not yet in an image (the owner holds the Windows rebuild): `NSIS_VERSION`
         3.13 and `NSIS_WINDOWS_ZIP_SHA256`, `Install-Nsis.ps1` in the final stage into `C:\nsis` (first on PATH,
         `NSISDIR` set), the Test-Container check, `custom.nsis`, `spec_nsis`, the `deps.json` row with CPL-1.0 and
         bzip2-1.0.6. Two deviations: provenance is `C:\nsis\kataglyphis-provenance.json`, because the toolchain
         manifest is written in base; and base keeps scoop's floating `extras/nsis` until its next rebuild, since
         removing it re-keys the whole chain.
         **In source 2026-12-07, for the next base rebuild:** base installs no scoop NSIS and pins 7-Zip (CON305
         item 5); `Invoke-DownloadWithRetry -UserAgent`, and `Install-Nsis.ps1` downloads through it with
         `kataglyphis-build`. Left: the rebuilt base and final stage on Windows.
      3. The hub module `WindowsNsis.Common.psm1` with a template and `kataglyphis-common.nsh`: a stable uninstall
         key, the upgrade, the MSI guard and the architecture check. Pester tests go through an invoker seam, and
         `Invoke-PackagerTool` must be exported. `Resolve-MakensisExe` fails on any version but the pin, since
         GitHub runners carry their own NSIS.
         **In source 2026-11-26:** `WindowsNsis.Common.psm1` (`Resolve-MakensisExe`, `Assert-NsisPayloadPath`,
         `New-NsisFileList`, `Invoke-NsisPackage`), `windows/scripts/nsis/setup.nsi` and `kataglyphis-common.nsh`,
         `Invoke-PackagerTool` exported, `Nsis.Common.Tests.ps1` (9 cases, host-portable) and eleven `windows-lane.nsis-*`
         recipes, plus the shared `Assert-PackagerInput` and `New-PackagerParentDirectory` in `WindowsMsix.Common`. The uninstaller deletes only the files it listed. Both architectures' setups compile with the pinned
         makensis 3.13 on a Windows host; no setup was run, since a per-machine install changes the host.
         Left: a silent install, upgrade, refusal and uninstall run in a Windows container, and the OxidANT pilot.
      4. The gates' NSIS branches: package licence, binary equality, MSVC notice, ORT licences and
         `New-PortableBundle`, which copies an `.exe` today only beside a same-stem `.msi` or `.zip`. Linux tests
         use a fake 7z; the real one runs in the Windows lane. The device install job has no checkout, so a module
         call there needs the module in the artifact or a sparse hub checkout; consumers on old pins keep the
         inline block. After an uninstall only `Uninstall.exe` may remain.
         **In source 2026-11-26:** both Python verifiers read a `-setup.exe` through `7z -tNsis` (installed paths,
         `$` entries excluded, case duplicates refused, an exact extraction); `Get-NsisSetupFileNames` and
         `Test-NsisSetup` in `WindowsMsiLicense.Common` feed the MSVC notice gate and both ORT censuses;
         `New-PortableBundle` checks and ships a setup found by its header, of any name; the device job fails on
         any file but `Uninstall.exe` after the uninstall. `test_package_nsis_setup.py`, `Nsis.PackageGates.Tests.ps1`
         and fifteen recipes; the verifiers read the hub's real test setups on a Windows host. Since 2026-12-22 the
         device job checks out the hub and installs through `Test-InstalledPackages.ps1`.
      5. `Invoke-AuthenticodeSign`: the signtool part of `Invoke-MsixSign`, format-neutral, with `-Require` so a
         failed signature stops the build, plus a small script for makensis's `!finalize` and `!uninstfinalize`.
         **In source 2026-11-26:** `Invoke-AuthenticodeSign` and `Assert-AuthenticodeSigner` in `WindowsMsix.Signing`
         (`Invoke-MsixSign` delegates to it), `windows/scripts/nsis/Invoke-NsisSign.ps1` behind `!finalize` and
         `!uninstfinalize` with `= 0`, and the `SignPfx` setup key, which also checks the signer of the written setup.
         The password stays in `MSIX_PFX_PASSWORD`/`MSIX_CERT_PASSWORD`; signtool's `/p` is now redacted in the build
         log, which printed it in plain text before. On a Windows host a real makensis 3.13 build test-signed and
         timestamped setup and uninstaller, and a wrong password stopped makensis with no setup written. Left: the
         OxidANT pilot with a per-build test certificate.
      6. `CPackCommon.cmake`: a version-free uninstall key (old versioned entries stay once; the release notes say
         so), `NSIS_DEFAULT ON|OFF` beside `WIX_DEFAULT`, the combined licence page, and a short file name or a path
         length check. CPack signs through `CPACK_NSIS_EXECUTABLE_PRE_ARGUMENTS`; a hub `NSIS.template.in` is needed
         only to change `.onInit` or the registry view.
         **In source 2026-12-07:** all four, plus `NSIS_SIGN_PFX` (a generated `!finalize`/`!uninstfinalize`
         header passed as `/X!include`) and `CPackNsisPathCheck.cmake` as a CPack pre-build script;
         `test-cmake-cpack-nsis.sh` covers them on Linux. Left: a real CPack NSIS build on Windows (makensis
         reads the `/X` argument, signs both, the check sees the staged tree) and the consumers' release notes.
      6a. The CPack setups that already ship: `cmake/CPackCommon.cmake` sets `CPACK_NSIS_COMPRESSOR` to zlib since
         2026-11-25 (above), so no LZMA stub ships at a pin that carries it.
      7. The pilot, OxidANT: `-SkipNsis` reaches `Invoke-WindowsLane.ps1` and `Build-GpuCandidate.ps1`, the payload
         is `$payloadFiles` plus the exe, the release pattern is `*/packages/*-setup.exe`. The Start-menu shortcut
         runs `gui`, so the MSI and MSIX shortcuts change in the same commit; no PATH entry. Install the x64 setup on
         the bare runner (`host-command`), because the image carries every DLL; then arm64 on the device.
         **In OxidANT 2026-11-27 (4890c0a), its Windows round running:** `Build-Windows.ps1`'s NSIS Setup step
         builds `kataglyphis_cli-<VERSION>-<arch>-setup.exe` into `dist/windows-<arch>/packages/`. The payload is the
         verified portable bundle rather than `$payloadFiles`, so the setup installs what the zip ships. A per-build
         `New-TestSigningCertificate` signs it, its random password only in `MSIX_PFX_PASSWORD`; the MSI guard reads
         `wix/main.wxs`'s UpgradeCode; the MSI (`Arguments='gui'`) and MSIX (`uap10:Parameters="gui"`) shortcuts start
         `gui` too. The bundle now ships `licenses/msvc-runtime/` (`Copy-MsvcRuntimeNotice`), and the licence page
         appends its notice. The licence verifier, the ORT licence check and `Assert-PackageMsvcRuntimeNotice` grade the
         written setup. OxidANT's `Test-NsisSetup.ps1` installs, upgrades, runs and uninstalls the x64 setup on the bare
         runner; the hub's device job does the arm64 one through `installed-run-command`. The release collects
         `*-setup.exe`. Left: the green Windows round, and OxidANT's MSI and MSIX payloads still lack the MSVC notice.
      8. Then OrchestrANT (format `nsis` in the Python packager), OmniAccelerANT (its installer module is in the hub
         as `WindowsAppFolder.Common`, and `Install-Wix.ps1` installs the pinned WiX on a runner; left: the pinned
         NSIS there, and ObservANT's hooks, which add a local-subnet firewall rule and an all-users Startup shortcut
         that the uninstaller removes), then the CMake repos.
      Open for the owner: nothing. The owner answered all five questions on 2026-11-24 (see Decided):
      - ~~whether the x64 setup refuses to run on ARM64 or only warns~~: it refuses.
      - ~~whether test-signed setups go into a Release~~: yes, at once, against the recommendation.
      - ~~a PATH entry for Python apps~~: none for the pilot; a pinned EnVar plugin stays an option for later.
      - ~~the compressor~~: zlib until the CPL-1.0 notice exists.
      - ~~OxidANT's Start-menu argument `gui` in MSI and MSIX too~~: yes, in the same change.
  Owner 2026-12-08: NSIS pilot in OxidANT starts now. Status: not started.

- [ ] **CON303 — the remaining docs phases** [L, ★★]. Owner decisions 2026-11-24, after the docs audit. The first
      phase is in: the narrowed priority 4, `writing-docs.md`, `glossary.md`, `decisions.md` and the `doc-prose`
      ratchet. Each later phase lowers the census rows it improves, in the same commit.
      - Move the dates and ids out of instructions, page by page, into `docs/decisions.md`.
      - Slim the hub `AGENTS.md` toward 6000 words. Its lines ~42-441 are one-liners appended under "Project
        priorities"; each moves to the page that owns it, and the "Copied X carries Y" lines become data for the
        copy-coverage gate.
        First pass done 2026-11-26: 26,270 to 12,299 words; the one-liners moved to their owner pages
        (`docs/INDEX.md` § Invariants by topic). Second pass done 2026-11-27: 7,321 words. The Linux Build
        Rules, Validation, Container Architecture, Quick Reference and Build Workflow bodies keep only the
        rule and a link, and every moved invariant table is a bullet list, one clause per sentence. Word
        budget done 2026-11-27: 5,194 words, under the 6000 target; Caching discipline, Repo Map, Shell
        safety, Push and Publish, Background jobs and Documentation Maintenance moved to their owner pages.
        Next: a wording pass over the invariant lists, whose items still use the old terse terms
        ("retain", "carry"); and the Companion files table as a data file that
        `verify_script_copy_coverage.py` reads (a larger change).
      - Split `code-quality-tooling.md`, `failure-modes.md`, `windows-builds.md` and `dependency-updates.md` into pages under about 800 lines.
        Done 2026-12-09: all four (PRs #621, #625, #627, #628).
      - Bring each consumer's `AGENTS.md` toward 3000 words, with a "Common tasks" block at the top, and seed its
        census (`verify_doc_prose.py --root . --seed`) and its README census (`verify_readme_length.py --root .
        --seed`).
      - Done 2026-11-24: `readme-length` holds every root README to 700 words and 160 characters a line (owner
        decision); badge lines and lines that are only a link are exempt. A README over them has census rows that
        may only fall. The hub README now fits both: 98 lines, 563 words, no line over 160 characters.
      - Done 2026-12-07: `doc-dupes` also compares passages within one page. The 19 same-page pairs were
        resolved to one owner each first, so the check went on with no allowlist row.
      - Let `agents-drift` also check from docs to tree, so a deleted package the docs still name fails.
      2026-12-08: the code-quality-tooling page is split into topic pages (PR #621). The failure-modes, windows-builds and dependency-updates splits are PRs #625, #627 and #628 (merged 2026-12-09). The next docs phases follow their merge.
      2026-12-13: the owner's hard cut supersedes the 6000 and 3000 word targets above; the hub `AGENTS.md`
      is under 3000 words. The rest continues as CON348 and CON349.

- [ ] **CON348 — docs wave 2: one site builder, the API under `/api/`, drift lists out of AGENTS.md** [L, ★★].
      Owner decisions 2026-12-13 (docs/decisions.md). Starts once the hub's `docs/family-site` and `docs/hard-cut`
      pull requests are merged.
      1. Switch OxidANT, OmniAccelerANT, ANThology and jotrockenmitlocken to the shared builder, with the family
         menu and the rustdoc or dartdoc reference under `/api/` of the same site.
      2. In every consumer that runs `agents-drift`, move the unit list to `docs/crates.md` (or the repo's
         equivalent page) and the workflow and console-script list to `docs/ci.md`. Set `[agents] units` and
         `workflows` in `quality-report.toml`, and link each page from sections 1 and 5.
      3. Bump each consumer's hub pin to the merged commit, run `verify_doc_prose.py --root . --seed-words` there
         once, and lower its `AGENTS.md` toward 1500 words.
      Done when every active consumer builds its site through the shared builder and no consumer `AGENTS.md`
      carries a drift list.

- [ ] **CON349 — docs wave 3: cut every page over 3000 words** [L, ★★]. Owner decision 2026-12-13. Hub first, then
      each consumer after its `--seed-words`. Split a page by topic or delete its history (git and the CHANGELOG keep
      it), lower its `words` row in the same commit, and delete the row once the page fits. The hub's pages over
      the ceiling, with their words when the ceiling went on:
      `docs/shared-script-libraries.md` 27595, `docs/linux-accelerator-images.md` 26053,
      `docs/cross-build-verification.md` 23158, `docs/build-cache-tiers.md` 21816,
      `docs/consumer-image-contract.md` 20712, `docs/linux-cross-failures.md` 19900, `docs/linux-cross-builds.md`
      18541, `docs/windows-cross-builds.md` 18514, `docs/geniex-local-ai-setup.md` 5802, `docs/windows-rocm.md`
      16735, `docs/windows-build-lanes.md` 15676, `docs/windows-failures.md` 15017, `docs/local-proof-workflows.md`
      13568, `docs/windows-build-invariants.md` 13529, `docs/windows-build-resources.md` 12259,
      `docs/third-party-licenses.md` 11987, `docs/windows-build-matrix.md` 11931, `docs/linux-host-setup.md` 11073,
      `docs/windows-host-setup.md` 10366, `docs/onnxruntime-single-source.md` 10127,
      `docs/windows-sources-and-smoke.md` 9998, `docs/docs-sites.md` 9817, `docs/python-ci.md` 9812,
      `docs/gate-operations.md` 9193, `docs/dependency-rewrite-driver.md` 8982,
      `docs/dependency-fleet-and-sources.md` 8441, `docs/dependency-pins-and-lockfiles.md` 8473,
      `docs/adopting-in-a-new-project.md` 8552, `docs/python-app-bundles.md` 7413, `docs/mutation-gate.md` 7253,
      `docs/windows-script-reference.md` 7240, `docs/size-and-complexity-gates.md` 6165,
      `docs/artifact-copy-completeness.md` 6117, `docs/linux-build-basics.md` 6076, `docs/gen1-riscv64-genai.md`
      5972, `docs/upstreamable-patches.md` 5953, `docs/gate-history.md` 5835, `docs/shell-and-container-gates.md`
      5722, `docs/cpp-and-python-tooling.md` 5565, `docs/readme-and-docs-gates.md` 5307, `docs/other-failures.md`
      5240, `docs/windows-container-build-performance.md` 5230, `linux/ansible/README.md` 5034,
      `docs/gpu-artifact-receipts.md` 4774, `.github/actions/README.md` 4751, `docs/gate-reports.md` 4490,
      `docs/hailo-support.md` 4259, `docs/vulkan-foreign-arch-sdk.md` 4058, `docs/rancher-desktop-linux-containers.md` 4041,
      `docs/ftp-deploys.md` 3912, `docs/overview.md` 3714,
      `docs/build-parallelism-memory-tuning.md` 3694, `docs/duplication-and-knob-contracts.md` 3670,
      `docs/image-acceptance.md` 3658, `docs/windows-agentic-loop.md` 3555, `docs/language-ai.md` 3406,
      `linux/sccache-s3/README.md` 3347, `linux/monitoring/README.md` 3233, `cmake/README.md` 3199, `linux/llm-stack/README.md` 3139,
      `shared/config/README.md` 3048.
      Done when `docs/scripts/doc-prose/` holds no `words` row but the `*` row.

- [ ] **CON305 — one Renovate call moves every pin** [L, ★★]. Owner request 2026-11-25. `bump_versions.py
      --audit-coverage` lists who moves each pin, and every `renovate-local.sh` run prints its brief form. On
      2026-11-25 one call wrote 185 of 550 keys; 115 versions move only by `--write-all` or by hand. In order:
      1. Drift: `LLVM_COMMIT`, `TVM_COMMIT`, the ORT and GenAI Windows source commits, ORT's Dawn tag and
         `LIBVPX_MESON_COMMIT` stay while Renovate moves their owner. Each gets a spec extra or a Renovate
         digest hint that moves it in the same call. Done for `LLVM_COMMIT` and `TVM_COMMIT` (safe-tier specs
         of the tag Renovate wrote) and `LIBVPX_MESON_COMMIT` (its wrap's branch head and archive SHA256, once per
         GStreamer version). Open: the ORT and GenAI commits are held and their upstream answers 404 (CON280);
         Dawn comes from ORT's `deps.txt` on the same upstream.
      2. Done 2026-11-26: `source-pins.txt`'s ORT and GenAI rows take tag and commit from `versions.env`
         through `sync_versions.py` (`source_pins.py`); `--check` fails a row that differs or is missing.
      3. The report tier and plain MANUAL pins with a feed move to the safe tier, each with its oracle. Open: no key
         moved yet; each needs the check that proves its new version (patch drift, an artifact, a build) named first.
         Until then `--approve KEY` moves one report key in the same call.
      4. In source 2026-12-07: `bump_versions.py --approve KEY[,KEY]` and `renovate-local.sh --approve` lift an
         `OWNER_DECIDED` lock (Node, Renovate's Node, CPython minor, JDK, the three WiX majors) or write one
         report-tier key; the report lists every lock. `WINDOWS_LTSC` follows MCR's `ltsc*` tags since 2026-12-07
         (owner decision that day): report tier, an `OWNER_DECIDED` lock, moved only by `--approve WINDOWS_LTSC`
         together with `WINDOWS_BASE_DIGEST`. Done 2026-12-08: `CUDA_ARCHITECTURES` is an `OWNER_DECIDED` lock (the owner kept the list at `75;86;87;89;120`).
      5. Base's floating scoop tools get pins at the next base rebuild, which re-keys the Visual Studio layer.
         **In source 2026-12-07:** `scoop-pins.json` pins eleven tools with a SHA256 per download, checked
         against scoop's cache after each install; `custom.scoop` and `spec_scoop` move them. Left: the
         rebuilt base on Windows, which proves scoop's cache naming and every hash. OpenSSL is pinned since
         2026-12-07 (owner decision that day): `OPENSSL_WINDOWS_VERSION` and both installers' SHA256 in
         `versions.env`, fetched through the asset mirror, then the LAN preseed, then slproweb. Left: fill the
         mirror (`fill-asset-mirror.sh --apply` with both URLs and SHA256s) before slproweb deletes 4.1.1, and the
         rebuilt base.

- [ ] **CON325 — BeschleunigerBallett: two functions the C++ initialiser fix revealed** [S, ★]. The same scanner
      fix keeps BB's oversized C/C++ count at 86 (develop c54318fa) but moves two rows:
      `ASManager::getBlasHandles` (read 126, is 8) and `ASManager::tlasInstances` (read 106, is 25) were swallowing
      `Src/GraphicsEngineVulkan/renderer/accelerationStructures/ASManager.cpp:177 ASManager::compactBLAS` (117
      lines) and `Src/GraphicsEngineVulkan/vulkan_base/PipelineBuilder.cpp:109 PipelineBuilder::buildState` (87).
      Work in BB, after its hub gitlink reaches the fix. Done when neither is over 80 lines. OxidANT, OrchestrANT,
      OmniAccelerANT and ANThology read the same count before and after the fix and need no row.
- [ ] **CON326 — AccelerANTgine: split `bind_onnx`, which the C++ initialiser fix revealed** [S, ★★]. The fixed
      `lang_units.py` (2026-11-30, owner: fix the scanner, re-baseline once) stops taking `::` in a trailing return
      type for a member initialiser list. At develop 9339520b it reads AccelerANTgine's oversized C/C++ functions
      as 4, not 11; seven of the old eleven were swallowed neighbours (`plugin_library_path` read 228 lines, is
      36). Newly visible: `Bindings/python/kataglyphis_bindings.cpp:158 bind_onnx` (171 lines). Still over 80:
      `bind_yolo` (152), `bind_text` (90), `Test/commit/webrtc_streamer_test.cpp:99 TEST` (101). Work in
      AccelerANTgine, after its hub gitlink reaches the fix. Done when its `quality-report.sh` lists no
      `bind_onnx` over 80 lines.
- [ ] **CON340 — a real restore of the NAS backups, once a quarter; the first by 2027-03-01** [S, ★★★]. The weekly
      backup reads its copies back (`linux/ansible/scripts/backup_verify.py`), but without the age key, which is
      in the password manager and never on pi-1. So nothing proves a bundle decrypts or a copy restores. By hand,
      on a machine other than pi-1, by 2027-03-01 and then by each 1 June, 1 September and 1 December:
      mount the NAS share and decrypt the newest `secrets/pi-1/*.tar.gz.age` with the key
      (`age -d -i backup-key.txt ... | tar -tzf -` lists it). Open the Semaphore and Grafana SQLite snapshots in it
      (`pragma integrity_check`). Open the newest Home Assistant `.tar` and check its `backup.json` has the expected
      date; an onboarding test instance restoring it is the full proof. List the Borg mirror with
      `borg list` and the passphrase from the bundle's `configuration.json`.
      Done when each of the four restored or listed, the date is noted here, and the next date is set.
      Steps in `linux/ansible/README.md#restoring`.
  Owner 2026-12-08: Zugriff prüfen. The NAS address is in neither the repo (`private.yml`) nor the family-hosts note; the owner has to supply it.
      Owner decision 2026-12-08: the NAS address is not given yet, so the item stays open and deferred.
- [ ] **CON347 — `test-python-types.sh` runs past the pre-commit verify timeout on a loaded host** [S, ★★]. Found on
      2026-12-08, when the changed-line sample (CON345) picked the one entry for a one-line edit to
      `lint-python-types.sh`: the verify step ran past 300 s with no output, and the hook refused the commit. The same
      suite passed in 357 s before that change. Left: find the stall (the suite's own time on an idle host, and whether
      a child waits on a file or a port). Done when a one-line edit to `lint-python-types.sh` passes the hook on a loaded
      host. The AGENTS.md rule applies: fix the suite, never raise its timeout.

  Owner 2026-12-08: the owner wants the check done by the agent. Status: not started; the list of GPL parts that ship in the Windows installers comes next.

## Open — OmniAccelerANT target parity (owner plan 2026-11-30)

The hub's and ModelANT's share of OmniAccelerANT's target-parity plan; the IDs in brackets are that plan's, and the
app's rows are in its `BACKLOG.md`, section *Open — target parity*. Owner decisions that bind here: the agent loop is Rust
in OxidANT; Qwen3-0.6B is the baseline model ([LAI-M4](docs/language-ai.md#milestone-0-groundwork-in-the-hub-and-modelant));
no MCP; GPU proof by scripted hand receipts; Hailo proven on a Pi 5 AI HAT+ 2 (Hailo-10H); MIGraphX on Windows wanted.

- [ ] **CON309 — espup and ESP-IDF in `:latest-esp`, for a firmware lane (TP-W1.7)** [M, ★★]. OmniAccelerANT builds
      `firmware/esp32-s3` with a host espup (`scripts/linux/lib/espup-env.sh`, pins in `tool-pins.env`) and the
      ESP32-S3-EYE app in a separate `espressif/idf` image; neither is in the family image (the owner rule "everything in the image" is superseded for ESP on 2026-12-08). Done when `:latest-esp` builds all three firmware trees offline and a smoke gate builds one. In source 2026-12-08 the install is the add-on `Dockerfile.esp`, built by `build-addon-image.sh --addon esp` (`docs/addon-images.md`); `CROSS_ESP_IMAGE=1` builds it in the chain.
      **In source 2026-12-08, unproved in an image:** `install-esp32-toolchain.sh` in the add-on `Dockerfile.esp` installs
      the pinned espup with Xtensa Rust 1.100.0.0, espflash, ESP-IDF v5.5.6 at its commit and ESP-WHO
      at OmniAccelerANT's commit. `ESP32_ENV=/opt/esp32/env.sh` puts them on `PATH`. The install and the `esp32`
      contract row build ESP-IDF's `hello_world` for esp32s3 offline. Crates and managed components still come from
      their registries. The installer ran to its end in a container from `:latest` on amd64, `hello_world` included:
      `/opt/esp32` 1.7 GB, `/opt/esp-idf` 0.7 GB, `/opt/esp-idf-tools` 3.4 GB, `/opt/esp-who` 60 MB. ESP-IDF's
      `install.sh` runs on a `PATH` without the image's venvs, since it refuses to nest one. Left: the next chain's
      `OK esp32` on amd64 and arm64, then the app's firmware lane (TP-W1.7).
- [ ] **CON311 — the live check runs inference on a published app (TP-W0.3)** [S, ★★★]. In source 2026-12-07:
      `check-live-site.js --inference` calls the app's `self.kataglyphisLiveCheck` hook (two cats in `two_cats.jpg`,
      `abc` → `defg` on the tiny model), and `docs-site.sh live` runs it for an app that publishes `live-check.json`
      ([the hook](docs/ftp-deploys.md#the-inference-hook)). Proved in Chrome against fixture pages, one of whose
      workers rejects as ORT Web would. Open: no app exposes the hook. Done when a consumer's published app does, and
      its docs job's live check fails on a build whose worker cannot load ORT Web.

- [ ] **CON312 — Firefox for Playwright in `:latest` (TP-W8.2)** [M, ★★]. WebKit out 2026-12-08 (the owner's answer in the prompts). After CON137 (the Python
      package without its browser download): Playwright's Firefox build, pinned and in the image, so the
      app's browser suites run in Chromium and Firefox. Done when the image smoke opens a page in each.
      **Firefox in source 2026-12-07, unproved in an image:** revision 1572 with both SHA256s (`tool-pins.env`), installed
      into `/opt/ms-playwright` by `install-playwright-browsers.sh`, refused when the wheel names another revision.
      Rendered a page on the host. **WebKit removed 2026-12-08 (the owner's answer, WebKit out):** the installer, its pins,
      the test cases and the contract's `playwright` probe drop it. PR #608 had merged WebKit beside the distro GStreamer.
      The earlier amd64 proof in a container covered WebKit too. Left: the next chain's `OK playwright` on the image
      (Chromium and Firefox).
- [b] **CON313 — the libhailort packaging contract (TP-W7.3)** [M, ★]. Which libhailort files a consumer ships with
      which licence texts; the host's `hailo_pci` DKMS and video group; the flatpak device argument; the Windows
      driver (never run on a device, [hailo-support.md](docs/hailo-support.md)). x64 ships it opt-in and unverified
      (owner). Blocked on OxidANT's Hailo backend (its TP-W7.2). Done when a shared check refuses a package without
      the texts or with a host-only library.
- [ ] **CON314 — productize the `:winamd64-rocm` MIGraphX plugin EP (TP-W11.3)** [M, ★]. Settles CON256 (e): the
      owner wants Windows consumers on `migraphx-ep.dll` beside DirectML. **In source 2026-12-07:** the contract's Windows
      column (name `MIGraphX`, `ORT_AMDGPU_EP_ROOT`, `<root>\migraphx-ep.dll`, notices `LICENSE`, `licenses\` with
      `AMDMIGraphX\`, `provenance.txt`), the EP build staging those notices, and the smoke gate's
      `Get-OrtAmdgpuPluginFinding` on every lane ([windows-rocm.md](docs/windows-rocm.md#the-plugin-eps-consumer-contract)).
      Left: a rocm chain whose smoke passes the new check, the parity receipt on the RX 9070 XT under Windows (a
      profile from `verify_ort_profile.py --device migraphx`), and the open redistribution of TheRock's HIP DLLs beside
      the module. Done when the published `:winamd64-rocm` carries it under that contract.
- [b] **CON315 — the detector as a HEF for Hailo-10H, in ModelANT (TP-W7.1)** [L, ★]. ModelANT, which has no
      backlog of its own. Compile DEIM-D-FINE-N with Hailo's Dataflow Compiler, int8 calibration, a contract against
      the fp32 model; whether DEIM compiles is unknown. Blocked on the owner accepting the Dataflow Compiler's EULA.
      Done when a ModelANT release carries the HEF and its contract passes on a Pi 5 AI HAT+ 2.
- [ ] **CON318 — publish a `:latest` with 08fd3314b (riscv64 GCC without LIBRARY_PATH)** [S, ★★]. The published
      `:latest` was built 2026-11-26 (revision 8634dbd6), before the fix of 2026-11-28, so OrchestrANT's riscv64
      on-request job still fails `fix_cmake_link` with `cannot find -lgcc_s_asneeded` (run 46169799489, hub issue
      #276). The owner chose the next planned image build over an extra one (2026-11-30). Done when a `:latest` with
      08fd3314b is published and OrchestrANT's riscv64 job is green, which closes #276.
- [ ] **CON319 — XNNPACK and DNNL in the Windows chain ORT** [M, ★★]. **In source** (f5645dfa1, 6a3aab929; `Build-OnnxFromSource.ps1` builds both EPs); left: the next `:winamd64` registers them and OrchestrANT's two cases run. Found 2026-11-30 in a local `:winamd64`
      (created 2026-10-17; re-check the current tag first): OxidANT's `kataglyphis_py_bridge` offers OmniAccelerANT's
      device names `xnnpack` and `dnnl` on Windows, and ORT 1.31 there answers "XnnpackExecutionProvider is absent from
      the loaded ONNX Runtime" (DNNL alike), while `cpu`, `auto` and `tract` find both cats. OrchestrANT's
      `tests/unit/detector/test_oxidant_two_cats.py` skips the two devices for it. Done when both register in
      `:winamd64` and those cases run there instead of skipping.
- [ ] **CON321 — a Python extension for Android in `:latest`: OrchestrANT's APK (owner 2026-11-30)** [L, ★★★].
      OrchestrANT takes OmniAccelerANT's devices through OxidANT's `kataglyphis_py_bridge` (PyO3 module
      `orchestrant._oxidant`, OrchestrANT `native/`); on Android that is tract only, as OmniAccelerANT's. The image has
      Flutter, the SDK and NDK 30 (`versions.env`), but no Flet build toolchain (`flet build apk`) and no Android
      CPython headers or `libpython` for PyO3's cross build (`PYO3_CROSS_LIB_DIR`) to `aarch64-linux-android`.
      Re-derive against the current `:latest` first. Done when `:latest` builds OrchestrANT's APK with the module
      offline and the emulator smoke detects both cats in `two_cats.png` on tract.
      Re-derived 2026-12-01 on a local `:latest` (created 2026-11-26): `/opt/venv` has `flet`, `flet-desktop` and
      `flet-web` 1.0.5 but no `flet-cli` (`flet build` tries to pip-install it and fails on the read-only venv);
      Flutter 3.50.1, JDK 21, NDK 30, rustup target `aarch64-linux-android` only; the emulator image is
      `google_apis;x86_64`. Flet 1.0.5's `flet build` needs, each fetched at build time unless pre-seeded: Flutter
      major.minor 3.44 (`.fvmrc` 3.44.8; Flet 1.1.x wants 3.47, none wants 3.50), exactly JDK 17, the
      `flet-build-template.zip` of its release, and serious_python 5.0.0's python-build release 20260921 (CPython
      3.14.7, the default; 3.12–3.14 only, so not the image's 3.15): `python-android-dart-3.14.7-<abi>.tar.gz`
      (arm64-v8a sha256 `a60e8905a4844c7f3329178daabb54fa1966bc6ab3d81b318266fa6bf83e43d9`, 11 MB, carries
      `libpython3.14.so` and no headers) plus dart-bridge 1.10.0's `libdart_bridge-android-<abi>-py3.14.so`, cached
      under `FLET_CACHE_DIR`. PyO3 needs no headers: a `PYO3_CONFIG_FILE` naming that `libpython3.14.so` links the
      module; `python-android-mobile-forge-3.14.7.tar.gz` (277 MB) is only needed for a sysconfigdata cross build.
      The x86_64 emulator needs the module for `x86_64-linux-android` too. Owner decisions 2026-12-01: the newest
      Flet, built with the image's own Flutter 3.50 (no second Flutter SDK) and the pinned JDK 21 (no JDK 17), so
      Flet's version checks have to accept or be pointed at those; the APK carries arm64-v8a and x86_64 (second
      Rust target, CPython tarball and module build); Gradle and pub are warmed by one `flet build apk` of a stub
      app at image build time.
      Implemented 2026-12-02, awaiting the image build: `06-packaging/install-flet-build.sh` (package stage, amd64)
      puts flet-cli 1.1.4 behind `flet-build`, seeds `FLET_CACHE_DIR`, warms `/opt/gradle` and `/opt/pub-cache`,
      stages `/opt/android/python/<abi>/{lib/libpython3.14.so,pyo3-config.txt}` and adds `x86_64-linux-android`
      (`docs/consumer-image-contract.md#flet-builds-android-apks-offline`). Proven in the local `:latest` by hand:
      a stub APK for both ABIs on Flutter 3.50.1 and JDK 21, then again under `--network none`, and a PyO3 0.30
      cdylib linked to `libpython3.14.so` for both targets. Left: (1) a real image build, watching the
      `flet-build` step's time and the layer size (the probe's Gradle home was 5.7 GB before pruning);
      (2) done 2026-12-02: OrchestrANT's `flet` pins and the hub's `FLET_VERSION` are 1.1.4; (3) OrchestrANT's Android
      Python dependencies, which the wheelhouse does not cover, so a fully offline build needs them seeded or
      vendored; (4) a contract row or smoke that runs `flet-build` in the shipped image; (5) the emulator smoke
      with both cats on tract.
      (4) in source 2026-12-07: contract row `flet-build` checks the prerequisites in the shipped image (version,
      libpython and PyO3 config per ABI, both Rust Android targets, writable caches, the template). A full
      `flet-build build apk` stays a lane step.
- [ ] **CON327 — the chain GenAI install carries its own licence texts** [S, ★★★]. Found 2026-11-30 (TP-W2.1):
      `/usr/local/lib/onnxruntime-genai` in `:latest` and the `:winamd64` GenAI root hold no LICENSE, no
      ThirdPartyNotices.txt and no llguidance licence. The chain wheel has none either. OmniAccelerANT therefore took them
      from forks at the pinned commit d01b2441 while `microsoft/onnxruntime-genai` answered 404, and its inventory still
      lacks the Rust crates llguidance links in (owner: generate them from llguidance's pinned Cargo.lock). Install the
      texts from the source tree GenAI is built from, plus the llguidance crate texts, as the ORT wheel licences are.
      In source since 2026-11-30: `genai_install_licenses` (Linux) and `Install-GenaiLicense` (Windows) install GenAI's
      LICENSE, ThirdPartyNotices.txt and llguidance's LICENSE under `licenses/onnxruntime-genai`, and the Linux artifact
      gate requires the first two. Since 2026-12-02 both lanes also stage the llguidance crate texts into
      `llguidance-crates/` with a `manifest.json` of hashes, which the Linux gate requires. Left: a chain that
      publishes them, the consumer switch. Done when both images' GenAI roots carry them and a consumer stages them
      by hash instead of keeping copies.
      Read 2026-12-29 in `:latest` (`235032a1`): `/usr/local/lib/onnxruntime-genai/licenses` holds all of them. The wheel
      still has none: `onnxruntime_genai-0.19.0.dist-info` has no `licenses/`, and its METADATA says only MIT. An app package takes the
      wheel, so OrchestrANT's licence checks went red until its notice took the texts from the hub's catalogue (#1203).
      Left as well: put the texts into the wheel's `dist-info/licenses` on Linux and Windows. The Windows DirectML wheel
      also needs the text of the `D3D12Core.dll` it brings.
- [ ] **CON328 — the Linux GenAI install drops the unused `libllguidance.so`** [S, ★]. `:latest` still installs
      `lib/libllguidance.so` beside `libonnxruntime-genai.so`, though GenAI links llguidance statically (no NEEDED
      entry, checked 2026-11-30). `Build-OnnxGenaiFromSource.ps1` already removes the Windows copy (38 MB). In source
      since 2026-11-30: `60-build-genai.sh` removes it and the GenAI artifact gate fails on one. Left: a chain that
      publishes it. Done when the Linux install has no `libllguidance*` and the image smoke checks that.
- [ ] **CON329 — `:latest`'s cross GCCs run the x86 `as`: the package image lacks their binutils** [M, ★★].
      Found 2026-11-30: in `:latest` `riscv64-linux-gnu-gcc a.c` fails with
      `Fatal error: invalid -march= option: 'rv64imafdcv_zicond_..._zvl64b'`. Re-derived 2026-12-07 on the local
      `:latest` `abb3030d`: the cause is not old binutils. `Dockerfile.package` starts from the base, so
      `binutils-{riscv64,aarch64}-linux-gnu` and the `-cross` libc are absent, the tooldir links to
      `/usr/bin/<triplet>-as` dangle, and GCC runs the x86 `as` (aarch64 fails too, on `-EL`). Distro binutils 2.46
      assembles GCC 16's default `-march` (the cross-android-amd64 artifact links C and C++ for both). In source
      since 2026-12-07: `append_cross_gcc_packages` installs the three packages per shipped foreign cross GCC, and
      the wrapper-smoke's `smoke-cross-all-arches.sh` sweeps every shipped cross GCC and links C and C++ with it.
      Proven by hand in a throwaway `:latest`: the smoke fails six checks, then passes after the install. Left: a
      chain that publishes it. Done when the published `:latest`'s wrapper-smoke passes those checks.
- [ ] **CON332 — GPU GenAI beside a GPU consumer's ORT: CUDA GenAI for NVIDIA, D3D12Core for DirectML** [M, ★★].
      Split from CON310. In the hub since 2026-12-07: `Copy-ChainGenAiBeside -Provider cuda` adds
      `onnxruntime-genai-cuda.dll`, `-Provider dml` adds `D3D12Core.dll`, and each throws when the chain GenAI lacks
      it. `ort-package-proof.sh` no longer grades `libonnxruntime-genai-cuda.so` as an ORT library
      ([the staging helpers](docs/onnxruntime-single-source.md)). Measured 2026-12-25 on an RTX 2080: OmniAccelerANT's
      NVIDIA package decodes on `cuda` once it carries the CUDA library and OxidANT registers the CUDA plugin (OxidANT
      #199). Its DirectML package decodes on `dml` as it is: without `D3D12Core.dll` GenAI takes Windows' own Direct3D 12,
      and only the test model had to change (`tiny-genai-model.py --shared-buffer`). So a package needs no `D3D12Core.dll`.
      Done when OmniAccelerANT's NVIDIA candidates stage the CUDA library
      and a GPU receipt (TP-W1.5) carries a GenAI decode on the GPU. Linux AMD has no GenAI route: OxidANT's
      `genai::Provider` is `cpu`, `cuda` or `dml` (OxidANT BACKLOG, *GenAI on MIGraphX*).
- [ ] **CON333 — the shipped GenAI's llguidance carries anyhow 1.0.98 and crossbeam-epoch 0.9.18 until the next image
      build** [S, ★★★]. llguidance 94fa3912's `Cargo.lock` pins RUSTSEC-2026-0190 (anyhow, fixed in 1.0.103) and
      RUSTSEC-2026-0204 (crossbeam-epoch, fixed in 0.9.20), and both link into `libonnxruntime-genai.so` and
      `onnxruntime-genai.dll`. Both lanes now build the pinned llguidance as GenAI's FetchContent source with
      `shared/upstream/llguidance/patches/0001`, and `check-cargo-lock.py` refuses another version before and after
      the build. Done when `:latest`, `:winamd64` and `:winarm64` are published from a build that ran the check.
- [ ] **CON335 — googletest in every image, so a consumer's gtest configure downloads nothing** [M, ★★★].
      Found 2026-12-01: OmniAccelerANT's plugin gtest fetches `googletest-1.18.0.tar.gz` from GitHub's release
      assets at CMake configure (`packages/kataglyphis_native_inference/{linux,windows}/CMakeLists.txt`,
      `FetchContent`), and three Windows jobs failed on it with HTTP 618 (runs 46646311873, 46644310368,
      46659120018). Put the pinned googletest source (or a built GTest config package) into `:latest`,
      `:winamd64` and `:winarm64` and name it in `versions.env`, so a consumer sets
      `FETCHCONTENT_SOURCE_DIR_GOOGLETEST` or `find_package(GTest CONFIG)`. Done when the plugin gtest configures
      offline in all three images.
      **Linux in source 2026-12-07, unproved in an image:** `GOOGLETEST_VERSION=1.18.0` and `GOOGLETEST_SHA256`
      (`tool-pins.env`), unpacked to `/opt/googletest/src` (`GOOGLETEST_SOURCE_DIR`) on every arch; contract row
      `googletest` configures a `FetchContent` project offline with it. Left: the next chain's `OK googletest`, and the
      Windows part: no Windows stage fetches a source tarball for consumers yet, and `:winarm64` is a bundle, so it
      needs its own step and Pester test in the Windows final stage.
      **Windows in source 2026-12-08:** `windows/Dockerfile` installs the pinned source at `C:\opt\googletest` and sets
      `GOOGLETEST_SOURCE_DIR` (`Install-PinnedGoogletest.ps1`, shared with NSIS's RUN to stay under the layer cap). The
      Pester test passes on the image's pwsh, offline. Left: the next Windows chain's `OK googletest` on :winamd64 and
      :winarm64, and the plugin gtest configuring offline there.
- [ ] **CON336 — sccache serves a C++-module consumer's stale object after an imported module's layout changes** [M, ★★★].
      Found 2026-12-01 on BeschleunigerBallett `ci/claude-uploads-v2` (130a51e0): after a build of its v1, a
      `Build-Windows-Container.ps1 -FreshContainer` build had 25 C/C++ cache misses and crashed every engine start
      with an ASan heap-buffer-overflow in `UploadQueue::UploadQueue`. `UploadQueue.ixx` had grown, but
      `VulkanRenderer.cpp`, which imports it, had not changed; sccache returned v1's object. Configuring with
      `-DCOMPILER_CACHE=` and rebuilding fixed it. The hub's extra cache key was removed
      2026-12-26: no build used it, and sccache hashes the interface itself. The stale entry is on the shared WebDAV level.
      2026-12-07: not reproduced. On Linux, sccache 0.19.0+965c019 (the Windows lane's build that day) misses
      correctly under clang and clang-cl with CMake 4.4's modmap, for direct, re-exported and interface-held imports,
      direct mode off and on: it hashes every `-fmodule-file=` BMI. The key is not the cause; it needs the Windows run's
      `SCCACHE_LOG` for `VulkanRenderer.cpp` ([§ Module interfaces](docs/build-cache-tiers.md#module-interfaces-and-the-cache-key-con336)).
- [ ] **CON341 — `:latest-esp` add-on: the ESP stack leaves `:latest`** [M, ★★]. Owner decision 2026-12-08 (`docs/decisions.md`). Code: take the ESP install out of `linux/Dockerfile.package` and build it as an add-on FROM the published `:latest`, pinned by digest, with the `esp32` row and its smoke. Done when the next chain's `OK esp32` runs on `:latest-esp`, and `:latest` has no `/opt/esp32`. In source 2026-12-08: `linux/Dockerfile.esp`, `build-addon-image.sh --addon esp`, `smoke-esp-image.sh`, `CROSS_ESP_IMAGE=1` (`docs/addon-images.md`). Left: the chain proof, the same as CON309.
- [ ] **CON342 — `:latest-android` add-on: the Android stack leaves `:latest`** [L, ★★]. Owner decision 2026-12-08 (`docs/decisions.md`), the second step after the slim profile. Code: drop the Android COPY lines from `linux/Dockerfile.package`, add the amd64 add-on, and write the migration list of the Android lanes. Done when the chain builds `:latest-android`, and `:latest` has no `/opt/android`. In source 2026-12-09. The chain proof waits for the lean tag's (owner decision 2026-12-08).
  Owner 2026-12-08: code preparation now, proof with the chain build. Owner 2026-12-09: the directory goes on arm64 and riscv64 too, so `:latest` keeps no `/opt/android` on any arch. `prune-host-payload.sh` removes it there, and the readers take a missing directory as payload-off. Status: in source 2026-12-10. Open: the chain build, and `:latest` checked on arm64 and riscv64.
- [ ] **CON346 — the live-site cost rows come from one host, not from CI** [S, ★]. `docs/scripts/mutation-costs.json` has the rows for `test-check-live-site.sh` as local measurements from one machine (PR #631). Done when a green CI round supplies them.

## Monitoring, backups and the develop gates, 2026-12-02 and 03

- [ ] **Who merged #509, #520, #521 and #523?** [S, ★]. They were merged from the shared account `Kataglyphis` between 23:14 and 23:23 UTC on 2026-12-02, while their checks were still open or red. Four sessions on that account deny it. Check the account's GitHub activity, then decide how sessions on a shared account may merge. Read 2026-12-07: each timeline shows a plain `merged` by `Kataglyphis`, no GitHub App and no auto-merge event; the public events feed no longer reaches that hour. Owner decision 2026-12-08: sessions on the shared account merge only with every check green, enforced by GitHub rules that the owner sets. Left: the owner reads the account's security log (github.com/settings/security-log) for the token or session that merged.
- [ ] **#364 fleet-health regression** [S]. The weekly run of 2026-12-07 (47788242800) reported 18 rows, so it stays open. Rows whose count fell or held (OrchestrANT's `high_critical_ids` 3 -> 1, OxidANT's `unsafe_blocks` 68 -> 66) still regress by design: a new member appeared. Left: the consumers fix the rows (OrchestrANT has nine, OmniAccelerANT three, OxidANT three, AccelerANTgine one, the fleet two shared facts).
- [ ] **Renovate dependency dashboards in 11 repos** [S]. Kept open on the owner's decision of 2026-12-03. Renovate recreates them when they are closed.

**Done 2026-12-02 and 03:** the NAS copies retry three times, a minute apart (#520). The probes of the Caddy pages check Caddy's root (#521; live, all five pages verify). The Prometheus and Loki copies join the weekly backup (#498). The arm64 gate fixture no longer depends on the host's loader (#523). The duplicate sccache test helper is gone (#509).

## Flet Android runtime on Python 3.15 (owner choice, 2026-12-09)

Upstream python-build has no 3.15 row yet, neither in release 20261221 nor on main, so no date is known. The owner chose an own stack over waiting. Flet switches to the `versions.env` Python with this build; 3.14.11 stays until then.

On 2026-12-29 CPython 3.15.3, the Dart bridge and OrchestrANT's Rust module were built by hand in `:latest-android` (`a5a21bed`) for arm64-v8a and x86_64, on the image's NDK 30. Nothing has run on Android yet, and no image holds it.

- [ ] **Own CPython 3.15 Android runtime in `:latest-android`** [L]. Source: the tarball whose digest `PYTHON_TGZ_SHA256` pins; output `python-android-dart-<version>-<abi>.tar.gz` (12 MB each). The hand build of 2026-12-29 ran python-build 20261221's `android/build-from-source.sh`, which compiles the libraries from source too. Our NDK pin works. What the image step must bring:
  - CPython 3.15 keeps its Android tooling in `Platforms/Android/` and starts it as `python3 Platforms/Android`. `build-from-source.sh` and `build.sh` still look in `Android/`.
  - `unset TARGET_ARCH` first (CON379), or zstd does not compile.
  - `rsync`, which `package-for-dart.sh` calls and the image lacks.
  - `--with-system-libmpdec=no` for `configure-host`: 3.15 takes its bundled libmpdec only when asked, and without it `_decimal` is missing.
  - The `CPYTHON_ANDROID_DEP_*` pins are not what 3.15.3 asks for: bzip2 1.0.8-3 (pinned 1.0.8-2), OpenSSL 3.5.10-0 (3.0.15-4), SQLite 3.53.4-0 (3.45.3-3), and zstd 1.6.0-0 has no pin. A build from source needs source digests instead.
  - armeabi-v7a was not built. serious_python's main branch unpacks only the ABIs an app targets, so check whether the pinned release still needs it.
- [ ] **Dart bridge for 3.15** [M]. Build `libdart_bridge-android-<abi>-py3.15.so` from `flet-dev/dart-bridge` at commit `d0bc8067fd7ee6f003e8ada25dcada8c1c994cf8` (tag v1.12.0, the `FLET_DART_BRIDGE_VERSION` pin). Its `android/build.sh` built both ABIs unchanged on 2026-12-29. serious_python reads it through `SERIOUS_PYTHON_DART_BRIDGE_DIST`.
- [ ] **Version table** [S]. A local manifest with a 3.15 row, fed to `serious_python:gen_version_tables --manifest` and to flet-cli through `FLET_PYTHON_BUILD_MANIFEST`. The pyodide fields are placeholders: only web builds read them.
- [ ] **Build and check** [M]. Static checks on the APK: the 3.15 libpython, and the bridge's DT_NEEDED naming it.
- [ ] **Runtime test** [S]. Boot the amd64 emulator lane and install the APK with `--abi arm64-v8a`: see [the emulator section](docs/consumer-image-contract.md#the-android-emulator-runs-on-amd64-with-kvm). The image build never boots the emulator, because its build host has no KVM. Until this runs, the stack is verified only statically.
- [ ] **Pins, licenses and docs** [M]. After the build passes: versions.env keys for the own artifacts, the Flet row in `docs/third-party-licenses.md`, and the Flet section of `docs/consumer-image-contract.md`.

## Directory mounts (closure rule, 2026-12-09)

- [ ] **Decide each named directory mount** [owner]. `docs/build-cache-tiers.md` § 1 names every directory a RUN mounts whole. For each one, keep it as a named exception or split it into per-file lists. A split re-keys its layer, so it waits for a planned rebuild boundary.

- [ ] **Share the compiler-cache closure instead of one mount list per RUN** [owner]. The flutter, toolchain and android stages bind the same resolver files in every RUN that compiles. The three rows in `docs/scripts/code-dupes.allow` (18, 142 and 43 → 49) are the owner-approved exceptions for it. A shared place re-keys every compiling layer, so it waits for a planned rebuild boundary and for riscv64 to build again.

## Local patches that go at a version bump (2026-12-23)

Upstream has fixed these. Each record's `retired_by` in [the register](docs/patch-register.md) names the pin and
required proof; grouping does not authorize a shared deletion. Build without each patch before deleting it.

The release exists, so the bump is ours to make:

- [ ] **Slang's `Invariant` passes**: 44, WN45 [S, ★]. The pin is at 2026.24.2 and the shaders use `[vk::invariant]`
  ([why](docs/upstream-patches-toolchain.md#44-slang-invariant-on-position)). Drop both passes once every image ships it, and
  regenerate OxidANT's WGSL then. Before that image ships, BeschleunigerBallett needs an OxidANT pin with OxidANT#237:
  on its pin `7e7bc0e8` naga refuses four shaders of the new compiler. A bare pin move does not build
  (BeschleunigerBallett#135); #160 there adapts the engine.

Waiting for a suitable pin and proof:

- [b] **GStreamer at a verified containing tag**: 10, 11, 12, 18, 148, WM2, WM6 and WM7 have fixes in 1.28.10 but not pinned 1.29.2; WM1 and WM5 are on `main` with no containing tag verified. No 1.29.3 tag exists. Retire each record only after its own clean A/B.
- [b] **GStreamer cairo wrap**: WM48 needs cairo 1.18.6+ in the wrap; clean configure/build/runtime A/B remains required.
- [b] **OpenCV after 5.1.0**: 65, 67, WN1, WN54. 65 is in 5.2.0; 67 and WN54 need bundled libpng 1.6.59.
- [b] **IREE after 3.15.0**: WN22 (iree#25537), WN23 (iree#25534), 86 (iree#25544). The 3.16.0 pre-releases have the first two; 86 merged after rc20261228.
- [b] **LiteRT with protobuf 32 or later**: WL9, WL10.
- [b] **libcamera with a newer libyuv wrap**: 16. Ask libcamera for the bump.
- [b] **Vulkan SDK with slang 2026.24.1**: 42. SDK 1.4.370.0 is too old.
- [b] **dartdoc 10.1.0**: 48.
- [b] **Flutter stable with flutter#196451**: 50. 3.50.4 lacks it; the beta 3.52.0-0.2.pre has it.
- [b] **DeepStream with DeepStream#117**: 92. 9.2.0 lacks it.
- [b] **Ubuntu with Mesa 26.3**: 95. 26.04 has 26.2.4.
- [b] **ROCm after 10.2**: 112.
- [b] **LLVM with llvm#219275**: WN32, likely 24.x. 23.1.8 lacks it.
- [b] **onnxruntime-genai after 0.20.0**: 3 (genai#3115), WO27.
- [b] **ONNX Runtime with onnxruntime#34748, #34747 and #29741**: 100, WO2, WO3, WO4. 1.32.0 lacks all three.

## Optional and later

Owner 2026-12-09: optional, for a future time. Kept here so it is not forgotten.

- [ ] **CON376 — the build writes the crate list of GStreamer's Rust plugins** [M, ★]. The license catalogue keeps
      that list by hand. `stage-cargo-licenses.py` cannot write it yet: it refuses the 29 crates from git, whose license
      files are symlinks (a Windows checkout may turn them into files that hold only a path), and crates without a text.
      Linux builds the two plugins with Meson's features, Windows with Cargo's defaults, so each needs its own list.
      Try it inside an image build first, because a refusal there stops the media stage.
- [ ] **CON227 — GPL parts beside the MSVC runtime in Windows installers** [S, ★]. Very low priority (owner, 2026-11-05). Check which GPL parts the consumers' installers really ship;
      the Windows FFmpeg build reports `GPL version 3 or later`, and older Visual Studio terms forbid putting Distributable Code under a licence that requires source disclosure. Nothing is decided: if a GPL part ships, ask someone who can judge it.
      Left separately, before a release: the installer's licence wording for the end-user terms.
      **Read 2026-11-26** from the latest x64 release payloads (byte scan of every `.dll`/`.exe`/`.pyd`):
      AccelerANTgine v0.0.3, OxidANT v2.3.4, OmniAccelerANT and ObservANT v2.2.1 and BeschleunigerBallett v1.6.0 ship
      no GPL binary. OrchestrANT v0.0.32 ships the image's FFmpeg n9.0.2 in `runtime/Lib/site-packages/cv2/bin`
      (`avcodec-63` … `swscale-10`, `av_license()` = `GPL version 3 or later`; configured `--enable-gpl
      --enable-version3 --enable-libx264 --enable-libx265`, x264 linked into `avcodec`) beside `msvcp140.dll` and
      `vcruntime140.dll` in `runtime/`, and carries no FFmpeg, x264 or x265 licence text or source offer. The two
      other GPL texts it carries are bundled notices (Pillow's FreeType FTL/GPL choice, NumPy's GCC runtime
      exception). The FFmpeg flags come from the hub's Windows build, so `:winamd64` consumers inherit them.
      **Owner decision 2026-12-26:** FreeType is used under the FreeType License, libnice under LGPL-2.1.
      **Owner decision 2026-11-26:** keep the GPL build. Every package that carries the image's FFmpeg ships the GPLv3
      texts of FFmpeg, x264 and x265 and a source offer for the exact revisions. Whether GPL parts may sit beside the
      MSVC runtime still needs someone who can judge it; until then the question stays open here.
      **Owner decisions 2026-11-26 (how):** the texts come from the image, copied from the exact source trees into
      `C:\runtime\licenses\{ffmpeg,x264,x265}`, and the packager carries them; a package gate refuses `avcodec-*.dll`
      without them, armed for a consumer when its hub pin and the image both carry the change. The source offer is the
      exact source archives attached to every release that ships the image's FFmpeg, named with their sha256 in the
      package, not a written offer and not upstream links.
      Steps: 1. the image ships texts and sources; 2. the Python app bundle carries them beside `cv2\bin`'s FFmpeg
      DLLs, and a package gate refuses `avcodec-*.dll` without them; 3. `release-publish` attaches the archives.
      **Step 1 in source 2026-11-26, not in an image (the owner holds the Windows rebuild):**
      `Publish-NativeSourceOffer` (`WindowsSourceOffer.Build.psm1`, a leaf only the FFmpeg RUN mounts, so the ONNX RUN
      keeps its key) writes `%FFMPEG_ROOT%\licenses\{ffmpeg,x264,x265,dav1d}`, `share\sources\ffmpeg\` (the exact
      archives, x264 as `git archive` of the pinned commit, the build scripts and patches, `sources.json`,
      `SOURCE-OFFER.txt`) and `provenance\ffmpeg.json`; the smoke gate checks it with `Get-NativeSourceOfferFinding`.
      The BtbN fallback writes none, so the gate refuses that image. Found on the way: the FFmpeg tarball is a GitHub
      tag archive with no pinned SHA-256 (`download_verified_file`'s rule), now recorded in the offer but still unpinned.
      **Step 2 in source 2026-11-26:** `WindowsSourceOffer.Common.psm1` (`Copy-NativeSourceOffer`,
      `Assert-PackageSourceOffer`); `New-PythonAppBundle.ps1` copies the offer after cv2's closure through
      `Copy-PythonAppFfmpegOffer`, and `New-PythonAppPackage.ps1` checks the ZIP, MSI and MSIX against the image's bytes.
      An image without the manifest warns and passes, so OrchestrANT stays green until the rebuild; the smoke gate keeps
      a newer image from losing it. Not run: an MSI or MSIX build and a real image. Left: step 3, the release archives.
      **Step 3 in source 2026-11-26:** `Export-NativeSourceArchive` writes the archives, build scripts, patches and
      `ffmpeg-sources.json` to `packages/source-offer/`, which OrchestrANT's `*/packages/*` already collects. The
      collector ships a byte-identical copy from several lanes once and proves each index complete with
      `check-source-offer.py`; `Publish-NativeSourceOffer` refuses one name twice. No consumer change. Not run: a real
      release.
      **FFmpeg pin in source 2026-11-27:** `FFMPEG_SHA256` (the tag archive's stream hash) and `FFMPEG_TAG_COMMIT`
      in `versions.env`. Linux's `fetch-ffmpeg.sh` and Windows' `Assert-FfmpegTarballStream` check the archive, and
      Linux's git fallback must land on the commit; `spec_ffmpeg_tag_commit` moves both after Renovate. It re-keys
      the Linux compiler image and the Windows FFmpeg stage, so it landed with a rebuild. Not run: a real FFmpeg build
      on either lane. CON227 stays open for the legal question beside the MSVC runtime.
      **Inventory 2026-12-07** ([third-party-licenses.md § GPL parts beside the MSVC runtime](docs/third-party-licenses.md#gpl-parts-beside-the-msvc-runtime-inventory)):
      AccelerANTgine v0.0.4's x64 GPU ZIPs ship FFmpeg n9.0.2's GPLv3 DLLs in `bin/` beside the MSVC
      runtime, with x264 and x265 linked, and carry FFmpeg's `GPL-3.0.txt` only: no x264 or x265 text and
      no source archive. The CPack path (`New-PortableBundle`) has no source-offer gate; only the Python
      app path does. BeschleunigerBallett v1.7.1 ships no GPL binary. The legal question stays open.

## A release that does not build twice

- [ ] **CON377 — a release on `main` publishes the files of a finished candidate** [L, ★★★]. Owner decision 2026-12-28, for every
      repository: never build the same commit twice. The hub's part is `release-finished.yml` and `candidate` in `release-publish.yml`
      ([how](docs/release-build-once.md)). Since 2026-12-29 every `release.yml` has it: OmniAccelerANT, OxidANT, OrchestrANT,
      AccelerANTgine, BeschleunigerBallett, ANThology, DocumANTation and jotrockenmitlocken. ModelANT needs nothing: only a tag
      builds a model. Open: no candidate has been published from `main` yet, and BeschleunigerBallett's docs job still needs
      `publish-on-dispatch: true`.
      Done when a release of each publishes without a second build.
