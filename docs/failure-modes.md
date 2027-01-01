<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Common failure modes — symptom lookup

The sections below moved to topic pages. Each heading stays here as a pointer, so links still resolve.

## riscv64 free-threaded Meson probe cannot run

Moved to [the uv cache seed loader path](riscv64-uv-cache-seed.md#cause).

The Windows notes are on eight pages:

- [Windows failures](windows-failures.md): Stevedore, networking and buildkitd
- [The layer store](windows-layer-failures.md)
- [Stalled steps and unreadable files](windows-stall-failures.md)
- [GPU SDKs and ML runtimes](windows-gpu-ml-failures.md)
- [Media, GStreamer and WebRTC](windows-media-failures.md)
- [arm64, riscv64 and cross builds](windows-cross-failures.md)
- [Compile, link and sccache](windows-compile-failures.md)
- [Scripts, CI and fetches](windows-script-failures.md)

## Forgejo mirror refuses a history: `gitmodulesUrl: disallowed submodule url`

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#forgejo-mirror-refuses-a-history-gitmodulesurl-disallowed-submodule-url).

## Rootless container cannot write a bind mount: `Permission denied`

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#rootless-container-cannot-write-a-bind-mount-permission-denied).

## nerdctl logs `failed to stop unit <id>.timer` and `force cleanup timed out for container`

See [Local runs under a rootless engine](rootless-container-runs.md#the-session-bus-is-hidden-from-nerdctl).

## OpenCV CUDA configure: `CUDA_CUDA_LIBRARY (ADVANCED)` linked by `opencv_cudacodec` is NOTFOUND

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#opencv-cuda-configure-cuda_cuda_library-advanced-linked-by-opencv_cudacodec-is-notfound).

## A download by artifact ID right after its upload finds the run's other artifacts

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#a-download-by-artifact-id-right-after-its-upload-finds-the-runs-other-artifacts).

## ONNX Runtime clone asks for a GitHub username

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#onnx-runtime-clone-asks-for-a-github-username).

## Consumer pattern limits flag the native plugin header's status helper

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#consumer-pattern-limits-flag-the-native-plugin-headers-status-helper).

## Workflow lint identifies an independent source copy as editor

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#workflow-lint-identifies-an-independent-source-copy-as-editor).

## Torch stage: `verify_ort_profile.py is missing ... check out the hub submodule before building`

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#torch-stage-verify_ort_profilepy-is-missing--check-out-the-hub-submodule-before-building).

## Windows media merge: `a merge would leave a mixed install; pin one version`

Moved to [Windows failures](windows-failures.md#windows-media-merge-a-merge-would-leave-a-mixed-install-pin-one-version).

## Local Docker-loaded GPU image does not resolve by repository@digest

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#local-docker-loaded-gpu-image-does-not-resolve-by-repositorydigest).

## MIGraphX core cannot find ROCm SQLite

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#migraphx-core-cannot-find-rocm-sqlite).

## MIGraphX install refused: Repeated normalized install path

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#migraphx-install-refused-repeated-normalized-install-path).

## Compiler planner refuses a fourth OCI transport delta

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#compiler-planner-refuses-a-fourth-oci-transport-delta).

## Early HIP compilation succeeds but ELF inspection fails

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#early-hip-compilation-succeeds-but-elf-inspection-fails).

## Linux HIP rejects amdgpu-internalize-symbols

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#linux-hip-rejects-amdgpu-internalize-symbols).

## Live configure snapshot refuses changing inputs

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#live-configure-snapshot-refuses-changing-inputs).

## Unchanged compiler inputs still rebuild after changing the local cache namespace

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#unchanged-compiler-inputs-still-rebuild-after-changing-the-local-cache-namespace).

## Cache diagnostic fixture inherits the capture socket

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#cache-diagnostic-fixture-inherits-the-capture-socket).

## Live compiler-cache reader rejects a changed log inode

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#live-compiler-cache-reader-rejects-a-changed-log-inode).

## Ordinary GPU launch refuses its SDK parent

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#ordinary-gpu-launch-refuses-its-sdk-parent).

## Stevedore delegation reports no such image or an unknown task instance

Moved to [Windows failures](windows-failures.md#stevedore-delegation-reports-no-such-image-or-an-unknown-task-instance).

## Stevedore preview reports Container status is unknown for a created container

Moved to [Windows failures](windows-failures.md#stevedore-preview-reports-container-status-is-unknown-for-a-created-container).

## Docker's daemon refuses `D:\docker` with `windowsfilter is on an ReFS volume`

Moved to [Windows failures](windows-failures.md#dockers-daemon-refuses-ddocker-with-windowsfilter-is-on-an-refs-volume).

## Windows GenAI clone reports repository not found after three attempts

Moved to [Windows failures](windows-failures.md#windows-genai-clone-reports-repository-not-found-after-three-attempts).

## cuDNN link/run skips despite installed SDK files

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#cudnn-linkrun-skips-despite-installed-sdk-files).

## Doc-link mutation baselines fail when host TMPDIR sits under repository logs

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#doc-link-mutation-baselines-fail-when-host-tmpdir-sits-under-repository-logs).

## probe-sccache reports NOCACHE despite recorded cache hits and misses

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#probe-sccache-reports-nocache-despite-recorded-cache-hits-and-misses).

## A BuildKit step is silent for 134 s, or a multiple of it

On this host a connection to a closed local port hangs in a BuildKit RUN until TCP gives up, instead of being refused. Ask
sccache for statistics only in a step that compiled, and give any other local probe its own short timeout.

## A compiling RUN fails with `sccache-s3-check| FAIL`

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#a-compiling-run-fails-with-sccache-s3-check-fail).

## A retained Linux image inspects successfully, but the parser unit says image not available

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#a-retained-linux-image-inspects-successfully-but-the-parser-unit-says-image-not-available).

## Media finalization requires a WebGPU receipt for a skipped GPU build

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#media-finalization-requires-a-webgpu-receipt-for-a-skipped-gpu-build).

## A native child returns ECHILD while running under Dart

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#a-native-child-returns-echild-while-running-under-dart).

## systemd expands a Bash array before starting a detector

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#systemd-expands-a-bash-array-before-starting-a-detector).

## A timed-out container starter leaves the detector running

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#a-timed-out-container-starter-leaves-the-detector-running).

## ARM64 onnxinference crashes after requesting an unavailable ORT API

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#arm64-onnxinference-crashes-after-requesting-an-unavailable-ort-api).

## ARM64 CTest discovery ends with `LeakSanitizer has encountered a fatal error`

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#arm64-ctest-discovery-ends-with-leaksanitizer-has-encountered-a-fatal-error).

## TensorRT protobuf compiler-option scope is not verified

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#tensorrt-protobuf-compiler-option-scope-is-not-verified).

## ARM64 TensorRT nvcc rejects `--target=aarch64-linux-gnu`

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#arm64-tensorrt-nvcc-rejects---targetaarch64-linux-gnu).

## MIGraphX sessions fail ASan with `new-delete-type-mismatch`

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#migraphx-sessions-fail-asan-with-new-delete-type-mismatch).

## MIGraphX factory teardown leaks its kernel registry

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#migraphx-factory-teardown-leaks-its-kernel-registry).

## CUDA sccache repeats report `multiple input files`

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#cuda-sccache-repeats-report-multiple-input-files).

## The rocm torch sees the GPU, then fails with `hipErrorInvalidImage`

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#the-rocm-torch-sees-the-gpu-then-fails-with-hiperrorinvalidimage).

## A cross-built plugin passes closure despite `ldd: not a dynamic executable`

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#a-cross-built-plugin-passes-closure-despite-ldd-not-a-dynamic-executable).

## TensorRT plugin reports throws with exceptions disabled

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#tensorrt-plugin-reports-throws-with-exceptions-disabled).

## Contents


**Linux and cross-lane**

- [Interrupted test run leaves a child alive](linux-cross-failures.md#interrupted-test-run-leaves-a-child-alive)
- [A reaping fixture's runner tree lives on under PID 1](linux-cross-failures.md#a-reaping-fixtures-runner-tree-lives-on-under-pid-1)
- [`exec format error` on a foreign-arch build](linux-cross-failures.md#exec-format-error-on-a-foreign-arch-build)
- [`rustup-init script does not match pinned RUSTUP_INIT_SHA256`](linux-cross-failures.md#rustup-init-script-does-not-match-pinned-rustup_init_sha256)
- [`no space left on device`](linux-cross-failures.md#no-space-left-on-device)
- [`No space left on device` in a Windows RUN while the host has space](linux-cross-failures.md#no-space-left-on-device-in-a-windows-run-while-the-host-has-space)
- [`env: 'vpython3': No such file or directory` in the riscv64 engine checkout](linux-cross-failures.md#env-vpython3-no-such-file-or-directory-in-the-riscv64-engine-checkout)
- [Stale downstream images](linux-cross-failures.md#stale-downstream-images)
- [`no active session` / `grpc: the client connection is closing` mid-chain](linux-cross-failures.md#no-active-session--grpc-the-client-connection-is-closing-mid-chain)
- [`registry_pin_ref` fails on a fresh push](linux-cross-failures.md#registry_pin_ref-fails-on-a-fresh-push)
- [`has no linux/amd64 child`](addon-images.md#has-no-linuxamd64-child)
- [`installer_pin_defaults: command not found` in an add-on](addon-images.md#installer_pin_defaults-command-not-found)
- [Terminal freeze during a long build](linux-cross-failures.md#terminal-freeze-during-a-long-build)
- [cerbero's `vvdec` compiles nothing for 30 minutes](sccache-standard.md#traps)
- [LiteRT configure: `fatal: expected flush after ref listing`](linux-cross-failures.md#litert-configure-fatal-expected-flush-after-ref-listing)
- [LiteRT wheel: `'tensorflow/python/lib/core/pybind11_lib.h' file not found`](linux-cross-failures.md#litert-wheel-tensorflowpythonlibcorepybind11_libh-file-not-found)
- [`logging.sh: line NNN: action: unbound variable` instead of the real error](linux-cross-failures.md#loggingsh-line-nnn-action-unbound-variable-instead-of-the-real-error)
- [A fault-injection test passes and proves nothing (`grep` is ugrep)](linux-cross-failures.md#a-fault-injection-test-passes-and-proves-nothing-grep-is-ugrep)
- [Shared harness mutations fail with `xdg-open` on batch fixtures](linux-cross-failures.md#shared-harness-mutations-fail-with-xdg-open-on-batch-fixtures)
- [`GENAI-BIND SKIP` reported green while the native binding is broken](linux-cross-failures.md#genai-bind-skip-reported-green-while-the-native-binding-is-broken)
- [The documented `GENAI_ALLOW_RISCV64` back-out does not reach the smoke](linux-cross-failures.md#the-documented-genai_allow_riscv64-back-out-does-not-reach-the-smoke)
- [An unresolved `NEEDED` in a library that nothing scans](linux-cross-failures.md#an-unresolved-needed-in-a-library-that-nothing-scans)
- [A prune step deletes the wheel a later step requires](linux-cross-failures.md#a-prune-step-deletes-the-wheel-a-later-step-requires)
- [The disk guard aims at the wrong number](linux-cross-failures.md#the-disk-guard-aims-at-the-wrong-number)
- [The cross-sbsa packages vanish between the repo RUN and the install](linux-cross-failures.md#the-cross-sbsa-packages-vanish-between-the-repo-run-and-the-install)
- [`BROKEN lib/gst-plugins/libgstnvvideoconvert.so -> libnvbufsurface.so.1.0.0` on the arm64 package stage](linux-cross-failures.md#broken-libgst-pluginslibgstnvvideoconvertso---libnvbufsurfaceso100-on-the-arm64-package-stage)
- [`no GStreamer plugin directory at /opt/gstreamer/lib/aarch64-linux-gnu/gstreamer-1.0`](linux-cross-failures.md#no-gstreamer-plugin-directory-at-optgstreamerlibaarch64-linux-gnugstreamer-10)
- [`zconf.h: No such file or directory` in civetweb under the SBSA DeepStream build](linux-cross-failures.md#zconfh-no-such-file-or-directory-in-civetweb-under-the-sbsa-deepstream-build)
- [A renamed or dropped distro package kills a stage hours in](linux-cross-failures.md#a-renamed-or-dropped-distro-package-kills-a-stage-hours-in)
- [apt: `libc6:i386` install is unsatisfiable after an archive/ports drift](linux-cross-failures.md#apt-libc6i386-install-is-unsatisfiable-after-an-archiveports-drift)
- [Windows CPython zlib-ng loses AVX-512 features](linux-cross-failures.md#windows-cpython-zlib-ng-loses-avx-512-features)
- [A from-source CPython silently drops an extension module](linux-cross-failures.md#a-from-source-cpython-silently-drops-an-extension-module)
- [`Could not run sizeof test binary`](linux-cross-failures.md#could-not-run-sizeof-test-binary)
- [The delete guard denies its own legitimate work](linux-cross-failures.md#the-delete-guard-denies-its-own-legitimate-work)
- [OpenCV: `std::complex` breaks on a shadowed `complex.h`](linux-cross-failures.md#opencv-stdcomplex-breaks-on-a-shadowed-complexh)
- [A smoke that never passed and always excused itself](linux-cross-failures.md#a-smoke-that-never-passed-and-always-excused-itself)
- [A trailing conditional fails the whole script](linux-cross-failures.md#a-trailing-conditional-fails-the-whole-script)
- [The copied Rust toolchain is the builder's arch](linux-cross-failures.md#the-copied-rust-toolchain-is-the-builders-arch)
- [A packaging script dies with no message](linux-cross-failures.md#a-packaging-script-dies-with-no-message)
- [A dry-run timer hangs after its command finished](linux-cross-failures.md#a-dry-run-timer-hangs-after-its-command-finished)
- [A callee invoked in an `if !` condition runs with errexit off](linux-cross-failures.md#a-callee-invoked-in-an-if--condition-runs-with-errexit-off)
- [A checksum probe that cannot reach the server reads as "nothing to verify"](linux-cross-failures.md#a-checksum-probe-that-cannot-reach-the-server-reads-as-nothing-to-verify)
- [A soname with no map entry is resolved by an `apt-cache` prefix guess](linux-cross-failures.md#a-soname-with-no-map-entry-is-resolved-by-an-apt-cache-prefix-guess)
- [The NVIDIA apt keyring 404s on `ubunturesolute`](linux-cross-failures.md#the-nvidia-apt-keyring-404s-on-ubunturesolute)
- [apt `gpgv` exits 111 after a `COPY --link` into `/tmp`](linux-cross-failures.md#apt-gpgv-exits-111-after-a-copy---link-into-tmp)
- [nvcc rejects the image's GCC 16](linux-cross-failures.md#nvcc-rejects-the-images-gcc-16)
- [A CUDA compile is `Killed` though average memory looked fine](linux-cross-failures.md#a-cuda-compile-is-killed-though-average-memory-looked-fine)
- [GCC 16.2 segfaults in a module unit's constructor over a `std::span` member](linux-cross-failures.md#gcc-162-segfaults-in-a-module-units-constructor-over-a-stdspan-member)
- [Every ASan GPU test leaks under `setup_loader_term_phys_devs` on a new runner image](linux-cross-failures.md#every-asan-gpu-test-leaks-under-setup_loader_term_phys_devs-on-a-new-runner-image)
- [An exception through std::call_once segfaults in libunwind](linux-cross-failures.md#an-exception-through-stdcall_once-segfaults-in-libunwind)
- [A Flutter 3.50 Linux app aborts at its first C++ exception](linux-cross-failures.md#a-flutter-350-linux-app-aborts-at-its-first-c-exception)
- [A Linux AMD package returns fewer, drifting detections on MIGraphX](linux-cross-failures.md#a-linux-amd-package-returns-fewer-drifting-detections-on-migraphx)
- [lavapipe segfaults building an acceleration structure on arm64](linux-cross-failures.md#lavapipe-segfaults-building-an-acceleration-structure-on-arm64)
- [llvmpipe segfaults at one vector width on a shader cache another width wrote](linux-cross-failures.md#llvmpipe-segfaults-at-one-vector-width-on-a-shader-cache-another-width-wrote)
- [Headless Chrome prints nothing under qemu-user](linux-cross-failures.md#headless-chrome-prints-nothing-under-qemu-user)
- [Chrome stops with `No usable sandbox!`](linux-cross-failures.md#chrome-stops-with-no-usable-sandbox)
- [An arm64 app dies in `ndk_translation` on an API 30 emulator](linux-cross-failures.md#an-arm64-app-dies-in-ndk_translation-on-an-api-30-emulator)
- [The Vulkan variables name an arch-specific SDK dir](linux-cross-failures.md#vulkan-env-names-an-arch-specific-sdk-dir)
- [A lane's `ARCH` arrives as `x86_64`](linux-cross-failures.md#a-lanes-arch-arrives-as-x86_64)
- [A command dies with `Illegal instruction` on amd64](linux-cross-failures.md#a-command-dies-with-illegal-instruction-on-amd64)
- [The core registry blacklists `libgstvalidatessim.so`](linux-cross-failures.md#the-core-registry-blacklists-libgstvalidatessimso)
- [GStreamer scan reports UNKNOWN after Broken pipe](linux-cross-failures.md#gstreamer-scan-reports-unknown-after-broken-pipe)
- [DeepStream: `nvstreammux` stops the pipeline with `reason error (-5)` and no message](linux-cross-failures.md#deepstream-nvstreammux-stops-the-pipeline-with-reason-error--5-and-no-message)
- [DeepStream: `Unable to load library: libnvinfer_builder_resource_sm75.so.10.16.1`](linux-cross-failures.md#deepstream-unable-to-load-library-libnvinfer_builder_resource_sm75so10161)
- [DeepStream: `nvv4l2decoder`: `/dev/nvidia0` "isn't a v4l2 driver"](linux-cross-failures.md#deepstream-nvv4l2decoder-devnvidia0-isnt-a-v4l2-driver)
- [A no-push wrapper build cannot find its own android image](linux-cross-failures.md#a-no-push-wrapper-build-cannot-find-its-own-android-image)
- [The torch RUN idles for minutes before `uv venv`](linux-cross-failures.md#the-torch-run-idles-for-minutes-before-uv-venv)
- [`RUNTIME_WHEELS_SOURCE=export` stops a runtime lane](linux-cross-failures.md#runtime_wheels_sourceexport-stops-a-runtime-lane)
- [A GPU venv ships two onnxruntime distributions](linux-cross-failures.md#a-gpu-venv-ships-two-onnxruntime-distributions)
- [The torch stage fails with `ORT-CENSUS FAIL`](linux-cross-failures.md#the-torch-stage-fails-with-ort-census-fail)
- [The torch stage fails with `CHAIN-WHEEL FAIL`](linux-cross-failures.md#the-torch-stage-fails-with-chain-wheel-fail)
- [A build or smoke stops on an ONNX Runtime that is not the chain's](linux-cross-failures.md#a-build-or-smoke-stops-on-an-onnx-runtime-that-is-not-the-chains)
- [The compiler stage selects distro Clang after building the pinned release](linux-cross-failures.md#the-compiler-stage-selects-distro-clang-after-building-the-pinned-release)
- [Source Clang works but the default LLVM soname still selects the distro](linux-cross-failures.md#source-clang-works-but-the-default-llvm-soname-still-selects-the-distro)
- [Native LLVM utilities remain on the distro after Clang selection is fixed](linux-cross-failures.md#native-llvm-utilities-remain-on-the-distro-after-clang-selection-is-fixed)
- [The wrapper smoke fails `clang --version` after a partial rebuild](linux-cross-failures.md#the-wrapper-smoke-fails-clang---version-after-a-partial-rebuild)
- [`fatal error: sanitizer/common_interface_defs.h: No such file or directory` on arm64/riscv64](linux-cross-failures.md#fatal-error-sanitizercommon_interface_defsh-no-such-file-or-directory-on-arm64riscv64)
- [A Jetson GPU container sees no GPU](linux-cross-failures.md#a-jetson-gpu-container-sees-no-gpu)
- [A USB camera delivers half its frame rate](linux-cross-failures.md#a-usb-camera-delivers-half-its-frame-rate)
- [A push leaves the repo bare: `core.bare and core.worktree do not make sense`](linux-cross-failures.md#a-push-leaves-the-repo-bare-corebare-and-coreworktree-do-not-make-sense)
- [A cross-built Rust tool links the build host's libbz2](linux-cross-failures.md#a-cross-built-rust-tool-links-the-build-hosts-libbz2)
- [Native Rust/Dart fixture compilation fails inside sccache](linux-cross-failures.md#native-rustdart-fixture-compilation-fails-inside-sccache)
- [HailoRT's configure is slow while the cache looks healthy](linux-cross-failures.md#hailorts-configure-is-slow-while-the-cache-looks-healthy)
- [`sccache-evict.service` fails with `sort: write failed: 'standard output': Broken pipe`](linux-cross-failures.md#sccache-evictservice-fails-with-sort-write-failed-standard-output-broken-pipe)
- [`sccache-evict` warns `no reads recorded from Garage's request log`](linux-cross-failures.md#sccache-evict-warns-no-reads-recorded-from-garages-request-log)
- [`Using ccache: /usr/bin/ccache` in a build that should use sccache](linux-cross-failures.md#using-ccache-usrbinccache-in-a-build-that-should-use-sccache)
- [Cerbero: `Checksum for … spandsp-0.0.6.tar.gz is 'eed29aa6…'`](linux-cross-failures.md#cerbero-checksum-for--spandsp-006targz-is-eed29aa6)
- [Cerbero: a fetch hangs for hours on a stalled mirror](linux-cross-failures.md#cerbero-a-fetch-hangs-for-hours-on-a-stalled-mirror)
- [Cerbero: a checksum fails once](linux-cross-failures.md#cerbero-a-checksum-fails-once)
- [`import hailo_platform` fails: `_pyhailort` is a 4 KB module](linux-cross-failures.md#import-hailo_platform-fails-_pyhailort-is-a-4-kb-module)
- [`cmake --list-presets`: `Unrecognized "version" field`](linux-cross-failures.md#cmake---list-presets-unrecognized-version-field)
- [`cmake --preset`: `File not found` for `KataglyphisPresets.json`](linux-cross-failures.md#cmake---preset-file-not-found-for-kataglyphispresetsjson)
- [`set: pipefail\r: invalid option name`](linux-cross-failures.md#set-pipefailr-invalid-option-name)
- [A Flutter web app's `/icons/` 404 on Apache](linux-cross-failures.md#a-flutter-web-apps-icons-404-on-apache)
- [Emoji draw as empty boxes on a self-hosted Flutter web app](linux-cross-failures.md#emoji-draw-as-empty-boxes-on-a-self-hosted-flutter-web-app)

- [`$cdb` is unset during a manual LSM handle scan](windows-compile-failures.md#cdb-is-unset-during-a-manual-lsm-handle-scan)

**Windows: the layer store (hcsshim)**

- [`hcsshim::ActivateLayer 0x20` on an AMD Radeon host](windows-layer-failures.md#hcsshimactivatelayer-0x20-on-an-amd-radeon-host)
- [`ExportLayer 0x3`, spawn flakes, `ExportLayer 0x70` — disk exhaustion in costume](windows-layer-failures.md#exportlayer-0x3-spawn-flakes-exportlayer-0x70--disk-exhaustion-in-costume)
- [`ExportLayer 0x3` at finalize of a heavy media layer, disk is fine](windows-layer-failures.md#exportlayer-0x3-at-finalize-of-a-heavy-media-layer-disk-is-fine)
- [Every RUN step reports `DONE 2841.2s` — the same number, whatever it runs](windows-stall-failures.md#every-run-step-reports-done-28412s--the-same-number-whatever-it-runs)
- [`hcsshim::ActivateLayer failed (0x20)` during build](windows-layer-failures.md#hcsshimactivatelayer-failed-0x20-during-build)
- [`ActivateLayer 0x20 "file used by another process"` on commit](windows-layer-failures.md#activatelayer-0x20-file-used-by-another-process-on-commit)
- [`ImportLayer ... (0xb7) "already exists"` — deterministic, burns the retry budget](windows-layer-failures.md#importlayer--0xb7-already-exists--deterministic-burns-the-retry-budget)
- [`ImportLayer ... (0xb7)` on the SAME chain-IDs across retries](windows-layer-failures.md#importlayer--0xb7-on-the-same-chain-ids-across-retries)
- [`failed to reimport snapshot` / `failed to write compressed diff` — the hcs-temp flake family](windows-layer-failures.md#failed-to-reimport-snapshot--failed-to-write-compressed-diff--the-hcs-temp-flake-family)
- [Finalize dies `unknown stream ID 9` on a Windows Update `.msu`](windows-layer-failures.md#finalize-dies-unknown-stream-id-9-on-a-windows-update-msu)
- [`exporting layers` prints nothing for 20+ minutes](windows-layer-failures.md#exporting-layers-prints-nothing-for-20-minutes)
- [A stage fails instantly with `exit code: 1` and zero container output](windows-stall-failures.md#a-stage-fails-instantly-with-exit-code-1-and-zero-container-output)
- [A Python module imports nowhere though its distribution is installed](windows-stall-failures.md#a-python-module-imports-nowhere-though-its-distribution-is-installed)

**Windows: container networking**

- [`Could not resolve host: github.com` seconds into the first downloading RUN](windows-failures.md#could-not-resolve-host-githubcom-seconds-into-the-first-downloading-run)
- [`The remote name could not be resolved` — CNI nat subnet drift](windows-failures.md#the-remote-name-could-not-be-resolved--cni-nat-subnet-drift)
- [nerdctl DNS failure in build](windows-failures.md#nerdctl-dns-failure-in-build)
- [`nerdctl pull` hangs in WSL without an error](windows-failures.md#an-image-pull-hangs-before-the-first-byte)

**Windows: buildkitd and the store**

- [A BK compile step freezes silently after `[output clipped, log limit 2MiB reached]`](windows-failures.md#a-bk-compile-step-freezes-silently-after-output-clipped-log-limit-2mib-reached)
- [`buildctl prune` returns `Total: 0B` no matter what you pass](windows-failures.md#buildctl-prune-returns-total-0b-no-matter-what-you-pass)
- [`buildctl` local export dies `file already closed` on a Windows rootfs](windows-failures.md#buildctl-local-export-dies-file-already-closed-on-a-windows-rootfs)

**Windows: Stevedore and the docker service**

- [`cannot access containerd socket ... Zugriff verweigert` (non-admin)](windows-failures.md#cannot-access-containerd-socket--zugriff-verweigert-non-admin)
- [`runtime "com.docker.hcsshim.v1" binary not installed`](windows-failures.md#runtime-comdockerhcsshimv1-binary-not-installed)
- [`failed to create TTRPC connection`](windows-failures.md#failed-to-create-ttrpc-connection)
- [Stevedore service won't start (1053 timeout)](windows-failures.md#stevedore-service-wont-start-1053-timeout)
- [`error getting credentials - err: exit status 1`](windows-failures.md#error-getting-credentials---err-exit-status-1)
- [`failed to extract layer ... failed to find link target` pulling servercore](windows-failures.md#failed-to-extract-layer--failed-to-find-link-target-pulling-servercore)

**Windows: build content and toolchain**

- [`No match was found` for Pester or PSScriptAnalyzer in Windows CI](windows-script-failures.md#no-match-was-found-for-pester-or-psscriptanalyzer-in-windows-ci)
- [`fatal: remote helper 'https' aborted session` during Windows CI checkout](windows-script-failures.md#fatal-remote-helper-https-aborted-session-during-windows-ci-checkout)
- [Windows media build crawls; `Building with ninja -j2`](windows-media-failures.md#windows-media-build-crawls-building-with-ninja--j2)
- [Rust smoke test: "rustup could not choose a version of cargo/rustc"](windows-script-failures.md#rust-smoke-test-rustup-could-not-choose-a-version-of-cargorustc)
- [A GitLab download "succeeds" with HTTP 200 but is a few KB](windows-media-failures.md#a-gitlab-download-succeeds-with-http-200-but-is-a-few-kb)
- [`TVM: llvm-config.exe not found on PATH`](windows-gpu-ml-failures.md#tvm-llvm-configexe-not-found-on-path)
- [`TVM ROCm spike: C:\llvm-patched\bin\llvm-config.exe has no AMDGPU target`](windows-gpu-ml-failures.md#tvm-rocm-spike-cllvm-patchedbinllvm-configexe-has-no-amdgpu-target)
- [`TVM: no member named 'matchIntrinsicSignature' in namespace 'llvm::Intrinsic'`](windows-gpu-ml-failures.md#tvm-no-member-named-matchintrinsicsignature-in-namespace-llvmintrinsic)
- [`lld-link: error: undefined symbol` for template instantiations after a green compile](windows-compile-failures.md#lld-link-error-undefined-symbol-for-template-instantiations-after-a-green-compile)
- [meson cross: `Summary section 'Build environment' already have key 'host cpu'`, then `Subproject "subprojects/glib" required but not found`](windows-media-failures.md#meson-cross-summary-section-build-environment-already-have-key-host-cpu-then-subproject-subprojectsglib-required-but-not-found)
- [Windows base: scoop cannot install a pinned tool, 404 on the installer](windows-script-failures.md#windows-base-scoop-cannot-install-a-pinned-tool-404-on-the-installer)
- [AArch64 cross compile aborts with `error: fixup value out of range`](windows-cross-failures.md#aarch64-cross-compile-aborts-with-error-fixup-value-out-of-range)
- [A source build produces UNPATCHED sources and says `SKIP: ... (already applied)`](windows-script-failures.md#a-source-build-produces-unpatched-sources-and-says-skip--already-applied)
- [`atlbase.h` not found when building LLVM in the container](windows-compile-failures.md#atlbaseh-not-found-when-building-llvm-in-the-container)
- [A build script dies with `The term ... is not recognized`, in the container only](windows-script-failures.md#a-build-script-dies-with-the-term--is-not-recognized-in-the-container-only)
- [`Test-Elevated` is not recognized during host lavapipe setup](windows-script-failures.md#test-elevated-is-not-recognized-during-host-lavapipe-setup)
- [A consumer's CMake says clang-cl "is not able to compile a simple test program"](windows-compile-failures.md#a-consumers-cmake-says-clang-cl-is-not-able-to-compile-a-simple-test-program)
- [CodeQL `database create` hangs for hours at near-zero CPU](windows-script-failures.md#codeql-database-create-hangs-for-hours-at-near-zero-cpu)
- [A Windows chain stops in seconds at `[bk:publish-gate:bk-windows-…]`](windows-script-failures.md#a-windows-chain-stops-in-seconds-at-bkpublish-gatebk-windows-)
- [A declaration that masks its command's exit status](windows-script-failures.md#a-declaration-that-masks-its-commands-exit-status)
- [RV1-FREETYPE: riscv64 OpenCV freetype/harfbuzz](windows-cross-failures.md#rv1-freetype-riscv64-opencv-freetypeharfbuzz)
- [A half-fetched dependency that every retry inherits](windows-script-failures.md#a-half-fetched-dependency-that-every-retry-inherits)
- [RVV changed what the optimizer can prove](windows-cross-failures.md#rvv-changed-what-the-optimizer-can-prove)
- [`webrtcbin`'s action signals never reply; `ffi_prep_cif` returns `FFI_BAD_TYPEDEF`](windows-media-failures.md#webrtcbins-action-signals-never-reply-ffi_prep_cif-returns-ffi_bad_typedef)
- [`dtlsconnection ... unexpected eof while reading` at the first DTLS step](windows-media-failures.md#dtlsconnection--unexpected-eof-while-reading-at-the-first-dtls-step)
- [`static_assert failed: 'unexpected size'` from `std::find` under clang-cl](windows-compile-failures.md#static_assert-failed-unexpected-size-from-stdfind-under-clang-cl)
- [A Windows test exits `0xC0000005` with no gtest line and no dump](windows-compile-failures.md#a-windows-test-exits-0xc0000005-with-no-gtest-line-and-no-dump)
- [A smoke check fails and names no finding](windows-script-failures.md#a-smoke-check-fails-and-names-no-finding)
- [`the GIL was re-enabled, first by iree._runtime_libs._runtime` on an ARM64 device](windows-gpu-ml-failures.md#the-gil-was-re-enabled-first-by-iree_runtime_libs_runtime-on-an-arm64-device)
- [`onnxinference` exits `0xC0000005` on an ARM64 device](windows-gpu-ml-failures.md#onnxinference-exits-0xc0000005-on-an-arm64-device)


---


## The shortlist AGENTS.md carried


Moved out of `AGENTS.md` on 2026-09-15 (owner decision D10), unedited except for this heading, the relative links and a failure count that had gone stale. The RULES stayed there; this is the reference behind them.

Symptom → cause → fix for every failure seen live on both lanes, keyed by the
error message you actually get:
[`docs/failure-modes.md`](failure-modes.md). Grouped as Linux/cross-lane ·
the Windows layer store (hcsshim) · container networking (CNI) · buildkitd and
the store · Stevedore and the docker service · build content and toolchain.

**Four reflexes that page encodes — worth holding before you need them:**

1. **Check free disk FIRST** on any weird hcsshim failure. Disk exhaustion
   wears three different costumes and only one of them names the disease.
2. **Prefer letting a doomed solve fail cleanly over killing it.** A clean
   finalize failure leaves no debris; a `buildctl` kill mid-finalize
   manufactures the deterministic `0xb7` that then costs a `-NoCache` re-run.
3. **After ANY red finalize, REBOOT before further A/B tests.** A wedged hcs
   state falsifies every experiment run after it.
4. **Identical step timings mean a TIMEOUT, not slow work.** When every RUN
   lands on the same number, decode that number against the shim teardown knob
   before debugging the workload (the 2026-08-31/09-01 incident: 2841.2 s
   byte-identical = lost exit notification × 45 min constant; a 240 s probe
   kill then misread it as a hard wedge for a day). Timing table + re-mitigate
   command: `docs/windows-stall-failures.md` § "Every RUN step reports DONE 2841.2s".

---


## Compiler planner rejects llvm-gnu-unique

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#compiler-planner-rejects-llvm-gnu-unique).

## Linux and cross-lane

Moved to [Linux and cross-lane failures](linux-cross-failures.md#linux-and-cross-lane).

## Windows: the layer store (hcsshim)

Moved to [Windows failures: the layer store (hcsshim)](windows-layer-failures.md) and [stalled steps](windows-stall-failures.md).

## Windows: container networking

Moved to [Windows failures](windows-failures.md#windows-container-networking).

## Windows: buildkitd and the store

Moved to [Windows failures](windows-failures.md#windows-buildkitd-and-the-store).

## Windows: Stevedore and the docker service

Moved to [Windows failures](windows-failures.md#windows-stevedore-and-the-docker-service).

## Windows: build content and toolchain

Moved to the Windows topic pages listed at the top of this page.

## The docs lock check asks for setuptools

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#the-docs-lock-check-asks-for-setuptools).

## `~/.gitconfig` holds thousands of `safe.directory` temp paths

Moved to [Other failures: GPU, toolchain, CI and cache](other-failures.md#gitconfig-holds-thousands-of-safedirectory-temp-paths).
