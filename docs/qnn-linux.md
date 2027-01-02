<!-- QNN-LINUX: the Qualcomm QAIRT/QNN lane on Linux. -->

# QNN on Linux (QAIRT)

arm64-only, and **on by default since 2026-11-05**: the media stage fetches the public
"Qualcomm AI Runtime Community" zip at `QNN_SDK_VERSION` (`versions.env`) through the asset
mirror, verified against `QNN_SDK_ZIP_SHA256`. **Since 2026-11-08 the EP is Qualcomm's plugin
EP, built from its pinned fork ([The plugin EP](#the-plugin-ep)); the ORT CPU build carries no
in-tree QNN EP any more (owner decision, BACKLOG CON232).** A zip staged in `linux/qnn-sdk/` is used
instead of the download; `QNN_SDK_SOURCE=drop` restores the pre-2026-11-05 contract, where only
a staged zip turns the lane on. amd64 and riscv64 stay QNN-less on every path. The Windows lane
follows the same contract with the same zip and pin.

## Staging

For a private Windows preseed endpoint, use the [QAIRT key handoff](build-secrets.md#private-qairt-endpoint-handoff).
The encrypted endpoint exchange does not change the SDK pin or authorize a public SDK upload.
The preserved private transfer tool verifies source and remote bytes without replacing an existing object; the receiving build still uses its original SDK hash/cache gate.

Nothing to stage: `resolve_qnn_sdk` (`01-core/qnn-sdk.sh`, loaded by `media_common_init`)
downloads `softwarecenter.qualcomm.com/.../Qualcomm_AI_Runtime_Community/All/<v>/v<v>.zip`
with `download_verified_file` (asset mirror first, `QNN_SDK_ZIP_SHA256` the only gate) into
the `qnn-sdk-<arch>` cache mount every QNN-resolving media RUN carries
(`/var/cache/qnn-sdk`, `QNN_SDK_CACHE_DIR`), once per chain. The zip is ~3 GB; it never lands in
a layer. The Community zip carries every target (`aarch64-oe-linux-gcc11.2`, the Windows
`aarch64-windows-msvc`, android, the hexagon skels), so one pin serves both lanes.

The mount is `sharing=shared`. With `locked`, the onnxruntime steps waited about 30 minutes behind
litert, tvm and the app wheelhouse, which hold it for their whole build, even on amd64, where
QNN is off. So a fetch writes `qairt-<v>.zip.<pid>.part`, and only a verified download is renamed
onto the zip. A failed fetch leaves nothing behind.

The pin moves with `bump_versions.py` `spec_qnn_sdk` (the sweep `renovate-local.sh` runs):
Qualcomm's software center lists no versions, so the pin follows the zip LiteRT main builds
against (`third_party/qairt/workspace.bzl`), refuses one the center does not serve, and moves
the sha with the version; the Windows lane fetches the same zip under the same pin
([windows-cross-builds.md](windows-cross-builds.md#qnn-execution-provider-121-2026-08-24-sdk-staged--multi-framework-2026-08-29)) ([dependency-updates.md](dependency-updates.md#the-sweep-rides-the-renovate-call)).

**Licence.** The Community zip's `LICENSE.pdf` grants distribution of the Software "solely in
object code format" as part of a product and "not on a standalone basis". The arm64 image ships
only the backend `.so` files beside ORT, as the hand-staged zip did; the zip itself stays in the
cache mount. The row in `docs/third-party-licenses.md` carries `LicenseRef-Proprietary-EULA`,
TensorRT's class.

A zip in `linux/qnn-sdk/` (exactly one `*.zip`) is used instead of the download and must match
the same pin: it is an offline copy, not a way to ship other bytes. Re-pin for a different SDK
(`sha256sum <zip>` into `QNN_SDK_ZIP_SHA256`, `QNN_SDK_VERSION` to match) in the same commit.

`resolve_qnn_sdk` (`01-core/qnn-sdk.sh`) verifies the hash, extracts, and asserts
three canaries: the `include/QNN/QnnInterface.h` anchor, `libQnnCpu.so` under
`lib/${QNN_SDK_LINUX_LIBDIR}` (default `aarch64-oe-linux-gcc11.2`), and
`QNN_OP_STFT` in `QnnOpDef.h` — the QNN API 2.25+ marker ORT has needed since
1.29.

### Only our part is unpacked

The zip holds the SDK for every platform: 7.5 GB once unpacked, most of it for Windows, Android and
Python. `/tmp` is memory in the media stage, and LiteRT and TVM unpack at the same time. So
`resolve_qnn_sdk` takes only `include/`, `lib/${QNN_SDK_LINUX_LIBDIR}/`, `lib/hexagon-v*/`,
`sdk.yaml`, where the plugin EP reads the SDK's version, and the licences: about 1 GB. A zip that
lacks one of them stops the build. A build that needs another part adds its pattern there.

### One query for the runtime libraries

Staging and the CPU artifact verifier share the shallow regular-library query in
`qnn-sdk.sh`. Staging keeps its `*.so*` pattern; verification keeps `libQnn*.so`.
Nested files and symlinks do not satisfy that query. The verifier imports the
canonical helper only after detecting a QNN provider. That RUN carries a fresh,
readonly `qnn-sdk.sh` mount at `/opt/scripts/01-core/qnn-sdk.sh`; a missing export
or failed selected import fails verification. Offline fixtures test path and
failure behavior, not QNN execution on hardware.

<a id="qairt_headers_dir"></a>
## The plugin EP

Qualcomm develops the QNN EP in [onnxruntime/onnxruntime-qnn](https://github.com/onnxruntime/onnxruntime-qnn),
a fork of ONNX Runtime that builds only the plugin library and ships monthly (2.5.0 in August,
2.7.0 in October 2026: new operators, QDQ fusions, `prepare_and_load`). The in-tree "Provider
Bridge EP" still ships upstream but gets none of that. We build the fork, never its wheels or
archives (the single-source rule counts a plugin EP as ORT, and the Python 3.11 to 3.14 wheels
would not fit the image's 3.15 anyway).

- **Pins.** `ORT_QNN_EP_VERSION` (the fork's tag) and `ORT_QNN_EP_SOURCE_SHA256` (its tag tarball) in
  `versions.env`, bumped by hand together. The fork's `cmake/deps.txt` keeps upstream's SHA1 pins, as
  the in-tree ORT build's does; one of them, `ort_core`, is microsoft/onnxruntime's source at the
  version the fork was developed against (1.29.0 for 2.7.0), fetched for the EP's internal headers.
  Upstream is gone, so the build archives the verified `ORT_QNN_EP_CORE_COMMIT` locally and points
  that row at it ([source pins](onnxruntime-single-source.md#source-pins-and-fork-fallback)).
  It does not have to match the chain's ORT: compatibility is the plugin ABI (`MIN_ORT_API_VERSION`
  24, ORT ≥ 1.24.1), and the chain's 1.31 is what loads it.
- **Build** (`03-media/build/onnxruntime/build/36-build-qnn-plugin-ep.sh`, the GPU RUN of
  `Dockerfile.media`, arm64 only; other arches leave the empty tree the merge stage COPYs). The fork's
  `tools/ci_build/build.py` runs twice, `--update` then `--build`, with `--use_qnn --qnn_home <QAIRT>
  --ort_home <shim>`: `--ort_home` makes `cmake/external/onnxruntime_prebuilt.cmake` skip building ORT
  core. The shim (`qnnep_ort_home`) carries the chain's library under the names the fork's copy step
  expects (`libonnxruntime.so.<ort_core version>` included, links into `/usr/local/lib/onnxruntime-cpu`)
  and, filled between the two steps, the public headers of the fork's own `ort_core` laid out flat as a
  release package has them (`qnnep_ort_home_headers`): the EP's source uses types of the ORT it was
  developed against (`Ort::Experimental::EpContextConfig` in 1.29) and does not compile against 1.31's
  headers. Compiling against its own version's headers and loading into the chain's newer runtime is
  the plugin ABI working as designed. Three traps: the fork's `tools/python/util` imports a helper it
  no longer ships whenever `torch` is importable, so build.py runs under `python -S`; a rerun in a dirty
  build dir fails the `ort_core` patch step, so the work dir is fresh every time; and the header set
  includes a `.inc` file, so every file of the three public dirs is linked, not only `*.h`. The fork's prebuilt step
  also copies `--ort_home`'s library into its build dir, so the "no ORT core of its own" check compares bytes with the
  chain's library instead of refusing the name (the first arm64 proof chain tripped on those copies).
  Configure uses the shared retry helper for up to three attempts, ten seconds apart. All attempts and
  stderr remain in `build.log`; exhausted retries retain the command's raw status. Compilation runs once
  after successful configuration. This handles the observed GitHub HTTP 504 while fetching the fork's
  pinned `protoc` 21.12; it does not substitute the host's unrelated compiler. Offline fixtures prove
  argument boundaries, attempt limits, logs and raw failures, without executing CMake or the network.
  The suite carries its tracked Bash worker, `linux/scripts/tests/fixtures/qnn-build-driver.sh`,
  into isolated mutation mirrors so shell checks cover the worker's actual language.
- **Output.** `/usr/local/lib/onnxruntime-ep-qnn/lib/libonnxruntime_providers_qnn.so` with the QAIRT
  backends (`libQnn*.so`, the HTP skels) staged beside it by `stage_qnn_runtime`, `licenses/`
  (the fork's MIT text and ThirdPartyNotices, QAIRT's licence) and `provenance.txt` (tag, source
  sha256, QAIRT version). `ORT_QNN_EP_ROOT` names the root on arm64 and is empty elsewhere
  (`Dockerfile.package`).
- **Gates.** `verify-media-artifacts.sh onnxruntime-ep-qnn` (both exports, the HTP backend, the
  texts; a missing plugin fails arm64 and skips the others); `onnxruntime-cpu` fails a provider in
  the CPU prefix; the module's NEEDED set must be the chain's, QAIRT's or the C/C++ runtime
  (`qnnep_verify_library`, `ldd` cannot run a cross-built module); the plugin root is a census REF and its two build roots (the fork source under the work dir, the fetched
  `ort_core`) are census chain roots, since the census reads the build root out of the module's own strings
  ([single-source rule](onnxruntime-single-source.md#a-plugin-ep-built-from-an-ort-fork-is-a-chain-root));
  the wrapper's runtime probe (`check-gpu-runtime.sh`, `accel_qnn_plugin_verdict`) wants the root,
  the module, its exports and backends on arm64 and none of it elsewhere.
- **Using it.** Register once per process, select the device, pass plain options:
  `ort.register_execution_provider_library("QNNExecutionProvider", f"{root}/lib/libonnxruntime_providers_qnn.so")`,
  `so.add_provider_for_devices([d for d in ort.get_ep_devices() if d.ep_name == "QNNExecutionProvider"], {"backend_type": "htp"})`;
  run options carry the `qnn.` prefix. The consumer move is CON231 step 2's code path, shared with
  the MIGraphX plugin ([contract](consumer-image-contract.md#qualcomms-plugin-qnn-ep)).
- **GenAI** no longer inherits a QNN EP (it loaded ORT's in-tree provider); GenAI on the Hexagon is a
  separate question, not a regression anyone measured.
- **Not proven on hardware**, as the in-tree EP never was: there is no Linux Qualcomm device in the
  fleet. The Windows arm64 bundle makes the same move in `Build-OrtQnnEpFromSource.ps1`.

## `QAIRT_HEADERS_DIR` — the trap that cost a build

**Pass the directory that directly HOLDS `Qnn*.h`, i.e. `<sdk>/include/QNN` —
not `<sdk>/include`.**

Upstream's cache variable documents itself as *"Path to pre-downloaded QAIRT/QNN
headers (root containing Qnn\*.h)"* (`litert/vendors/CMakeLists.txt:20`), and
LiteRT's own vendor code includes it **bare**:

```c
#include "QnnLog.h"  // from @qairt        <- litert/vendors/qualcomm/core/common.h:13
```

It is easy to believe the include root works, because upstream *does* contain a
probe that tries `<dir>` and then `<dir>/QNN`:

```cmake
if(LITERT_ENABLE_QUALCOMM AND NOT QAIRT_HEADERS_DIR)
  ...
  foreach(_cand IN LISTS _qnn_candidates)
    if(_cand AND EXISTS "${_cand}/QnnCommon.h")
      set(QAIRT_HEADERS_DIR "${_cand}")
    elseif(_cand AND EXISTS "${_cand}/QNN/QnnCommon.h")
      set(QAIRT_HEADERS_DIR "${_cand}/QNN")
    endif()
  endforeach()
endif()
```

**That probe only runs when `QAIRT_HEADERS_DIR` is empty**, on the path where upstream downloads
the SDK itself. When we set the variable from the outside, the whole point of staging our own SDK,
the block is skipped and the value is consumed verbatim. There is no `/QNN` fallback.

Symptom when it is wrong, ~7 minutes into the LiteRT build:

```
litert/vendors/qualcomm/core/common.h:13:10: fatal error: QnnLog.h: No such file or directory
gmake[2]: *** [vendors/qualcomm/core/CMakeFiles/qnn_common.dir/build.make:79] Error 1
```

`_litert_qairt_include_dir` (`03-media/build/litert/build-litert.sh`) now builds
the path once for both the configure path and the wheel path, and **asserts
`QnnLog.h` is really there** before handing it to CMake — so a future SDK layout
change fails immediately with a clear message instead of deep inside a compile.

## The Hexagon skeletons are DSP payload

`qnn-sdk.sh` stages the backend `.so` files and the `hexagon-v<nn>/` skeleton dirs into the
ORT tree. The skeletons are Hexagon (QDSP6, ELF machine 164) objects the HTP backend uploads to
the DSP; the image's own loader never maps them. The runtime-image smoke's tree-arch gate
therefore skips `hexagon-v<nn>/` dirs, as it skips a cross toolchain's target payload, and names
a QDSP6 object anywhere else (`tree-arch.hexagon-skels-are-dsp-payload`,
`tree-arch.hexagon-filter-is-narrow`). The 2026-11-06 arm64 smoke found 107 of them under
`onnxruntime-cpu/lib/` before the filter existed.

## No staged SDK: upstream's unhashed 1.5 GB download

LiteRT's `litert/vendors/CMakeLists.txt` downloads three vendor SDKs with **no `EXPECTED_HASH`**:
QAIRT from softwarecenter.qualcomm.com (about 1.5 GB), MediaTek's NeuroPilot from AWS S3 and
Samsung's LiteCore. Since v2.5.0 each download sits behind its own switch,
`LITERT_ENABLE_QUALCOMM`, `LITERT_ENABLE_MEDIATEK` and `LITERT_ENABLE_SAMSUNG`, and
`LITERT_ENABLE_ALL_VENDORS` turns all three on by default. The whole `vendors/` directory is
added only with `LITERT_ENABLE_NPU=ON`, which the Linux lane passes only with a staged QAIRT and
which the android lane leaves at upstream's ON.

`litert_vendor_fetch_args` (`03-media/build/litert/android/litert-qairt-guard.sh`) passes
`LITERT_ENABLE_MEDIATEK=OFF` always and `LITERT_ENABLE_QUALCOMM=OFF` unless a QAIRT SDK is
staged. CMake ignores a `-D` it does not declare, so `litert_vendor_off`
(`litert-vendors-patch.sh`) first checks that the switch still guards the download, by the
`if(LITERT_ENABLE_<VENDOR> AND NOT <DIR>)` line, and a moved line fails the stage. The vendors file
itself is no longer patched. Up to v2.3.0 the QAIRT download was gated on `QAIRT_HEADERS_DIR` alone,
so the guard rewrote that line to `if(FALSE)`, and a stub header dir kept NeuroPilot off.

Other vendors stay at upstream's default. Google Tensor builds against the header LiteRT ships,
and the Arm Vulkan ML dispatch fetches its Vulkan-Headers with a SHA256. OpenVINO and Broadcom
build only when their SDK is found locally.

The guard is sourced by **both** lanes. It has to be: the android lane clones its own tree, so
the cross lane's arguments cannot cover it, which is how it went unnoticed until backlog YA. It
sits under `android/` because `Dockerfile.android` COPYs only that directory, the same constraint
that put `litert-eigen-fetch.sh` there.

The android lane can never have a staged SDK anyway: the only zip this repo takes is the **Linux**
`aarch64-oe-linux-gcc11.2` build, the wrong ABI for android. So its Qualcomm switch is always off.

## The Samsung Exynos dispatch is off

The android LiteRT build compiles LiteRT's Samsung Exynos NPU dispatch against
Samsung's AI LiteCore headers, pinned as `LITECORE_VERSION` and `LITECORE_SHA256`.
Samsung's portal answers HTTP 403 for that archive, even to a logged-in account,
and neither the asset mirror nor a build host holds a copy. So the owner approved
a temporary exception: `LITERT_SAMSUNG_DISPATCH=0` in `versions.env`. The
re-enable item is in `BACKLOG.md`. `Dockerfile.android` and the `:latest-android`
add-on's `Dockerfile.android-addon` both forward the switch as an ARG and an ENV.

At 0, `03-media/build/litert/android/litert-samsung-dispatch.sh` fetches nothing and
passes `LITERT_ENABLE_SAMSUNG=OFF`, after `litert_vendor_off` checks that the switch still gates
upstream's unhashed LiteCore download. Since v2.5.0 that one switch is enough: no stub header dir,
and no patch of upstream's force-enable, which v2.5.0 removed. The stage logs an INFO line that the
dispatch is off. After configure, the stage fails if the build graph still holds
`libLiteRtDispatch_Samsung.so`.

The image never shipped that library: upstream gives it no install rule. So no
smoke or parity row names it, and the configure check is where the switch shows.
The cross lane passes `LITERT_ENABLE_SAMSUNG=OFF` too, whatever the switch says: GCC 16 ICEs on
the vendor code there, and no image ships its SDK header.

At 1, the stage fetches the archive through `download_verified_file` and passes
`LITERT_ENABLE_SAMSUNG=ON` with the extracted headers; any failure stops it. The message says
whether the download or the checksum failed.

To turn the dispatch back on:

1. Put `ai-litecore-ubuntu2404-v<LITECORE_VERSION>.tar.gz` into the asset mirror
   under `<LITECORE_SHA256>/`, the layout
   [the asset mirror](linux-cross-builds.md#the-asset-mirror) reads. Or
   wait until Samsung serves it again.
2. Set `LITERT_SAMSUNG_DISPATCH=1` in `versions.env` and run
   `python3 docs/scripts/sync_versions.py --write`.
3. Rebuild the android stage. Its configure check then requires the library.

## What is real, and what was invented

Windows #154 established that `TFLITE_ENABLE_QNN`, `USE_QNN` and
`IREE_TARGET_BACKEND_QNN` are **not upstream options**. CMake drops an undeclared
`-D` silently and exits 0, so all three logged success and did nothing. TVM and
IREE have no Qualcomm path at all.

| framework | real switch | state |
|---|---|---|
| onnxruntime | `onnxruntime_USE_QNN` | real, validated |
| LiteRT | `LITERT_ENABLE_QUALCOMM` with `LITERT_ENABLE_NPU`, and `QAIRT_HEADERS_DIR` for the headers | real, validated |
| TVM | — | no Qualcomm path; flag removed |
| IREE | — | no Qualcomm path; flag removed |

## Validation, 2026-09-03 (media-arm64, real v2.49.0.260730 staged)

* `QNN: SDK zip SHA256 verified (QNN_SDK_ZIP_SHA256)` — the existing pin
  validated the staged zip; no re-pin was needed.
* ORT: `Built target onnxruntime_providers_qnn` →
  `libonnxruntime_providers_qnn.so` linked.
* **The staged libs land.** 45 `libQnn*.so` were copied into
  `onnxruntime/capi` and into the wheel — the full backend set: HTP stubs for
  V68/V69/V73/V75/V79/V81, LPAI, DSP, GPU, `libQnnSystem.so`,
  `libQnnSaver.so`, and `libQnnTFLiteDelegate.so` on the LiteRT side.
* LiteRT: `Qualcomm dispatch ON`, with `LITERT_ENABLE_NPU=ON`.
* **First run FAILED** at `qnn_common` on the `QAIRT_HEADERS_DIR` trap above —
  which is exactly what this validation existed to find. Fixed, then re-run.
