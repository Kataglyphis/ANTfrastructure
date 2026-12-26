# Linux Accelerator Images

## Optional NVIDIA GPU image chain

Optional NVIDIA GPU image chain, built as a **variant chain**:
`CROSS_VARIANT=nvidia bash linux/scripts/build-cross-chain.sh --target-arches amd64 --push`
(`ENABLE_NVIDIA=true` alone implies the variant). The chain inserts a `gpu`
stage (`Dockerfile.nvidia`) between the SHARED sdk and media, and every tag it
writes from there on carries `-nvidia` — `:cross-toolchain-nvidia-<arch>`,
`:cross-media-nvidia-<arch>`, `:cross-android-nvidia-<arch>`,
`:latest-nvidia-<arch>`, `:latest-nvidia` — so it can never overwrite the
default chain's tags. Before 2026-09-22 `ENABLE_NVIDIA=true` changed only the
build args, and a GPU run pushed its bytes under the default `cross-media-<arch>`
and `:latest`. The rules: [`AGENTS.md` § Image and tag naming](../AGENTS.md#image-and-tag-naming-published-tags).

The three stage tags live in a separate, private package,
`ghcr.io/kataglyphis/kataglyphis_beschleuniger-stages` (`<repo>-stages`,
`tag-naming.sh` `cross_stage_repo`), because they carry TensorRT's SDK
([§ Stage images](#stage-images-a-private-package)). `:latest-nvidia` and its
`-<arch>` wrappers stay in the public package.

- `linux/Dockerfile.nvidia`: CUDA <!-- generated:cuda -->13.5<!-- /generated:cuda -->, cuDNN <!-- generated:cudnn -->9.29.0.40<!-- /generated:cudnn -->, TensorRT <!-- generated:tensorrt -->11.5.0.63<!-- /generated:tensorrt --> (amd64, [§ TensorRT 11](#tensorrt-11)), NCCL, cuBLAS/cuSPARSE/cuFFT, NVTX. The chain's `gpu` stage, after `:cross-sdk-<arch>`.
- `linux/Dockerfile.media`: Builds media stack with NVIDIA codec headers + ORT CUDA/TRT/cuDNN EPs when `ENABLE_NVIDIA=true`.
- `linux/Dockerfile.android`: Android SDK/NDK on top of the NVIDIA media layer.
- `linux/Dockerfile.torch`: Torch/Python add-on on top of the Android NVIDIA layer.
- `linux/Dockerfile.torch`: Final entrypoint image (`:latest-nvidia-<arch>` wrapper, indexed as `:latest-nvidia`).

## NVIDIA GPU Build (Linux)

> **Tag: `:latest-nvidia`** (a manifest over the per-arch wrappers
> `:latest-nvidia-amd64` and `:latest-nvidia-arm64`; an amd64 host cross-builds the arm64 one by default),
> per [`AGENTS.md` § Image and tag naming](../AGENTS.md#image-and-tag-naming-published-tags).
> **Published for amd64 and arm64** (the index read 2026-11-30 lists both). The 2026-10-11 amd64 index
> (`sha256:810f36b3…`) ran on a GPU on 2026-10-12
> ([§ The GPU run on the published image](#the-gpu-run-on-the-published-image-2026-10-12)); the arm64
> child comes from the [cross-sbsa route](#cross-from-the-amd64-host-sbsa-phases-c-and-d-the-gpu-stage-and-the-media-consumers).
> The old single-arch `:nvidia` (a 2026-04-22 build on the Ubuntu 24.04 base) and its stage
> tags were deleted from the registry on 2026-09-22.

> **Requirements:**
> - Host driver >= 590.44 (for CUDA <!-- generated:cuda -->13.5<!-- /generated:cuda -->).
> - `nvidia-container-toolkit` installed and configured on the host.
> - `--runtime=nvidia` or `--gpus all` passed to `docker run`.

The NVIDIA variant chain inserts `Dockerfile.nvidia` as its `gpu` stage **after** the shared `:cross-sdk-<arch>` and before media. The later stages are the standard Dockerfiles with `ENABLE_NVIDIA=true`, which the chain derives from the variant.

**Files involved:**

| File | Purpose |
| --- | --- |
| `linux/Dockerfile.nvidia` | Installs CUDA <!-- generated:cuda -->13.5<!-- /generated:cuda -->, cuDNN <!-- generated:cudnn -->9.29.0.40<!-- /generated:cudnn -->, TensorRT <!-- generated:tensorrt -->11.5.0.63<!-- /generated:tensorrt -->, NCCL, cuBLAS, cuSPARSE, cuFFT, NVTX |
| `linux/Dockerfile.media` | Media stack: conditionally builds ORT with CUDA/TRT/cuDNN EPs when `ENABLE_NVIDIA=true` |
| `linux/Dockerfile.android` | Conditionally builds on top of the NVIDIA media image |
| `linux/Dockerfile.torch` | Conditionally tags the final entrypoint image |
| `linux/scripts/03-media/build/onnxruntime/build/30-build-native-nvidia.sh` | ORT build script with CUDA, TensorRT, cuDNN EPs |

**Build (orchestrated, amd64):**

```bash
CROSS_VARIANT=nvidia bash linux/scripts/build-cross-chain.sh \
  --target-arches amd64 --parallel-archs --log-dir ./logs/build-logs/nvidia
```

What the variant changes, all in `build-cross-chain.sh` / `stage-defs.sh`:

- **It starts at `gpu`** and refuses `--from-stage base|compiler|sdk`: those are
  the default chain's, so run that chain first when they are stale.
- **TensorRT 11 on amd64** (owner 2026-10-20): `ENABLE_TENSORRT=true` by default on an amd64
  build platform, `false` elsewhere; `ENABLE_TENSORRT=false` opts one run out
  ([§ TensorRT 11](#tensorrt-11)). From 2026-09-22 to 2026-10-20 the default was `false`, and the
  only `libnvinfer` was DeepStream's TensorRT 10.
- **amd64 only, and it pushes only from `CROSS_BUILD_PLATFORM=linux/amd64`.**
  Every target must BE the build platform's arch: `Dockerfile.nvidia` installs
  the build platform's CUDA and the ORT/OpenCV/TVM CUDA builds compile for it,
  so an arm64 target would get x86_64 GPU libraries under an arm64 tag. And the
  shared `:cross-sdk-<arch>` it builds on is the amd64 lane's (no build-host
  infix), so off linux/amd64 a variant may only run `--no-push` — the
  [Jetson lane below](#nvidia-on-arm64-sbsa-one-image-for-servers-and-jetson),
  which stays local. `build-cross-stage.sh` applies the same refusals.
- **Its own state:** `chain-status-nvidia.json` and `logs/build-logs/nvidia/`.
  Chains run **strictly one at a time**: a second chain refuses to start while
  the pidfile names a live one.
- **The runtime lane budgets 280 GB per arch** (`CROSS_RUNTIME_LANE_GB`), not 165. A rocm lane
  filled 225 GB free and failed `failed to extract layer`. Its wrapper is about 100 GB unpacked.
  The smoke unpacks a second copy beside it.
- The wrappers take `onnxruntime-gpu` + `pytorch-<PYTORCH_CUDA_INDEX>` (`pytorch-cu134`) unless you pin
  `ONNX_PACKAGE` / `PYTORCH_EXTRA`, and only that one onnxruntime flavour: the
  amd64 CPU `onnxruntime_dnnl` wheel is pruned from a GPU venv. Both flavours' `cp3XYt`
  twins stay in `/opt/wheels-free-threaded`, and an X.Yt venv takes the one its GIL store names
  ([free-threaded wheels](consumer-image-contract.md#the-free-threaded-wheels)). The manifest is
  `:latest-nvidia` over the `:latest-nvidia-<arch>` the run built. An nvidia chain
  on amd64 builds BOTH arches in one run by default, arm64 through the SBSA cross
  route below, so an amd64-only run (`CROSS_NVIDIA_SBSA=0`) is refused by the
  completeness gate, as for `:latest`.
- **The standalone runtime helpers refuse a default output tag** under a
  variant: `build-runtime-artifacts.sh` / `build-runtime-manifest.sh` read the
  variant's android, so a prefix without `-nvidia` (a plain `:latest`) is an
  error, and `build-runtime-artifacts.sh` defaults to `:latest-nvidia`.

**Run with GPU access:**

```bash
sudo nerdctl run --rm -it --gpus all ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest-nvidia

# or with nvidia runtime explicitly
sudo nerdctl run --rm -it --runtime=nvidia ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest-nvidia
```

**Version overrides** (all have sensible defaults): `CUDA_VERSION`,
`CUDNN_VERSION` and `TENSORRT_VERSION` are `versions.env` pins, forwarded to
every stage as build-args. Change them there, not per command. The apt forms
(the `<major>-<minor>` package suffix, cuDNN major) are derived inside `Dockerfile.nvidia`.

**Key differences from the standard build:**

| Feature | Standard build | NVIDIA build |
| --- | --- | --- |
| CUDA Toolkit | Not installed | CUDA <!-- generated:cuda -->13.5<!-- /generated:cuda --> |
| cuDNN | Not installed | cuDNN 9 |
| TensorRT | Not installed | TensorRT <!-- generated:tensorrt -->11.5.0.63<!-- /generated:tensorrt -->'s runtime `.so` files (amd64, [§ TensorRT 11](#tensorrt-11)) |
| NCCL | Not installed | Installed |
| cuBLAS/cuSPARSE/cuFFT | Not installed | Installed |
| NVTX | Not installed | Installed |
| GStreamer nvcodec | Auto-detected (off in builds) | Always enabled |
| ORT native EP | CPU only | CPU + CUDA + cuDNN (+ TensorRT when enabled) |
| ORT Python Package | `onnxruntime` (the `ONNX_PACKAGE` ARG default in `linux/Dockerfile.torch`) | `onnxruntime-gpu` (via `ONNX_PACKAGE`) |
| PyTorch Extra | `pytorch-cpu` | `pytorch-<PYTORCH_CUDA_INDEX>` (via `PYTORCH_EXTRA`) |
| ORT output dir | `/usr/local/lib/onnxruntime-cpu` | Both cpu and `/usr/local/lib/onnxruntime-gpu` |
| Image tag | `:latest` (3-arch manifest) | `:latest-nvidia` (manifest, amd64 only) |

The standard build's release target is the multi-arch manifest `:latest`
([`linux-build-basics.md` § Image Hierarchy](linux-build-basics.md#image-hierarchy)
owns the tag scheme). `:latest-cross` is its retired old name; details in
[`linux-containers-on-windows.md` § The image: always `:latest`](linux-containers-on-windows.md#the-image-always-latest).

### TensorRT 11

> **On in every amd64 nvidia build** from the first chain after 2026-10-20 (owner decision,
> CON31). `ENABLE_TENSORRT=false` opts one run out; an arm64 nvidia build gets no default.

**What ships**: TensorRT <!-- generated:tensorrt -->11.5.0.63<!-- /generated:tensorrt -->'s runtime `.so` files in
`/usr/lib/x86_64-linux-gnu`, and nothing else of its SDK ([§ Redistribution](#redistribution)):

| Files | What |
| --- | --- |
| `libnvinfer.so.11`, `libnvinfer_plugin.so.11`, `libnvonnxparser.so.11` | the runtime, its plugins, its ONNX parser |
| `libnvinfer_lean.so.11`, `libnvinfer_dispatch.so.11`, `libnvinfer_vc_plugin.so.11` | the lean and dispatch runtimes, the version-compatibility plugin |
| `libnvinfer_builder_resource_{sm75,sm80,sm86,sm89,sm90,sm100,sm120,ptx}.so.11.4.0` | every GPU generation from Turing on, the RTX 2080's sm_75 included; `libnvinfer` `dlopen()`s them by file name from this default dir |
| `/usr/share/doc/libnvinfer*11`, `…/libnvonnxparsers11`, `…/tensorrt-11.4.0.106/README.txt` | the debs' notes; the README names the SLA |

`libnvinfer.so.11` needs only glibc, libgcc and libstdc++: it loads CUDA at run time and never
cuDNN.

**Where it comes from.** NVIDIA's CUDA apt repo for Ubuntu 26.04 (`ubuntu2604/x86_64`) serves
11.4.0.106 built for CUDA 13.4, the image's line. `install-tensorrt.sh` installs exactly
`${TENSORRT_VERSION}-1+cuda${TENSORRT_LINUX_CUDA}` (both in `versions.env`) and fails on
anything else. apt checks every deb against the repo's signed index, and the repo's keyring is
SHA-pinned (`CUDA_KEYRING_DEB_SHA256_X86_64`). It names twelve packages and never the
`tensorrt`, `tensorrt-libs` or `tensorrt-dev` metapackages, which pull
`libnvinfer-win-builder-resource11` (1.65 GB to download, 1.90 GB installed), which builds
Windows engines.
`TENSORRT_HOME=/usr/local/tensorrt` links TensorRT's own headers and libraries only, since
`Dockerfile.nvidia` puts its `lib` on `LD_LIBRARY_PATH`. The package stage copies the runtime
files above (`copy_tensorrt_payload`).

**The ORT TensorRT EP is the plugin** ([§ The plugin TensorRT EP](#the-plugin-tensorrt-ep)). Since
2026-11-08 the ORT GPU build passes no `--use_tensorrt`: the in-tree EP, its `--use_full_protobuf`
and the `/usr/local/tensorrt` merge tree are gone, `verify-media-artifacts.sh onnxruntime-gpu`
fails a `libonnxruntime_providers_tensorrt.so` in the GPU prefix, and the runtime smoke fails one
anywhere in the image. GenAI stays a plain CUDA build: its `--use_trt_rtx` is TensorRT-RTX, whose
wheel requires `onnxruntime-trt-rtx`, which nothing here builds.

Every published image ships only TensorRT's runtime `.so`/`.dll` files, DeepStream's 10.x and the
Windows lane's included. Headers, dev links, `trtexec` and bindings serve build stages, and the
gates fail an image that carries one. Never install the `tensorrt*` metapackages (the 1.9 GB
Windows builder resource), and never ask GenAI for `--use_trt_rtx` (TensorRT-RTX, not TensorRT).

**Size**: +2.81 GB in the runtime image (14 files; 1.93 GB of debs), +2.82 GB in the `gpu` stage,
which media and android inherit, plus the plugin module (6.4 MB). DeepStream's TensorRT 10 (2.6 GB)
stays beside it.

### The CUDA plugin EP

Since 2026-11-08 the ORT GPU build adds `onnxruntime_BUILD_CUDA_EP_AS_PLUGIN=ON` (ORT 1.31,
[its design](https://github.com/microsoft/onnxruntime/blob/v1.31.1/docs/cuda_plugin_ep/QUICK_START.md)):
`libonnxruntime_providers_cuda.so` keeps its name in `/usr/local/lib/onnxruntime-gpu/lib` and in
the `onnxruntime-gpu` wheel's `capi/`, but it is a plugin EP, exporting `CreateEpFactories` and
`ReleaseEpFactory` and no `GetProvider` bridge. ORT 1.31.1's in-tree module exports the two plugin
entry points as well (measured in the nvidia android image), so the `GetProvider` bridge alone tells the
two apart, and
`30-build-native-nvidia.sh` reads them after the build (`assert_onnx_cuda_plugin_ep`), the media
verify stage reads them again, and the runtime smoke's `gpu_cuda_plugin_verdict` fails an image
whose module still exports `GetProvider` or whose wheel's build info lacks `cuda-plugin-ep=1`
(the published `:latest-nvidia` of 2026-10-19 is that image). The wheel registers the plugin on
`import onnxruntime`; `InferenceSession(..., providers=["CUDAExecutionProvider"])` then resolves
it through the registered plugin's device, so Python code is unchanged. A C++ or Rust consumer
registers `/usr/local/lib/onnxruntime-gpu/lib/libonnxruntime_providers_cuda.so` under the name
`CUDAExecutionProvider` before it creates a session
([the contract](consumer-image-contract.md#the-cuda-plugin-ep)). cuDNN stays a build-time header
dependency; kernels that need it fail with `NOT_IMPLEMENTED` where no CUDA fallback exists.

### The plugin TensorRT EP

The TensorRT EP is NVIDIA's standalone plugin
([onnxruntime/onnxruntime-ep-tensorrt](https://github.com/onnxruntime/onnxruntime-ep-tensorrt),
`ORT_TENSORRT_EP_COMMIT`; no release or tag yet, so a commit tarball), built by
`37-build-tensorrt-plugin-ep.sh` in the ORT GPU `RUN` and shipped at
`/usr/local/lib/onnxruntime-ep-tensorrt/lib/libonnxruntime_ep_tensorrt.so`, named by
`ORT_TENSORRT_EP_ROOT` on an nvidia image with `ENABLE_TENSORRT` (`ENABLE_TENSORRT=false`, the
Jetson image, builds none and leaves the empty tree the media merge copies). It registers under
the name `TensorRTPluginExecutionProvider`; the plugin itself needs an ORT ≥ 1.24.4 core.

The script follows the MIGraphX plugin's pattern: the source archive and the four git
dependencies its `CMakeLists.txt` declares by tag (protobuf v21.12, onnx at a commit, GSL v4.0.0,
flatbuffers v23.5.26; the `tensorrt` rows of `plugin-ep-seeds.txt`, the one table both plugin builds
read) come through `download_verified_file` at the `ORT_TENSORRT_EP_*` pins as
release archives, seeded as `FETCHCONTENT_SOURCE_DIR_<NAME>` under
`FETCHCONTENT_FULLY_DISCONNECTED`; a declaration without a seed at the same repository and tag
fails the build (googletest is declared only under the tests option, which stays off). The plugin
wants `ORT_HOME/include` and `ORT_HOME/lib/libonnxruntime.so` (the chain GPU prefix through the
same shim the MIGraphX plugin uses) and `TENSORRT_HOME/include` with `libnvinfer.so.11`,
`libnvinfer_plugin.so.11` and `libnvonnxparser.so.11` directly beside it, which the apt packages
split, so the script links a tree. nvcc is the image's CUDA at `CUDA_ARCHITECTURES`, through the
sccache-class launcher the resolver names (`-Donnxruntime_ep_tensorrt_OBJECT_CACHE=OFF`, so the
project's own `find_program(sccache)` does not decide). Measured in the nvidia android image on
2026-11-08: 97 s for configure and build, 6.4 MB. The module links `libonnxruntime.so.1`,
`libnvinfer.so.11`, `libnvinfer_plugin.so.11`, `libnvonnxparser.so.11`, `libcudart.so.13` and
`libz.so.1`; G2 (`ort_assert_chain_only tensorrt-ep`, both chain prefixes) stamps the tree, the
census knows it as the consumer `tensorrt-ep`, and the runtime smoke's `gpu_tensorrt_plugin_verdict`
wants the root, both exports, a resolved closure and TensorRT 11 from the default lib dir.

On the ARM64 SBSA cross lane, select target CXX before loading the CUDA descriptor:
CMake 4.4.5 reads CUDAHOSTCXX before its host-compiler define. Run
`20261109-102131-e69f48d7` reached TensorRT after both CUDA wheel variants and QNN
passed, then nvcc used native g++ and rejected `--target=aarch64-linux-gnu`.
The regression retains failed setup status, and real before/fixed compiler controls
reproduce the failure and compile an AArch64 object respectively.

Closure inspection must itself succeed. Native ldd returned 1 with `not a dynamic
executable` for the ARM module while the former gate passed. Native plugins now
retain ldd failures; TensorRT's SBSA check uses `cross_target_qemu_runner`, the
compiler's target loader and C++ runtime, explicit chain/TensorRT/CUDA/target-runtime
paths and a 60-second timeout. The loader lists dependencies without initializing
a factory. A full isolated TensorRT repeat against the target CPU core passed both
exports, five original licence texts, G2 and this loader check; it recorded 317 C/C++
and 12 CUDA subcompilation hits, no misses/errors and one uncached internal step.
Final GPU media/runtime builds, remote cache, registration and inference remain
separate proofs. See [CUDA option parsing](build-cache-tiers.md#nvcc--hipcc).

Two traps the first in-image runs found, both now gates: the module's export check must not use
`grep -q`, which closes the pipe at the first of its ~4000 dynamic symbols and lets `pipefail`
fail `readelf` ([failure-modes](windows-gpu-ml-failures.md#a-plugin-module-with-both-exports-fails-its-export-check)); and
G2 must read `libonnxruntime_ep_*` modules and `Microsoft.ML.OnnxRuntime.EP.*` package
directories as consumers of ORT, not as ORT (`_ortg_component_name`).

**Measured** on 2026-10-21 in a throwaway container on the published `:latest-nvidia`
(`sha256:0e9dec34…`, built 2026-10-19), as root, without a GPU:

| Step | Result |
| --- | --- |
| `setup-cuda-repo.sh`, then `install-tensorrt.sh` | the twelve packages at `11.4.0.106-1+cuda13.4` in 164 s: 1932 MB of debs, 2817 MB installed |
| `TENSORRT_HOME` | links to TensorRT's 20 headers and 24 library files, nothing else |
| The files `copy_tensorrt_payload` takes | 14 files, 2.81 GB |
| `getInferLibVersion()` of `libnvinfer.so.11` | 110400 |
| `ldconfig -p` | the `.so.11` files from `/usr/lib/x86_64-linux-gnu`, DeepStream's `.so.10` ones from its prefix |
| ORT v1.31.0 configured with `30-build-native-nvidia.sh`'s flags | 65 s: CUDA 13.4.92 with GCC 16.2.0, `NV_TENSORRT_MAJOR is 11`, `Find TensorRT libs at /usr/local/tensorrt/lib/libnvinfer.so;/usr/local/tensorrt/lib/libnvonnxparser.so` |
| The `onnxruntime_providers_tensorrt` target | built in 359 s at 8 jobs, 957 KB; it needs `libnvinfer.so.11`, `libnvonnxparser.so.11`, `libcudnn.so.9`, `libcublas.so.13` and `libcudart.so.13`, all resolved |

A session through the EP needs a GPU: the RTX 2080 run of the next build (`BACKLOG.md` CON31).

#### Redistribution

TensorRT ships under NVIDIA's *License Agreement for NVIDIA Software Development Kits*
(v. May 24, 2021) with its *TensorRT Supplement* (v. February 25, 2021):
[the SLA](https://docs.nvidia.com/deeplearning/tensorrt/latest/reference/sla.html), which the
debs' README names. Each deb's `copyright` file carries an Apache-2.0 header; the SLA is the
stricter text, and it is the one applied. The passages that decide:

- § 1.1: the licence to distribute the portions "identified in this Agreement as distributable",
  "as incorporated in object code format into a software application" that meets § 1.2.
- Supplement § 2: "The following portions of the SDK are distributable under the Agreement: the
  runtime files .so and .dll."
- § 1.2: the application must add material functionality beyond the SDK, and the distributable
  portions "shall only be accessed by your application". A developer tool not named as
  distributable is for internal use only.
- Supplement § 1: "The SDK is licensed for you to develop applications only for use in systems
  with NVIDIA GPUs."

**Decided 2026-10-20**: the owner asked for TensorRT 11 in `:latest-nvidia` if the SLA allows it.
It allows the runtime `.so` files under § 1.2, the conditions the owner accepted for DeepStream's
licence of the same family on 2026-10-01 (§ [Licence](#licence-the-owner-decision)). So only those
ship: no header, dev link, `trtexec` (`libnvinfer-bin`) or Python binding, and the GPU runtime
gate fails an image that carries a header or a dev link.

**Decided 2026-10-21: runtime files only, in every published image** (owner: "Rausnehmen").
Headers, dev links, `trtexec`, Python bindings and whole SDK trees serve a build stage and never
ship; a gate fails an image that carries one.

- **DeepStream's TensorRT 10.** `ds_stage_tensorrt` puts the three runtime debs' `.so.10*` files
  and their docs into the prefix, and the three header debs into `ds_build`'s tmp (`ds_trt_sdk`,
  with the dev links), which the components compile against and the same RUN deletes. The
  components link it through an explicit `-L` on their compiler word, not `LIBRARY_PATH`: GCC 16
  searches `/usr/lib/x86_64-linux-gnu`, where TensorRT 11's dev links live, before a bare
  `LIBRARY_PATH` dir, and the 2026-10-28 chain linked `libnvinfer.so.11` that way. The
  published `0e9dec34…` carried 13 headers (0.88 MB) and three dev links there; `lib/`'s 22
  runtime files and links (2.5 GB) stay. A custom `nvinfer` parser includes
  `nvdsinfer_custom_impl.h`, which includes `NvInfer.h`: build one in a stage that installs
  `libnvinfer-headers-dev` 10.16.1.11. No family repo builds one (searched 2026-10-21).
- **Windows** (`:winamd64-nvidia`; `:winamd64` is CPU and has no TensorRT): the DLLs ORT's TensorRT
  EP loads ([`windows-build-matrix.md` § TensorRT setup](windows-build-matrix.md#tensorrt-setup-gpu-lane)).
  Images published before the download fix (CON230, 2026-11-06) carry none.

#### Stage images: a private package

**Decided 2026-10-21** (owner: "Auf privat stellen"): a pushed build stage that carries the SDK is
not public. The nvidia chain's `gpu`, `media` and `android` stages hold TensorRT 11's headers, dev
links and `/usr/local/tensorrt` (ORT's TensorRT EP and DeepStream's components compile there), and
GHCR sets visibility per package, so they push to `<repo>-stages`, never to `<repo>`:

| Stage | Tag |
| --- | --- |
| `gpu` | `ghcr.io/kataglyphis/kataglyphis_beschleuniger-stages:cross-toolchain-nvidia-<arch>` |
| `media` | `…-stages:cross-media-nvidia-<arch>` |
| `android` | `…-stages:cross-android-nvidia[-host<arch>]-<arch>` |

The push, the inline registry cache it imports, the `GPU_PIN`/`MEDIA_PIN`/`ANDROID_PIN` digests, the
ancestry annotations and the runtime lane's `--artifact-image-prefix` all derive from these tags.
Unchanged: `base`, `compiler` and `sdk` (shared), every rocm stage, which hold no NVIDIA SDK file
(FFmpeg's `nv-codec-headers` are MIT), and `:latest-nvidia`, which ships the runtime files only.

- A new user package is **private** on its first push; linking a repository passes on its access
  permissions, never its visibility ([GitHub docs](https://docs.github.com/en/packages/learn-github-packages/configuring-a-packages-access-control-and-visibility)).
  The Linux stages set no `org.opencontainers.image.source` anyway.
- Pulling takes a login with `read:packages`, which the build hosts have. No workflow pulls a stage tag.
- The first chain after the move starts at `gpu` (the variant default): the package is empty until
  then, so a `--from-stage media` resume has no parent.
- The Windows `-Gpu` chain pushes no stage: `trt-extract` (`bk-windows-tensorrt-sdk-nvidia`) and every
  other stage stay in the local containerd store, and only `-PushRef` pushes the final image.
  `-ExportCacheRef` (`mode=max`, every stage) refuses the public package on nvidia.
- The tags published before the move (`cross-toolchain-nvidia-amd64`, `cross-media-nvidia-amd64`,
  `cross-android-nvidia-amd64`) were deleted from the public package with `ghcr-delete-tags.sh`.

## GPU architecture coverage

One source of truth: `CUDA_ARCHITECTURES` in `versions.env`. Everything else is a fallback
default or an assertion that must move WITH it, so a trim cannot happen by accident. Changing the
set is an owner decision, never a speed lever for a dev iteration.

Today: `75;86;87;89;120`.

| CC | Architecture | Hardware |
| --- | --- | --- |
| 75 | Turing | T4, RTX 2060-2080 |
| 86 | Ampere GA10x | RTX 3060-3090, A10, A40 |
| 87 | Ampere GA10B | Jetson AGX Orin |
| 89 | Ada Lovelace | RTX 4060-4090, L40/L40S |
| 120 | Blackwell | GeForce RTX 5050-5090, RTX PRO Blackwell |

Not built, one token each: `80` Ampere GA100 (A100, A30) · `90` Hopper (H100, H200) · `100`
B100/B200 · `103` B300/GB300 · `110` Jetson Thor · `121` GB10/DGX Spark. 80 and 90 were
retired; their line stays commented in `versions.env`. 75 was added
so the RTX 20xx cards run the NVIDIA packages.
CUDA 13 floors at 75: Maxwell, Pascal and Volta left the toolkit, so nothing below it can
come back while `CUDA_VERSION` is 13.x.

To add or remove one, edit these together (a gate fails otherwise, by design):

1. `linux/scripts/01-core/versions.env` — the value.
2. `windows/scripts/tests/Pins.CanonicalValues.Tests.ps1` — the pinned assertion.
3. `linux/scripts/tests/test-version-forwarding.sh` — forwards the literal twice.
4. `docs/scripts/mutations.d/` — the mutation's find/replace text.
5. The `${CUDA_ARCHITECTURES:-…}` fallbacks (ORT, OpenCV) and
   `windows/Dockerfile.media-builder`'s ARG default + the psm1 fallback:
   `sync_versions.py --check` grades the Dockerfile, the rest are plain copies.

Four facts decide WHICH number you need; they are not interchangeable:

- A cubin runs on its own major only, at an equal-or-higher minor. 86 does not reach 87; 89
  does not reach 120. Neighbours buy nothing.
- ONNX Runtime narrows it further. It rewrites every entry to `sm_<cc>a-real` (arch-specific,
  `-real` = cubin only), so in the ORT artefact `120` covers 12.0 and NOT 12.1 (GB10), and `100`
  would cover B100/B200 but not B300 (10.3). Spell out the exact hardware you own.
- There is no PTX to fall back on. ORT embeds none and OpenCV leaves `CUDA_ARCH_PTX` empty, so
  a missing arch is a hard failure on the session's first node (`no kernel image is available`),
  not a slow path. That is what retiring 80 costs an A100. Consumers run one kernel first, so the
  card is named or `auto` takes the CPU:
  [`linux-accelerator-images.md` § A card without a CUDA kernel](#a-card-without-a-cuda-kernel).
- No letter suffixes (`90a`, `100f`): ORT appends the `a` itself, and OpenCV's dotted-form
  conversion mangles a suffixed entry. Digits only, ascending for readability;
  nothing depends on the order (the trailing-`90`→`90a` rewrite is gone: it silently did nothing
  once the list stopped ending in 90).

Cost: each entry is a full cubin per CUDA source file, so five arches compile every ONNX
Runtime and OpenCV CUDA kernel five times, the biggest lever on GPU build time.
`CUDA_ARCHITECTURES=120` alone cuts the CUDA compile to roughly a fifth for a local iteration.

ROCm has the same question, unanswered. `amdrocm-core-dev10.0` pulls all 25 gfx targets
(~19.6 GiB) because nothing selects. Per-gfx metapackages are the largest single size win there:
[`linux-accelerator-images.md` § ROCm](linux-accelerator-images.md).

## A GPU package's host runtime

A consumer's GPU package ships the chain ORT and its provider, never the vendor runtime
(`ort_assert_no_bundled_host_runtime`): the host brings it, at the versions the image builds against.

| Package | The host needs |
| --- | --- |
| NVIDIA (`cuda`) | driver 590.44 or newer, CUDA <!-- generated:cuda -->13.5<!-- /generated:cuda --> and cuDNN <!-- generated:cudnn -->9.29.0.40<!-- /generated:cudnn --> runtime libraries |
| AMD (`migraphx`) | a driver ROCm <!-- generated:rocm -->10.2<!-- /generated:rocm --> supports ([matrix](https://rocm.docs.amd.com/en/latest/compatibility/compatibility-matrix.html)), ROCm <!-- generated:rocm -->10.2<!-- /generated:rocm --> with HIP and MIGraphX <!-- generated:migraphx -->2.19.0<!-- /generated:migraphx --> |

Without them the package's own device is refused with the first library the loader cannot open
(`libcublasLt.so.13: cannot open shared object file`); `cpu` still runs.

## The GPU runtime gate

`check_gpu_runtime` (`linux/scripts/06-packaging/check-gpu-runtime.sh`) runs in the runtime smoke
on every image, without a GPU:

- **rocm**: `ROCM_PATH` and `HIP_PATH` are `/opt/rocm`, `/opt/rocm/bin` is on `PATH`, the
  `hipconfig` on `PATH` names `/opt/rocm`, `hipcc`'s clang is `/opt/rocm`'s, `hipcc` builds a HIP
  program for gfx1201, `ORT_AMDGPU_EP_ROOT` is `/usr/local/lib/onnxruntime-ep-amdgpu`, and its
  `lib/libmigraphx-ep.so` is shipped, exports `CreateEpFactories` and `ReleaseEpFactory` and resolves
  every library it needs. Any other image advertises no ROCm root and no `ORT_AMDGPU_EP_ROOT`.
- **`ENABLE_TENSORRT=true`**: `libnvinfer`, `libnvinfer_plugin` and `libnvonnxparser` of
  `TENSORRT_VERSION`'s major resolve from `/usr/lib/<triplet>`, `getInferLibVersion()` equals the
  pin, its builder resources are in that dir, and the plugin TensorRT EP
  `${ORT_TENSORRT_EP_ROOT}/lib/libonnxruntime_ep_tensorrt.so` is shipped, exports both plugin entry points
  and resolves that TensorRT. Without it, no TensorRT of that major and no TensorRT EP.
- **Every image**: no TensorRT header (under `/usr/include`, `/usr/local/include`,
  `/usr/local/tensorrt` or `/opt/nvidia`), no dev link (in the default lib dir or DeepStream's
  TensorRT prefix), no `trtexec` and no `tensorrt` Python package ([§ Redistribution](#redistribution)).
- A probe that printed nothing fails.

`deepstream-verify.sh` adds two: no DeepStream library resolves a TensorRT outside its own 10.x
prefix, and that prefix holds only runtime `.so` files, ldconfig's links and docs. On 2026-10-21
the published `:latest-rocm` failed six of the rocm rows (no roots, and `hipcc` could not link); the
published `:latest-nvidia` passed as an image without TensorRT, and failed the SDK row and
`deepstream-verify.sh` on DeepStream's 13 headers and three dev links.
`test-gpu-runtime-check.sh` keeps both probes.

## A card without a CUDA kernel

`CUDA_ARCHITECTURES` decides which cards run; no PTX falls back, so any other card fails. ONNX
Runtime still creates its CUDA session there, and the first node then stops with
`CUDA error: no kernel image is available for execution on the device`, too late to choose the CPU.
So every consumer first runs one kernel on the selected card: a 59-byte model with one float `Relu`,
ONNX Runtime's own CUDA code rather than a vendor library with its own kernels.

| Consumer | Probe | On no kernel |
| --- | --- | --- |
| OxidANT | `crates/inference/src/person_detection/cuda_probe.rs` | `cuda` fails with `ProviderUnavailable`, `auto` moves on |
| OrchestrANT | `orchestrant/yolo/cuda_probe.py` | `--device cuda` fails, `auto` moves on |
| AccelerANTgine | `Src/cuda_probe.hpp` | `initialize` returns `ProviderUnavailable`; it has no `auto` |
| OmniAccelerANT | through its OxidANT pin | as OxidANT |

The failure names the card and its compute capability, read from the driver, and the way to the
CPU. Only a missing kernel stops anything: the real session reports every other failure, such as no
GPU or no CUDA library. The plugin's error lacks the name `cudaErrorNoKernelImageForDevice`, which the
built-in provider wrote. [`ort-plugins.json`](../shared/contracts/ort-plugins.json) holds the texts to
look for, which `lacks_cuda_kernel` in each `ort_plugin_eps` helper knows. The probe needs no list of
architectures. Each language keeps its own copy; the model bytes are:

```text
08083a330a0c0a0178120179220452656c751201705a0f0a0178120a0a08080112040a020801620f0a0179120a0a08080112040a0208014202100d
```

It does not cover a card that runs ONNX Runtime's kernels and lacks one in a vendor library, and
it has not run on a card that has the kernel: the probe's success path waits for that hardware.

## NVIDIA on arm64 (SBSA): one image for servers and Jetson

The arm64 GPU chain uses NVIDIA's **SBSA** CUDA repository (the Arm-server
build), not JetPack. The same image targets a Grace-class server GPU and a
Jetson Orin, because newer L4T releases run SBSA CUDA against their Tegra
driver. Built natively on a Jetson AGX Orin (L4T R39) on 2026-09-21/22, base to
runtime, and run on its GPU: PyTorch, the ONNX Runtime CUDA EP, OpenCV CUDA and
an `nvcc -arch=sm_87` kernel, each checked against a CPU result.

### Building it on an arm64 host

This is the sequence that ran on the Orin, before the chain had a `gpu` stage;
the names below are the variant names it would write today. It stays by hand
because every stage is `--no-push` there, and the orchestrator refuses a
`--no-push` run that resumes mid-chain (the variant chain always starts at
`gpu`). `--no-push` keeps every
stage local, so each child reads its parent from an OCI layout exported with
`nerdctl save <tag> | tar -x -C <dir>`:

```bash
export CROSS_BUILD_PLATFORM=linux/arm64   # build on, and only for, this host
A=(--target-arches arm64 --cross-targets arm64 --no-push)
R=ghcr.io/kataglyphis/kataglyphis_beschleuniger S="$R-stages"   # S: the nvidia stages' package

# 1. base -> compiler -> sdk
bash linux/scripts/build-cross-chain.sh --to-stage sdk "${A[@]}"

# 2. the GPU layer on the sdk (export the sdk to an OCI layout first)
nerdctl build --platform linux/arm64 -f linux/Dockerfile.nvidia \
  -t "$S:cross-toolchain-nvidia-arm64" \
  --build-context "$R:cross-sdk-arm64=oci-layout://$SDK_OCI" \
  --build-arg BASE_IMAGE="$R:cross-sdk-arm64" --build-arg UBUNTU_VERSION=26.04 \
  --build-arg ENABLE_TENSORRT=false --build-arg CUDA_INSTALL_COMPAT=0 .

# 3. media and android, each FROM its parent's layout
export ENABLE_NVIDIA=true ENABLE_TENSORRT=false TVM_USE_CUDA=1
CROSS_MEDIA_BASE_IMAGE="$S:cross-toolchain-nvidia-arm64" CROSS_MEDIA_BASE_CONTEXT="$NVIDIA_OCI" \
  bash linux/scripts/build-cross-chain.sh --only media "${A[@]}"
CROSS_ANDROID_BASE_IMAGE="$S:cross-media-nvidia-arm64" CROSS_ANDROID_BASE_CONTEXT="$MEDIA_OCI" \
  bash linux/scripts/build-cross-chain.sh --only android "${A[@]}"

# 4. runtime: call the helper directly, with the android layout as the artifact
#    (the directory must be named <root>-arm64)
CROSS_NO_PUSH=1 ARTIFACT_CONTEXT_ROOT="$ANDROID_OCI_ROOT" ARTIFACT_CONTEXT_MODE=oci \
  bash linux/scripts/build-runtime-manifest.sh --image "$R:latest-nvidia-hostarm64" \
  --target-arches arm64 --artifact-image-prefix "$S:cross-android-nvidia-hostarm64" \
  --artifact-build-mode cross --skip-manifest
```

Step 4 does not go through `build-cross-chain.sh --only runtime`: a runtime run
whose android stage was not built in the same run PULLS the android image from
the registry, and would package the published generation instead of this one.
Every pin must match the one the lower stages were built with; the wrapper
smoke refuses a toolchain whose `clang --version` differs from `LLVM_RELEASE`.

The knobs that exist for this lane:

| Knob | Default | What it does |
|---|---|---|
| `ENABLE_TENSORRT` | `true` in `Dockerfile.nvidia`; the chain sets `false` off amd64 | `false` builds CUDA + cuDNN with no TensorRT anywhere: this lane has no TensorRT route. |
| `CUDA_INSTALL_COMPAT` | `1` | `0` skips `cuda-compat`, the datacenter forward-compat driver. On a Jetson the driver comes from L4T and the compat `libcuda` can shadow it. |
| `CUDA_MB_PER_CICC` | `3500` | Memory budget per `cicc` process for the ORT GPU job count. Heavy CUDA files peak at 3.5-6 GB; the average lies, because they are staggered. |
| `NVCC_PREPEND_FLAGS` | `-allow-unsupported-compiler` | nvcc rejects the image's GCC 16 by version. Set in `Dockerfile.media` and `Dockerfile.package`. |

`CUDA_ARCHITECTURES` carries `87` (Orin). The list stays ascending for
readability only: since 2026-09-23 nothing depends on its order, because the
trailing-`90` → `90a` rewrite ORT used to need is gone (AGENTS.md § GPU
architecture coverage). OpenCV ignores
`CMAKE_CUDA_ARCHITECTURES` on its default path and gets `CUDA_ARCH_BIN` in its
own dotted form. Build with the image's GCC 16, never a downgraded
`CUDAHOSTCXX`: a GCC 15 host compiler produced the `GLIBCXX` link failures it
seemed to avoid.

What does NOT build on an arm64 host: the Android payloads. Google ships the
NDK and SDK build tools for x86_64 Linux only, so `Dockerfile.android` skips
them there and the stage passes media through.

### What the runtime lane adds for a GPU image

With `ENABLE_NVIDIA=true` the package copies the CUDA toolkit, cuDNN and NCCL
out of the media artifact (`copy-media-payloads.sh`), puts `nvcc` on `PATH`,
and fails when the toolkit is missing. The wrapper then resolves
`ONNX_PACKAGE=onnxruntime-gpu` and `PYTORCH_EXTRA=pytorch-${PYTORCH_CUDA_INDEX}` unless an
operator pinned them, and its own gates assert `torch.version.cuda` and
`CUDAExecutionProvider`. A `--no-push` run hands the wrapper the android wheels
as a directory context; why not an OCI one is in
[`failure-modes.md`](linux-cross-failures.md#a-no-push-wrapper-build-cannot-find-its-own-android-image).

### Running it on a Jetson

Rootless nerdctl needs three extra flags, each answering one failure:
[`linux-host-setup.md` § B2b](linux-host-setup.md#b2b-a-gpu-container-on-a-jetson-with-rootless-nerdctl).
[`linux/jetson-webcam/`](../linux/jetson-webcam/README.md) is a working example:
USB-camera object detection at 30 fps with 13 ms GPU inference.

### Known limits

- The official PyTorch CUDA wheels (`PYTORCH_CUDA_INDEX`) warn that they do not target compute
  capability 8.7. What was run worked; a kernel with no Orin code will fail.
  ORT, OpenCV and TVM are built here with native `sm_87`.
- No TensorRT on this lane (see `ENABLE_TENSORRT`).
- Nothing from this lane is published. A `--no-push` build on a Jetson tags
  `latest-nvidia-hostarm64-arm64` locally (an image built before the variant
  naming is `latest-cross-hostarm64-arm64`). It does not become
  `:latest-nvidia-arm64`: the published arm64 entry comes from the cross-sbsa
  route on the amd64 host (below).

### Cross from the amd64 host (SBSA), phases C and D: the gpu stage and the media consumers

The nvidia chain cross-builds the **arm64 gpu stage** on the amd64 host, from NVIDIA's
`ubuntu2604/cross-linux-sbsa` packages. It is the default (owner directive): `CROSS_VARIANT=nvidia`
without `--target-arches` builds `amd64,arm64`, and `CROSS_NVIDIA_SBSA=0` turns the route off.
The explicit forms still work:

```bash
CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=1 bash linux/scripts/build-cross-chain.sh --target-arches arm64 --only gpu --push
CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=1 bash linux/scripts/build-cross-stage.sh --stage gpu --arch arm64
```

The stage's apt caches are keyed by build arch AND target (`apt-lib-amd64-arm64`): under
`--parallel-archs` the amd64 lane's `apt-get update` would otherwise erase the cross repo's lists from
a shared cache between two RUNs
([failure-modes.md](linux-cross-failures.md#the-cross-sbsa-packages-vanish-between-the-repo-run-and-the-install)).

What the stage installs beside the host CUDA (`install-cuda-stack.sh`, `install-tensorrt.sh`),
every step logged and gated:

| Piece | Source | Where it lands |
|---|---|---|
| CUDA 13.4 target (cudart, math libs, headers) | `cuda-cross-sbsa-13-4` and the `lib*-cross-sbsa-13-4` set | `/usr/local/cuda-13.4/targets/sbsa-linux` |
| cuDNN target, pinned to `CUDNN_VERSION` | `libcudnn9-cross-sbsa-cuda-13` | `/usr/lib/aarch64-linux-gnu`; the deb ships `.so.9.X.Y` and `cudnn*_v9.h` only, so the stage adds the `.so.9`/`.so` links and `cudnn*.h` |
| TensorRT target, the host's twelve packages as `-cross-sbsa` | `libnvinfer11-cross-sbsa` … | `/usr/lib/aarch64-linux-gnu`, farmed into `/usr/local/tensorrt-sbsa-linux/{include,lib}` |
| The target's shared runtime: cudart, nvrtc, nvtx, cupti, cuBLAS, cuFFT, cuRAND, cuSOLVER, cuSPARSE, NPP, nvjpeg, nvjitlink, nvfatbin, the `nvcc` set, NCCL (19 debs; the cross debs carry the math libs as link stubs and static archives only, and NCCL/nvcc have no cross package) | the `sbsa` repo's arm64 debs at the HOST's versions, `apt-get download` + `dpkg-deb -x` (`cuda_cross_target_runtime_packages`) | `/opt/cuda-target/arm64/` (a staging root for the package stage) |

Gates: every target ELF is AArch64 (`cross ELF gate: 83 target ELF files, all AArch64`;
only the GPU libs are judged in the multiarch dir, where binutils' `bfd-plugins/libdep.so`
is legitimately x86-64), the cross TensorRT's `libnvinfer` is AArch64, and `verify-cuda-stack.sh`
cross-compiles a kernel device-less with `nvcc -ccbin aarch64-linux-gnu-g++ -target-dir sbsa-linux`
and checks the object is AArch64. The stage writes `/usr/local/cuda/cross-target.env`
(`CUDA_CROSS_TARGET_DIR`, `_ARCH`, `_TRIPLET`, `_STAGING`) for later RUNs and stages.

**Phase D (2026-10-29): the media consumers.** `cross-cuda.sh` is opt-in (`source_module
cross-cuda.sh` in the ORT common library, `build-opencv.sh`, `build-ffmpeg.sh`, `tvm.sh`;
`cross-env.sh` stays a pure aggregator). Under an active cross build with `cross-target.env`
present, `cuda_cross_load` exports the target dir, triplet, staging root, stub `libcuda`,
cuDNN and TensorRT roots, `CUDAHOSTCXX`, and for CMake's classic `FindCUDA` the two
environment variables it reads when cross-compiling, `CUDA_TOOLKIT_ROOT` and `CUDA_LIB_PATH`
(the stubs dir). `append_cmake_cuda_cross_args` adds `CMAKE_CUDA_COMPILER`,
`CMAKE_CUDA_HOST_COMPILER`, `CUDAToolkit_ROOT` and the stub `CUDA_CUDA_LIBRARY`; OpenCV also
passes `CUDA_TOOLKIT_TARGET_DIR` and `CUDA_NVCC_FLAGS=-target-dir sbsa-linux`, TVM points
`USE_CUDA`/`USE_CUDNN` at the target roots, ffmpeg takes the target include and lib dirs.
Every consumer links the math libraries from `lib/stubs`; the shared runtime the image ships is
the staged set above. Two cross-link traps the first real build found: the sdk stage's Vulkan
step leaves `/usr/lib/<triplet>/libstdc++.so` pointing at the HOST's library (OpenCV repins
GCC's target one, like ffmpeg and GStreamer), and Meson derives rustc's linker from the `c`
entry, so with the sccache launcher list the Meson files also set `rust_ld = '<cc>'`.
Proved on the amd64 host: `onnxruntime_gpu-1.31.0-…-linux_aarch64.whl`,
`onnxruntime_genai_cuda-0.17.0-…-linux_aarch64.whl`, OpenCV `NVIDIA CUDA: YES`, `cuDNN: YES`.

**Phase E (2026-10-29): the package stage.** `copy-media-payloads.sh` reads the artifact's
`cross-target.env`; when it names the image's arch, `copy_cuda_payload` assembles the target's
`/usr/local/cuda-X.Y` from the cross debs' `targets/sbsa-linux` (headers, link stubs, static
archives) under the staged sbsa debs (`bin/nvcc`, `nvvm`, the shared math runtime, NCCL), ships
cuDNN, NCCL and TensorRT from the target multiarch dir only, and reads every shipped ELF's
machine (`CUDA payload arch gate: N ELF files, 0 not the target's`; a host binary fails the copy).
The chain no longer stops at android: `CROSS_VARIANT=nvidia CROSS_NVIDIA_SBSA=1 … --from-stage
runtime --target-arches arm64` runs the runtime lane (base, package, torch wrapper with the
`PYTORCH_CUDA_INDEX` aarch64 wheels, smokes under QEMU; `setup-rootless-binfmt.sh --arches arm64` registers the
emulator without sudo). A non-amd64 package gets `ENABLE_DEEPSTREAM=false`, as its media stage did.
`CROSS_RUNTIME_SKIP_MANIFEST=1` pushes the children and leaves `:latest-nvidia` alone: the
completeness gate refuses an arm64-only index against the published amd64 one, so joining both
arches in one index is a separate merge step (the research plan's phase B).
The first local cross gpu stage took 35 min on 2026-10-28, +~5 GB of debs; with the runtime staging ~50 min.

## DeepStream (nvidia variant)

> **On in every amd64 nvidia build, and never in `:latest` or `:latest-rocm`.** Since
> 2026-10-07 an nvidia chain on an amd64 build platform sets `ENABLE_DEEPSTREAM=true` itself
> (`stage-defs.sh`), and `ENABLE_DEEPSTREAM=false` opts one run out. The arm64 target takes the
> same flag once its SBSA libraries are staged (§ [DeepStream on arm64 (SBSA)](#deepstream-on-arm64-sbsa));
> unstaged, its media stage gets `false` and says so. A default or rocm chain refuses the
> flag. The owner allowed publishing it on 2026-10-01 (§ [Licence](#licence-the-owner-decision))
> and chose the full TensorRT 10 builder resources on 2026-10-07, so the image keeps every GPU
> generation, the RTX 2080's sm_75 included. Tracked as CON42 in [`BACKLOG.md`](../BACKLOG.md).

[NVIDIA DeepStream](https://github.com/NVIDIA/DeepStream) 9.1 is two things. Its
GStreamer plugins, utilities and apps are Apache-2.0 source. Its runtime (`nvvideoconvert`,
`nvv4l2decoder`, the tiler, `libnvbufsurface`, the tracker's `libnvds_nvmultiobjecttracker`,
the `nvds_*` libraries) is a prebuilt `.deb` under NVIDIA's SDK licence. The image unpacks
the `.deb` and builds the source against the image's own GStreamer 1.29.2, not against the
Ubuntu 24.04 GStreamer 1.24 that NVIDIA targets.

```bash
CROSS_VARIANT=nvidia bash linux/scripts/build-cross-chain.sh \
  --target-arches amd64 --parallel-archs --log-dir ./logs/build-logs/nvidia
```

Rules for DeepStream:

- The package stage ships its runtime `.so` files without the static archives.
- Never put `/opt/nvidia/deepstream/deepstream-*/lib` on `ld.so.conf`: its `libnvv4l2.so` carries
  the SONAME `libv4l2.so.0`.
- Its TensorRT is a private 10.x beside the variant's 11.x, and no process may hold TensorRT 11 in
  its global symbol scope while it runs `nvinfer`.

### DeepStream on arm64 (SBSA)

In source since 2026-11-04 (CON42 phase 7), unproved until the first nvidia arm64 chain. NVIDIA
publishes no SBSA DeepStream package: the arm64 release asset is Jetson's
`deepstream-binaries-aarch64_<ver>_arm64.deb` (`DEEPSTREAM_BINARIES_ARM64_SHA256`), which leaves
`libnvbufsurface`, `libnvbufsurftransform`, `libnvdsbufferpool` and `libgstnvdsseimeta` (which the
new `nvstreammux` and the SEI serialization link; found 2026-11-05) to L4T. Their SBSA builds, which
need only `libEGL.so.1`, `libcuda.so.1` and GStreamer, exist in one place: `/usr/lib/aarch64-linux-gnu/tegra` of
NVIDIA's SBSA container (`DEEPSTREAM_SBSA_IMAGE`, pinned by digest; read 2026-11-04). The route:

1. `bash linux/scripts/05-frameworks/stage-deepstream-sbsa.sh` on the build host copies the four
   files and `LicenseAgreement.pdf` out of that digest into `linux/deepstream-sbsa/` (ignored by
   Git but for its README) and checks them against `DEEPSTREAM_SBSA_*_SHA256`. `--check` re-verifies.
2. The media stage mounts the directory read-only. `ds_arch_problem arm64` refuses a missing file
   or other bytes; with the four present the Jetson `.deb` is unpacked and overlaid with them.
3. TensorRT 10 comes from the same CUDA repo's `sbsa` path (`DEEPSTREAM_TRT_*_ARM64_SHA256`), into
   the same private prefix as on amd64.
4. The components cross-compile: the target toolchain from `setup_linux_cross_env` replaces each
   Makefile's `g++`/`gcc`/`cc` while keeping its kind, `TARGET_DEVICE=aarch64` overrides the
   Makefiles' `gcc -dumpmachine`, nvcc gets `-ccbin` and `--target-directory=sbsa-linux` from the
   gpu stage's `cross-target.env`, and `/usr/local/cuda-<ver>-sbsa-linux` is a view (host `bin`,
   target `include` and `lib64`) so the Makefiles' hard-coded CUDA paths link the target's
   libraries. The REST server's dependencies take `append_cmake_cross_args`. The cross compiler
   strings carry `-idirafter /usr/include/<triplet> -idirafter /usr/include -L/usr/lib/<triplet>`
   (the cross GCC's sysroot is `/usr/<triplet>`, so apt's `:arm64` headers are invisible without
   them), every component make gets `LIB_INSTALL_DIR=<DeepStream lib>/`, and `/usr/lib/<triplet>/tegra`,
   which the Makefiles' aarch64 branches hard-code, is a build-time link to that dir.
5. The build stage runs the file gates only and defers the loader and registration gates to the
   package stage, which runs natively under QEMU and repeats every gate; `nvv4l2decoder` and the
   libv4l2 plugin are amd64's, so the SBSA route registers eight elements and decodes in software
   unless a host injects NVDEC.
6. The Jetson `.deb`'s files carry no RUNPATH (L4T puts its tegra dir on `ld.so.conf`) and NEED
   bare CUDA names (`libcufft.so`, `libcublas.so`, `libnppial.so`, `libnppist.so`); the build
   stage sets `RUNPATH=$ORIGIN:…/deepstream-9.1/lib` on every file without one (`$ORIGIN` first:
   `libnvdsgst_deepstream_bins.so` NEEDs nine sibling plugins, as amd64's `-rpath=$ORIGIN` reaches)
   and rewrites each bare NEEDED to the SONAME of the CUDA dev link (`libcufft.so.12`,
   `libcublas.so.13`, …), read from the target view or, since the staged arm64 runtime holds only
   cudart's, from the host toolkit of the same version, as the amd64 `.deb` carries both. The SBSA
   container ships `libnvdsbufferpool.so` under its
   bare name; the stage copies it under its SONAME `libnvdsbufferpool.so.1.0.0`, which every
   plugin NEEDs, and links the bare name. The three VPI consumers (`nvmultiobjecttracker`,
   `opticalflow_orin`, `vpicanmatch`) stay unresolved on `libnvvpi.so.4`, excused on arm64
   only: VPI is L4T's; the UCX and Maxine excuses are amd64's, since the Jetson `.deb` ships
   neither file. The TensorRT 10 SDK's `-L` precedes the sysroot flags on the compiler word, or
   the components link the image's TensorRT 11.

The chain gates the flag per arch (`deepstream_arch_supported`, `build-helpers.sh`): amd64 always,
arm64 only with the four files staged. Licence: the four libraries ship under the DeepStream
licence the container carries beside them; the owner approved staging them on 2026-11-04.

### What ships

| Path | What |
| --- | --- |
| `/opt/nvidia/deepstream/deepstream-9.1/` | the runtime `.deb`'s tree, plus the components built from `DEEPSTREAM_COMMIT` installed into it, as NVIDIA's `build/build.sh` does |
| `/opt/nvidia/deepstream/deepstream` | a link to it, which some upstream Makefiles and configs name |
| `…/deepstream-9.1/sources/includes/` | the SDK headers, for building custom plugins; a custom `nvinfer` parser also needs TensorRT 10's headers, which do not ship ([§ Redistribution](#redistribution)) |
| `…/deepstream-9.1/LicenseAgreement.pdf` | NVIDIA's licence, as the `.deb` ships it |
| `/opt/nvidia/deepstream/tensorrt-10.16.1.11/` | DeepStream's own TensorRT 10: its runtime `.so` files and their docs (§ TensorRT 10 beside 11) |
| `/opt/gstreamer/lib/multiarch/gstreamer-1.0/deepstream` | a link to `…/lib/gst-plugins` in the directory `GST_PLUGIN_PATH` names on every arch (the cross-built arm64 GStreamer has no `lib/<triplet>`); the registry scan follows it |
| `/etc/ld.so.conf.d/010-deepstream-tensorrt.conf` | the TensorRT 10 lib dir, the only DeepStream path on the loader path |
| `/usr/lib/<triplet>/libnvinfer_builder_resource_*.so.10.16.1` | links into the TensorRT 10 prefix, which an engine build `dlopen()`s by file name (§ [TensorRT builder resources, by file name](#tensorrt-builder-resources-by-file-name)) |
| `/usr/lib/<triplet>/libv4l/plugins/libcuvidv4l2_plugin.so` | a link to NVIDIA's NVDEC plugin, so the distro `libv4l2` loads it (§ [NVDEC through the distro libv4l2](#nvdec-through-the-distro-libv4l2)) |
| `ENV USE_NEW_NVSTREAMMUX=yes` | the new `nvstreammux`; the legacy one fails on GStreamer ≥ 1.28 (§ [nvstreammux: the new one only](#nvstreammux-the-new-one-only)) |

`deepstream-9.1/lib` is deliberately **not** on the loader path. `libnvv4l2.so` there
carries the SONAME `libv4l2.so.0`, so `ldconfig` would hand NVIDIA's copy to every V4L2
user in the image (NVIDIA's `install.sh` does exactly that, with an `update-alternatives`
entry). The libraries find each other through their `RUNPATH`
(`/opt/nvidia/deepstream/deepstream-9.1/lib`); measured 2026-10-01, every element resolves
that way with `LD_LIBRARY_PATH` unset.

The script is `linux/scripts/05-frameworks/deepstream.sh` (`build` in the media stage,
`stage-runtime` or `assert-absent` in the package stage). Every download is pinned in
`versions.env` (`DEEPSTREAM_*`) with a SHA256: the release `.deb` (GitHub's asset digest),
the six TensorRT 10 debs (from the CUDA repo's `Packages` index; the three header debs serve the
build only), and the source commits.

### What needs a GPU host

- **The driver's own libraries**: `libcuda.so.1` and `libnvidia-ml.so.1` come from the host,
  injected by `nvidia-container-toolkit` (`--gpus all`, or `--device nvidia.com/gpu=all`
  through CDI; rootless nerdctl: [`linux-host-setup.md` § B2c](linux-host-setup.md#b2c-a-gpu-container-on-an-x86-desktop-with-rootless-nerdctl)).
  NVIDIA states driver 595.58.03 or newer for DeepStream 9.1.
- **The image's `cuda-compat` libcuda (615.71.09) can take over.** The CDI spec of
  `nvidia-container-toolkit` 1.20.1 runs `nvidia-cdi-hook enable-cuda-compat
  --host-driver-version=595.58.03`. In the container it left an
  `/etc/ld.so.conf.d/00-compat-<uuid>.conf` naming `/usr/local/cuda-13.4/compat`, so
  `libcuda.so.1` resolves to the image's compat driver before the host's, and `nvidia-smi`
  reports CUDA 13.4 (the host: 13.2). Measured 2026-10-12 on the RTX 2080, a GeForce card, with
  the 595.58.03 open kernel module: CUDA initialises through the compat libcuda, and DeepStream
  runs on it and on the host's own libcuda alike.
- **Everything beyond registration.** Without a GPU the gates prove the elements load and
  register. Measured without a driver, `nvstreammux` stops at PAUSED with
  `Cuda failure: status=100` and `Unable to set device in gst_nvstreammux_change_state`
  (100 is `cudaErrorNoDevice`).

The gate command, from the sample data asset (not in the image):
[`deepstream-sample-data_9.1.0.deb`](https://github.com/NVIDIA/DeepStream/releases/download/v9.1.0/deepstream-sample-data_9.1.0.deb),
671818070 bytes, sha256 `21ee7ddcfdda83d56924f25ed124e314689bf65af8ca971b7404fdb292685e98`
(GitHub's asset digest, checked against the download), installed with `dpkg -i`. It runs in
the image's environment, which sets
`USE_NEW_NVSTREAMMUX=yes` (§ [nvstreammux: the new one only](#nvstreammux-the-new-one-only)):

```bash
cd /opt/nvidia/deepstream/deepstream-9.1/samples/configs/deepstream-app
gst-launch-1.0 -e filesrc location=../../streams/sample_720p.h264 ! h264parse ! nvv4l2decoder \
  ! mux.sink_0 nvstreammux name=mux batch-size=1 \
  ! nvinfer config-file-path=config_infer_primary.txt ! fakesink
```

`config_infer_primary.txt` builds an FP16 engine from `resnet18_trafficcamnet_pruned.onnx`
on first use. The new mux has no `width`/`height` properties; `nvinfer` scales.

### The GPU run (2026-10-01)

**Passed**, on an RTX 2080 (sm_75, compute capability 7.5), host driver 595.58.03 through
CDI with rootless nerdctl. It ran in a throwaway container FROM the published `:latest` amd64
child as root: the variant's CUDA 13.4.2 + cuDNN 9.26.0.51 installed the way
`Dockerfile.nvidia` does (`ENABLE_TENSORRT=false`), then `deepstream.sh build` and
`deepstream.sh stage-runtime`. The pipelines ran in the package stage's environment (no CUDA
on `LD_LIBRARY_PATH`). Pass/fail and functional facts only; the licence forbids publishing
benchmark results (§ [Licence](#licence-the-owner-decision)).

| Check | Result |
| --- | --- |
| The nine gate elements register against the real driver, fresh registry | pass, no `Cuda failure` during the scan |
| TensorRT engine build for sm_75 (engine file removed first) | pass: `serialize cuda engine to file: …onnx_b30_gpu0_fp16.engine successfully` |
| `nvv4l2decoder` (NVDEC) with the distro `libv4l2` 1.32.0 | pass **with** the plugin link (§ [NVDEC through the distro libv4l2](#nvdec-through-the-distro-libv4l2)); without it, fail |
| decode → `nvstreammux` → `nvinfer` → `nvvideoconvert` → `nvdsosd` (`process-mode=1`, GPU) | pass: a pad probe on `nvdsosd` counted 1442 frames, all `NVBUF_MEM_CUDA_DEVICE`, 30214 objects in four classes |
| Two sources, batch 2, `nvinfer` → `nvtracker` (NvDCF, `config_tracker_NvDCF_perf.yml`) → `nvmultistreamtiler` → `nvdsosd` | pass: 2884 frames from both pads, every object carries a tracker id |
| `nvstreamdemux` back to two branches; `nvurisrcbin` on an MP4 | pass, both to EOS |
| An `nvdsosd` frame copied out to JPEG | pass: boxes and labels drawn on the cars and people |
| The same pipeline as the runtime user (uid 1001) | pass |
| CUDA 13.4 runs the 13.2-built kernels (phase 3) | pass: `libnvbufsurftransform.so` and the tracker (RUNPATH `/usr/local/cuda-13.2/lib64`, absent) load `libcudart.so.13.4.92` and run their sm_75 SASS; TensorRT 10.16 (a CUDA 13.2 build, `getInferLibVersion()` 101601) builds and runs the engine |
| The legacy `nvstreammux` (`USE_NEW_NVSTREAMMUX` unset) | **fail**, every time: § [nvstreammux: the new one only](#nvstreammux-the-new-one-only) |

Reproduce it in the package stage's environment, not with `Dockerfile.nvidia`'s `ENV`. That
stage puts `lib64/stubs` on `LD_LIBRARY_PATH` (the package stage replaces the variable).
There, the registry scan's `hip` plugin `dlopen()`s `libcuda.so`, gets the stub, and the
stub's SONAME `libcuda.so.1` then stands in for the driver for the rest of the scan: measured,
`nvh264dec`, `nvh264enc` and `cudaconvert` vanish from the registry and DeepStream's
`plugin_init` logs `Cuda failure: status=34` (`cudaErrorStubLibrary`). The build stages have
no GPU, so only a hand-run gate meets this.

Three defects surfaced, each fixed in the source: the builder-resource links, the libv4l2
plugin link, and the mux switch below. The published image carries all three, and the
2026-10-12 run used each of them. A fourth, outside DeepStream, turned the first into a
segfault:
[`linux-cross-failures.md` § An exception through std::call_once segfaults in libunwind](linux-cross-failures.md#an-exception-through-stdcall_once-segfaults-in-libunwind).

### The GPU run on the published image (2026-10-12)

**Passed, except `nvblender`.** The published `:latest-nvidia` ran as pulled: index
`sha256:810f36b38714b423652902ed35f4b221d36f868639a83a3b4da47c476b4a033e`, amd64 manifest
`sha256:23e3cc9e5bbbfc64d8395e1d171faa56c89e9b09cbb95bedcba225110fe4bdd5`, built 2026-10-11 from
hub a6dd6992. The host is the one of 2026-10-01: the RTX 2080 (sm_75), driver 595.58.03 with
the open kernel module, rootless nerdctl 2.4.0 with CDI from `nvidia-container-toolkit` 1.20.1.
Every pipeline ran through the image's entrypoint, in its own `ENV`, as root unless a row says
uid 1001. A pad-probe program, compiled in the image against `sources/includes`, counted the
metadata. Pass/fail and functional facts only (§ [Licence](#licence-the-owner-decision)).

| Check | Result |
| --- | --- |
| `nvidia-smi` in the container | pass: driver 595.58.03, `CUDA Version: 13.4`, from the compat libcuda (§ [What needs a GPU host](#what-needs-a-gpu-host)) |
| The nine gate elements, fresh registry, real driver, as uid 1001 | pass: no `Cuda failure` and no segfault in the scan; only `libnvdsgst_ucx.so` is blacklisted, the documented UCX exception; `nvh264dec`, `nvh264enc` and `cudaconvert` register too |
| `deepstream-verify.sh` with `DSV_WIRED=1`, as `check_deepstream` runs it, GPU attached | pass: `DeepStream gates passed` |
| The gate command above, no engine file | pass: `serialize cuda engine to file: …onnx_b30_gpu0_fp16.engine successfully`, then `Got EOS from element "pipeline0"`. The process loaded `libnvinfer_builder_resource_sm75.so.10.16.1` through its default-dir link, and reached NVDEC through the distro `libv4l2` and the plugin link |
| decode → `nvstreammux` → `nvinfer` → `nvvideoconvert` → `nvdsosd` (`process-mode=1`) | pass: 1442 frames, all `NVBUF_MEM_CUDA_DEVICE`, 30214 objects in four classes, as on 2026-10-01. A frame copied out to JPEG shows boxes and labels |
| Two sources, batch 2, `nvinfer` → `nvtracker` (NvDCF) → `nvmultistreamtiler` → `nvdsosd` | pass: 2884 frames from both pads, every object carries a tracker id |
| `nvstreamdemux` to two branches; `nvurisrcbin` on an MP4 | pass: 1442 frames on each branch; 1442 frames |
| All of the above as uid 1001, with uid 1001 building the engine in its own copy of the samples | pass |
| CUDA 13.4 under NVIDIA's CUDA 13.2 builds | pass: `libcudart.so.13.4.92` |
| The host's libcuda 595.58.03 in place of the compat one | pass: the `nvdsosd` pipeline, same counts |
| The legacy `nvstreammux` (`USE_NEW_NVSTREAMMUX` unset) | **fail**, as documented: `streaming stopped, reason error (-5)` |

The plugins no run had covered (CON42's open question). Of the 40 files in `lib/gst-plugins/`,
21 are NVIDIA's prebuilt ones (their `.comment` reads Ubuntu GCC 13.3.0, marked P below); the
rest were built here with GCC 16.2.0.

| Element | Result |
| --- | --- |
| `nvv4l2h264enc`, `nvv4l2h265enc` (P) | pass: 1442 frames to MP4, decoded back to 1442 by `nvv4l2decoder`, clean |
| `nvv4l2av1enc` (P) | fail on this GPU: `Device '/dev/v4l2-nvenc' has no supported format`. Turing's NVENC has no AV1 encoder |
| `nvv4l2decoder` on H.265 (P) | pass: 1443 frames |
| `nvjpegdec`, `nvjpegenc` (P) | pass: a JPEG round trip, the MJPEG sample (1442 frames), 1442 frames encoded |
| `nvof` → `nvofvisual` (P) | pass: optical-flow metadata on all 1442 frames; the picture colours the moving bus, cyclist and car |
| `nvsegvisual` (P) | pass: a class map on all 1442 frames. The samples carry no segmentation model, so `nvinfer` (`network-type=2`) ran a 1x1-convolution ONNX exported in the image |
| `nvdslogger`, `nvdsxfer` (P) | pass: 1442 frames each |
| `nvinferaudio` (P) | pass: the SONYC classifier on the sample WAV, two sources batched, labels on all 490 audio frames |
| `deepstream_bins` (P): `nvinferbin` → `nvtrackerbin` → `nvtilerbin` → `nvosdbin` → `nvvideoencfilesinkbin`; `nvanalyticsbin`; `nvrtspoutsinkbin`; `nvdewarperbin` | pass: the MP4 decodes back to 1442 frames with boxes and tracker ids; analytics metadata on every frame; EOS; 120 frames dewarped to 480 surfaces |
| `nvunixfdsink` → `nvunixfdsrc` (P), two processes | pass for the frames: 1141 crossed as CUDA surfaces, intact. EOS does not cross the socket |
| `nv3dsink` (P), under the image's Xvfb | pass |
| `nveglglessink` (P) | not run: under Xvfb it gets Mesa's EGL, no `EGLDisplay`, and segfaults. It needs an NVIDIA-driven display |
| `nvblender` (P) | **fail**: § [nvblender](#nvblender-a-read-after-unmap-and-a-second-pad-it-ignores) |
| `nvds3dbridge`, `nvds3dfilter`, `nvds3dmixer`, `nvdsvisionencoder` (P) | not run: their samples need a RealSense camera, Triton (not built), a model outside the sample data, or a GL display |
| `nvdewarper`, built here around NVIDIA's `libnvds_dewarper.so` | pass: 120 frames to 480 coherent surfaces, once the new mux has `num-surfaces-per-frame=4` (§ [nvstreammux: the new one only](#nvstreammux-the-new-one-only)) |
| `nvmultiurisrcbin`, `nvdspreprocess`, `nvdspostprocess`, `nvdsvideotemplate`, `nvdsanalytics`, `nvvideotestsrc`, `nvimagedec`/`nvimageenc`, `dsexample`, all built here | pass, each to EOS. `nvdspreprocess` only once its config names `lib/libcustom2d_preprocess.so` (§ [What the build changes against upstream](#what-the-build-changes-against-upstream)) |

A pipeline that decodes an MP4 through `nvv4l2decoder` prints `gst_meta_api_type_has_tag:
assertion 'tag != 0' failed` two to four times. It does so on GStreamer 1.24.2 as well (below),
and nothing fails. Two consumer traps came out of the run, a registry scanned without a GPU and
an engine cache in the root-owned tree:
[`consumer-image-contract.md` § DeepStream in `:latest-nvidia`](consumer-image-contract.md#deepstream-in-latest-nvidia).

#### nvblender: a read after unmap, and a second pad it ignores

`nvblender` blends nothing on GStreamer 1.29.2. Every `NvBufSurfTransformCompositeBlend` call
fails with `Error(-3) in NvBufSurfTransformCompositeBlend dropping buffer`, and the plugin's
own debug line names the cause: `op_surf = (nil)`. It takes its output surface from
`GstMapInfo.data` after `gst_buffer_unmap()`, the read the legacy mux makes. Two measurements
prove it:

- An `LD_PRELOAD` shim that restores `GstMapInfo` after unmap, as GStreamer < 1.28 left it,
  gives a valid `op_surf` on every frame, and the blends succeed while input frames arrive. As
  a control, the same shim makes the legacy mux run: 1442 frames, 30214 objects.
- Ubuntu 24.04's GStreamer 1.24.2, loaded in the same container with NVIDIA's prebuilt
  plugins, gives a valid `op_surf` without the shim.

The second defect is NVIDIA's own. With two inputs `nvblender` never reaches EOS, on 1.24.2 as
on 1.29.2: it passes none of `sink_1`'s events (caps, segment, EOS) to `GstVideoAggregator`, so
the aggregator waits for `sink_1` forever. Its criticals (`invalid cast from 'GstNvblenderPad'
to 'GstVideoAggregatorConvertPad'`, a NULL debug category, `tag != 0`) appear on 1.24.2 too.

The image cannot fix either: the plugin is NVIDIA's binary, and the shim switches GStreamer's
check off for every caller in the process. Do not use `nvblender` in this image.

### TensorRT builder resources, by file name

The first engine build stopped with
`Error Code 6: API Usage Error (Unable to load library: libnvinfer_builder_resource_sm75.so.10.16.1 … No such file or directory)`.
`libnvinfer.so.10` `dlopen()`s its builder resources by file name. Their SONAME is
`do_not_link_against_nvinfer_builder_resource_sm75`, and `ld.so.cache` holds only SONAMEs, so
the `ld.so.conf` entry for the private prefix does not help; `dlopen()` finds the file name
only in a default directory. A distro TensorRT lives there, the private copy does not.
`deepstream.sh` therefore links each `libnvinfer_builder_resource_*.so.10.16.1` into
`/usr/lib/<triplet>/` (in both `build` and `stage-runtime`), and the gates check the links.
The names carry the full TensorRT version, so they cannot collide with TensorRT 11's.

### NVDEC through the distro libv4l2

Without the link, `nvv4l2decoder` opened `/dev/nvidia0` as a plain V4L2 node:
`Error getting capabilities for device '/dev/nvidia0': It isn't a v4l2 driver`. NVDEC is
NVIDIA's libv4l2 plugin (`lib/libv4l/plugins/libcuvidv4l2_plugin.so`), and the distro
`libv4l2` loads plugins only from `/usr/lib/<triplet>/libv4l/plugins/` (a compile-time path,
no environment override). `stage-runtime` links the plugin there; with the link the decoder
runs on the distro `libv4l2`, so the SONAME hijack in NVIDIA's `install.sh` stays out.
Measured on a non-NVIDIA node (`v4l2_open("/dev/null")`): the plugin's `init` returns NULL
and `libv4l2` moves on. Without a driver its `dlopen()` fails on `libcuda.so.1`, which
`libv4l2` also skips. GStreamer's own `v4l2src` does not use `libv4l2` by default.

### nvstreammux: the new one only

NVIDIA's legacy `nvstreammux` is a prebuilt static archive
(`libnvdsgst_multistream_legacy.a`) linked into the source-built plugin, and it is the
default unless `USE_NEW_NVSTREAMMUX=yes`. On GStreamer 1.29.2 it accepts the first buffer and
returns `GST_FLOW_ERROR` with no message; the pipeline reports only
`h264parse0: Internal data stream error … reason error (-5)`. Traced instruction by
instruction: the legacy chain maps the input buffer, unmaps it, and then reads
`GstMapInfo.data`. Since GStreamer 1.28, `gst_memory_unmap()` calls `gst_map_info_clear()`,
which sets `memory`, `flags` and `data` to NULL to catch exactly that use-after-unmap, so the
check sees NULL and fails. GStreamer 1.24, which NVIDIA builds against, left the struct
alone.

The new mux (`gst-nvmultistream2`, Apache-2.0 source, built here) has no such read, and
NVIDIA's other readers of the switch (`libnvdsgst_customhelper.so`, `libnvds_yml_parser.so`)
follow the same variable. So `Dockerfile.package` sets `ENV USE_NEW_NVSTREAMMUX=yes` when
`ENABLE_DEEPSTREAM=true` and leaves it empty otherwise. Applications built for the legacy mux
must use the new mux's properties (`config-file-path`, no `width`/`height`). A source with
several surfaces per frame, such as `nvdewarper`, needs `num-surfaces-per-frame` set: the new
mux asks upstream only when the property is 0, and it defaults to 1. Without it, measured on
2026-10-12, the mux takes no dewarped frame and pushes empty batches in a tight loop.

Other prebuilt NVIDIA plugins could carry the same read. The 2026-10-12 run drove 15 of the 21
prebuilt plugin files with sample data
([§ The GPU run on the published image](#the-gpu-run-on-the-published-image-2026-10-12)):
`nvblender` carries it. The others ran to EOS with sound output, apart from the legacy mux
itself and the AV1 encoder, which Turing lacks. Not run: the three ds3d
plugins and `nvdsvisionencoder` (nothing in the sample data drives them), `nveglglessink`
(needs an NVIDIA-driven display) and UCX (not loadable).

**GPU architectures.** NVIDIA's prebuilt kernels carry SASS for sm_75, 80, 89, 90, 100,
110, 120 and 121, plus PTX for sm_90. The two source components with CUDA code
(`nvdsinfer`, `nvll_osd`) build with nvcc's default, sm_75 SASS plus sm_75 PTX, so they run
on every card from Turing on (newer ones JIT the PTX once). TensorRT 10.16 ships builder
resources for sm_75, 80, 86, 89, 90, 100 and 120. So the RTX 2080 (sm_75) can run
DeepStream; since 2026-11-07 the variant's `CUDA_ARCHITECTURES` (75;86;87;89;120) covers it in
ONNX Runtime and OpenCV too (CON217).

### TensorRT 10 beside 11

DeepStream 9.1 needs TensorRT 10, and the variant ships TensorRT 11:

- NVIDIA's prebuilt `libnvds_nvmultiobjecttracker.so`, `libnvds_inferutils.so` and
  `libnvds_utils.so` link `libnvinfer.so.10` (and `libnvonnxparser.so.10`).
- The Apache-2.0 `nvdsinfer` does not compile against TensorRT 11.3: 56 errors, from
  `IInt8Calibrator`, `BuilderFlag::kINT8`/`kFP16`, `kEXPLICIT_BATCH`,
  `IBuilder::platformHasFastFp16`, `ITensor::setType` and `ILayer::setPrecision`, all
  removed in 11.

So the image carries TensorRT 10.16.1.11 privately. NVIDIA publishes it only in the
`ubuntu2404` CUDA repo, built for CUDA 13.2. The sonames differ (`.10` vs `.11`), so the two
do not collide on disk or in `ld.so.cache`.

**One process must not have TensorRT 11 in its global symbol scope.** Both libraries
export the same unversioned symbols (`createInferBuilder_INTERNAL`, `getInferLibVersion`,
…). Measured 2026-10-01 with a library linked against `libnvinfer.so.10`, loaded after
`libnvinfer.so.11`:

| TensorRT 11 opened with | the `.10` library's `getInferLibVersion()` |
| --- | --- |
| `RTLD_LOCAL` | 101601 (its own, correct) |
| `RTLD_GLOBAL` | 110300 (TensorRT 11's, the wrong ABI) |

GStreamer loads plugins with local binding, and ONNX Runtime opens its TensorRT EP the same
way, so the image's own consumers stay apart. An application that links `libnvinfer.so.11`
directly, or `dlopen`s it with `RTLD_GLOBAL`, must not also run DeepStream's `nvinfer` or
`nvtracker`.

Both ship from the first build after 2026-10-20 ([§ TensorRT 11](#tensorrt-11)): TensorRT 11's
runtime in `/usr/lib/<triplet>`, DeepStream's 10 in its prefix. `deepstream-verify.sh` fails a
DeepStream library that resolves a TensorRT outside that prefix, and the GPU runtime gate fails
an ORT TensorRT EP that resolves anything but TensorRT 11 from the default dir
([§ The GPU runtime gate](#the-gpu-runtime-gate)). Until then the image carried no TensorRT 11:
measured on 2026-10-12 and on the 2026-10-19 build (`sha256:0e9dec34…`), its only `libnvinfer`
is this TensorRT 10, ORT has the CUDA EP only, and no stale `tensorrt.conf` is left.

### CUDA 13.2 vs 13.4

The runtime is built against CUDA 13.2, the variant ships 13.4.2. Measured: every CUDA
soname the tree needs (`libcudart.so.13`, `libcublas.so.13`, `libcufft.so.12`,
`libnpp*.so.13`, `libnvjpeg.so.13`) resolves against 13.4.2 through `ld.so.conf`, and `ldd -r`
reports no missing symbol in any library whose sonames all resolve. The `RUNPATH` entry
`/usr/local/cuda-13.2/lib64` in NVIDIA's binaries simply does not exist here. The kernels
run on 13.4 as well ([§ The GPU run](#the-gpu-run-2026-10-01)).

### What the build changes against upstream

Each of these is a measured failure of NVIDIA's own `build/build.sh` flow in this image:

- **GCC 16.** Its libstdc++ no longer includes `<cstdint>` and `<algorithm>` transitively,
  and `-Werror` turns its new `non-c-typedef-for-linkage` warning into an error. The build
  pre-includes a compat header through `CXX`, `CC` and `NVCC_PREPEND_FLAGS`, and adds
  `-Wno-error=non-c-typedef-for-linkage` where the compiler is C++. Each Makefile keeps its
  own compiler: `gstnvcustomhelper` compiles C with `CXX:=gcc` (g++ rejects its enum
  conversions), `nvds_analytics` compiles C++ with make's default `cc`, and a `CC:=g++`
  must stay g++ or libstdc++ goes unlinked. Affected: `nvds_analytics`, `gst-nvdsmetamux`,
  `gst-nvdspreprocess` and two `ds3d` CUDA libraries.
- **nvcc and `/usr/include/gstreamer-1.0`.** `gst-nvvideotestsrc` hard-codes the distro
  include path for its CUDA file; the build hands nvcc `/opt/gstreamer`'s through
  `NVCC_CFLAGS`, which that Makefile appends to.
- **Only plugins in `lib/gst-plugins/`.** Upstream installs `libpostprocess_impl.so` and
  `libcustom2d_preprocess.so` there. The registry scan `dlclose()`s them. `libpostprocess_impl.so`
  registers a static quark string, so the next plugin can segfault in
  `g_quark_from_static_string` (seen with `nvmultistreamtiler`, from a clean registry). The
  build moves them to `lib/`. NVIDIA's configs still name the old place: measured 2026-10-12,
  the sample data's `config_preprocess.txt` stops with `Could not parse custom lib path` until
  its `custom-lib-path` names `lib/libcustom2d_preprocess.so`.
- **Headers at `sources/includes`**, placed before the build: `ds3d/dataloader/lidarsource`
  includes from there, the full SDK's layout.
- **`/opt/nvidia/deepstream/deepstream`**, also before the build: `nvmsgbroker`,
  `gst-nvdynamicsrcbin` and others link from it.
- **protoc**: Ubuntu 26.04's `protoc` is 3.21.12, the version upstream downloads, so the
  build uses it rather than a second copy.
- **opentelemetry-cpp without gRPC**: `nvds_rest_server` uses only the OTLP HTTP exporter.

Not built, each with its reason in `DS_EXCLUDED` (`deepstream.sh`): the Triton pair
(`nvdsinferserver`, `gst-nvinferserver`; no Triton server in the image), the two Azure IoT
adaptors (no azure-iot-sdk-c), `gst-nvdsudp` (NVIDIA's login-gated Rivermax SDK) and
`gst-dsexample-cuda` (an example; upstream skips it too).

### The gates

`linux/scripts/05-frameworks/deepstream-verify.sh`, run at the end of the media build, in
the package stage (against the wired plugin link) and by the runtime smoke
(`check_deepstream`, which also fails a tree in any non-nvidia image):

- **Soname closure** with `LD_LIBRARY_PATH` unset. `libcuda.so.1` and `libnvidia-ml.so.1`
  are the driver's. The other misses are documented exceptions, per arch (UCX, RealSense,
  libtorch, NVIDIA Maxine, the Triton filter, and `libnvdsgst_sparse4d.so`, whose `RUNPATH`
  NVIDIA left pointing at `deepstream-9.0`); an exception that stops applying fails as stale. The
  third-party libraries built for `nvds_rest_server` get an `$ORIGIN` `RUNPATH`, since their
  own install paths do not exist in the image.
- **One GStreamer**: every plugin resolves `libgst*-1.0.so.0` from `/opt/gstreamer`, and the
  tree ships no GStreamer core library. `gst-inspect-1.0`, which the registration gate runs,
  must load its core from there too.
- **No libv4l2 hijack**: the lib dir is on no `ld.so.conf`, and `libv4l2.so.0` resolves to the
  distro's.
- **Only plugins in `gst-plugins/`**, and a registry scan that does not crash. The check
  reads `nm` to the end: a `grep -q` under `pipefail` SIGPIPEs `nm` on a large plugin, and
  the first run moved `libgstnvvideo4linux2.so` out that way.
- **Runtime only**: the TensorRT 10 prefix holds its `.so.10*` files, ldconfig's
  `do_not_link_against_*` links and docs, nothing else (owner, 2026-10-21).
- **The `dlopen()` links**: every TensorRT builder resource resolves by file name from the
  default directory (build and package), and the package's `libv4l2` plugin dir holds the
  NVDEC plugin (`DSV_WIRED=1` only).
- **Registration** of `nvinfer`, `nvstreammux`, `nvvideoconvert`, `nvtracker`, `nvdsosd`,
  `nvv4l2decoder`, `nvmultistreamtiler`, `nvstreamdemux` and `nvurisrcbin`, with CUDA's stub
  `libcuda`/`libnvidia-ml` standing in for the driver.

**The build stage resolves like the final image.** The `deepstream` stage is FROM
`gstreamer`, which still carries a distro GStreamer 1.28 core: the toolchain's
`software-properties-common` pulls in `packagekit` and with it `libgstreamer1.0-0`, and the
gstreamer stage's `gir1.2-gstreamer-1.0` and `libgtk-4-dev` add the base, GL and extra
libraries. The final image purges them (`03-media/runtime/install-deps.sh`) and ranks
`/opt/gstreamer` first through `configure-runtime.sh`'s `000-gstreamer.conf`; the build
stage had neither. So `ld.so` gave even `/opt/gstreamer/bin/gst-inspect-1.0` the 1.28 core,
which refused every component built against 1.29 (`has incompatible version (plugin: 1.29,
gst: 1.28), not loading`), and `libgstrtspserver-1.0.so.0`, which only the prefix has, did
not resolve at all (run 20261010-193517). `ds_build` therefore writes the same
`000-gstreamer.conf` before its gates. The stage's `/etc` never reaches the image, which
copies only `/opt/nvidia` from it.

Not covered by the gates: inference, NVDEC, a TensorRT engine build. The GPU runs above
covered them, in a throwaway container on 2026-10-01 and on the published image on
2026-10-12; no lane has a GPU.

### Licence: the owner decision

The runtime `.deb` ships NVIDIA's *Software License Agreement for NVIDIA Software
Development Kits* (v. September 14, 2021) with a *DeepStream Supplement*, as
`LicenseAgreement.pdf`. The repository's README says all release assets fall under it. The
passages that decide publishing on GHCR:

- § 1.1 (iii) and § 1.2 (i): as in TensorRT's SLA ([§ Redistribution](#redistribution)):
  distributable portions only, inside an application with material additional functionality.
- § 2.2: "you may not distribute or sublicense the SDK as a stand-alone product."
- Supplement § 1: "The following portions of the SDK are distributable under the Agreement:
  the runtime files ending with “.so” as part of your application".
- Supplement § 3 I: "You are not permitted to disclose the results of any benchmarking or
  other competitive analysis relating to the SDK without the prior written permission from
  NVIDIA". So this page records no DeepStream timings.
- Supplement § 3 II: "The SDK is licensed for use with a computer system incorporating one
  or more NVIDIA GPU hardware products and running NVIDIA software drivers."

What the image would redistribute that is not a `.so`: `LicenseAgreement.pdf`, the static
`libnvdsgst_multistream_legacy.a` and `libnvds_service_maker_utils.a`, and the
`pyservicemaker` wheel. TensorRT 10 falls under TensorRT's own SLA
([§ Redistribution](#redistribution)).

Whether a general-purpose development image counts as an "application" with "material
additional functionality" is a legal question, not a build one.

**Decided 2026-10-01: the owner allows publishing it** in `:latest-nvidia`. The chain no
longer refuses a push with `ENABLE_DEEPSTREAM=true`. What ships is held to the supplement's
words where that costs nothing: the package stage deletes the two static `.a` archives (a
build-time input only), and `LicenseAgreement.pdf` ships beside the runtime. The
`pyservicemaker` wheel stays. No page here records DeepStream timings (Supplement § 3 I).

## The media fan-out strategy, as AGENTS.md carried it

Moved out of `AGENTS.md` on 2026-09-15 (owner decision D10), unedited except for this heading and the relative links. The RULES stayed there; this is the reference behind them.

`Dockerfile.media` uses a parallel multi-stage DAG (BuildKit runs independent stages concurrently):

```
base ─┬─ onnxruntime ───────┐
      ├─ litert ────────────┤
      ├─ opencv ────────────┼─ media-inputs ─ gstreamer ─ libcamera ─ final
      ├─ ffmpeg ────────────┤
      └─ app-wheelhouse ────┘
```

- `--mount=type=cache` (apt/ccache/sccache/uv/pip/cargo) keyed per-arch via `id=...-${TARGETARCH}`, `sharing=locked`.
- `--mount=type=bind,readonly` for per-library build scripts — no COPY layer, so editing one library's scripts invalidates only that RUN, not downstream layers.
- `--mount=type=tmpfs` for `/tmp` scratch (no layer bloat).
- `COPY --link` for layer-parallel copying from independent build stages.
- Shared/common files (`core/common.sh`, `activate-cross-python.sh`, `verify-media-artifacts.sh`, 01-core helpers) are COPY'd in the `base` stage (rarely change → stable cache).
- Runtime scripts are COPY'd only in the `final` stage (must persist in the published image; build scripts are NOT shipped).

## Torch Add-on (Linux)

Builds on the package image (`BASE_IMAGE`, default `:latest-package-<arch>`), and
the runtime lane builds it as the per-arch wrapper `:latest-<arch>`
(`build-runtime-manifest.sh`). The old standalone `:torch` tag was deleted from
the registry on 2026-08-27. A local build:

```bash
nerdctl build -t local/kataglyphis:torch-amd64 -f linux/Dockerfile.torch .
```

## AMD GPU Build (Linux)

> **Tag: `:latest-rocm`** (per-arch wrapper `:latest-rocm-amd64`), never `amd`: a variant must
> not read like an architecture. **Published since 2026-10-09.** The old `:amd` went with `:nvidia`.

> **Requirements:**
> - Host driver compatible with ROCm 10.1 (see the [compatibility matrix](https://rocm.docs.amd.com/en/latest/compatibility/compatibility-matrix.html)).
> - `--device=/dev/kfd --device=/dev/dri` passed to `docker run`.

The ROCm variant chain inserts `Dockerfile.amd` as its `gpu` stage **after** the shared `:cross-sdk-amd64` and before media; the later stages run with `ENABLE_AMD=true`.

**Files involved:**

| File | Purpose |
| --- | --- |
| `linux/Dockerfile.amd` | Installs ROCm 10.1 + MIGraphX 2.18 from AMD TheRock repo (HIP, MIOpen, RCCL, rocBLAS, rocFFT, MIGraphX) |
| `linux/Dockerfile.media` | Media stack: builds the MIGraphX plugin against the CPU ORT prefix when `ENABLE_AMD=true` |
| `linux/Dockerfile.android` | Conditionally builds on top of the AMD media image |
| `linux/Dockerfile.torch` | Conditionally tags the final entrypoint image |
| `linux/scripts/03-media/build/onnxruntime/build/35-build-migraphx-plugin-ep.sh` | Builds AMD's plugin EP against the chain CPU ORT |

**Notes:**
- The ROCm version is pinned by `ROCM_VERSION` in `linux/scripts/01-core/versions.env`.
  `linux/scripts/01-core/setup-rocm-repo.sh` adds the TheRock apt repos in deb822
  `.sources` format (`stable.repo.amd.com`), with core ROCm and MIGraphX as
  separate repo stanzas sharing the same GPG key and Origin ("AMD ROCm").
  Package names use the `amdrocm-*` prefix, and every name the script installs
  carries the ROCm release ([below](#the-rocm-release-is-in-every-package-name)).
  `MIGRAPHX_VERSION` moves together with `ROCM_VERSION`.
- MIGraphX packages come from a separate repo path (`/rocm/migraphx/packages/ubuntu2604/`) on the same `stable.repo.amd.com` host. The toolchain image pins the AMD repo to provide only ROCm/MIGraphX packages via an apt pin on Origin "AMD ROCm".
- AMD's [plugin MIGraphX EP](#amds-plugin-migraphx-ep) replaces the in-tree provider. The rocm variant builds no ORT GPU prefix or `onnxruntime-migraphx` wheel; it ships the chain CPU `onnxruntime` wheel and its [free-threaded twin](consumer-image-contract.md#the-free-threaded-wheels).
- The media stage strips all external apt sources from the SDK base image and configures clean resolute-only sources to prevent cross-distro package conflicts. 01-core modules are bind-mounted into build stages so `media_common_init()` can locate cross-build helpers.

**Build (orchestrated):**

```bash
CROSS_VARIANT=rocm bash linux/scripts/build-cross-chain.sh \
  --target-arches amd64 --log-dir ./logs/build-logs/rocm
```

Same variant rules as NVIDIA (starts at `gpu`, own state, one chain at a time),
plus: **amd64 only** — any other `--target-arches` is refused. The runtime lane
copies `/opt/rocm` into the package (`copy-media-payloads.sh`
`copy_rocm_payload`; `publish_rocm_ld_path` writes `/etc/ld.so.conf.d/000-rocm.conf`), and the wrappers
take the CPU `onnxruntime` wheel, AMD's plugin EP, the chain's own ROCm torch and the app's
`pytorch-rocm10` extra for its other packages
([§ The rocm image ships one ROCm, ours](#the-rocm-image-ships-one-rocm-ours)). The wrapper
builds the app's `develop`
([`linux-cross-builds.md`](linux-cross-builds.md#the-app-the-wrapper-builds)).

### MIGraphX source-prefix loader paths

GPU production and the runtime copier share `publish_rocm_ld_path` and its
ordered directory helper `media_rocm_library_paths` from
`06-packaging/media-payloads.sh`. Existing
`/opt/rocm/migraphx/lib` and `lib64` come first; sorted retained HIP, distro
MIGraphX and legacy paths follow once each. A command-line `/opt/rocm` symlink
is followed and `core-asan-*` is pruned.

Directory discovery and sorting must succeed before `000-rocm.conf` is replaced.
Their raw failures remain fatal under conditional callers; an absent ROCm tree
removes a stale configuration. The internal optional image-root argument supports
offline filesystem staging while configuration entries remain image-relative.

Filesystem and mutation controls prove this directory/publication policy. They
do not inspect ELF ABI, prove the actual loader's selected library, build the
source backend, or establish a shipped final-image or GPU acceptance receipt.
The normal producer and conditional runtime environment now select this source
prefix in code. Actual GPU-stage construction and shipped-soname selection
checks remain required; a generic probe accepting any /opt prefix is insufficient.

### Source backend entry-library loads

Ordinary ROCm GPU4 on 2026-11-14 completed the full source/backend build,
installation and exact-row stager, but a real fresh process could not load its
core: `librocm_sysdeps_sqlite3.so` was present under the SDK's nested sysdeps
directory and absent from the loader configuration. Preserve the failed image
and its evidence; successful compilation did not establish runtime loading.

The shared `media_rocm_library_paths` discovery now includes that exact vendor
soname, retains source-prefix priority and excludes the ASAN tree. After
`publish_rocm_ld_path` and `ldconfig`, the ordinary AMD `build-image.sh` invokes
`stage-backend-install.py verify-loads --prefix /opt/rocm/migraphx` through the
selected host Python. This requires an absolute regular directory, contained
selected library targets and hashes matching the installed provenance before
actually loading all seven entry libraries. Missing dependencies remain fatal.
The existing stager and its packaging ELF companion stay in the narrow script
closure; the gate does not import a private fallback or modify its install receipt.

The real new-gate control fails with status 2 on the unchanged GPU4 image. A
disposable container using the corrected publisher and `ldconfig` passes all
seven entry loads; separate cold bare-soname processes select the source core
and GPU libraries, whose hashes match the original installation record. Inputs,
raw statuses, process maps and independent container absence are retained under
`logs/test-results/webgpu-registration-20261110/rocm-sqlite-loader-20261114/image-replay-1/`.
The original image stays unchanged. This replay is not a normally rebuilt image.

The exact repaired production commit `8c4e13b01fb43f8f55e5ca39aa7c0109d23504e5`
passes all 6,246 actual registry mutations, all 42 default groups and 617 suites
with 32,480 assertions. The complete source receipt at
`logs/test-results/webgpu-registration-20261110/rocm-sqlite-loader-20261114/full-preflight-1/complete-preflight-proof.json`
has SHA256 `8df2bdea4f10936a5577207c701d0df30801fa6a664d74ed74c2240cd3933db3`.
Its raw command, cleanup and independent engine-query statuses are zero; the
owned container is absent and test unit stopped. This does not accept a GPU image.
Separate host selector commit `158daf7f` passes 122 affected mutations, 26 quality
groups and 16 normal-hook controls. Its read-only original-image selector replay
proves resolution only. The later ordinary GPU5 actually completes from exact
production `8c4e13b0` and the original compiler/SDK, including the real seven-entry
loader gate. Its local image is manifest
`sha256:a28498addfacbbbfbc978f6206d2c0eb5a6cc66ed1e34151aca27e2b92575715`,
config `sha256:a131014ad1e1e25dbd9cca13e68431db3e36336b497aa8b6ccedcdb9afc249c7`.
The completed source RUN takes 364.0 s and retains 5,266 cache requests, 5,244 hits,
one miss, eleven unclassified errors and six noncacheable calls; the final S3 drain
reports one write and zero failed writes. The bounded reader retains the complete
outer RUN's zero-byte log and is sealed/stopped. Empty retention does not classify
the errors, and these counters do not prove other language or Media phases cached.

The first real native GPU export rehashes all 43 layers, matches all 41 SDK layer
descriptors/diffIDs and shares the original verified parent blobs. Both actual
producer/extractor statuses are zero and the export unit is stopped. Receipt
`logs/test-results/webgpu-registration-20261110/rocm-sqlite-loader-20261114/gpu-context-current.proof-stopped.json`
has SHA256 `720ba079c115c9a1e3fbbc15ac4531accf1011340a89f4bddd067f00efa4bc87`.
This proves native byte ancestry; it grants no hardware, complete binary-licence
or finished-consumer/FINAL acceptance. The successful original compiler, SDK and
GPU units remain loaded terminals for downstream identity checks.

Owner-authorized local image cleanup first freed 121,229,893,632 bytes without
losing any unselected image or cachemount. After GPU5 loaded, a separate canonical
regular-layer cleanup ran only with the engine and every BuildKit record type idle,
freed 58,852,618,240 bytes and preserved all 12 cachemounts and 47 image identities.
The normal ROCm Media unit then started with the checked GPU digest/native context,
`ORT_WEB_REQUIRED=1` and `ORT_WASM_WEBGPU_FLAVORS=true`, after fresh admission of
235,083,415,552 bytes against the unchanged 193,273,528,320-byte floor.
Its six-hour bound may outlive the session. Native/GIL/FT, both actual Wasm modes,
all affected final runtimes and finished-consumer checks remain required.

The pre-Media inventory found no reusable exact ROCm Media local cache export;
the normal fresh export and retained compiler/source cachemounts remain selected,
without a local layer-hit claim. Preserve actual per-phase cache statistics and
[the complete NVIDIA OpenCV, non-x86 Torch and consumer Rust follow-ups](build-cache-tiers.md#nvcc--hipcc)
at their corresponding real lanes. An isolated kernel or forwarding a flag cannot
replace those measurements.

The original backend's preserved actual `CMakeCache.txt` selects vendor SQLite
3.51.3 from `/opt/rocm/core/lib/rocm_sysdeps` and nlohmann/json 3.12.0 from
`/opt/rocm/share/cmake/nlohmann_json`. Their selected-source and notice obligations
still need the complete linked-binary review; the existing original-notice receipt
continues to record `complete_binary_licence_review=false`. Configuration selection
alone does not prove which dependency bytes reached the finished binary.

The baked gate checks absolute entry loads. Its tiny native DSO and child-command
fixtures prove hash/path refusals, actual dispatch, order and fatal errors, without
proving vendor compilation or GPU inference. Neither entry loading nor the
diagnostic maps prove every ABI use, complete dependency bytes, full binary
licence closure, finished-consumer parity or digest-specific FINAL acceptance.
Those remain required after exact new-source verification and an ordinary rebuild.

### MIGraphX source-backend preparation

The normal `Dockerfile.amd` GPU stage retains AMD's apt SDK, then invokes
`build/migraphx/build-image.sh NEW_WORK SOURCE_CACHE ROCM_ROOT`. This entry
selects the host Python, installs exactly `PY_PYBIND11_VERSION` without extra
dependencies, runs the complete source stack, publishes the shared ROCm loader
configuration and runs `ldconfig`. Required failures stop the remaining phases.

The following GPU environment keeps source MIGraphX first, then the inherited
GNU/source-LLVM PATH, and appends ROCm tools. It does not insert the distro LLVM
directory before the pinned source compiler. The executable-resolution fixture
uses the actual Dockerfile expression, paths containing spaces and conflicting
distro/vendor tool names; it does not prove driver ABI or a built GPU image.

The SDK and AMD use `stage-script-closure.py` and the declarative plans under
`linux/scripts/script-closures`. Their common plan owns 21 shared inputs once.
The SDK core plan selects 24 files, including the compiler-cache companion
required by common.sh. AMD selects 76 files: current core/bootstrap/download
helpers, the media entry and architecture flags, both source patches, build and
CMake consumer projects, original-notice policies and the packaging ELF reader.

Before a solve, the host driver reads the Dockerfile's literal
`org.kataglyphis.build-script-closure` label and creates a fresh named `hub-scripts`
context beneath the full receipt SHA256 and a fixed `files` leaf. The validated
`HUB_SCRIPTS_KEY` build argument selects that exact path for the SDK COPY and
AMD read-only mount. Missing keys cannot select the flat context root. No broad
source-tree mount enters either Dockerfile. Host staging rejects
path escapes, symlinks, missing inputs,
repeated destinations, reserved receipt paths and recursive/empty plans.
Selected file bytes and the semantic receipt remain exact; modes and timestamps
are normalized. Unselected file changes and plan comments leave the staged
output byte-identical in the unit controls. Actual BuildKit cache reuse remains
a required separate measurement.

The SDK copies its prepared named context. The AMD compile RUN binds only its
selected bundle read-only at /opt/scripts. Compiler caches retain their existing
per-architecture IDs; verified source archives and uv use separate persistent
mounts. The asset mirror and S3 credentials remain secrets.
The closing drain prints measured statistics to stderr. A failed build also drains
without replacing its raw status; its workspace remains until the failed layer is
discarded. Successful workspace cleanup preserves the installed original notices
and provenance and does not prune caches.

GPU and conditional final-runtime environments put `/opt/rocm/migraphx` before
the retained distro tree in PATH, PKG_CONFIG_PATH, CMAKE_PREFIX_PATH and
LD_LIBRARY_PATH. PYTHONPATH selects the installed flat `lib` extension directory;
it is not assumed to be a site-packages tree. CPU runtime environments retain
their earlier search paths. These integration and shell controls are source
evidence only. A normal rebuilt backend, selected-byte loader proof, complete
binary licence review and all finished-consumer/final-image receipts remain open.

The corrected backend is being prepared separately from the existing apt SDK.
`linux/scripts/03-media/build/migraphx/prepare-source-build.sh` takes
`NEW_WORK MIGRAPHX_ARCHIVE ROCM_CMAKE_ARCHIVE MSGPACK_ARCHIVE ROCM_ROOT`. It checks the copied
archives against the recorded SHA256 pins, retains the upstream notices and
applies the canonical MaxPool patch. Every fetched dependency in `source-archives.txt`, rocMLIR
included, must match MIGraphX's own requirements file; `test-migraphx-requirement-pins.sh` fails a new
row that skips the check. Its MIT build tools and the already pinned Boost-licensed msgpack headers are
installed into the new workspace; the original archives and system SDK are unchanged.

The original msgpack release exports its CMake package only when its C library
is enabled. Preparation builds that small static archive and installs the
upstream package; MIGraphX consumes its C++ header interface. The original
COPYING and Boost licence text remain beside the prepared headers.

This preparation requires the pinned source-built LLVM through absolute paths.
A short compiler name let CMake select a distro compiler in the first refused
probe. All GPU, rocMLIR, composable-kernel, rocBLAS, hipBLASLt, MIOpen, HIPRTC,
Python, ONNX and TensorFlow switches remain enabled. The configured cache and
HIP compiler probe must confirm those selections. Compiler-cache launchers use
the canonical resolver and retain statistics in the command log.

For repeatable isolated probes, use
`linux/scripts/launch-migraphx-configure-proof.py` with new output and explicit
unit names, the three verified archives, the existing compiler-cache directory and
the exact local ROCm tool image. It freezes the staged source, uses an offline
container with the ordinary entrypoint and records a five-minute user-unit
bound, ownership token and canonical cleanup hook. The final loaded unit state,
cleanup and independent engine inventory still need to be checked.

The latest real probe reaches the installed msgpack C++ package and then refuses
missing Protobuf development files. Full backend configuration has not passed.
The preserved `source-check.sh` driver runs independent archive/compiler/plan and
launcher regressions, their mutations and ordinary source quality gates; these
checks do not provide the missing dependency or accept a backend.

For recurring source checks, use `linux/scripts/launch-migraphx-source-check.py`
with `--template` pointing to a previously reviewed local invocation,
`--output` to a fresh directory, `--unit` to a fresh explicit service name and
one or more `--manifest` files. Selection resolves IDs against the new frozen
registry, so old manifests cannot silently replay obsolete mutation anchors.
The launcher retains the reviewed offline resources, normal image entrypoint,
ownership cleanup and all four locked quality inputs. It refuses existing units
and changed tool locks. Sealing the actual terminal unit and independently proving
container absence remain separate required steps.

Offline source checks need the complete locked project environment and the
separate uvx tool cache. Reuse matching lock inputs; a project venv alone cannot
satisfy an uncached uvx request. Offline wheels retain the exact hashes recorded
in the [quality lock](../quality/uv.lock), with their own persistent UV_CACHE_DIR.
The ordinary tool pins and all report scopes still apply.

Before a full producer pays for parser dependencies,
`check-source-sdk.sh NEW_WORK ROCM_ROOT` checks the selected native SDK package
closure with the same source-built compiler and GCC context. It requires HIP,
HSA, MIOpen, rocBLAS, hipBLAS/hipBLASLt, HIPRTC, SQLite, pybind11, CK host and
rocMLIR. CK host and rocMLIR must meet 1.0.0; an ordinary LLVM MLIR package
cannot satisfy rocMLIR. The new output directory preserves compiler identity,
CMake arguments, pybind11 lookup diagnostics and raw configuration status.

The script carries the shared entry/compiler companions and both CMake files
under `sdk-closure`. Imports stay in the entry shell; work allocation retains
caller-visible paths, refuses reuse and preserves directory failures. The existing bounded
launcher accepts `--mode sdk` without source archives for this probe, while its default remains source
configuration; unknown modes fail. Real CMake tests use isolated package-config
doubles for independent required names, absent/incompatible metadata and raw
dispatch failures. Each package lookup has function scope so vendor config
variables cannot erase an earlier missing result. A valid CMake control proved
the original false success before this guard. The real ROCm SDK probe resolves
nine packages and refuses missing CK host and rocMLIR; pybind11 comes from the
image Python 3.15 environment. This proves resolution policy, not SDK binary ABI, compiled
bindings or GPU inference. Normal producer wiring and actual library compilation
remain required.

Backend notice staging reads pybind11 from the same selected Python that runs
the stager. Its version must match the caller pin; exactly one regular original
distribution notice must match the checked notice policy. The build cache's
`pybind11_DIR` must resolve to that distribution's CMake package. Version,
missing/ambiguous notice, path escape, symlink and foreign package failures
precede provenance. The original text is staged at
`share/licenses/migraphx-source-build/pybind11/LICENSE` with its version recorded.
The retained fixture is the exact original 3.1.0 notice from the verified
compiler image, not generated text; a pin bump requires revalidating that source.
This is one dependency notice contract, not complete binary licence review.

A genuine isolated rocmlirTriton build now compiles and installs its real fat
archive and 2,272 installed files, preserves 44 original notice files, and
successfully links/runs the external host C API consumer against that archive.
The consumer checks API6, registered MIGraphX dialect and the high-level
`migraphx-to-tosa` pipeline while retaining its input bytes. Its first measured
cache result is 98 hits and 3,072 misses. Seven cache errors and two compiler
failures map to explicit negative CMake feature probes; read/write errors and
timeouts are zero. The same-source warm replay has 3,169 hits, one successful
CMake coverage-probe miss, the same seven classified cache errors and two
negative compiler probes. All 2,272 installed files, modes, ownership and
symlink targets are identical; original notices and the external API pass again.
Both bounded units are stopped with successful independent container-absence
checks. The complete MIGraphX
backend, normal GPU/Runtime wiring, binary licence closure and finished consumer
and image acceptance remain required.

For the source parsers, `build-source-deps.sh NEW_WORK ABSEIL_ARCHIVE PROTOBUF_ARCHIVE`
builds the existing requirements-pinned Abseil first and Protobuf second, into
`NEW_WORK/host-deps`. Run it only as part of a producer admitted by the normal
resource guard. It verifies copied original archives, uses static PIC libraries
and the same absolute source LLVM/GCC setup, and refuses an absent or replaced
compiler-cache pin. Protobuf uses local dependencies only; FetchContent stays
disconnected. Its own protoc is built with its runtime. Pass that private prefix
as `MIGRAPHX_DEPS_PREFIX` when preparing the backend. The source entry owns the
compiler, install and dependency prefix defaults and preserves explicit values;
source checks also enforce the strict environment-knob registry.

Source entries carry `cli-common.sh`, `entry-common.sh` and `source-common.sh`;
CLI validation rejects an empty work root, publishes the first work argument and restores caller positional
context before framework imports; native workspace/compiler setup shares the
same caller-visible slots and raw failures. the dependency entry also carries
`source-deps.sh`. The original Abseil and Protobuf LICENSE files and bundled
utf8_range MIT text stay in `host-deps/share/licenses`. Later backend packaging
must carry these original texts with the linked code. The independent command
doubles exercise arguments, real archive extraction, original notice bytes and
raw configure/build/install failures. They do not prove vendor compilation or
installed package compatibility. Real Protobuf/Abseil compilation and the
remaining Python/rocMLIR/CK development closure are still required.

A configured workspace is not a built backend. Production build/install,
dependency licence staging, runtime precedence, normal media wiring and actual
finished-consumer/image acceptance remain required. No disabled compiler pass
or diagnostic preload satisfies those requirements.

The CK host dependency now has a separate entry point,
`linux/scripts/03-media/build/migraphx/build-source-ck.sh
NEW_WORK CK_ARCHIVE ROCM_CMAKE_ARCHIVE`. It selects the `codegen` subdirectory at
the exact commit recorded in MIGraphX's requirements, with a SHA256-pinned archive,
C++20, static/PIC output and upstream's static-library `CArrays` embedding mode.
The attempted `LD` mode fails CMake export generation because its internal
header archive is not in the upstream export set; retain that failed attempt.
Each generated header translation unit uses the same compiler-cache launcher.
The shared
ROCm-CMake bootstrap validates its version and retains its original license.
The dependency builder retains the CK root LICENSE with the installed host output.
Its protocol regressions do not establish an installed SDK or GPU inference.

`launch-migraphx-configure-proof.py --mode ck` accepts the CK archive as
`--archive` and the pinned `--rocm-cmake-archive`; no msgpack input is used.
It retains the bounded owned-container transport and raw component failure.
This small host component is not a full ROCm kernel, rocMLIR or media rebuild.
The requirements select `ROCm/rocmlirTriton`, whose release source vendors LLVM/MLIR
and Triton; generic installed MLIR is insufficient. Its genuine source build and
the full backend remain required, with all selected MIGraphX features enabled.


The separate rocmlirTriton preparation entry is
`linux/scripts/03-media/build/migraphx/prepare-source-rocmlir.sh
NEW_WORK ROCMLIR_ARCHIVE ROCM_CMAKE_ARCHIVE ROCM_ROOT`. Its version, exact upstream
commit and complete archive checksum are pinned in `versions.env`. The genuine
archive contains LLVM, MLIR, LLD and Triton; the source contract checks their
required project files before configuring. It bootstraps the same pinned ROCm-CMake
macros, selects the source-built native LLVM/GCC, records NUL-delimited CMake
arguments and verifies the configured compiler-cache launchers and required flags.

This entry only configures: it does not build or install the vendor libraries.
It retains the requirements' fat `rockCompiler` library, static/PIC settings and both
`X86;AMDGPU` LLVM targets. `TRITON_OFFLINE_BUILD=ON` and the launcher's disabled
network prevent configure-time dependency downloads; FetchContent options are
recorded even when this upstream configure reports them unused. Triton's upstream
backend selection remains unchanged. An ordinary installed MLIR cannot substitute
for the vendored compiler tree.

`rocmlir-source-notices.sha256` preserves 42 named original licence files plus the
complete original `xxhash.cpp` and `ConvertUTF.h` notice carriers. The copier verifies
staged bytes, refuses a reused destination and never hashes the preserved original
through a helper that can delete a bad input. All three primary texts are required.
This source collection includes unused upstream components; it neither proves
linkage nor completes the per-file licence review of a future binary. The curated
entry records the primary Apache/LLVM-exception, MIT and legacy NCSA texts; further
selected-target obligations still require review before packaging.

Use `launch-migraphx-configure-proof.py --mode rocmlir --archive FILE
--rocm-cmake-archive FILE` with the other normal launcher arguments. Both inputs
are read-only; no msgpack archive is used. The bounded normal-entrypoint unit
retains raw status, cache statistics, ownership restoration and owned-container
cleanup. A successful configure and source-notice receipt is not SDK installation,
GPU inference or final runtime/image acceptance. The source regressions cover
missing trees, invalid paths/hashes, original-byte preservation, conditional-call
failures, exact arguments and missing or changed configured facts.

The reusable `source-proof.sh` worker owns the offline quality environment and
bind-mount cleanup for these source checks. Both proof workers carry the shared
`proof-cleanup.sh`; it preserves child status and treats import or ownership failures
as failures. Its fixed container paths are the
existing proof layout: `/workspace`, `/hub`, `/proof`, `/cache`,
`/quality-wheels` and `/quality-cache`; callers retain the bounded unit transport.


The full library entry is `linux/scripts/03-media/build/migraphx/build-source-rocmlir.sh`,
with the same four arguments as preparation. Run it only after normal resource
admission; it is a large vendor build. It sources preparation into the same shell
so the selected compiler, host Python and compiler-cache binding remain available.
The memory-heavy job helper caps the caller's requested parallelism.

Before building, `inspect-rocmlir-build.py` reads the selected `librockCompiler`
target with Ninja's `compdb-targets`, `inputs` and `commands` tools. It never executes
the recorded build commands. Every planned C/C++ object action must retain the
selected cache launcher, source compiler and GCC toolchain. Assembly is reported
separately and still checked for the selected compiler. Unknown compiler outputs
cannot disappear from the census. The fat-library MRI plan must contain unique,
nonempty static archives. Raw subtool failures remain fatal; a fresh output
directory and unchanged CMake/Ninja inputs bind the observation.

The actual preserved configuration currently plans 3,062 C++, nine C and four
assembly actions, and merges 274 archives. These are planned actions, including
build tools and generated-code prerequisites; they do not prove compilation,
linkage, cache hits or which objects a final consumer will load.

The builder selects the actual upstream Linux target `librockCompiler`, then
installs from the generated `build/mlir/tools/rocmlir-lib` package directory.
That directory's real CMake install script includes the library, public/external
headers and package exports; it has no child install scripts. This avoids assuming
a complete unbuilt LLVM toolchain can be installed after selecting only the
required package. Nonempty archive/configuration/header checks and the selected
source `llvm-ar t` must pass before the original notice policy is copied into
`host-deps/share/licenses/rocmlir`. Before reporting success, the builder runs
the separate external consumer below. The actual vendor build, downstream SDK/API
execution, selected-target binary licence review, normal producer wiring and
finished-consumer/image acceptance remain required. The lifecycle regression
suite uses explicit command doubles and cannot replace those proofs.

The external check is `linux/scripts/03-media/build/migraphx/verify-source-rocmlir.sh
NEW_WORK ROCMLIR_PREFIX ORIGINAL_SOURCE`. Its CMake project requires the exact
rocMLIR package and dialect API versions, the supplied imported archive and both
installed include roots. All three selected headers must match the original source.
It compiles a C++17 program that registers the dialects and passes, loads the
MIGraphX dialect and inspects the printed high-level pipeline for `migraphx-to-tosa`.
Failed state checks and stdout writes remain fatal. The installed payload and
selected original headers must remain byte-identical across execution; original
notice hashes are checked non-destructively before and after it.

Use `launch-migraphx-configure-proof.py --mode rocmlir-consumer --deps-prefix PREFIX
--original-source TREE` for its bounded worker. Both inputs are mounted read-only.
The regression fixture retains hash-bound original declarations and their original
licence texts, creates a real CMake export, then compiles and executes an explicit
small C-API implementation double. Its refusal controls exercise the production
probe and transport, not a built rocmlirTriton library or numerical GPU inference.
CK and rocMLIR consumers share native compiler/cache configuration and archive
selection without dropping their distinct API and input-identity checks.

The pinned upstream Linux Python module enumerates versions only through 3.14.
The prepared source build applies `002-select-pinned-python.patch` after the padding
correction. It requires `PYTHON_VERSION` and `PY_PYBIND11_VERSION` exactly, uses
`Python_EXECUTABLE` and its sysconfig-paired config tool, and checks that tool's
prefix, extension suffix and every include root. Raw failed probes stay fatal
even if they returned plausible output. A cache value or PATH entry cannot replace
the selected config. Missing selected headers fail before backend compilation.
Windows discovery retains its existing branch.

The installed backend stager requires exactly one Python extension whose filename
matches its selected runtime interpreter's extension suffix. Both actual patches
are preserved with the installed provenance. The [upstream pybind11 licence](https://raw.githubusercontent.com/pybind/pybind11/v3.1.0/LICENSE)
is BSD-3-Clause; the source inventory now names that header dependency explicitly.
Complete linked-binary licence review, including staged original texts for every
selected header-only and system dependency, remains required before distribution.

Use `verify-source-python.sh NEW_WORK PATCHED_MIGRAPHX_SOURCE` to test only the
upstream Python module functions through a real tiny binding. The bounded
`launch-migraphx-configure-proof.py --mode python-consumer --original-source TREE`
transport mounts that source read-only. It records the selected source/compiler,
CMake arguments, exact interpreter/extension ABI, cold-loaded module origin and
bytes, constant result and GIL state. This small module is not the MIGraphX backend
and does not prove free-threaded support, GPU inference or image acceptance.
The controlled CMake tests separately demonstrate the original 3.14 enumeration
failing the selected-ABI assertion and the correction refusing foreign inputs.

When the plugin builds against a dedicated source prefix, `MIGRAPHX_HOME` selects
that prefix while `ROCM_HOME` selects HIP. The normal `core/lib/cmake/hip` package
takes precedence over other trees; a missing HIP package fails before configuration.

For a bounded actual parser component build, use the same
`launch-migraphx-configure-proof.py` launcher with `--mode parsers`,
`--archive ABSEIL_ARCHIVE` and `--protobuf-archive PROTOBUF_ARCHIVE`.
Both archives are required regular files and reach fixed read-only mount paths.
The worker invokes the existing pinned parser builder, whose own verified
extraction and compiler/cache checks still apply; no generated package metadata
or disabled feature replaces that builder.

Before freezing the staged source, this mode probes the output filesystem with
the production `disk-guard.sh` helper and checks exact available bytes independently.
Both must meet 180GiB; unknown values and failed probes refuse. The receipt
records the admission values. The launcher never reclaims space or downgrades
that refusal. Parser units retain the ordinary offline entrypoint, two CPUs,
6GiB memory, the worker's two-job cap, a one-hour start bound and the existing
180-second stop bound. Preparation modes retain their five-minute bound.
Canonical cleanup and independent engine absence still precede a passed result.
A passed component build alone does not wire or accept an ordinary GPU image.

The same launcher accepts `--mode rocmlir-build --archive ROCMLIR_ARCHIVE
--rocm-cmake-archive ROCM_CMAKE_ARCHIVE` to invoke `build-source-rocmlir.sh`,
including real compilation, installation, original notices and its required external
C-API consumer check. Both archives are read-only; the same two independent
180GiB admission checks run before freezing. This profile retains four CPUs,
12GiB memory, four worker jobs, a two-hour start bound and the same stop/cleanup
policy. `--mode rocmlir` remains preparation only with its five-minute bound.
Transport fixtures cover exact archives, resource profiles, executed worker job
values, early disk refusal and raw failure. A successful launcher or protocol
double is not evidence of a successful vendor build or ordinary image acceptance.

A genuine isolated Linux build of the pinned Abseil and Protobuf now completes
configuration, compilation and installation with the selected Clang/GCC,
static PIC output and C++17. Its supplied development prefix contains 975 files,
including 94 static archives, protoc, exported packages and the three original
Abseil/Protobuf/utf8_range notice texts. External target/API or protoc execution
has not been proved by that receipt.

The first measured run reports 652 compiler requests: 155 hits, 496 misses and
one cache error. The repeat reports 651 hits, zero misses and the same one
expected error; all 975 installed files remain byte-identical. The error is
the explicit Abseil C++20 feature test rejecting the selected C++17 mode, bound
to its CMake configure event and sccache log. Read/write/timeout and non-cacheable
counts are zero. This is not a claim that every cache-error counter is zero,
nor evidence for rocMLIR, the full backend or an ordinary finished image.
The original archives and both successful component outputs remain preserved.

For the complete dependency sequence, preserve and use
`linux/scripts/03-media/build/migraphx/build-source-stack.sh
NEW_WORK SOURCE_CACHE ROCM_ROOT` inside a normally admitted producer. The normal
large-build resource guard and disk floor still apply. This command does not itself
wire the source prefix into `Dockerfile.amd` or establish a finished image.

### Early HIP device compiler check

`check-hip-compiler.sh NEW_WORK ROCM_ROOT` is a required source-stack step after
archive-plan validation and before downloads or parser/CK/rocMLIR builds. The
pinned own source Clang/GCC pair must report AMDGPU in `llvm-config --targets-built`
and compile the tracked `hip-compiler-probe.hip` kernel as a gfx1030 device-only
object, using the selected ROCm headers and device libraries. The ordinary full
backend retains its complete GPU architecture selection. A version string or
CMake `HAS_HIP` fact alone cannot satisfy this gate.

The probe uses `--no-gpu-bundle-output` so the device result is a raw AMDGPU ELF
for inspection. Without that option, pinned Clang can successfully emit an
offload bundle instead; successful compilation alone cannot satisfy an ELF
verdict. Non-ELF results now produce an explicit diagnostic. This changes the
probe's output format, not its required ROCm headers, device libraries or pin.
Header-free compiler controls establish format only and do not prove ordinary
HIP compatibility, backend compilation or inference. See the
[Clang option reference](https://clang.llvm.org/docs/ClangCommandLineReference.html).

rocMLIR and the full backend pass an unset `JOBS` request to the existing
heavy-C++ policy instead of forcing two workers. That policy caps concurrency
by available cores and remaining host/cgroup RAM with its unchanged 4096-MiB
per-job budget. An explicit `JOBS` request still goes through the same cap;
`PARALLEL_JOBS` does not bypass it. Measure actual commands and memory on the
next ordinary rebuild before reporting a speedup.

SDK and HIP entries share `native-check-common.sh` for their two-argument
contract, fresh work and source compiler bindings; copied entries carry that
companion alongside `cli-common.sh`, `entry-common.sh` and `source-common.sh`.

The shared `smoke_with_compiled_object` lifecycle removes temporary compiler
outputs on success and failure. The dedicated work directory retains compiler
identity, exact NUL-delimited arguments, raw status, stdout/stderr, the verified
AMDGPU ELF object and its SHA256. Allocation, compilation, inspection or cleanup
failure cannot pass. The test fixture uses synthetic ELF and compiler doubles;
it proves transport and refusal policy, not actual HIP compilation. A successful
real object still does not prove all GPU targets, host/device linkage, runtime
compatibility, inference or image acceptance.

The first ordinary source build on 2026-11-14 completed genuine rocMLIR and its
external C API, then failed at its first HIP object because native source LLVM
contained only X86/AArch64/RISCV. Keep that failed build and its cache receipts.
The repair adds AMDGPU to native LLVM while foreign target-native installs stay
narrow. Installed-prefix reuse and fresh compiler/SDK qualification also require
the selected backends; rebuild and qualify the ordinary chain before any GPU claim.

Its sibling `source-archives.txt` is the seven-input contract: MIGraphX, ROCm-CMake,
msgpack, Abseil, Protobuf, CK and rocmlirTriton. Version and checksum pins must all
resolve before the first fetch. Protobuf and msgpack use their original release
payloads; a GitHub source snapshot with the same version has different bytes.
The table retains the existing checksums rather than accepting that substitute.
Selected names, expanded URLs and hash-keyed cache paths are recorded in
`NEW_WORK/source-archive-plan.txt`.

The source cache names each archive `SHA256.tar.gz`. A regular existing file must
pass the canonical SHA256 verifier before it is reused; symlinked files refuse.
A bad file is discarded by that verifier and fetched through the existing
verified mirror/upstream downloader. Download failures keep their status, and
returned bytes must pass another hash check before a child starts.
A genuine retained-input replay proved all seven cache hits without a fetch;
that is source-cache evidence, not a cold URL download or compiler-cache result.

The sequence builds the static parser dependencies, builds CK and runs its
external target/original-header check, then builds rocMLIR with its required
post-install C-API check. It supplies exactly those three new development
prefixes to the SDK resolution check before invoking the complete backend entry.
Existing output prefixes refuse before downloads or builds. Each required child
runs unconditionally and its failure stops later work. The work tree, source
plan and component evidence remain available for diagnosis.

Copies carry `source-stack.sh`, `source-archives.txt`, the selected children and
their documented shared closures. Independent regression controls use real
hashing and explicit download/build doubles; they do not prove actual parser,
rocMLIR or backend compilation, full linked-notice obligations, shipped loader,
PATH/pkg-config/Python precedence, GPU parity or final runtime/image acceptance.

The full backend entry is `linux/scripts/03-media/build/migraphx/build-source-backend.sh
NEW_WORK MIGRAPHX_ARCHIVE ROCM_CMAKE_ARCHIVE MSGPACK_ARCHIVE ROCM_ROOT`.
Run it inside a normally admitted producer after preparing all required development
dependencies. It retains preparation in the build shell, so all ten features,
the selected compiler/cache and host Python reach the actual full build.
`MIGRAPHX_DEPS_PREFIX` may contain semicolon-separated absolute prefixes, including
spaces; each selected notice component needs exactly one owner.
The default install prefix is `/opt/rocm/migraphx`; select a fresh absolute
`MIGRAPHX_SOURCE_PREFIX`. Existing paths, symlinks and aliases resolving to an
existing prefix refuse before preparation. The ordinary resource admission and
disk floor still apply to this large build.

The entry uses memory-capped jobs, builds and installs the configured project,
then rechecks its original source-input hashes. Its preserved
`stage-backend-install.py` helper coalesces exact repeated CMake manifest rows, then requires a complete, unique normalized install inventory,
nonempty selected headers/configuration, all selected core/frontend/target libraries,
a Python extension, native ELF identities and the exact installed version.
ELF identity checking uses the canonical packaging reader; it does not inspect
complete loader structures, prove ABI compatibility or run the libraries.
Installed paths and symlink targets must stay under the selected prefix. Different
manifest spellings that normalize to one path still refuse. Each selected library
must appear exactly once in `lib` or ROCm's private `lib/migraphx/lib`; a missing or
ambiguous library refuses before notice staging. The ordinary GPU recipe invokes
the complete source stack. The observed GPU3 run built all backend targets and
installed them, then failed the earlier repeated-row check; no successful GPU image
or final consumer acceptance follows from that attempt.

`backend-source-notices.sha256` binds eight original dependency notice files.
The rocMLIR component must also retain its complete existing original-notice policy.
The backend's own original licence must match the unique primary file inside the
hash-checked source archive. The selected texts and actual applied patch are copied
under `share/licenses/migraphx-source-build`; only after byte checks pass is
`build-provenance.json` written with source/archive/patch and installed-file identities.
The receipt explicitly keeps complete binary licence review false.
It does not cover every linked header-only or system dependency and does not
establish complete redistribution obligations, numerical GPU execution or final
consumer/image acceptance. Failed staging can leave partial output without a receipt.

Copies of the stager need both notice policy files beside it and
`06-packaging/ort_census_probe.py` in the shared relative script layout.
The regression suite compiles one tiny native test library and uses explicit build
lifecycle doubles. It cannot replace successful genuine MIGraphX staging,
the selected-target licence review, source-prefix precedence checks or real
finished-consumer/provider-profile acceptance.

The installed CK host target is checked separately by
`linux/scripts/03-media/build/migraphx/verify-source-ck.sh
NEW_WORK CK_PREFIX ORIGINAL_HEADER`. The original header is
`include/ck/utility/type.hpp` from the pinned CK archive. Its separate CMake project
requires the exact recorded package version from the supplied prefix, links
`composable_kernel::ck_host` and calls the real `GetHeaders` API. It checks the
selected library path and compares every byte of that one embedded header with
the original; this host check does not execute a GPU kernel or compare every header.

Use `launch-migraphx-configure-proof.py --mode ck-consumer --deps-prefix PREFIX
--original-header FILE` for the bounded proof. Both inputs are mounted read-only.
The same optional `--deps-prefix` works in `--mode sdk` and precedes the image SDK
search paths; the default SDK path list remains when no prefix is supplied.
Fixture CMake/C++ tests reject wrong versions, missing targets, a fallback package,
foreign selected libraries, truncated header output and swallowed child failures.
Actual CK imported-target link and original-header evidence are separate from those
fixtures and still do not establish normal image, backend or GPU acceptance.

The native CMake entries share directory initialization and plan recording in
`source-common.sh`. The plan prepends source, build and Ninja arguments to the caller-owned options,
including spaces and empty values, and preserves the array binding. It then appends
the selected compiler and cache flags, records NUL-separated arguments and retains
raw native/cache failures without writing a partial plan. Source imports and each
caller's configure/error-reporting order stay at their original points.

### AMD's plugin MIGraphX EP

Since 2026-11-07 the rocm media stage builds AMD's out-of-tree ONNX Runtime plugin EP
([onnxruntime/onnxruntime-ep-amdgpu](https://github.com/onnxruntime/onnxruntime-ep-amdgpu), `ORT_AMDGPU_EP_COMMIT`)
and the wrapper ships it at `/usr/local/lib/onnxruntime-ep-amdgpu/lib/libmigraphx-ep.so`, named by
`ORT_AMDGPU_EP_ROOT`. The built-in MIGraphX provider in `microsoft/onnxruntime` is unmaintained (AMD on
onnxruntime#32571); the plugin takes its op list from `migraphx::get_onnx_operators()`, compiles with
`standardize_outputs` and refuses a strided output loudly where MIGraphX ignores the option (BACKLOG CON231).
The spike that decided it: built inside `:latest-rocm` against the image's ORT 1.31 and MIGraphX 2.18.0 in 59 s,
the plugin ran the DEIM detector on an RX 9070 XT in 4 ms per frame with detector parity to the CPU provider.

`35-build-migraphx-plugin-ep.sh` builds it the way the Windows lane does: the source archive and every
`FetchContent_Declare` URL of its `src/CMakeLists.txt` are fetched through `download_verified_file` at the
`ORT_AMDGPU_EP_*` pins and seeded as `FETCHCONTENT_SOURCE_DIR_<NAME>` under `FETCHCONTENT_FULLY_DISCONNECTED`;
a declaration without a seed at the same URL, or a seed at another URL, fails the build (the Linux twin of
`Assert-FetchContentSeeded`). ORT's install ships no CMake package, so the script writes an imported
`onnxruntime::onnxruntime` over the chain's `libonnxruntime.so.1`; MIGraphX comes from the image's
`lib/cmake/migraphx`. It runs inside the media stage's `onnxruntime-gpu` `RUN`, which skips the ORT GPU build on
rocm and builds the plugin over the CPU prefix. Its source and pins come from that `RUN`'s existing mounts.
The module links through the compiler-cache launcher and is checked for its two exports
(`CreateEpFactories`, `ReleaseEpFactory`) and a resolvable closure, in the media stage
(`verify-media-artifacts.sh onnxruntime-ep-amdgpu`) and in the runtime smoke (`gpu_plugin_ep_verdict`). The
texts of everything linked into it ship under `licenses/`. Native GPU packages must protect
`libmigraphx-ep.so` from closure rewriting and preserve the complete original plugin license tree.
The AppImage patchelf wrapper's `--keep-ort` opt-in skips this module too. `test-linux-closure-install.sh` proves
both paths with a recording patcher, not a finished AppImage or GPU inference.
A consumer registers it as
[the contract says](consumer-image-contract.md#amds-plugin-migraphx-ep). It is the only MIGraphX EP: the
in-tree `--use_migraphx` EP and its `onnxruntime-migraphx` wheel are gone, the app venv takes the CPU
`onnxruntime` wheel, and the runtime smoke fails an image that still ships `libonnxruntime_providers_migraphx.so`.

<a id="the-plugin-carries-no-runpath"></a>The module links no RUNPATH: `000-rocm.conf` and `000-onnxruntime.conf`
resolve its libraries, and the media-stage closure check adds the core's lib dir to match. A relocatable
bundle refuses an image path in this byte-graded module ([dead entries](linux-build-basics.md#dead-run-path-entries)).

The app-venv build uses `verify_ort_plugin_library` for the selected MIGraphX and TensorRT modules: the
advertised root must be absolute, `ctypes.CDLL` must load the module and its dependencies, and both factory
exports must resolve. AMD also requires the CPU ORT provider; the HIP/CUDA Torch checks remain required. This does not register a factory or run
inference: MIGraphX registration itself enumerates GPUs and fails with HIP error 100 without a device.

#### Node compute info ownership

The pinned `58afd43b` source allocates both `NodeComputeInfo` and `EpContextNodeComputeInfo`, then
releases them through `OrtNodeComputeInfo`, whose C ABI has no virtual destructor. A real Clang
ASan consumer caught its 40-byte allocation being deleted as the 32-byte C base. The build now
applies `build/patches/001-node-compute-info-lifetime.patch` through the canonical `apply-patch.sh`
before seeding. Both derived nodes share a private polymorphic owner. Its C base may have a
nonzero offset, so each of the six callbacks adjusts the pointer before the upstream macros
reinterpret it. The shared macros and external C API stay unchanged.

`test-ort-migraphx-nodes.sh` compiles the actual patched class and cleanup definitions from
pinned upstream slices against a minimal C ABI fixture. ASan must reject the unpatched control
and accept both patched node types, their callbacks and mixed/null cleanup. This is a source
regression, not an SDK, GPU or rebuilt-image proof. Standalone real-SDK/GPU checks and the next
media/acceptance chain must prove the delivered module; accepted older receipts retain their
original coverage. Keep sanitizer checks enabled.

#### Kernel registry ownership

After the node cleanup fix, a real CPU/two-GPU ASan probe exposed a further 1470-byte leak.
`ProviderFactory` caches the raw registry returned by `CreateKernelRegistry` without freeing it.
`build/patches/002-kernel-registry-lifetime.patch` replaces that cache with `Ort::KernelRegistry`
and locks lazy creation. The owned member is declared after the data transfer, so its kernel
state remains valid while the registry is released. The factory retains its nonvirtual C ABI.
Both ownership patches run before seeding and retain the first failed patch's raw status.

`test-ort-migraphx-factory.sh` compiles the actual factory members in source order and its
registry callback against a minimal owning SDK fixture. The original raw cache must fail
LeakSanitizer; the fixed source checks empty registries, a failed creation followed by a retry,
reuse, twelve concurrent callers and release order. Both source suites carry
`ort_migraphx_patch_fixture.py` and the pinned node/factory slices. These fixtures prove local
ownership behavior; the real module, consumer build and finished packages need their own
sanitizer and inference results. Leak detection remains enabled.

### Repeat a native plugin probe

Use the versioned driver with a selected immutable image and preserve its output directory:

```bash
bash linux/scripts/run-in-ci-image.sh . --engine nerdctl --image "$image" --workdir /tmp -- \
  bash /workspace/linux/scripts/probe-ort-plugin.sh tensorrt /workspace/logs/test-results/native-probe-001
```

The provider is `migraphx`, `tensorrt` or `qnn`; its image root variable selects the module.
`probe-ort-plugin.sh` requires the family image's pinned Python, creates an isolated uv venv and
extracts the actual `verify_ort_plugin_library` implementation from `assemble-torch-app.sh`.
The extracted function, source and module hashes, raw exit status and coverage limits remain in
its evidence directory. The extraction runs the test harness in a child shell so its EXIT trap
cannot replace probe cleanup. The final report passes only after its temporary venv is removed.
This proves native loading and both factory exports, not registration, inference, a rebuilt wrapper
or consumer acceptance. Hardware and published-image checks remain separate required evidence.

### Running it on an AMD GPU

The image runs as uid 1001, and `--device` keeps each node's host owner and mode: on Ubuntu
`/dev/kfd` and `/dev/dri/renderD*` are `root:render 0660`. Pass the host's group numbers:

```bash
sudo nerdctl run --rm -it --device=/dev/kfd --device=/dev/dri \
  --group-add "$(stat -c %g /dev/kfd)" --group-add "$(stat -c %g /dev/dri/renderD128)" \
  ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest-rocm
```

- Without them the node stays closed, and the entrypoint names the flag:
  `Warning: /dev/dri/renderD128 is closed to uid 1001: add --group-add 990 to the run`.
  Measured 2026-10-21 on a 0660 render node: `open()` fails as shipped and succeeds with
  `--group-add`.
- A rootless engine maps no host group into the container: the node shows group 65534, and
  `--group-add` cannot reach it. Make the nodes `0666` on the host (a udev rule), or run rootful.
- PyTorch's DataLoader workers need shared memory: add `--ipc=host` or `--shm-size`.

**The ROCm roots.** The wrapper sets `ROCM_PATH=/opt/rocm` and `HIP_PATH=/opt/rocm` and appends
`/opt/rocm/bin` to `PATH`; outside the rocm variant they are empty (`Dockerfile.package`, CON31).
ORT's MIGraphX EP, GStreamer's `hip` plugin, torch and every HIP build use the same `/opt/rocm`
([§ The rocm image ships one ROCm, ours](#the-rocm-image-ships-one-rocm-ours)), so
`torch.utils.cpp_extension.ROCM_HOME` and the HIP torch runs on agree.

**A GPU run on a Windows host** (2026-10-21, Rancher Desktop's WSL VM). WSL has no `/dev/kfd`;
ROCm reaches the GPU through `/dev/dxg` and `librocdxg`, which `/opt/rocm` ships. Run with
`--device /dev/dxg -v /usr/lib/wsl:/usr/lib/wsl:ro -e LD_LIBRARY_PATH=/usr/lib/wsl/lib`, as uid 1001:

| Check | Result |
| --- | --- |
| `rocminfo` | the Ryzen 9 9950X's iGPU (gfx1036). The RX 9070 XT (gfx1201) is not enumerated over DXG on this host |
| A HIP program from `hipcc`, roots set | builds and runs on gfx1036: 64 of 64 values right |
| The same, roots unset (as published) | does not link |
| The smoke's Add graph through ORT's MIGraphX EP | MIGraphX compiles and serves it, roots set or not |
| torch 2.14.1+rocm7.14 (the image then took pytorch.org's wheels) | sees the iGPU, then `hipErrorInvalidImage`: its wheels carry no gfx1036 kernels. The chain torch builds them |

### The rocm image ships one ROCm, ours

`/opt/rocm` at `ROCM_VERSION`, from AMD's apt repo, is the only ROCm in the rocm image. torch
and torchvision are built from the pinned sources against it, with kernels for every
`ROCM_GFX_TARGETS` entry (RDNA4 `gfx1200`/`gfx1201` and the RDNA2 iGPU `gfx1036`).
download.pytorch.org has no ROCm 10 line, and its `rocm7.x` wheels bring a second ROCm
(`rocm-sdk` in the venv, its own `hipcc`) with no `gfx1036` kernels.

- `Dockerfile.media`'s `torch-rocm-wheelhouse` stage runs
  `05-frameworks/torch/build-torch-rocm-wheels.sh`. It shares the riscv64 build's bootstrap,
  source fetch and free-threaded twin (`torch-build-lib.sh`). The amd64 CPU image builds its
  torch there too (next section). On every other image the stage only creates its empty output
  dirs.
- Its RUN gets the driver's source closure one file at a time: the three torch scripts, the
  free-threaded helpers and the wheel gate as context binds, and the 24 `01-core` files from the
  `torch-rocm-core` scratch stage. `versions.env` and `sccache-s3-level.sh` bind from the
  context too, over their copies, because `verify_pin_fallbacks.py` and the sccache drain test
  read only context binds. An edit elsewhere in `01-core` or
  `05-frameworks/torch` keeps this multi-hour layer cached. `test-torch-rocm-mounts.sh` derives
  the closure from the scripts' code and fails on a directory bind, a missing file or an extra
  one. It reads names, not control flow, so a path built at run time is out of its reach.
- The wheels are `torch==<PYTORCH_VERSION>+rocm<ROCM_VERSION>` and
  `torchvision==<TORCHVISION_VERSION>+rocm<ROCM_VERSION>`. They reach the venv as `/opt/wheels`
  chain wheels, like every other chain wheel.
- Lean first: flash and memory-efficient attention, kineto, MAGMA and the triton dependency
  are off. Each is a later step.
- The HIP device passes go through sccache (`compiler_cache_gpu_launcher HIP`). torchvision's
  few kernels build without a launcher, because `cpp_extension` drops it for a HIP torch.
- OrchestrANT's `pytorch-rocm10` extra locks PyPI's CUDA torch. The wrapper keeps the
  extra's other packages and holds out that torch and its CUDA stack.

| Gate | Runs in | Fails when |
| --- | --- | --- |
| `verify-media-artifacts.sh torch-chain-wheels` | the build stage | not exactly one torch and one torchvision `+rocm<ROCM_VERSION>` wheel; a `Requires-Dist` on `rocm*`, `triton*` or `mkl*`; a ROCm or MKL library inside a wheel |
| `repair-wheels.sh` | media final | it skips auditwheel for a `+rocm` wheel: a repair would copy `/opt/rocm`'s libraries into it |
| `smoke-torch-venv.sh` `assert_rocm_torch` | the wrapper smoke | `torch.version.hip` is not `hipconfig`'s; `torch.version.rocm` is not `ROCM_VERSION`; a `ROCM_GFX_TARGETS` entry is missing from `_cuda_getArchFlags()`; a loaded ROCm library is outside `/opt/rocm`; a `rocm*`, `triton*`, `cuda*` or `nvidia*` distribution is in the venv; a core ROCm library file exists outside `/opt/rocm` |
| `check-gpu-runtime.sh` | the wrapper smoke | `hipconfig` or `hipcc`'s clang is not `/opt/rocm`'s |

The Windows lane builds its own torch against its own pinned SDK:
[`windows-rocm.md`](windows-rocm.md).

### The amd64 CPU torch runs on OpenMP OpenBLAS

download.pytorch.org's CPU torch does its matmuls in MKL. On AMD CPUs MKL takes its generic
path and never uses AVX-512. On the 9950X it reached 57 to 65 % of numpy on OpenBLAS.
So the amd64 image without a GPU stack builds its own torch, in the same stage and driver as
the ROCm one:

- `torch_source_flavor` picks `rocm` with `ENABLE_AMD`, `openblas` on amd64 without
  `ENABLE_AMD` or `ENABLE_NVIDIA`, and nothing elsewhere. The nvidia image keeps the CUDA torch
  from download.pytorch.org.
- The wheels are `torch==<PYTORCH_VERSION>+openblas` and
  `torchvision==<TORCHVISION_VERSION>+openblas`, with a free-threaded torch twin.
- `BLAS=OpenBLAS` against `libopenblas-openmp-dev`. oneDNN (`USE_MKLDNN=1`) keeps the
  convolutions, and upstream's other CPU defaults stay.
- OpenBLAS must be the OpenMP build. Debian ranks the pthread build first, whose threads fight
  torch's OpenMP pool. `openblas_select_openmp` (`platform.sh`) sets the alternative and fails
  when `libopenblas.so.0` still resolves elsewhere. The build stage runs it.
- The torch is not auditwheel-repaired, so it needs the distro's `libopenblas0-openmp` at run time.
  `openblas_torch_runtime_install` (`platform.sh`) installs and selects it beside a `+openblas` torch,
  in media final before the free-threaded proof and in `setup-torch-venv.sh`. For a `+rocm` twin
  media final adds `libopenblas0`, Debian's default build.
- The wrapper keeps the `pytorch-cpu` extra and holds its torch out with
  `--no-install-package`, as on rocm.

| Gate | Runs in | Fails when |
| --- | --- | --- |
| `_torch_assert_openblas_omp` | the build stage | `CMakeCache.txt` lacks `BLAS:STRING=OpenBLAS` or `OPENBLAS_USES_LIBGOMP:BOOL=TRUE`; `env_forwarded.txt` lacks `USE_MKLDNN` |
| `verify-media-artifacts.sh torch-chain-wheels` | the build stage | not exactly one torch and one torchvision `+openblas` wheel; a `Requires-Dist` on `mkl*`; an MKL library inside a wheel |
| `openblas_torch_runtime_install` | media final, the wrapper | the install fails, or `libopenblas.so.0` does not resolve to the OpenMP build |
| `repair-wheels.sh` | media final | it skips auditwheel for a `+openblas` wheel, which would graft this stage's pthread OpenBLAS |
| `smoke-torch-venv.sh` `assert_openblas_torch` | the final smoke | `BLAS_INFO` is not `open`; MKL is on; `conv2d` skips oneDNN; the mapped `libopenblas` is not under `openblas-openmp/`; torchvision is not `+openblas` |

No cold build time or chain-torch benchmark exists yet. Consumers that run `uv sync`
outside the wrapper still lock download.pytorch.org's torch.

### The ROCm release is in every package name

AMD's `stable` suite is rolling: ROCm 10.1 joined it on 2026-09-30, beside 10.0.
A versionless metapackage such as `amdrocm-core-dev` depends on the newest
release's package (`amdrocm-core-dev10.1`), so `ROCM_VERSION=10.0` did not pin
the install. `amdrocm-migraphx` 2.17.0 still needs the 10.0 libraries, so one
install got both trees: 262 packages of 10.1 and 73 of 10.0 (`apt-get install
-s`, 2026-10-07).

`setup-rocm-repo.sh` therefore installs versioned names only. `rocm_packages`
builds them from `ROCM_VERSION` and `MIGRAPHX_VERSION`:

| Package | ROCm 10.0 | ROCm 10.1 and later 10.x |
| --- | --- | --- |
| core, runtime, blas, dnn, hipblas-common, fft, rccl, sparse, solver | `amdrocm-<name>-dev10.0` | `amdrocm-<name>-dev10.1` |
| MIGraphX and its `-dev` | `amdrocm-migraphx=<MIGRAPHX_VERSION>+rocm10.0.*` | `amdrocm10-migraphx=<MIGRAPHX_VERSION>-*` |
| ASAN (`ENABLE_ROCM_ASAN=true`) | `amdrocm-asan10.0` | `amdrocm-asan10.1` |

- Any other release stops the script before its first download:
  `no MIGraphX package name known for ROCm <release>`. Add the release's
  MIGraphX name to `rocm_packages` first.
- A `MIGRAPHX_VERSION` that the release does not ship stops `apt-get install`:
  `Version '2.18.0+rocm10.0.*' for 'amdrocm-migraphx' was not found`.
- After the last install, every installed `amdrocm*` package whose name carries a
  release must carry `ROCM_VERSION`. Otherwise the build stops and lists them.
- `test-rocm-packages.sh` fails when `versions.env` names a release that
  `rocm_packages` does not know, so a ROCm bump cannot skip this table.

Measured with `apt-get install -s` on 2026-10-07: the 10.0 list selects 251
packages, 249 named `…10.0` plus the two MIGraphX ones (`2.17.0+rocm10.0.0`).
With ASAN it is 281, again all 10.0. The 10.1 list, the pin since that day,
selects 264: 262 named `…10.1` (all `10.1.0-3`) plus `amdrocm10-migraphx` and
`amdrocm10-migraphx-dev` at `2.18.0-1`. With ASAN it is 298, again all 10.1. The
real install is 7.0 GB of downloads and 21.7 GB on disk, and the release check
passes on it.

### Where ROCm 10.1 puts MIGraphX

Measured on 2026-10-07: the 10.1 list installed in `:latest`, and the 10.0
packages' file lists (`dpkg-deb -c`):

| What | ROCm 10.0 (`amdrocm-migraphx` 2.17.0) | ROCm 10.1 (`amdrocm10-migraphx` 2.18.0) |
| --- | --- | --- |
| MIGraphX headers, `migraphx-config.cmake`, `libmigraphx_c.so.3` | `/opt/rocm/{include,lib/cmake/migraphx,lib}` | `/opt/rocm/extras-10/{include,lib/cmake/migraphx,lib}` |
| The other MIGraphX libraries, behind `libmigraphx_c`'s RUNPATH | `/opt/rocm/lib/migraphx/lib` | `/opt/rocm/extras-10/lib/migraphx/lib` |
| `migraphx-driver` | `/opt/rocm/bin` | `/opt/rocm/extras-10/bin`, on no `PATH` |
| `/opt/rocm/lib` | MIGraphX's directory, with no HIP in it | the `rocm-lib` alternative, `core-10.1/lib` |

In 10.1, `/opt/rocm/{core,bin,include,lib}` are all alternatives links into
`core-10.1`, beside a new `core-10` link. `core-10.1` carries HIP 7.16.26385 and
AMD clang 24.

Three places followed MIGraphX out of `/opt/rocm/lib`:

- **`setup-rocm-repo.sh`** writes the directory holding `libmigraphx_c` into
  `/etc/ld.so.conf.d/rocm.conf`, beside `/opt/rocm/lib`. It finds `migraphx.hpp`
  anywhere under `/opt/rocm`, and fails unless `ldconfig -p` lists
  `libmigraphx_c`. The first 10.1 install stopped at `migraphx.hpp not found`.
- **`35-build-migraphx-plugin-ep.sh`** discovers the directories above
  `lib/cmake/migraphx` and `lib/cmake/hip` under `MIGRAPHX_HOME` and passes both
  through `CMAKE_PREFIX_PATH`. The lookup root remains `/opt/rocm`, while the
  MIGraphX package comes from `extras-10`; no in-tree ORT MIGraphX build remains.
- **`publish_rocm_ld_path`** adds the same directory to the runtime image's
  `000-rocm.conf`, because `libmigraphx-ep.so` needs
  `libmigraphx_c.so.3`.

The 10.1 layout also reached the **CPU** ORT build, which never asks for ROCm.
`/opt/rocm/lib` is now the merged `core-10.1/lib`, so `/opt/rocm/lib/cmake` holds
the `amdrocm-dnn-dev10.1` (hipDNN) package's flatbuffers 25 config, and
`/opt/rocm/share/cmake` an nlohmann_json one. `/opt/rocm/bin` is on `PATH`, and
CMake searches the parent of every `PATH` entry, so ORT's `FIND_PACKAGE_ARGS`
took both and put `-I/opt/rocm/include` on `onnxruntime_flatbuffers`.
`ort.fbs.h` then stopped at `FLATBUFFERS_VERSION_MAJOR == 23` with `25 == 23`
(rocm chain `20261009-131840`, media stage). Two arguments keep ROCm out:

- **`append_onnx_native_base_build_args`** passes
  `CMAKE_DISABLE_FIND_PACKAGE_flatbuffers=TRUE` to every native ORT build, so
  only ORT's pinned 23.5.26 fetch serves flatbuffers. The MIGraphX build had
  carried that define on its own since 2026-09-27.
- **`append_onnx_rocm_isolation_args`** gives the CPU build
  `CMAKE_IGNORE_PREFIX_PATH=${ROCM_HOME:-/opt/rocm}` when that root exists,
  the Linux twin of the Windows rocm lane's isolation argument. Its configure
  then names `/opt/rocm` in no `flags.make`. The plugin build supplies its own ROCm prefixes.

TheRock's LLVM is clang 24 now. `Dockerfile.package` borrows libFuzzer only from
a same-major `clang/23` copy, so a rocm image no longer finds one to borrow.
That changes nothing while the image's own LLVM 23 ships libFuzzer, which
`:latest` does.

## ROCm: what the first `:latest-rocm` run must carry (planned, 2026-09-22)

Measured against AMD's current docs and the live repo indexes before the first
rocm chain run. Everything here is verified against **TheRock** packages
(`stable.repo.amd.com`, `amdrocm-*`) on **Ubuntu 26.04**, which is what
`setup-rocm-repo.sh` installs — not the classic `repo.radeon.com` `rocm-*` set
most AMD pages still describe.

### ASAN: a separate image, never `:latest-rocm`

The owner asked for the AddressSanitizer packages alongside the normal ones
([install/asan.html](https://rocm.docs.amd.com/en/latest/install/asan.html?fam=all&os=ubuntu&ubuntu-ver=26.04&i=tar)).
They exist for ROCm 10.0 / Ubuntu 26.04, in a parallel repo path
(`.../core/packages-asan/ubuntu2604/`, same signing key), as
`amdrocm-asan10.0`, `amdrocm-core-devel-asan10.0`,
`amdrocm-developer-tools-asan10.0`, `amdrocm-opencl-asan10.0`,
`amdrocm-core-sdk-asan10.0`. Four facts decide the shape:

1. **Size.** Measured from that repo's `Packages.gz` on 2026-09-22: 143
   packages, `amdrocm-llvm-dev-asan10.0` alone **61.7 GiB** installed,
   `amdrocm-llvm-asan10.0` 29.3 GiB, **134.8 GiB** for the full set. A
   `:latest-rocm` that carries this is not shippable.
2. **GPU coverage.** Every one of the 30 gfx-specific ASAN packages is
   gfx942 or gfx950 (MI300/MI350). On any other AMD GPU the instrumented
   libraries do nothing.
3. **Not the headline feature.** There is no ASAN MIGraphX and no ASAN PyTorch
   wheel line, so the two things this image exists for stay uninstrumented.
4. **Co-installing hijacks `update-alternatives`.** The ASAN debs register the
   same alternatives as the normal packages (`core`, `rocm-lib`, `rocm-bin`,
   `hipcc`, …) with the same priority, so `/opt/rocm/lib`, `/opt/rocm/bin` and
   `/usr/bin/hipcc` can silently resolve into `/opt/rocm/core-asan-10.0`. The
   outcome is a coin flip between rebuilds, not a deterministic last-wins.

ROCm 10.1 (the same `Packages.gz`, 2026-10-07) is far smaller but not otherwise
different. It has 94 ASAN packages and 47.0 GiB for the full set, and
`amdrocm-llvm-dev-asan10.1` is 2.0 GiB. Counted the same way, 10.0 has 91
packages and 134.8 GiB. The gfx-specific packages are still gfx942 and gfx950
only.

**Decided and implemented (owner, 2026-09-22): optional, and OFF.** A >100 GiB
image is not acceptable as the default, so `ENABLE_ROCM_ASAN` (`Dockerfile.amd`,
default `false`) gates the whole thing:

- The parallel `packages-asan` repo stanza is only written when the knob is on,
  and only `amdrocm-asan${ROCM_VERSION}` is installed — not the SDK metapackage
  that drags in the 61.7 GiB `amdrocm-llvm-dev-asan10.0`.
- After that install, `setup-rocm-repo.sh` re-`--set`s every alternative whose
  value points into `core-asan-*` back to `core-${ROCM_VERSION}` and then
  ASSERTS that `/opt/rocm/{core,lib,bin}` and `hipcc` resolve to the normal
  tree. The build fails if they do not.
- `copy_rocm_payload` deletes `/opt/rocm/core-asan-*` from the payload unless
  the knob is on, so a default `:latest-rocm` cannot carry it even if a builder
  installed it by hand.
- Runtime stays the consumer's business and is never baked: `HSA_XNACK=1` and
  `LD_LIBRARY_PATH`/`LD_PRELOAD` into the ASAN prefix, documented in the run
  recipe. The ASAN directories never enter `/etc/ld.so.conf.d/`:
  `publish_rocm_ld_path` prunes `core-asan-*`, whose `lib` holds a
  `libamdhip64` of its own.

The **tarball** install the owner's URL selects (`i=tar`) stays the better shape
if the alternatives dance ever misbehaves: it unpacks to a prefix we choose and
registers no alternatives at all. The apt route is what is wired, because it
keeps the signed-repo supply chain we already pin.

**The install half ran once, in a throwaway container (10.1, 2026-10-07).** No
image build has run it. `setup-rocm-repo.sh` ran with `ENABLE_ROCM_ASAN=true`
over the installed 10.1 list and exited 0:

- It added 34 ASAN packages, a 6.2 GB download and 29 GB in
  `/opt/rocm/core-asan-10.1`.
- No alternative points into `core-asan` afterwards, and
  `/opt/rocm/{core,lib,bin}` and `hipcc` resolve into `core-10.1`.
- The release check passed over all 298 packages.

That run also showed that `publish_rocm_ld_path` would have put
`core-asan-10.1/lib` on the loader path.

The ASAN libraries only do anything on gfx942/gfx950 hardware, which no lane
has.

### The non-ASAN work the same sweep turned up

| # | Change | Why |
| --- | --- | --- |
| 1 | Install per-gfx metapackages instead of the all-architecture ones | `amdrocm-core-dev10.0` pulls all 25 gfx targets (19.6 GiB). The single largest size win: ~18.4 GiB → 9-13 GiB. |
| 2 | `ROCM_PATH`, `HIP_PATH` and `/opt/rocm/bin` on `PATH` in the shipped image | **Done 2026-10-21** in the source (CON31): without them `hipcc` could not link ([§ Running it on an AMD GPU](#running-it-on-an-amd-gpu)). |
| 3 | Assert the installed ROCm and MIGraphX versions at the end of `Dockerfile.amd` | **Done 2026-10-07**, in `setup-rocm-repo.sh`: every name carries the release, MIGraphX is pinned through apt, and a package of another release fails the build ([§ The ROCm release is in every package name](#the-rocm-release-is-in-every-package-name)). |
| 4 | Write the RESOLVED path into `/etc/ld.so.conf.d/000-rocm.conf` | It currently writes the literal `/opt/rocm/lib`, which re-resolves through alternatives in a derived image. |
| 5 | `/dev/kfd` access for uid 1001, documented with numeric host GIDs (or the udev rule), plus `--device /dev/kfd --device /dev/dri --group-add`, `--ipc=host`, `--shm-size` | **Done 2026-10-21** (CON31): the run line, and an entrypoint warning that names the missing `--group-add` ([§ Running it on an AMD GPU](#running-it-on-an-amd-gpu)). |
| 6 | Do NOT add `--security-opt seccomp=unconfined` to the documented run command, and never bake `HSA_OVERRIDE_GFX_VERSION` | Both are cargo-cult carried from old ROCm guides; the first weakens every consumer's sandbox, the second silently lies about the GPU. |
| 7 | Writable MIOpen cache/db paths | The image is designed to run `--read-only`; MIOpen writes on first use. |
| 8 | Build-time self-check that works with NO GPU | `hipconfig`, `rocm_agent_enumerator`, `migraphx-driver` and the plugin export/closure checks work GPU-less; `rocminfo`/`amd-smi` and inference need a device. Write `amd-smi`, not `rocm-smi` (deprecated in ROCm 10.0). |
| 9 | Point consumers at AMD's Container Runtime Toolkit (CDI), which supports nerdctl | Cleaner than hand-rolled device flags, and it covers Ubuntu 26.04. |
| 10 | Fix the Renovate comment on `ROCM_VERSION` | It watches a TheRock git tag, not the apt package we install. |

Checked and NOT applicable: `PYTORCH_ROCM_ARCH` (a source-build knob; we install
prebuilt wheels) and `GPU_TARGETS`/`AMDGPU_TARGETS` (no such knob for the
MIGraphX EP build). The kernel driver stays on the HOST — the image ships
userspace only, and that is correct.

## Intel GPU user space

Every amd64 image, the `nvidia` and `rocm` variants included, installs Ubuntu's free Intel GPU user
space in the package stage (owner decision 2026-11-12, CON258 and CON259): the VA driver
`intel-media-va-driver`, the Quick Sync runtime `libmfx-gen1.2` and the OpenCL ICD
`intel-opencl-icd`, about 0.3 GB installed. FFmpeg is built with `--enable-libvpl` there, for its own
Quick Sync codecs. It links Intel's oneVPL dispatcher at `LIBVPL_VERSION`, built by
`build-libvpl.sh`, static and PIC, as on Windows. Ubuntu's `libvpl-dev` is a release behind and no
longer installed. `so-package-map.txt` denies `libvpl.so.*`, so the validator cannot pull it back.
Upstream leaves `CXX_LIB` unset, so a static `vpl.pc` lacks `-lstdc++` and FFmpeg's C check fails.
The build passes `-DCXX_LIB=-lstdc++` and checks `vpl.pc` for it. It is not a variant: an Intel GPU sits beside other
vendors' cards, and a tag names one variant only. Intel's Vulkan driver already ships with
`mesa-vulkan-drivers`.

Intel's GPU user space is the free build, in every amd64 image. The package stage installs
`intel-media-va-driver`, `libmfx-gen1.2` and `intel-opencl-icd`, never
`intel-media-va-driver-non-free`, and never a variant for them.

- **Not proven on hardware.** No image carries it yet and nothing has run on an Intel GPU. The
  smoke's `check_intel_gpu_userspace` grades presence only: the three driver files and FFmpeg's
  `h264_qsv` encoder. An amd64 image built before the change fails it; the drivers come back with a
  runtime-lane re-run, the encoder needs the media stage rebuilt.
- **amd64 only, by arch.** `select_dev_packages` asks for the three packages only when
  `dpkg --print-architecture` is `amd64`. On arm64 and riscv64, `apt-cache show` finds
  `intel-media-va-driver` but apt has no installation candidate, and the runtime preflight refused
  the plan.
- **The free driver, on purpose.** The multiverse `intel-media-va-driver-non-free` is the same
  driver built with Intel's non-free media kernels. What the free build cannot encode on a given
  GPU is read from `vainfo` on the device (CON257).
- **Running it.** The container needs the render node, `--device /dev/dri`, and a rootless engine
  needs that node accessible to its user. The host side is CON268.
- **Not there yet.** PyTorch on Intel GPUs (CON261, postponed). OpenVINO, its ONNX Runtime plugin
  and the NPU driver are in source, below.

### The Intel probe

The probe reports what a host or an image sees, one tab-separated fact per line. It lists the DRM
and accel nodes with their mode, vendor and driver, and the Vulkan devices. Per render node it
reads the VA driver and runs one short H.264 VA-API encode. It counts the elements of GStreamer's
VA and Quick Sync plugins and reads OpenCV's OpenCL state. From a hand-encoded model it runs one
explicit ONNX Runtime session per provider and reads from the profile which provider ran the node.
The CPU provider standing in is a fallback, never a pass. With the OpenVINO plugin EP it lists that
plugin's devices, the NPU included, and runs a session on each. A missing tool is a fact, never a
crash, and every child has a timeout.

```bash
nerdctl run --rm --device /dev/dri --device /dev/accel \
  -v "$PWD/linux/scripts/intel_accel_probe.py:/probe.py:ro" IMAGE \
  python3 /probe.py --expect intel --record /tmp/facts.json
```

- A rootless engine needs render and accel nodes of mode 0666; the probe prints each mode.
- Without an expectation it only reports. With `--expect intel` it fails unless an Intel render node
  encodes, Quick Sync has elements and an Intel Vulkan device is listed.
- `--facts` grades a recorded run again. The suite's fixtures hold the AMD host of CON257, a run of
  the published image on an RTX 2080 host, and a synthetic Intel pass.
- Not covered: it has never run on Intel hardware, and the Intel pass is synthetic.

## OpenVINO and its ONNX Runtime plugin

amd64 only, in every amd64 image (CON260). Three pieces, each pinned in `versions.env`:

| Piece | Built by | Ships at |
|---|---|---|
| OpenVINO `OPENVINO_VERSION` at `OPENVINO_COMMIT` | `03-media/build/openvino/build-openvino.sh`, the `openvino` media stage | `/opt/openvino` (archive layout, `runtime/lib/intel64`) |
| Intel's plugin EP `ORT_OPENVINO_EP_VERSION` | `38-build-openvino-plugin-ep.sh`, the `onnxruntime-ep-openvino` stage | `${ORT_OPENVINO_EP_ROOT}/lib/libonnxruntime_providers_openvino_plugin.so` |
| FFmpeg's `--enable-libopenvino` | `build-ffmpeg.sh`, against `/opt/openvino` only | `/opt/ffmpeg` |

Intel's binary EP bundles its own OpenVINO and TBB. The `openvino` wheels stop at cp314. So all of
it is built here (decision CON260).

- The stage fetches the pinned commit, never the tag, with its submodules.
- Every CMake download is off. TBB is Ubuntu's, the prebuilt NPU compiler is off, and FetchContent
  runs disconnected.
- It installs the CPU, GPU and NPU plugins, the ONNX and IR frontends, the C API and `openvino.pc`.
  The NPU plugin links Level Zero's loader statically, so no `libze_loader.so` ships.
- The JAX frontend is off. 2026.5.0 builds it and names it in `openvino.pc`, but installs it only
  with Python, so FFmpeg's link check would fail on it.
- `openvino_verify_install` names each missing file, a wrong version in `openvino.pc`, and a
  library `openvino.pc` links that the prefix does not hold.
- Python bindings are not built yet.

The plugin EP follows the TensorRT plugin's pattern. Its `cmake/deps.cmake` declares GSL,
nlohmann_json and googletest by git tag. googletest is used even with the tests off. All three are
`openvino` rows of `plugin-ep-seeds.txt`.

- The ORT shim adds two things this plugin reads. It links the headers as `onnxruntime/<name>.h`. It
  writes a ConfigVersion with the chain library's version, so `find_package(onnxruntime 1.30.0)`
  refuses an older ORT.
- It builds in its own stage `FROM openvino`, so the ORT stage never waits for OpenVINO.
- G2 and the census contract (`openvino-ep`) grade it as an ORT consumer. To both guards, a provider
  whose name ends `_plugin` is a consumer.

Our build wins the loader. `000-openvino.conf` puts `/opt/openvino/runtime/lib/intel64` first, and
`so-package-map.txt` denies `libopenvino.so.*`, `libopenvino_c.so.*` and `libze_loader.so.*`. The
runtime smoke's `accel_openvino_plugin_verdict` checks the plugin under `ORT_OPENVINO_EP_ROOT`. It
wants both exports, a resolved closure and `libopenvino.so` from `/opt/openvino`. Other arches must
ship neither the plugin nor the variable.

A host build of 2026.5.0 with the stage's CMake arguments installs and passes the verify. Not proven
yet: the stages have not run in a chain, and nothing has run on an Intel GPU or NPU.

### Intel's NPU user space

The package stage installs two debs from Intel's `linux-npu-driver` release for Ubuntu 26.04
(`06-packaging/intel-npu-driver.sh`). The tarball is checked against `INTEL_NPU_DRIVER_SHA256`.

- `intel-level-zero-npu` holds `libze_intel_npu.so.1`, the Level Zero driver.
- `intel-driver-compiler-npu` holds the compiler OpenVINO's NPU plugin loads. It is Intel's
  prebuilt; building it means the MLIR NPU compiler, which is not done.
- `intel-fw-npu` stays out. It is firmware the host kernel reads.

The container needs `/dev/accel/accel0` and the host's `intel_vpu` driver with that firmware (CON268).

## Hailo (in the standard image)

HailoRT + `hailortcli` + the `hailonet` element + **TAPPAS** (`hailofilter`,
`hailocropper`, `hailooverlay`, `hailoaggregator`, `hailotracker`, ...) +
pyhailort are built into the **standard runtime** (`:latest`) for amd64 and
arm64, for hosts with a Hailo-10H accelerator (Hailo-8 support was dropped
2026-09-20; riscv64 has no HailoRT support). There is **no separate Hailo tag**:
the standalone `:hailo` variant and `linux/Dockerfile.hailo` were retired on
2026-09-22 as a duplicate of this build (see [overview.md § Tag naming](overview.md#tag-naming) for the current rule). Design, upstream matrix and pins:
[`hailo-support.md`](hailo-support.md). The PCIe kernel driver is host-only
(GPL-2.0, DKMS) — the image needs `--device=/dev/hailo0`.

**Files involved:**

| File | Purpose |
| --- | --- |
| `linux/Dockerfile.torch` | The Hailo `RUN` in the standard wrapper: builds the payload natively in the runtime image (amd64/arm64; riscv64 skips) |
| `linux/scripts/03-media/build/hailo/build-hailort.sh` | Verified sources → offline CMake build → self-checks (`hailortcli --version`, `gst-inspect-1.0 hailonet`) |
| `linux/scripts/03-media/build/hailo/hailo-build-lib.sh` | The build's two switches, `HAILO_NESTED_CACHE` and `HAILO_PYHAILORT_IPO`, and the checks behind them |
| `linux/scripts/01-core/versions.env` | `HAILORT_*`, `HAILO_PROTOBUF_*`, `TAPPAS_*` pins (also the Dockerfile ARG defaults) |

**Build:** the normal chain (`make cross-build`, or `build-cross-chain.sh`) —
nothing Hailo-specific to run. Two switches pick between the default (the
cached nested build, a real pyhailort) and the build as it was before
2026-09-24: [`hailo-support.md`](hailo-support.md#the-nested-build-cache-and-pyhailort-two-switches).

**Run:**

```bash
nerdctl run --rm -it --device=/dev/hailo0 ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest
```

## Edge accelerators

These are host/device procedures for the boards the runtime artifacts get
deployed to. Host-side driver and performance setup is
[Linux Host Setup](linux-host-setup.md). The images themselves are covered
elsewhere: Hailo-10H is built into `:latest`
([`hailo-support.md`](hailo-support.md)), and a Jetson runs the arm64 SBSA GPU
image ([above](#nvidia-on-arm64-sbsa-one-image-for-servers-and-jetson)).

### Hailo-10H: compiling an ONNX model to `.hef`

The Hailo toolchain does not consume ONNX at runtime. A model goes through
three stages — parse, quantize, compile — and each emits an intermediate `.har`.

**1. Parse.** Let the parser infer the graph boundaries first:

```bash
hailo parser onnx /local/shared_with_docker/model.onnx --hw-arch hailo10h
```

If it cannot resolve the ends of the graph, pin them explicitly. The node names
are model-specific — read them off the failure message or a Netron dump:

```bash
hailo parser onnx /local/shared_with_docker/model.onnx \
  --hw-arch hailo10h \
  --start-node-names images \
  --end-node-names Conv_1058 Conv_1065 Conv_1088 \
  --tensor-shapes "[1,3,640,640]"
```

**2. Quantize.** Needs a model script (`.alls`) and a calibration set:

```bash
hailo optimize /local/shared_with_docker/model.har \
  --hw-arch hailo10h \
  --output /local/shared_with_docker/model_quantized.har \
  --model-script /local/shared_with_docker/model.alls \
  --use-random-calib-set
```

A minimal `.alls`:

```
post_quantization_optimization(finetune, policy=enabled, learning_rate=1e-5, epochs=3, batch_size=16, dataset_size=64)
performance_param(compiler_optimization_level=2)
```

`--use-random-calib-set` is for smoke-testing the pipeline only — accuracy will
be poor. For a real run, supply images:

```bash
wget http://images.cocodataset.org/zips/val2017.zip
mkdir -p /local/shared_with_docker/coco/
unzip val2017.zip -d /local/shared_with_docker/coco/
```

Some tools want a single `.npy` instead of a directory:

```python
import os
import numpy as np
from PIL import Image

image_dir = "./images_for_calibration"
output_file = "calib_data.npy"
image_size = (640, 640)   # match the model input
num_images = 100

all_images = []
for i, file in enumerate(sorted(os.listdir(image_dir))):
    if i >= num_images:
        break
    if file.lower().endswith((".jpg", ".jpeg", ".png")):
        img = Image.open(os.path.join(image_dir, file)).convert("RGB")
        img = img.resize(image_size)
        all_images.append(np.array(img, dtype=np.uint8))   # uint8 for Hailo

np.save(output_file, np.stack(all_images))
print(f"Saved {len(all_images)} images to {output_file}")
```

**3. Compile:**

```bash
hailo compiler /local/shared_with_docker/model_quantized.har \
  --output-dir /local/shared_with_docker/
```

For a model the Hailo Model Zoo already knows, the three steps collapse into one:

```bash
hailomz compile yolov9c \
  --ckpt /local/shared_with_docker/yolov9c.onnx \
  --classes 80 --hw-arch hailo10h \
  --calib-path /local/shared_with_docker/coco/val2017/val2017
```

Inspect a compiled graph with `hailo visualizer /path/to/model.har`.

For a calibration set in TFRecord form rather than a directory of images, the
Model Zoo ships the converters:

```bash
python hailo_model_zoo/datasets/create_coco_tfrecord.py val2017
python hailo_model_zoo/datasets/create_coco_tfrecord.py calib2017
```

Format reference:
[hailo_model_zoo DATA.rst](https://github.com/hailo-ai/hailo_model_zoo/blob/master/docs/DATA.rst).

### Hailo-10H: the driver

The PCIe module is not loaded automatically — after every reboot:

```bash
sudo modprobe hailo_pci
```

Before installing a **new** driver version, remove the old one or the DKMS build
will collide with the loaded module:

```bash
lsmod | grep hailo
sudo modprobe -r hailo_pci
sudo dkms status
sudo dkms remove <module>/<version> --all
```

On a Raspberry Pi this sometimes requires a kernel built from source — see the
[Raspberry Pi kernel documentation](https://www.raspberrypi.com/documentation/computers/linux_kernel.html).

### NVIDIA Jetson

Identify the board and capture a full spec dump before filing anything:

```bash
cat /proc/device-tree/model     # e.g. NVIDIA Jetson Orin NX ...
inxi -Fxxx > jetson-specs.txt
```

Power mode gates clock speeds and therefore every benchmark number:

```bash
sudo nvpmodel -q                # query the active mode
```

**Never let unattended-upgrades touch Docker on a Jetson.** In
`/etc/apt/apt.conf.d/50unattended-upgrades`, the `"Nvidia:jetson"` origin is
fine; adding `"Docker:jammy"` is not — the upgrade breaks the Jetson container
runtime integration and `docker` fails to start
([NVIDIA forum thread](https://forums.developer.nvidia.com/t/failed-to-start-docker/324791/3)).

If it already happened, pin back:

```bash
sudo apt-get install -y --allow-downgrades \
  docker-ce=5:27.5.1-1~ubuntu.22.04~jammy \
  docker-ce-cli=5:27.5.1-1~ubuntu.22.04~jammy
```

The torchvision note below applies to NVIDIA's JetPack wheels installed on the
board itself. The SBSA image above needs none of it:
[NVIDIA on arm64 (SBSA)](#nvidia-on-arm64-sbsa-one-image-for-servers-and-jetson).

**torchvision must be built from source.** The Jetson PyTorch wheels come from
NVIDIA, not PyPI, and the matching torchvision is not published — installing it
with pip pulls a build against the wrong torch:

```bash
sudo apt-get update
sudo apt-get install -y libjpeg-dev zlib1g-dev
# check the pytorch site for the torchvision tag matching your torch version
git clone --branch v0.20.0 https://github.com/pytorch/vision.git
cd vision
pip3 install -r requirements.txt
python3 setup.py install
```

If the board cannot reach any host, its resolver is the usual cause — see
[TLS handshake failures](linux-host-setup.md#b5-tls-handshake-failures-inside-containers).

## Native WebGPU static plugin

The Linux native CPU and NVIDIA ORT builds request
`--use_webgpu static_plugin --use_external_dawn` from pinned ORT v1.31.1;
the free-threaded wheel replays those arguments. Keep `ORT_ENABLE_WEBGPU` and
`ORT_WEBGPU_ALLOW_CROSS` opt-outs. The pinned mode enables EP API adapters and
a statically linked plugin factory, registered when ORT creates its environment;
it does not require a separate WebGPU shared module.

The configured-cache verdict requires `onnxruntime_USE_WEBGPU`,
`onnxruntime_USE_EP_API_ADAPTERS`, `onnxruntime_WEBGPU_STATIC_PLUGIN` and
`onnxruntime_USE_EXTERNAL_DAWN` to match the native selection after CPU, NVIDIA
and free-threaded builds; disabled native selections require all four OFF.
A failed build cannot be hidden by a subsequent successful verdict.
The shared CMake reader keeps the launcher's existing first-value policy, while
Boolean feature checks require BOOL entries and reject duplicate values. A missing
reader export fails during ORT bootstrap before compilation.

`record_onnx_webgpu_build_products` invokes the preserved
`build/onnxruntime/build/lib/ort-webgpu-build-proof.py` after native/GIL output is
final, before the warm tree is reconfigured for free-threading. The FT pass records
its own extension after its configured verdict and wheel store succeed. Each
prefix carries `ort-webgpu-build.json`: source ref/revision, per-phase configured
flags and cache digest, plus separate SHA256 values for the native core and each
wheel's Python extension. Missing, duplicate, linked or non-ELF products fail;
an FT phase must match its GIL source/mode and retain its earlier product bytes.
An explicit build without a Python wheel records the native core alone.

The build records retain their **pre-repair hashes**. The canonical
`repair-wheels.sh` check/follow transport now adds `wheel_delivery` mappings:
precheck proves the current wheel against its source/mode record, preserves its
allocated ELF fingerprint and arms a pending check; follow requires that exact
manifest, wheelhouse, product and build binding before publishing final hashes.
Repeated checked repairs retain a continuous history. The native core is checked
again, and a native-only OFF build cannot become a Python delivery proof.

A skipped optional GPU build still leaves empty GIL/FT census placeholders.
Check/follow treats that prefix as unbuilt only when it contains directories and
exactly empty top-level census manifests. It publishes no build or delivery receipt.
Any native library, wheel, unknown file, nested manifest, existing receipt or symlink
requires the normal proof; empty manifest rows do not excuse damaged or missing
evidence for a built prefix. The default-amd64 media solve exposed this distinction
on 2026-11-11. This exception does not prove required CPU output or final acceptance.

`runtime/ort_webgpu_delivery.py` uses the canonical build-proof API and the shared
bounded `ElfSections` parser in `python_app_deb_elf.py`, shipped beside `python-app-deb-depends.py`
in every mounted/copied closure. Code, data, architecture, symbol names/types/values and
section-to-loader correspondence remain protected. Stripping removes unallocated
metadata; patchelf may relocate typed note/hash/symbol tables and rewrite dynamic
string offsets, so fingerprints normalize those addresses and symbol section
indices. Only `.dynamic`, `.dynstr` and `.gnu.version_r` content is excluded.
This does not verify loader metadata semantics, dependency lookup or inference.

Missing prechecks, changed build bindings, code/data/symbol changes and section-only
copies that conceal changed loaded data fail without publishing the new manifest.
Atomic receipt-write failures stay fatal. The preserved `finalize-media.sh` owns
collection, GIL repair/verify, FT repair/verify/store, installation and final smokes.
It preserves raw phase failures, fatal native installs, advisory foreign installs
and the smoke's OpenCV/caller Python paths; its extraction shrinks the frozen
Dockerfile budget while retaining every narrow dependency mount.
Real strip/patchelf fixtures exercise
these boundaries, including GIL and FT, while the raw census fixture retains its
separate transport scope.

`runtime/ort_webgpu_runtime.py` checks the actual imported Python extension in a
separate interpreter process. It requires exactly one owning prefix, its unchanged
native core, the expected source ref, compatible phase flags and continuous,
completed wheel delivery with the exact final manifest and extension bytes.
Pending repairs, ambiguous owners and native-only receipts cannot prove Python.
Default discovery shares the delivery gate's unbuilt-prefix predicate: only absent
prefixes or directories containing solely empty top-level census placeholders are
omitted. Explicit requests are retained, and payloads, damaged receipts, unknown
files and broken links still reach the required proof and fail when invalid.
Enabled mode first unregisters the static factory successfully; both modes then
require ORT's precise missing-registration error as a negative control. It does
not enumerate devices. The FT store runs the same gate using its installed FT
venv and checks the GIL before import, after import and after the factory calls.
The runtime smoke requires a successful child and exactly one OK sentinel.
Existing ONNX/GenAI transports move unchanged into `check-ort-runtime.sh`, reducing
the smoke driver's frozen size. Fixtures use stub bindings, not real ORT; actual
image matrix remains open, including executing these probes against each actual
native/GIL/FT product.

For a media image without the final runtime venv, reuse
`runtime/ort_webgpu_media.py`. It selects each GIL/FT wheel from its completed
delivery receipt in `/opt/wheels` and `/opt/wheels-free-threaded`, creates a fresh
venv per prefix and interpreter, and installs that exact wheel plus the caller's
explicit `PY_NUMPY_VERSION` pin. NumPy permits normal package import; no substitute
ORT is fetched and dependency resolution is disabled. The default is offline;
`--allow-network` permits fetching the pinned NumPy wheel through the configured
uv cache. Run inside the selected image with its normal entrypoint and a bounded
owned-container unit, keeping the same UID for any shared cache.

```bash
python3 -I linux/scripts/03-media/runtime/ort_webgpu_media.py \
  --prefix /usr/local/lib/onnxruntime-cpu --source-ref "$ONNXRUNTIME_VERSION" \
  --gil-python /usr/local/bin/python3.15 --ft-python /usr/local/bin/python3.15t \
  --numpy-version "$PY_NUMPY_VERSION" --work-dir /proof/media-factories
```

Load both version pins through `01-core/load-versions-env.sh`; the supplied
interpreters must belong to the selected image. Repeat `--prefix` for every built
CPU/NVIDIA prefix. The evidence directory must not exist. Every child retains its
argv, stdout and stderr, including partial timeout output; failed phases preserve
earlier evidence and never write the overall receipt. Native/GIL/FT factories run
in separate processes through the canonical runtime gate. This proves factories
and precise negative controls, not WASM, devices, inference or final-image
consumer acceptance. Stub-child regression and mutation controls cover transport;
an actual media replay remains separate evidence.

### Six WebGPU Media command profiles

`local-proof/webgpu_media_lanes.py` prepares the six CON233 Media tuples through
the same canonical stage argument builder used by ordinary launchers. Default
amd64, arm64 and riscv64 use an SDK parent; ROCm amd64 and NVIDIA amd64/arm64 use
a GPU parent. Every profile retains an explicit local repository, absolute paths,
`repository@sha256` parent, `ORT_WEB_REQUIRED=1`, both WASM modes and
`CROSS_BUILD_PLATFORM=linux/amd64`. Only NVIDIA arm64 adds
`CROSS_NVIDIA_SBSA=1`; its canonical stage tag stays in the private stages package.
Canonical tag lookup clears inherited accelerator toggles. Prepared environments
select both toggles explicitly and clear the default variant, so an AMD- or
NVIDIA-enabled tool image cannot silently select another Media profile.
These required WebGPU profiles explicitly enable both `ORT_ENABLE_WEBGPU` and
`ORT_WEBGPU_ALLOW_CROSS`; ordinary build opt-outs remain available separately.

The returned command and environment are preparation data. They explicitly claim
neither verified parent ancestry nor a launch. Before executing them, the owning
launcher must qualify the exact parent OCI/source chain, apply normal idle-host,
storage and cache admission, and register bounded unit/container cleanup. The
ordinary `launch-normal-media.py` selects ROCm amd64 by default. Its explicit
NVIDIA variant follows the same-target [GPU and Media handoffs](local-proof-workflows.md#nvidia-gpu-and-media-handoffs)
for amd64 and arm64/SBSA, including the Android OCI export that supplies runtime inputs.
The [NVIDIA runtime and FINAL path](local-proof-workflows.md#nvidia-runtime-and-local-final)
uses that stopped export and checks the target's CUDA and TensorRT settings.
The [default Media launcher](local-proof-workflows.md#default-amd64-media-admission)
qualifies the exact same-target SDK/source and compiler ancestry before shared idle-host
admission with at least 300 GiB available; stricter caller reserves remain intact.
The [default Media and Android handoffs](local-proof-workflows.md#default-media-and-android-handoffs)
bind the same-target parent and cross build environment through native export.
Actual default and NVIDIA builds and current image acceptance remain
open. Command tests compare all six profiles with independent expectations
and the real shell stage graph; they do not build ORT or run a GPU.

### Combined media factory acceptance

Use `runtime/ort_webgpu_acceptance.py` when the media proof must cover native,
GIL, free-threaded, Asyncify and JSPI together. It shares the existing media
parser, isolated native/Python replay and raw failure handling. Every selected
native prefix must have completed wheel delivery and all static WebGPU flags
enabled. The explicit expected ORT ref and full Git revision must match every
native/Python build receipt and the complete two-flavor WASM receipt before any
child starts. The WASM build configuration remains explicit.

```bash
python3 -I linux/scripts/03-media/runtime/ort_webgpu_acceptance.py \
  --prefix /usr/local/lib/onnxruntime-cpu --source-ref "$ONNXRUNTIME_VERSION" \
  --source-revision "$checked_ort_revision" \
  --gil-python /usr/local/bin/python3.15 --ft-python /usr/local/bin/python3.15t \
  --numpy-version "$PY_NUMPY_VERSION" --wasm-prefix /path/to/compiled-wasm \
  --wasm-config Release --work-dir /proof/all-media-factories
```

Use the actual preserved WASM install prefix and checked upstream revision;
neither path nor revision is inferred from a version label. Repeat `--prefix`
for every selected CPU/NVIDIA product. The existing offline NumPy policy applies.
After native/GIL/FT succeeds, the canonical WASM replay must freshly report exactly
Asyncify and JSPI, with valid factory controls and unchanged compiled products.
The entry retains WASM argv, stdout and stderr, checks the input receipts again,
then writes its overall `receipt.json`. A failure keeps the native subreceipt and
raw logs but cannot produce an overall receipt. Existing output is preserved.

Copy this entry with `ort_webgpu_media.py` and its runtime/delivery companions,
the canonical WASM/build proof scripts, WASM runtime helper and complete
`webgpu-factory-probe/` tree in their repository layout. Node must support JSPI.
Run in a bounded owned container inside each actual selected media image; a
successful replay of one image does not cover the other five target/variant
lanes. This proves factory registration and negative controls for the checked
products, not adapters, browser operation, inference, licences or final consumers.
The regression fixture uses synthetic ELF/WASM and a fake Node, so it supplies no
actual compiled-provider or image acceptance evidence.

The local default-amd64 media replay on 2026-11-12 passed all three factory
phases, including the GIL-disabled FT checks, against image index
`sha256:b6b654b62f92e5448c71a293327651016d0b915cdc4a2a6baec4006db5b82d4f`.
Evidence is retained in
`logs/test-results/webgpu-registration-20261110/media-default-amd64-20261112-2/factory-proof-4/proof.json`,
with raw status zero, checked cleanup and independent container absence. This
covers the CPU prefix in that media image; other target/variant products, WASM
execution and fresh final runtime/consumer acceptance remain open.

The 2026-11-14 ROCm amd64 Media build from Hub `8c4e13b0` rebuilt Asyncify and
JSPI after rejecting the shared output cache. The completed outer BuildKit RUN
took 1,096.6 seconds. Across all four passes, ccache recorded 1,274 hits and
245 misses among 1,519 cacheable calls. The native, GIL, FT and both Wasm factory
replays checked Media manifest
`sha256:253d1f9c807a968acc79dbcefb7c7f6aac8f2f5bf40dcf0dec3096d16e12edb7`
with ORT `6af1a932e2286d5c58166085d24c68783033edee`. The default-amd64 Media
manifest `sha256:170d74a478e32bd30811b572ed2c46120d9bbbbc0a6a88aae6e05d3b01bac447`
contains the same Wasm module and loader hashes. The combined gate passed all
five factory phases offline on that digest on 2026-11-22, including the
GIL-disabled FT check. Evidence is retained under
`logs/test-results/webgpu-registration-20261110/orchestrant-current-helper-20261122-1/static-docs-20261122-1/`.
The six-lane production rebuild, FINAL consumers and GPU parity remain open.

The preserved C API probe is built in both native CPU/NVIDIA producers before the
GIL receipt and FT reconfiguration. Its CMake project reads the core's configured
compiler, toolchain and C flags; command-line compiler overrides cannot substitute
a host compiler. The shared cache/linker resolver and configured-cache assertion
remain in the path. Required helper exports, configure, build and installation
failures stop the producer before receipt publication. Each prefix ships its
own `bin/ort-webgpu-factory-probe`, using an absolute include of its own C API
header. Compilation keeps `-Wall -Wextra -Werror`; the pinned upstream header uses
an enum expression outside ISO-pedantic C, so the project retains GNU C extensions.

The native runtime phase checks source/mode and exact core bytes, then runs that
prefix's executable against the explicit core path in a separate process. Native
`GetAvailableProviders` lists compiled providers without device enumeration: the
probe rejects legacy internal WebGPU and requires the CPU baseline. It creates
the owning environment and checks the first unregistration and exact missing-key
control, including error code. Providers, statuses, environment and loader handle
are released; a cleanup failure cannot print a successful verdict. Runtime also
requires raw success, one matching mode sentinel and unchanged core/probe bytes.
Every selected native prefix must pass. Its CMake install also preserves the Hub's
original MIT text under `share/licenses/ort-webgpu-factory-probe/LICENSE`.
Real executable fixtures use a deliberately
small fake C ABI, while a separate compile uses byte-verified official headers;
neither completes real ORT registration or the target image matrix.

### WASM static-plugin artifacts

The C++ WASM WebGPU Asyncify and JSPI flavors also select `static_plugin` and
check the first three flags ON, with external Dawn OFF for Emscripten's integrated
Dawn. They use reduced operators rather than the minimal build that pinned ORT
forbids with static plugins. The JSEP JavaScript backend retains its own path.
A failed configuration follows the existing optional-flavor policy or fails under
`ORT_WEB_REQUIRED=1`. Shared completed WASM assets use cache epoch `-wgpu4`, so
this migration cannot reuse the legacy in-tree EP binaries or the uninstrumented `-wgpu3` pool.
The cache identity also includes `ONNXRUNTIME_WASM_BUILD_TYPE` and the enabled flavor
set; completed Debug, Release and disabled-flavor assets cannot shadow each other. Both flavors use one shared driver
that preserves their original argument order and JSPI-only exception behavior.

`ort-webgpu-wasm-proof.py record` checks each flavor before the next pass clears
its CMake tree. Schema 3 binds the source ref/full revision and the configuration.
Per flavor it binds six typed mode flags, the cache digest and the exact WASM and MJS
digests. Asyncify and JSPI also bind the probe license and their runtime receipt. For
those two, `record` executes `webgpu-factory-probe/run-wasm.mjs` with the original bytes
and one thread.
The source-owned `wasm.cmake` hook defers binding the shared C probe to the real
`onnxruntime_webassembly` target, so it uses that target's compiler and C API.
An existing semicolon-separated `CMAKE_PROJECT_TOP_LEVEL_INCLUDES` value is
preserved before this hook; the two core passes retain their existing arguments.

The exported `OrtWebGpuFactoryProbe(1)` rejects the legacy compiled provider,
creates an ORT environment, unregisters its static factory once, requires the
precise missing-library failure on the second call and releases the environment.
Native builds retain their loader cleanup. The WASM entry flushes its C verdict
before returning; the Node driver requires numeric zero and actual JSPI support
for JSPI. A timeout, inner failure, missing/duplicate/wrong-mode C marker or
changed module, loader, Node executable or recipe fails. Raw child output,
status and timeout are written before a flavor receipt is accepted.

The instrumented product also carries `ort-webgpu-factory-probe.LICENSE`, the
Hub's original MIT notice. The probe companion must match the root `LICENSE`
byte-for-byte; each flavor binds the staged text, and missing, altered or linked
destinations fail. Consumers distributing these modules carry that notice with
ORT's own original notices.

The web output carries ORT's `LICENSE` and `ThirdPartyNotices.txt` from the source tree beside any wasm.
The collector skips the `*.mjs.bak` copy each loader leaves. A site stages the output with
[`stage-ort-web.py`](docs-sites.md#staging-ort-web-for-an-app).

Each flavor's runtime JSON is hash-bound to the schema-3 receipt. The CPU and
JSEP passes add their own entries. Each holds its flags, its CMake cache hash, its
wasm and its loader. Neither has a factory probe. Verify needs both core builds,
both flavors when they are on, and the five runtime and probe files. `web-wasm-cache.sh` additionally binds the full payload and eleven direct
recipe files, validates copied bytes and keeps internal cache markers out of the
delivered output. Missing/altered receipts, changed recipes and old marker-only
pools require a fresh build; nonregular trees fail before reset. These checks
trust the builder's source-to-module relation rather than authenticating it or
proving complete compiler/environment reproducibility.

For a fresh runtime replay against a receipt-bearing product directory, run
`python3 build/lib/ort-webgpu-wasm-proof.py replay --prefix <directory>
--source-ref <pin> --source-revision <full-revision> --config <configuration>`
from the ONNX build-script directory. Replay runs both flavors in separate bounded
Node processes and emits their raw result records without rewriting products.
This proves factory registration and its negative controls only; browser/device
availability, inference and complete global-runtime teardown remain separate.

For CON233's own chains, export `ORT_WEB_REQUIRED=1 ORT_WASM_WEBGPU_FLAVORS=true`.
The canonical media-stage argument builder forwards both; required build, copy and
receipt failures propagate through the outer driver. After JS staging,
`web-wasm-cache.sh --verify-delivery` replays both enabled factory modules in
separate Node processes, retains their raw result records and checks both
products and receipts again. Cached builds still run these checks.
The same mode verifies the core artifacts when flavors
are explicitly disabled. `--verify-only` remains available for receipt and
artifact inspection. Neither mode creates a cache or rebuilds products.
Start the strict AMD64 lane before foreign targets so the common host-built pool
exists; a foreign-target skip cannot seal an empty directory. The existing disk
admission and digest-pinned parent handoff rules still apply.

The prepared source at `031569f5` passes 280 Python methods, all 131 affected
actual mutations, 26 normal quality groups and 16 unchanged normal-hook samples.
Its full 42-group, 5,824-mutation Linux preflight passes 600 suites and 32,176
assertions; the successful terminal, complete mutator and independent cleanup are sealed. Earlier
failed fixtures, the surviving recipe mutation and the three quality failures
remain preserved; the accepted source proof is
`logs/test-results/webgpu-registration-20261110/webgpu-wasm-factory-20261113/source-proof.json`.
These are source and fixture results for CON233. Actual build/runtime
registration proofs, separate media rebuilds for default amd64/arm64/riscv64,
ROCm amd64 and NVIDIA amd64/arm64, and new consumer acceptance remain open.
The goal's WASM artifact proof must check both enabled WebGPU flavors; an optional
flavor dropped by the generic build policy does not complete that proof.
Existing published-image receipts do not prove this change.

## AMD source-stack invariants

Rules for the AMD source stack: MIGraphX, rocMLIR, CK and the ROCm paths. Each item is one rule.

- The AMD GPU PATH retains the inherited GNU/source-LLVM order before ROCm compiler tools. Source MIGraphX remains first. Native LLVM alternatives select the explicit source prefix. After Python setup, its executable tree wins PATH behind GNU. Incomplete tools, foreign selections, full-version mismatches and default shared-LLVM loader-cache losses fail.
- The normal AMD producer loads all seven recorded source entry libraries after shared ROCm path publication and ldconfig. Preserve selected-byte checks, fatal dependency failures and ASAN exclusion. Selected loads do not prove complete ABI, licence closure or inference.
- rocMLIR library builds keep preparation bindings in the build shell, inspect every planned C/C++ cache/compiler/toolchain binding, use memory-capped jobs and install the generated package leaf. Required archive/exports/headers and original notices precede success. Plans and payload presence do not prove linkage or binary licence closure.
- External rocMLIR consumers require exact package/API pins, the supplied archive and original headers, observable dialect/pipeline state, unchanged inputs and original notices. Host fixture proofs do not establish vendor linkage or GPU acceptance.
- Full MIGraphX source builds retain preparation scope, fresh-prefix refusal, memory-capped jobs, raw failures and unchanged source inputs. Installed manifests, native ELF identities and original notice hashes must pass before provenance is written. Copied stagers carry both notice policies and the shared ELF census reader in its relative packaging layout.
- Backend notice staging requires the selected Python pybind11 version, its unique original distribution notice and matching configured CMake package. Preserve the original text and provenance version before any receipt is written.
- Linux MIGraphX Python builds require the exact selected interpreter and pybind11 pins, paired config prefix/suffix/headers and one matching installed extension ABI. Retain both source patches in provenance. Plugin builds resolve HIP from ROCM_HOME independently of the MIGraphX source prefix and prefer the normal SDK core.
- Full MIGraphX source-stack copies carry source-stack.sh, source-archives.txt and all selected child closures. Validate every archive pin before fetching, rehash cache hits and retain every required API/SDK/build failure.
- The normal AMD image builds the complete source stack after the retained apt SDK, pins pybind11 in the selected Python and consumes the declared selected-file bundle with both compiler caches and success/failure drains. Source MIGraphX wins GPU and shipped runtime search paths.
- Actual MIGraphX parser and rocMLIR proof units require their original archives, the canonical disk probe and at least 180GiB in exact available bytes before freezing. Retain ordinary offline entrypoints, exact bounded resource profiles and cleanup. Parser builds keep two jobs/6GiB/one hour. RocMLIR builds keep four jobs/12GiB/two hours. The launcher performs no reclaim or floor override.
- rocmlirTriton preparation carries `source-rocmlir.sh` and `rocmlir-source-notices.sha256`. Preserve all vendored compiler trees, fat static/PIC targets, original notice bytes and configured cache facts. Source preparation does not prove binary licence closure. Proof workers carry `proof-cleanup.sh` and retain raw status and fatal ownership failures.
- MIGraphX CK host builds use the requirements-pinned codegen subdirectory, C++20, static/PIC output and original CK license. Generic MLIR does not replace rocmlirTriton.
- CK host consumer probes select the exact installed package and library, compare original header bytes and retain child failures. Metadata alone does not prove linkage or GPU inference.
- Native MIGraphX CMake plans share caller-array initialization and NUL argument recording. Copied CK verification entries carry their CMake/C++ project and existing shared companions.
- Carry `ort_webgpu_delivery.py`, the canonical build-proof module and `python-app-deb-depends.py` with `python_app_deb_symbols.py` and `python_app_deb_elf.py` through media/runtime copies.
- MIGraphX licence copying uses its existing file-gap helper. Keep empty-list behavior and missing-file failures visible.
- Explicit zero padding contributes to MaxPool on negative inputs. Preserve that padding and a valid CPU baseline when testing compiler folds. A pass-disable or preload diagnostic is not a shipping compiler fix. Compile original and patched passes successfully before accepting a numerical regression control.
- MIGraphX source preparation uses its requirements-pinned rocm-cmake API and absolute source-built LLVM paths. Keep all selected GPU features and reject a configuration-only receipt as image acceptance.
- Linux MIGraphX source entries carry `cli-common.sh`, `entry-common.sh` and `source-common.sh`. The parser-dependency builder also carries `source-deps.sh`, retains the original Abseil, Protobuf and utf8_range notices and checks cache, compiler, static/PIC and offline facts before building.
- The MIGraphX SDK check carries both `sdk-closure` CMake files and requires CK host, rocMLIR and the selected development packages. Ordinary MLIR metadata is not rocMLIR, vendor config variables cannot erase missing facts, and resolution is not ABI or inference acceptance.
- ROCm runtime paths keep source MIGraphX public and private lib directories before retained distro paths, follow a command-line ROCm symlink and exclude ASAN. Discovery and ordering failures must precede any configuration replacement.
- MIGraphX install manifests coalesce exact repeated CMake rows only. Retain alias, complete-tree, unique-library, native-ELF and original-notice refusals for public and private ROCm layouts.
- GPU and runtime ROCm configuration share `publish_rocm_ld_path` from `media-payloads.sh`. Keep the required source build, publication and ldconfig calls unconditional and preserve their raw failures.
- Base, toolchain and required-platform entry points carry `module-bootstrap.sh` in copied and mounted closures. Keep the per-file mounts narrow.
- - The HIP smoke requests raw device ELF with `--no-gpu-bundle-output`. Copied GPU launchers carry `gpu_source_profile.py`. An explicit alternate source requires the exact reviewed HIP, backend-install or runtime-load repair and its own complete preflight while preserving the original qualified SDK identity. Tool and documentation descendants do not inherit that production proof.
- Native source LLVM retains AMDGPU beside the configured CPU backends. Reuse checks query the installed targets. The MIGraphX stack must compile an offline HIP device object before fetching heavy dependencies. This does not prove GPU inference.
