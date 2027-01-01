# Changelog

> **Older entries** are archived, newest archive first:
> [`2026-12-14 … 2026-12-15`](docs/changelog-archive-2026-12-15.md) ·
> [`2026-12-09 … 2026-12-13`](docs/changelog-archive-2026-12-13.md) ·
> [`2026-12-06 … 2026-12-08`](docs/changelog-archive-2026-12-08.md) ·
> [`2026-11-18 … 2026-12-06`](docs/changelog-archive-2026-12-06.md) ·
> [`2026-11-15 … 2026-11-17`](docs/changelog-archive-2026-11-17.md) ·
> [`2026-11-13 … 2026-11-14`](docs/changelog-archive-2026-11-14.md) ·
> [`2026-11-07 … 2026-11-12`](docs/changelog-archive-2026-11-12.md) ·
> [`2026-11-05 … 2026-11-06`](docs/changelog-archive-2026-11-06.md) ·
> [`2026-11-05`](docs/changelog-archive-2026-11-05.md) ·
> [`2026-10-23 … 2026-11-04`](docs/changelog-archive-2026-11-04.md) ·
> [`2026-10-20 … 2026-10-22`](docs/changelog-archive-2026-10-22.md) ·
> [`2026-10-19`](docs/changelog-archive-2026-10-19.md) ·
> [`2026-10-13 … 2026-10-18`](docs/changelog-archive-2026-10-18.md) ·
> [`2026-10-08 … 2026-10-12`](docs/changelog-archive-2026-10-12.md) ·
> [`2026-10-01 … 2026-10-07`](docs/changelog-archive-2026-10-07.md) ·
> [`2026-09-22 … 2026-09-30`](docs/changelog-archive-2026-09-30.md) ·
> [`2026-09-08 … 2026-09-21`](docs/changelog-archive-2026-09-21.md) ·
> [`2026-08-29 … 2026-09-07`](docs/changelog-archive-2026-09-07.md) ·
> [`2026-08-14 … 2026-08-28`](docs/changelog-archive-2026-08-28.md) ·
> [`through 2026-08-13`](docs/changelog-archive-2026-08-13.md).
> Archive when this file passes ~700 lines; never delete. Cut on a DATE boundary.

## 2026-12-31 — The test runner fills the machine it runs on

- `ctest-run.sh --jobs auto` picks the number of tests at a time from the cores and the free memory, so the same command is
  fast on a 4-core runner and on a workstation ([quick-and-full-tests.md](docs/quick-and-full-tests.md#how-many-tests-run-at-once)).
  Without the option nothing changes.

## 2026-12-31 — A pull request checks its Markdown docs without the image

- `build-docs.yml` builds a pull request's `builder: markdown` site on the runner, from `versions.env` and `docs/uv.lock`. The
  image's pull had taken 471 s for a build of 20 s ([docs-site-structure.md](docs/docs-site-structure.md#a-pull-requests-markdown-site)).
- A published site is still built in the image, and so is one with an API reference.

## 2026-12-31 — FFmpeg gets the empty export list fix, and more patch records are corrected

- WM47 is filed as [FFmpeg PR 27520](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls/27520): `makedef` fails when no symbol is
  exported. Our grep gate stays until the pin has it.
- WN28 to WN31 stay local: Hailo's code fails only under clang-cl, and Hailo plans no Windows on ARM64.
- 33 waits for two open sccache pull requests on background writes. 176 is right on CPU and Vulkan with a current IREE, so it
  needs a WebGPU build before it can be filed.
- `upstreamable-patches.md` no longer lists LLVM 163, which is merged.

## 2026-12-31 — Five patch records follow their upstream

- 178 is fixed upstream: Dawn made the functions behind Tint's tables `constexpr`. The patch stays until IREE takes that Dawn.
- 57 needs no merge request: Cerbero now tries its own mirror after a wrong checksum. The redirect stays until the pin after
  1.29.2, and the prepared patch is gone.
- 91 and 162 stay local: NVIDIA does not support GCC 16 for DeepStream, and DeepStream#174 is closed.
- WM44 waits for x265 alone: the owner accepted its contributor agreement by e-mail.

## 2026-12-31 — Three waits leave the Linux chain

- Installing one target package took about 55 s on arm64 and riscv64, because each apt query parsed the lists of
  every arch again. In the full build of 2026-12-20, `ffmpeg/install-deps` ran 24 minutes on arm64 and 79 seconds on
  amd64. `_cross_apt` keeps apt's parsed index on the cache mount.
- The compiler stage waited 134 s for gpg's first contact with the key server, on 2026-12-20 and on 2026-12-31. GCC's
  signing keys now come over plain HTTPS, and gpg's own fetch is the fallback. The accepted fingerprints are unchanged.
- The watch over the WSL disk's piece list held its caller for the full 120 s, and the chain then warned that it had not
  started, although it ran. Its log redirect handed the caller's pipes to the watch. The watch now writes its log itself.
- GCC compiled on 15 of 32 cores: the cap reserved 2500 MB per job, while 14 compilers together used 9.1 GB at most. It
  is 1200 now, which gives 31 jobs there.
- LLVM compiled with 9 jobs, because the cap reserved 3500 MB for each. The largest files of Clang need 1.75 GB each, so the
  cap is 2000 now and gives 19 jobs.
- ONNX Runtime GenAI announced 6 jobs and compiled one file at a time, in every image: its `build.py` calls `cmake --build`
  without a job count. `detect_jobs` now exports `CMAKE_BUILD_PARALLEL_LEVEL` as well.
- The native GenAI build also compiled GenAI's own tests and benchmark, which no image runs or ships. Both are off now, as
  they already were in the cross builds.
- IREE compiled with 9 jobs for 194 minutes, because it took torch's estimate of 4096 MB per job. Its compilers average
  1.3 GB at most, so it counts 2500 MB now, which gives 15 jobs on the build host.
- `Repair-WslDisk.ps1 -Maintain` stopped with Windows error 665 on a piece list of 100 %: freeing a block needs room in that
  list. It now rewrites a full list before it frees anything.
- `Repair-WslDisk.ps1 -Renew` moves the WSL disk into a new file, region by region. It is the cure without a restart for a
  compaction that hangs inside Windows (error 809), which affects that one file only.
- `family-run.sh --split-arches` no longer writes the local stage export. One media export made 350,000 pieces in 35 minutes,
  filled the piece list of the WSL disk and ended a build of ten hours.
- The `web-lane-tools` step waited nine minutes on amd64 and arm64, where it builds nothing. It asked sccache for statistics
  without a running server, and in BuildKit a closed local port lets a connection hang for 134 s instead of refusing it.
- IREE's source came with a second LLVM, nested in torch-mlir, which took most of four minutes per build. Only the top-level
  submodules come now, eight at a time, as on Windows.
- ONNX Runtime for Android no longer compiles its own test programs, which no image runs or ships.
- `-Renew` flushes the old file before it checks that the file is empty, because a write still in the cache has no blocks yet.

## 2026-12-31 — The dartdoc guide parser moves to markdown-it-py 4.4.0

- `quality/dartdoc` pins 4.4.0. The published image carries 4.2.0, so a guide-rendering docs site needs the image that the next
  rebuild publishes. This lands directly before that rebuild.

## 2026-12-31 — The Linux chain no longer waits for its uploads

- A stage of a pushing chain uploads while the next one builds ([docs](docs/stage-uploads.md)). The next stage reads the
  finished one from an OCI layout, and a pinned `crane` 0.22.1 uploads that layout byte for byte. The registry's digest is
  checked against the pinned one. `CROSS_ASYNC_PUSH=0` waits as before.
- ONNX Runtime's CUDA step compiles up to eight files at once with one nvcc thread each, instead of two with four
  ([docs](docs/build-resource-monitoring.md#the-cuda-steps-job-count)). The limit of eight `cicc` stays. On 2026-12-23 the
  step took 155 min on amd64 and 211 min on arm64, while the host averaged 13 to 15 % CPU.
- `ONNX_NVCC_THREADS` only sized the job count; ONNX Runtime now gets it too.
- wasm-bindgen 0.2.132, the version OxidANT locks, and cargo-c 0.10.29.
- `bump_versions.py` no longer offers an alpha as the newest Node.
- Patch 171 for Binaryen now names Emscripten 5.0.5, the first release with the upstream fix.
- Flet's client is built with ANThology `d4f55699`. Both client locks take its file_saver 0.9.1: with the older lock, a checkout
  that pins that ANThology built no package.

## 2026-12-31 — The script suites run beside the preflight gates

- `linux-x64.yml` runs the suites in two `script-tests` jobs, one share each, while `preflight` runs every other gate. One job
  did both and took 20 minutes, two thirds of it for the suites ([docs](docs/test-tiers.md#shares-for-parallel-jobs)).
- `RUN_TESTS_SHARD=K/N` picks a share in `run-tests.sh`. An empty share is green only when the selection holds other suites.
- `PR verdict` needs both shares, a risky pull request cannot pass without them, and one proof receipt covers all three jobs.

## 2026-12-31 — Agents remove unused images themselves

- The permission in `shared/contracts/reclaim-permission.json` now covers images that no container uses, by exact name and
  without force, when a registry still has them or they are the agent's own
  ([rules](docs/automatic-reclaim.md#unused-images)). Volumes and every other prune stay the owner's.
- The owner runs `Grant-ReclaimPermission.ps1` or `grant_reclaim_permission.py` once more per host; it replaces the older text.
  Until then the host check names the older one.

## 2026-12-31 — llama.cpp, ExecuTorch and TVM for the browser; TVM works with NumPy 2.6

- `:latest` ships three more browser engines, each built by its own stage at a pinned commit
  ([docs](docs/web-ai-runtimes.md)): `llama-web` (wllama 4.1.0), `executorch-web` (1.7.0) and
  `tvm-web` (0.27.0).
- `web-engines.mjs` offers `executorch` and `tvm` on the CPU and WebGPU. `compile-tvm-web.py` turns an ONNX model into their
  TVM modules, for which the image's own LLVM now has the WebAssembly target.
- The image gate compiles TVM's probe model in the image and requires all three engines, on CPU and WebGPU.
- `web-engines-check.js` takes `--models` in place of `--iree-models`: one folder per engine that needs compiled models.
- `probeEngines` marks the `npu` rows `guaranteed: false`. On a Snapdragon X PC WebNN reported success while Windows computed on
  the GPU: Windows offers browsers no NPU library there.
- NumPy 2.6 scalars reached TVM as tensors, so no model compiled. Both lanes patch tvm-ffi with a port of
  [tvm-ffi#994](docs/upstream-patches-ml-evidence.md#179).
- `bump_versions.py` moves wllama and ExecuTorch with the Dawn bindings and the PyTorch release their sources name.
- Safari: `llama-web` carries wllama's second module, `wllama-compat.wasm`, for a browser without JSPI or relaxed SIMD
  ([which Safari lacks what](docs/web-ai-runtimes.md#safari)). It needs wllama's own patch to Binaryen, so the stage builds
  `wasm-opt` at Emscripten's commit. `executorch-web` ships its CPU builds with and without relaxed SIMD. Both browser
  checks take `--older`, and the image gate runs every engine that way as well.

## 2026-12-31 — The small checks can share the lint job

- `lint-gates.yml` takes `python-static`, `security-audit`, `renovate-entrypoint`, `powershell-path` and `submodule-pins`. Each
  runs that check as a step of the one lint job, after a red step too ([docs](docs/one-lint-job.md)).
- These checks were half of all CI jobs and needed seconds each, while an account runs 20 jobs at once.
- `consumer-lanes` and the Renovate check count the inputs as the lanes they run. The separate lanes stay as they are.

## 2026-12-31 — A round of version updates before the image rebuild

- Images: LiteRT 2.5.1, Flet 1.2.3, NumPy 2.6.0, sqlite3 wasm 3.9.5 (the same file as 3.9.4), llama.cpp HIP b13852 and hadolint
  2.20.0. The nvidia lanes' torch comes from cu135.
- Upstream serves torchvision's cu134 wheel on the cu135 index. The venv probe now accepts a torchvision of the same CUDA
  major, which is what torchvision itself checks; torch must still name `PYTORCH_CUDA_INDEX`.
- Host tools: Renovate 45.60.5 on Node 26.15.1, gersemi 0.30.3, windows_exporter 0.32.3, and Renovate's npm overrides.
  `bump_versions.py --approve RENOVATE_NODE_VERSION` offered a Node 27 alpha, so that pin was set by hand.
- Not moved: `markdown-it-py` in `quality/dartdoc`, which has to land with the image rebuild.

## 2026-12-31 — The image pull runs beside the disk cleanup

- `prepare-linux-ci-host` starts the pull before the cleanup when the free disk is sure to suffice. Every container job
  starts about 80 s sooner (median of three x64 runners each: 332 s against 411 s).
- A runner that `min-free-gb` may refuse keeps the old order and is still refused before the pull
  ([docs](.github/actions/README.md#prepare-linux-ci-host)).

## 2026-12-30 — IREE for the browser, on the CPU and through WebGPU

- `:latest` ships IREE's runtime for the browser under `/usr/local/lib/iree-web`: `simd` for every page and WebGPU, `threads` for
  a cross-origin isolated one ([docs](docs/web-ai-runtimes.md#iree)). Its own `iree-web` stage builds both.
- `compile-iree-web.py` turns an ONNX model into the modules those need. The amd64 `iree-compile` now targets WebGPU.
- `web-engines.mjs` offers IREE beside the other three, and the image gate compiles a small model and runs it on the CPU, with
  and without threads, and through WebGPU.
- Five upstream fixes and one compiler flag are carried ([why](docs/upstream-patches-ml-evidence.md#172-to-178-iree-in-the-browser)).

## 2026-12-30 — One interface over the browser engines

- `web-engines.mjs` lets a visitor pick what runs a model: ONNX Runtime Web, OpenCV.js or LiteRT.js, on the CPU, the GPU or
  through WebNN ([docs](docs/web-ai-runtimes.md#choosing-an-engine-in-an-app)). `stage-web-engines.py` puts the image's
  files into a site.
- `web-engines-check.js` runs each engine in headless Chrome on a model with a known answer.
- A new gate runs that check on every built amd64 image before its index is published
  ([docs](docs/web-ai-runtimes.md#the-image-gate)).
- `opencv-web` carries its version and the licence texts of the libraries inside OpenCV.js.

## 2026-12-30 — Emscripten in the image

- `:latest` ships Emscripten on amd64, arm64 and riscv64, at the release ONNX Runtime Web is built with. `emcc` is on `PATH`
  ([docs](docs/web-ai-runtimes.md#emscripten)).
- Upstream has no riscv64 archive, so the android stage cross-builds that release's Clang and Binaryen from source.
- The image check gains an `emscripten` row: a small program with SIMD and exceptions must compile and run in Node.
- `spec_ort_emsdk` moves the arm64 archive's SHA256 and the two source commits with the release.

## 2026-12-30 — OpenCV for the browser, with its neural network module

- `:latest` ships OpenCV.js under `/usr/local/lib/opencv-web`: `simd` for every page, `threads` for a cross-origin isolated
  one. Both can run ONNX models through `cv.dnn` ([docs](docs/web-ai-runtimes.md#opencvjs)).
- Its own `opencv-web` stage builds them beside the other media stages. It runs each build in Node and fails on a wrong answer.

## 2026-12-30 — The web loader can ask for WebNN, and through it for an NPU

- `loadOrtWeb({ base, webnn: 'npu' })` runs ONNX models on WebNN where the browser offers it. Otherwise the loader makes its
  usual choice and records why. It never picks WebNN unasked ([docs](docs/web-ai-runtimes.md#webnn-and-the-npu)).
- `ort-web-loader-check.js` has the cases `webnn` and `no-webnn`. A consumer copies the loader again with its next hub pin.

## 2026-12-30 — LiteRT-LM's own web package is in the Linux image

- `/usr/local/lib/litert-lm-web/core` holds `@litert-lm/core`, pinned as `LITERT_LM_WEB_VERSION`. `litert-lm-web/utils` holds the
  module it imports. The older `@mediapipe/tasks-genai` stays where it was ([docs](docs/web-ai-runtimes.md)).
- The media smoke counts and compiles the four new modules. The three npm packages have rows in the licence list.

## 2026-12-30 — The mutation gate runs in sixteen shards

- The nightly run's `mutations` job is split into 16 parts, 12 before. The work had grown until the slowest part took 25 to
  29 of its 30 minutes, and two of the last nine nights were red because a slow runner passed the limit. The work is spread
  evenly over the test commands, so no single slow suite was left to fix ([docs](docs/mutation-gate.md#the-shard-plan)).

## 2026-12-30 — One command lets agents free disk space on a new host

- The owner runs `Grant-ReclaimPermission.ps1` on Windows or `grant_reclaim_permission.py` on Linux once per host. It adds
  the permission to Claude Code's settings and keeps a copy of the old file, under a new name each time. Before, a text
  had to be pasted ([docs](docs/automatic-reclaim.md#on-a-new-host)).
- The text is in `shared/contracts/reclaim-permission.json` and nowhere else. It now covers finished containers too, by exact
  name and without their volumes. The command replaces the two older texts.
- `Test-HostSetup.ps1` and `verify-host-config.sh --reclaim` compare the whole text, name an older one, and print the command.
  They used to say nothing on a host whose Claude Code had no settings file yet.
- `Install-Wslc.ps1` installs the daily disk-space task before it touches WSL. A failed WSL update or a container that did
  not start had ended the script without the task.
- `AGENTS.md` lets agents remove finished containers themselves. On a host that has the daily task, run
  `Install-DiskSpaceTask.ps1` once more: a module in its copy changed.

## 2026-12-30 — A release can leave out one vendor's check on a card

- `gpu-promote.yml` takes `untested-packages`, such as `nvidia`, beside `untested-version`. Only these packages of that version
  ship without a hand receipt; the others still need theirs ([how](docs/gpu-hand-receipts.md#promote-the-packages)). Before, the
  exception covered all packages. A name that fits no package stops the run.

## 2026-12-30 — The push hook reads only its own list of failed suites

- A failed suite can quote a test run of its own in its log. The hook took that run's suites for its own and stopped the push
  on a stray quote. It now reads the last line, which is the run's own.

## 2026-12-30 — The weekly fleet health names jobs close to their time limit

- New metric `ci.tight_jobs`: the jobs that took 85 % of their `timeout-minutes` or more in one of the last three develop
  runs ([how](docs/fleet-health.md#tight-jobs)). A new one is a regression and opens the issue.
- A regressed set now says what is new in it, in the run and in the issue. Before, only the count changed.
- First finds: OxidANT's Windows x64 build and its Linux build for arm64 reached their limits, and OmniAccelerANT's web build
  took 55 of 60 minutes.

## 2026-12-30 — The daily disk-space task registers in a fresh process

- `Install-DiskSpaceTask.ps1` copied its files and then failed, because `WindowsHostMaintenance.DiskTask.psm1` did not import the
  module that registers a task. The tests had loaded it already; one now starts a process of its own.

## 2026-12-30 — A Python file's wrong executable flag fails on every host

- The lint gates compare a tracked Python file's `#!` line with its executable flag in git's index
  ([docs](docs/gate-operations.md#proving-a-gate-can-go-red)). Ruff's EXE001 and EXE002 pass under WSL and on Windows, so
  only the strict lane on GitHub had named such a file.
- The five files it named in DocumANTation, AssetANT and jotrockenmitlocken are repaired; CON386 has the rest, in the hub.

## 2026-12-30 — hadolint, 7-Zip and llama.cpp move, and LLVM takes a patch

- `HADOLINT_VERSION` v2.17.0 -> v2.19.0. It reports every ShellCheck finding of a `RUN`, so it misread the Windows files.
  Each now has `# hadolint shell=pwsh`, and the list of 17 rules waived for them is gone. The gate takes a hadolint on
  `PATH` only at the pin, as it does ShellCheck: the images' 2.15.1 ignores that line
  ([docs](docs/shell-and-container-gates.md#dockerfile-lint-hadolint-rule-selection-dockerfile-lint)).
- `SEVENZIP_WINDOWS_VERSION` 26.06 -> 26.07. `LLAMA_CPP_HIP_BUILD` 13722 -> 13815 for the Windows rocm image; not built yet.
- `PY_CMAKE_VERSION` and `CMAKE_VERSION_RISCV64` 4.5.1 -> 4.5.2, `CARGO_EXPAND_VERSION` 1.0.131 -> 1.0.132.
- `WEBDAVCLIENT_REF` moves to the head of its `develop`; only docs and packaging differ.
- `bump_versions.py` no longer offers libvpl v2023.4.0, which is older than the pinned 2.18.0.
- LLVM merged #257028, so patch 163 waits only for a release.
- Kept: `SQLITE3_WASM_VERSION`, which the apps lock; `PYTORCH_CUDA_INDEX` and `FLET_VERSION`, which move with OrchestrANT;
  and NumPy 2.5.5, since 2.6.0 is a new minor release that no image has built against.

## 2026-12-30 — The GPU hand run's Ctrl+C test passes every time

- `test_gpu_hand_run.py` read a file that its child had opened and not yet written: 11 of 448 runs failed. The child now
  writes beside it and renames.

## 2026-12-30 — The container image disk can grow

- `New-WslImageDisk.ps1 -Grow` enlarges the vhdx while WSL is stopped, and `image-disk.sh grow` fills the new room. The images
  stay ([docs](docs/wsl-image-disk.md#make-it-larger)). Before, a larger disk meant deleting it and loading every image again.

## 2026-12-30 — The family run builds the add-ons you ask for

- `CROSS_SLIM_IMAGE`, `CROSS_GATES_IMAGE`, `CROSS_ESP_IMAGE` and `CROSS_ANDROID_IMAGE` now reach the units that `family-run.sh` and
  `chain-latest.sh` start. Before, they were dropped without a word. The plan names them.
- A failed add-on no longer keeps the next one, nvidia or rocm from being built. The run still ends red
  ([docs](docs/addon-images.md#how-it-is-built)).

## 2026-12-30 — The licence list names ShellCheck, hadolint and gitleaks

- `:latest` has shipped the three lint tools without a row in `docs/deps/deps.json`. The licence pages and the curated SBOM
  now name them; ShellCheck and hadolint are GPL-3.0, so both point to their source.
- Two pages name OxidANT's plugin adapter and CUDA probe where they live now, in `crates/ort`. AccelerANTgine uses that crate.

## 2026-12-30 — The nightly wslc task finds its modules again

- `WindowsWslc.Maintenance.psm1` had begun to import `WindowsHostElevation.Common.psm1`, which the installer did not copy. The
  task ended with code 1 before it could write a log. Run `Install-WslcMaintenance.ps1` once more on a host that has the task.
- `Repair-WslDisk.ps1` shows WSL's words with `Write-Host`, so a transcript keeps them.

## 2026-12-30 — One command per host frees disk space

- `Free-BuildDiskSpace.ps1` on Windows and `reclaim-build-space.sh --agent` on Linux report first and need no elevation.
  Each ends with the free room of every disk before and after ([docs](docs/automatic-reclaim.md)).
- New in reach: old agent folders in a hub checkout's `logs`, scratch of ended Claude sessions, WSL crash dumps, finished
  folders in `_agents`, and stopped containers in the daily Linux run. The image store has a floor of its own when it lies
  on a disk of its own.
- Both sides check the age before git and stop at the first young file. `Clear-DiskSpace.ps1` walks each tree once and
  prints its progress. On a real host its report took 74 seconds instead of 17 minutes.
- The search for documents that name a log folder fetches nothing into a partial clone. A file or branch that git cannot
  read keeps every folder; before, git's answer read as "not named".
- An attack on fixtures found deletes that must not happen, now each a test: a disk mounted in an old folder, a clone root
  that links to another disk, stashes and branches in submodules, a clone whose worktree lies elsewhere, a folder copied
  today, git bundles and patches of agents, and folders that only WSL or a Linux container uses.
- It also found runs that did nothing: a host without nerdctl, and an `_agents` folder that is a link or a checkout. A
  second run at the same time now names a short disk, and a folder that went only in part is a failure.
- `Install-DiskSpaceTask.ps1` installs a daily task without elevation. `Test-HostSetup.ps1` and
  `verify-host-config.sh --reclaim` name each part a host lacks.
- Proven on fixtures only: no real host ran a delete, and no task was installed. Open points: CON383, CON384 and CON385.

## 2026-12-30 — A Python app's GPU packages build again

- NVIDIA: the builder lists the vendor libraries that GenAI's CUDA library takes from the host, `libcurand` and `libcufft`
  among them. It read only ONNX Runtime's provider, and the closure then refused the bundle.
- AMD: the plugin's texts from the image go to `licenses/onnxruntime-ep-amdgpu/image/`. The license catalogue's texts of the
  same component already lay in the folder above, and the stage refused to mix them.
- Windows: `Assert-PackagePayload` and `Assert-PackageOrtFamily` (`-GenAiDirectory`) take the GenAI DLLs from one folder of
  their own. They allowed a single folder for the whole family, and a Python environment has two.
- All three stopped OrchestrANT's 0.1.0 candidate. No finished package has been built with the fix yet.

## 2026-12-29 — Ansible and ansible-lint join the gates image (CON382)

- `:latest-gates` installs both from the new `linux/ansible/requirements.lock`, compiled with hashes from the two existing
  pin files. The control node still installs `requirements.txt`. The smoke has four new rows
  ([docs](docs/gates-image.md)). Not published; built locally for amd64 only.
- `linux/ansible/scripts/check-playbooks.sh` is the one check of the playbooks: syntax, ansible-lint, and now also the suites
  that run them, which CI had always skipped. `ansible.yml` and `check-gates-image.sh` run it.
- Those suites fail where `ANSIBLE_PLAYBOOK` is set and does not run, and name each skipped class on a host without Ansible.
  One playbook may take five minutes, not one: the arm64 image is checked under QEMU, and at an eighth of a CPU one timed out.
- Renovate's `pip-compile` manager moves pin and lock together, still three days after a release. The local driver refreshes
  such a lock with the `uv pip compile` command in its header.

## 2026-12-30 — A licence list can name the version an older image holds

- A row in a repository's `components.json` may give `shipped_sources`, the address of each version that today's images
  hold and the catalogue no longer does. The reader refused such a package, or listed the recipe's version without a word
  where the repository read `versions.env`. OxidANT listed ONNX Runtime 1.32.0 and shipped 1.31.1.
- The addresses of Eigen in ONNX Runtime and of UniLib in GenAI, both under MPL-2.0, moved from the notice into `sources`,
  so they follow the version too. A test keeps every address with a commit out of the notices.

## 2026-12-30 — A release can carry different sources for x64 and arm64

- `collect-release-assets.sh` stopped when two uploads offered different FFmpeg sources under one name. The FFmpeg for arm64
  has no x264 or x265, so OrchestrANT's 0.1.0 candidate failed in its last step. Different offers now ship as
  `source-offer-x64.zip` and `source-offer-arm64.zip` ([docs](docs/branch-and-release-strategy.md#collecting-the-release-files)).

## 2026-12-29 — A script keeps our ONNX Runtime mirrors at the pins

- `docs/scripts/sync_ort_mirrors.py` says whether the three mirrors hold what `source-pins.txt` pins, and `--write` adds a
  missing tag or moves `main` forward, never by force (CON280). They had missed `v1.32.0` and GenAI `v0.20.0`.

## 2026-12-29 — The fleet update's test sees a directory with '..' without Ansible too

- `test-fleet-update.sh` proved the normalized working directory only where `ansible-playbook` is installed, so the
  recorded mutation survived on every other host and in the CI image. A check of the expression itself now runs everywhere.

## 2026-12-29 — The nightly wslc pass removes an image pulled by digest

- Such an image has a repository and no tag. The pass asked for `repository:<none>`, wslc answered `invalid reference
  format`, and the pass failed on each night with too little free space. It now removes the image by its ID, and keeps
  one that a container names by digest. A host takes the fix when `Install-WslcMaintenance.ps1` runs again.

## 2026-12-29 — A run in the CI image no longer waits 3 s for rootless nerdctl

- `run-in-ci-image.sh` hides the session bus from rootless nerdctl. At every removal nerdctl waited 3 s for health check
  timers it had never made, and a run stopped in that time left its container in state `Created`
  ([docs](docs/rootless-container-runs.md#the-session-bus-is-hidden-from-nerdctl)). Measured on nerdctl 2.4.4: 6.0 s became
  2.6 s for a container that does nothing. nerdctl still logs two warnings, with other words.

## 2026-12-29 — A run in the CI image brings back neither build caches nor an older git index

- `run-in-ci-image.sh` leaves a directory with a valid `CACHEDIR.TAG` out of its copy, in both directions, and names it on
  stderr ([docs](docs/rootless-container-runs.md#what-the-copy-leaves-out)). A cargo target directory of 18 GB had come
  back and nearly filled a drive. A virtual environment and a directory with tracked files still travel. `--volume` keeps
  a cache between runs.
- A file under `.git` that the host changed during the run stays the host's, and lock files stay where they are. Until now
  the run's older index undid a commit made meanwhile.

## 2026-12-29 — An edit to one script no longer rebuilds every image after the toolchain

- `linux/scripts/context_closure.py` writes one ignore file per chain Dockerfile. A mounted or copied folder under `linux/scripts` now holds only the files its RUNs name.
  Measured on the 681 merges and commits of the last 30 days: 88 of them re-keyed the toolchain image without a version bump, now 37. For nvidia it is 77 to 12, for amd 76 to 9.
  A version bump still re-keys everything, because every stage reads `versions.env`.
- The toolchain image bakes only the scripts that later images run. BuildKit's own context matched each generated list exactly.
- The flutter and web-lane-tools RUNs mount `01-core` once. Their three rows in `code-dupes.allow` are gone.
- `docs/build-cache-tiers.md` § 1.4 decides each remaining directory mount and says why it stays whole. New gate: `context-closure`.

## 2026-12-29 — VP8 on Windows is done (CON241)

- The packet-loss lab ran on the patched Windows image: 277 to 289 of 300 frames at 2 % loss and 260 to 264 at 10 %, in 12 runs without an error. The C depayloader reaches the same range.
  The published chain's smoke log passes the VP8 loopback and holds no `ERROR:` line. The failure page now names the cause.

## 2026-12-27 — A full C: no longer damages the WSL disk unnoticed

- Linux and Windows chains start only with 100 GB free on C:, and `run-in-ci-image.sh` only with 50 GB. A build had filled the
  drive, which turned the distro read-only and stopped WSL from starting. `FORCE_LOW_DISK=1` or `-MinFreeGb` overrides it.
- `build-cross-chain.sh` starts `Repair-WslDisk.ps1 -Watch` on Windows by itself; `CROSS_HOST_DISK_WATCH=0` turns it off.
- `Repair-WslDisk.ps1 -Rewrite` holds the scattered free room back, tries a refused write-back again, and stops at 74 % instead
  of 50 %. The module `WindowsFreeRoom.Common.psm1` does the holding.
- `Repair-WslDisk.ps1 -Maintain` does everything that is due in one go: block table, `e2fsck -p` on a file system that recorded
  errors, the room of freed blocks that `fstrim` leaves in the disk file, and the piece list.



## 2026-12-29 — Android apps with ANThology's widgets build offline, and the emulator gets ONNX Runtime

- `flet-build`'s template takes `material_ui` and `cupertino_ui` from the desktop client's lock, and the add-on's warm build
  holds ANThology's controls. An app with them needs no pub.dev then (CON381).
- `flet-build` resolves the Flutter packages from the cache a second time, right before `flutter build`. An app's own
  extension joins only after the first time, and the build asked pub.dev again.
- Dart's `sqlite3` takes the library Python brings on Android. It downloaded its own from GitHub in every build.
- `flet-build-toolchain.py anthology-wheel` packs those controls as the wheel an app depends on.
- `/opt/android/onnxruntime/x86_64` is ONNX Runtime with GenAI for the x86_64 emulator, where OxidANT fell back to tract.
- The add-on no longer ships the four Android build scripts under `/opt/scripts/03-media`. They lacked the file each of them
  reads first, so none could start, and no repository runs them (CON365).
- No published image has this yet: it comes with the next chain build and the next `:latest-android`.

## 2026-12-29 — The Linux chain can fetch GenAI 0.20.0

- `source-pins.txt` still named the `onnxruntime-extensions` commit of GenAI 0.19, so `20-fetch.sh` would have stopped every
  Linux and Android chain. A real Android build found it.
- `ONNXRUNTIME_GENAI_EXTENSIONS_COMMIT` and `ONNXRUNTIME_GENAI_LLGUIDANCE_COMMIT` in `tool-pins.env` now hold both commits, and
  the version sweep reads them from GenAI's own `deps.txt`. `sync_versions.py --check` compares the rows.
- `/opt/android/onnxruntime` leaves out ONNX Runtime's own test library.

## 2026-12-29 — Flet's Android build runs on our own Python 3.15

- The android add-on builds CPython at `PYTHON_VERSION` and Flet's Dart bridge from source for arm64-v8a and x86_64, instead
  of taking Flet's 3.14.11 ([docs](docs/android-python.md)). A Flet app for Android and the same app on the
  desktop now share one Python minor. No published image has it yet: it comes with the next build of `:latest-android`.
- An app with its own Rust or C module needs a `cp315` Android wheel then. `/opt/android/python/<abi>` carries
  `libpython3.15.so` and the PyO3 config for it.
- `CPYTHON_ANDROID_DEP_*` names the libraries CPython 3.15.3 asks for, zstd among them. The pins of Flet's prebuilt CPython,
  its bridge and its host Python are gone.
- The add-on's smoke took any file named `cmake`, and by disk order that was CMake's shell completion, which failed the check.
  It now takes `bin/cmake`.

## 2026-12-29 — The GenAI wheel carries the licence texts of what is linked into it

- The chain's `onnxruntime_genai` wheel holds llguidance and its Rust crates, but only GenAI's own licence texts. Linux and
  Windows builds now put every text of the GenAI install into the wheel's `dist-info/licenses` and name it in METADATA (CON327).
- The Windows DirectML build adds Microsoft's terms for `D3D12Core.dll`. No published image has either yet: they come with
  the next chain build.
## 2026-12-29 — The Linux image ships wasm-bindgen and gersemi (CON380)

- `:latest` gets `wasm-bindgen` 0.2.131 with its test runner on every arch, at the release OxidANT locks. AccelerANTgine's
  demo job compiled it for 83 s in every run. A consumer on another lock can still replace it with `cargo install`
  ([docs](docs/image-wasm-bindgen.md)).
- `:latest` gets the locked `gersemi` on amd64 and arm64, so the CMake format gate downloads nothing.
- Two contract rows check both, `wasm-bindgen` and `lint-tools`. No image is built yet: the next chain is the proof.

## 2026-12-29 — The COCO class names in German and French

- `shared/config/coco-classes.de.txt` and `coco-classes.fr.txt` name the 80 classes in the order of `coco-classes.txt`,
  with ANThology's words. AccelerANTgine's browser demo reads them.

## 2026-12-27 — FFmpeg's NVIDIA headers come by commit

- Both lanes fetch nv-codec-headers at `NV_CODEC_HEADERS_COMMIT`, not by tag name, so a moved tag changes nothing (register entry WM40, now gone).
  `bump_versions.py` moves the commit with the tag.

## 2026-12-26 — Build folders inside a checkout may be deleted

- The `rm` deny rules in `.claude/settings.json` cover the `~/GitHub` folder itself, no longer every
  path in it, so an agent can remove a stale `target`. A single checkout is no longer covered by them.
  `test-claude-deny-rules.sh` checks both sides.

## 2026-12-29 — A consumer chooses the GPU ONNX Runtime by name (CON196)

- Every image now ships `/opt/scripts/packaging/ort-select.sh cpu|cuda|migraphx`. It points the build and the loader at
  that provider's ONNX Runtime, and stops with the missing file's name if the image lacks it.
- The wrapper smoke links a program for each provider in every image. It must load the chosen ONNX Runtime alone.

## 2026-12-29 — An Android app can link LiteRT from the image

- `/opt/android/litert` held four command-line tools and nothing to link (CON366). It now also has `lib/libLiteRt.so` and
  the C API's headers. The add-on's smoke test compiles and links a program against them.
- `:latest-android` no longer carries the GStreamer, LiteRT, ONNX Runtime and OpenCV build scripts (CON365). They could
  not start there, because the files they load first were missing, and no consumer used them.

## 2026-12-29 — `/workspace` ships empty

- The published image held an empty `hailort.log` in `/workspace`. The Hailo step now turns that log off, and the build fails
  if any step leaves a file there.
- `FT_QEMU_SYSROOT` is the only place searched when it is set. Three suites that assumed a runner now pass in the image too.

## 2026-12-29 — LiteRT no longer writes past cpuinfo's L2 list (CON364)

- LiteRT fetches the same faulty cpuinfo as ONNX Runtime did. `patches/litert/003-cpuinfo-l2-count.patch` lets its CMake
  module patch that source, for the Linux libraries, the wheel and Android (record 170). The images get it with their next build.
- Both cpuinfo patches also take the merged cpuinfo#414: two texts of `/proc/cpuinfo` end inside their buffers (CON367).
- Ubuntu Ports has riscv64's `libgcc-s1` `16-20260322-1ubuntu1.1` now, so the arm64 chain no longer waits for it.

## 2026-12-29 — A red baseline names its failure

- When a mutation's own test is already red, `verify_mutations.py` prints the failed lines from the middle of the output too.
  Before, it showed only the first and last three lines.

## 2026-12-29 — The patch register follows upstream

- Merged: iree#25575 (WN25) and iree#25526 (87). Both patches stay until a release contains the fix.
- llama.cpp for the K3 moves to build b13802, which contains llama.cpp#35658. Patch 144 is gone, and 143 is rebased onto it.
  Not yet run on a K3.
- NVIDIA does not plan to support GCC 16 in DeepStream and suggests a fork (#174, records 91 and 162). Both workarounds stay.

## 2026-12-29 — `make` compiles again in the published images (CON379)

- `linux/Dockerfile.torch` empties `TARGET_ARCH` after its last build step. GNU make puts that variable into its own compile
  rule, so `make a.o` ran `cc amd64 -c a.c` and failed. `TARGETARCH` still names the arch.
- The contract row `make-cc` compiles a file that way in every image. The published images get the fix with their next build
  ([docs](docs/image-decisions.md#the-published-images-leave-target_arch-empty)).

## 2026-12-29 — The license catalogue knows D3D12Core.dll

- `shared/licenses/native-components.json` has an entry `d3d12core` with Microsoft's license text. GenAI's DirectML wheel
  brings the file, and Microsoft's package lists it as distributable. An app takes the entry like any other row.

## 2026-12-29 — The web apps' start screen speaks French

- `shared/web/javascript/`: `setMessage` takes a French text as its last argument, and the cookie notice and the loading
  message have one. A call without it stays English for a French visitor. Each app gets both files with its next sync.
- The German cookie notice says "du" now, as the website does.

## 2026-12-29 — An app's own Flet client carries its name and icon (CON109)

- The client that `flet_anthology` builds takes `name`, `gui_script` and `icon` from `packaging/app.json`: the title, the
  window's class on Linux, and `flet.exe`'s icon and description on Windows ([docs](docs/python-app-flet.md)). Until now
  each app's window showed Flet's icon under Flet's name.
- `StartupWMClass` in a Python app's desktop entry is that command in every format. An AppImage named `AppRun` there and a
  Flatpak its wrapper, which no window is called.
- The GenAI library in a Linux bundle finds the bundle's ONNX Runtime. `chain_genai` had stopped every bundle at the
  provenance check, which no pull request here builds.

## 2026-12-29 — A Python app's package can run language models (CON109)

- `chain_genai` in `packaging/app.json` puts the image's ONNX Runtime GenAI wheel into the bundle, on Linux and Windows x64
  ([docs](docs/python-app-genai.md)).
  OrchestrANT's assistant needs it: without the wheel an installed app has no local model.

## 2026-12-29 — An app builds its own Flet client (CON109)

- `flet_anthology` in `packaging/app.json` names an app's ANThology checkout. `python-app-bundle.sh` and
  `New-PythonAppBundle.ps1` then build the desktop client from it instead of taking the image's. So a change in ANThology
  needs a submodule pin and no image. Owner decision, because ANThology changes often.
- `install-flet-client.sh app <out> <checkout>` and `Install-FletClient.ps1 -AnthologyTree` do it. ANThology's version may
  differ from the committed lock; every package from pub.dev must still be in it with the same sha256.

## 2026-12-29 — The Flet client draws ANThology's widgets (CON109)

- The image's Flet client, desktop and web, is built with ANThology's `packages/anthology_flet`. A Python program gets
  OmniAccelerANT's frame, search, pages, charts and legal texts from the widgets themselves. Linux on every arch and
  Windows x64 share the trim and the pins `ANTHOLOGY_COMMIT` and `ANTHOLOGY_SOURCE_SHA256`.
- `/opt/flet-client/BUILD` names the commit: `extensions=anthology_flet@<commit>`. Contract row `flet-client` compares it.
- Both locks are renewed: 21 packages join, and `material_ui` and `cupertino_ui` move. The Linux client grows from 37 to 44 MB.
- Built by hand with `install-flet-client.sh` on amd64. arm64, riscv64 and Windows wait for the next chain.

## 2026-12-29 — x265 4.4, from GitHub

- `X265_VERSION` is 4.4 and follows `Multicorewareinc/x265`; x265 left Bitbucket, where 4.2 is the last tag. The tarball equals the tag.
- With clang-cl 23.1.7 and our switches, 4.4 builds and encodes on the host. No Windows image has been built with it.
- The bump helper takes the hash GitHub publishes for the source tarball, and refuses a release without one.
- `x265.pc` still names no advapi32, so WM44 stays.

## 2026-12-29 — The lldb and x265 fixes are open upstream

- Record 163 is [llvm#257028](https://github.com/llvm/llvm-project/pull/257028), open for review.
- WM44 is [x265#1102](https://github.com/Multicorewareinc/x265/pull/1102), open for review and checked with MSVC and clang-cl on `master`. x265 moved to GitHub in 2026-04; our draft still named Bitbucket.

## 2026-12-29 — A release can publish what `develop` already built

- A run of `release.yml` with `candidate=true` on `develop` finishes a release and keeps its files. The new reusable `release-finished.yml` publishes them on `main` for exactly that commit, so nothing is built twice. Without a candidate `main` builds as before. No consumer changes until its `release.yml` calls it ([Build once](docs/release-build-once.md)).

## 2026-12-29 — A nightly run no longer cancels a release candidate (CON377)

- `build-docs.yml` groups its site build by workflow too. A nightly run and a candidate on `develop` shared one group, so the
  later one cancelled the other's docs job, and with it the release.
- [Build a release once](docs/release-build-once.md#what-counts) says what becomes of a site that a lane publishes.
- `Host.RustDesk.Tests.ps1` defines its helpers in `BeforeAll`. A new `BeforeEach` had made it a Pester suite, where helpers at
  the top of the file do not exist, so 7 tests failed in the nightly run.

## 2026-12-29 — A release candidate can keep its docs site (CON377)

- `build-docs.yml` takes `retention-days`, 7 by default. OmniAccelerANT's candidate keeps the site with its demo until `main`
  puts it online. Before, that site waited for a web lane that no longer runs on `main`, and would have stayed old.

## 2026-12-28 — MLIR no longer needs the complex-number define

- WN56 is gone. IREE v3.15.0's MLIR uses its own `mlir::Complex`, so `_SILENCE_NONFLOATING_COMPLEX_DEPRECATION_WARNING` silenced nothing.
- Proof: all 1262 MLIR and StableHLO sources at the pinned commits compile with clang-cl 23.1.7 and MSVC 14.52 without STL4037. A control file with the same flags raises it. IREE's own code and torch-mlir name no non-floating `std::complex`; they were searched, not compiled.
- `Measure-BuildWarnings.ps1 -Baseline` lists three floods now.
- Record 45: the CI of tvm-tirx#298 waits for a committer's `approve ci`.

## 2026-12-28 — pyhailort's build tools are pinned

- `PY_PYBIND11_LT3_VERSION` 2.13.6 and `PY_SCIKIT_BUILD_CORE_VERSION` 1.2.1 replace two open version ranges (168). Built with them in the published amd64 image, the module equals the shipped one, byte for byte. Upstream needs pybind11 below 3, so Renovate offers that key 2.x only.

## 2026-12-28 — The owner can ship one version of the GPU packages without a check on a card

- `gpu-promote.yml` takes `untested-version` and `version-file`. When the caller's version is the named one, the promotion skips the hand receipts and warns. The clean host's receipt and the approval stay required, and every other version needs its receipts as before. `stage_gpu_artifact.py` has `--untested-on-gpu` for it.

## 2026-12-28 — One HailoRT patch is gone, and an unchecked TensorFlow download stops

- The pyhailort build no longer passes `pybind11_DIR` (157): scikit-build-core gives CMake site-packages, and in the published amd64 image the wheel is the same, byte for byte, without it. Leaving out 72 gives an empty module, and leaving out 73 stops the build, so both stay. The module imports on Python 3.15.2.
- FFmpeg's TensorFlow C SDK stops when `TENSORFLOW_C_SHA256` is unset. Before, it warned and fetched the archive unchecked (166). The feature is off by default.
- `migraphx_sdk_closure_tests.py` takes Git Bash on Windows instead of the WSL launcher. It failed 22 cases there and left files in the repository root; now all 10 tests pass and nothing is left behind.

## 2026-12-28 — Slang 2026.24.2

- `SLANG_VERSION` moves from 2026.23.1 to 2026.24.2. naga 30.0.2 and 31.0.1 take all 85 WGSL files of OxidANT, whose shaders now copy a uniform before a function takes it.
- That release honours `[vk::invariant]`, which OxidANT's and BeschleunigerBallett's shaders carry. The two passes that add `Invariant` (44, WN45) find nothing to add then. They stay until every image ships the new compiler.
- `SLANG_SOURCE_COMMIT` lost its `bump:hold`. The commit comes from the version's tag, so the hold let the version move without it, and riscv64's source build would have refused the tag.

## 2026-12-28 — libvpx 1.16 and the cuDNN arm64 address

- The Windows GStreamer builds libvpx 1.16.0 (`meson-1.16`), whose C++17 default replaces our `cpp_std` override (WM49). With clang-cl, 1.15.2 fails without the override and 1.16.0 builds, on x64 and arm64. A VP8 and VP9 round trip gives the same sizes and error for both. The bump keeps the pin when a new GStreamer names an older port.
- `Install-Cuda.ps1` asked for `_cuda13.5-archive.zip` on arm64, a 404. NVIDIA names both platforms by the CUDA major, and the pinned hash was already that file's. The bump now refuses a manifest with another name.

## 2026-12-28 — vvdec links with GNU ld again

- `install-vvdec.sh` failed on `develop` since the removal of `--allow-shlib-undefined` (161). That option had also replaced `LDFLAGS`, so vvdec linked with GNU ld. Without it lld ran, and lld cannot read GCC's LTO objects. The script now sets `USE_LLD=false`.
- The removal had been proven with a plain CMake call, not with the script. The script itself now builds v3.3.0 on amd64, arm64 and riscv64, with the size and exports of the earlier libraries. `test-vvdec-linker.sh` fails without the setting.

## 2026-12-28 — Four local patches are gone

- vvdec builds without `--allow-shlib-undefined` (161) and `-Wno-error=unused-but-set-variable` (170). v3.3.0 gives the same library, byte for byte, on amd64, arm64 and riscv64. The `maybe-uninitialized` waiver (83) stays: riscv64 fails without it.
- The arm64 OpenCV lane drops `/D_USE_MATH_DEFINES` (WN8). OpenCV 5.1.0 sets the define itself where it needs it: all modules but one file compiled for arm64 without ours, and that file fails the same way with it.
- `Install-Cuda.ps1` no longer writes an `nv/target.h` stub (WH19). No header of the pinned CUDA and no source we checked includes it. `Assert-CudaHeaders` still requires the real `nv/target`.
- Slang stays at 2026.23.1: naga 31.0.1 refuses the WGSL of 2026.24.2 in the same four OxidANT shaders as 30.0.2.

## 2026-12-28 — Five upstream drafts, checked against today's sources

- New drafts: x265 names advapi32 in `x265.pc` (WM44), and lldb's CTF plugin names zlib (163). lldb fails only with `LLVM_LINK_LLVM_DYLIB=ON`, as our build sets it; static LLVM libraries hide the defect.
- The three GStreamer drafts (WM3, WM4, WM13) apply to today's `main`. They are plain diffs with facts now, because GStreamer takes no AI-written text. Nothing is filed.

## 2026-12-28 — Three local patches go upstream

- Filed: distutils#452 looks for `PCbuild` in the base installation (WN50), and onnxruntime-extensions#1195 keeps a C++ standard newer than 17 that the caller sets (WO31).
- Filed: iree#25575 makes clang-cl take the 64-bit fallback instead of `__udivti3` (WN25). The owner approved its change and text first, as IREE's AI policy asks.
- IREE merged #25544, so `setup.py` honours the stable-ABI switch (86). Our rewrite stays until a release has it. Every other stored upstream state matches the live one.
- The new Windows suites share their fixtures: one cargo-retry runner and one set of meson setup arguments.

## 2026-12-28 — Windows x64 app packages can carry Flet's desktop client

- `flet_client` in `packaging/app.json` also takes a list of platforms, `linux` and `windows-x64`. `true` and `false` mean what they did, and `true` still fails on Windows arm64, which has no client.
- `New-PythonAppBundle.ps1` copies the image's client to `flet-client\windows`, puts its VC++ DLLs beside `flet.exe`, and the launchers point `FLET_VIEW_PATH` at it. The published `:winamd64` has carried the client since 2026-12-14.
- A Linux bundle with the client builds: `libsecret` no longer reaches `runtime/` before the Python runtime, which wants a fresh directory, and the client's plugins look for the engine beside them, not on their build host. `gtk-runtime.py` takes only the libraries the client needs, ships each one's copyright file, and knows the texts of the image's own GCC. The `.deb` declares `libegl1` and `libgles2`, which the window opens by name. Flutter's bridge to Java stays out, since the client never opens it and it needs a JVM.
- The app ships Flet's licence text itself, as `licenses/flet-LICENSE`. The builder refuses an app without it.

## 2026-12-27 — The full patch register reconciles independent fixes and local policy

- The register now covers 266 records and 63 patch files. Linux records 151–170 and Windows WM47–WM53, WN55–WN60, WH19, WL45, WO33 and WO34 are new; no patch was deleted and no upstream issue or merge request was posted.
- Live tag checks removed the assumed GStreamer 1.29.3 retirement: 1.28.10 contains several fixes missing from pinned 1.29.2, while WM1 and WM5 have no verified containing tag. Every fixed-upstream row names its pin blocker and clean A/B; no removal is approved.
- Cargo retry recovery and CUDA header-order tests pass. Static application passed all 24 applicable pinned patches, with three Flet patches left to their lockfile gate. Full pinned build, ARM64, riscv64 and ROCm removal proofs remain blocked.

## 2026-12-27 — Full local-patch audit classifies mixed records

- WM9, WH14, WM15 and WO33 are filed upstream work; WN50's import-lib half is draft-ready; WO24, WN24, WM47 and Linux 78 are not-filed actions. No issue or merge request was posted.
- WO29, WN50, WN24, WM35 and WH15 were split into independent policy, upstream and removal-proof decisions. No patch was deleted; removal candidates stay local pending their named A/B builds.
- Direct probes reproduced FFmpeg's empty-export success, WN24's independent flags, WM14's three diagnostics and WO31's Ninja rejection. Current-pin checks kept WO27, WL9, WL10 and WL44 local.
- WO15 is fixed upstream by CUTLASS#3896 in 4.9.0, while ORT still pins 4.7.0; its minimal host A/B reproduced the old specialization error and the 4.9 pattern passing. WO20's fixture now names the actual KleidiAI 1.30.0 pin, WO33 retirement requires both GenAI and CUDA pins, and WO29's comment no longer asserts an unproven zlib cause.

## 2026-12-27 — Local-patch removal candidates stay local

- Focused suites and isolated A/B probes earned no removal or new upstream filing. WO30, WM36, WN41, WM27, Linux 56, Linux 69, Linux 99 and Linux 150 stay `wont-file`; their records name the remaining proof.
- The csound disable formerly sharing Linux 56's anchor is now record 150, separate from skia. The existing signedness defect stays `not-filed` in record 55; no upstream posting was made.

## 2026-12-28 — PCs that are not always on update by one click

- New playbook `update-pcs.yml` and Semaphore template *Update my PCs*, started by hand. It updates every host of the new inventory group `pcs` that answers and skips the others. The steps are those of *Update Windows*.
- A PC restarts only when nobody is signed in; otherwise the log says `RESTART DUE`. A PC with less than 20 GB free is refused. `win-1` restarts as before. See `docs/pc-updates.md`.

## 2026-12-28 — The fleet's update ends green on the control node again

- *Update the fleet* failed at its last step on 6, 13 and 20 December. systemd refused the timer's path with `..`, and a reboot scheduled first closed SSH for that step. The path is normalized and the timer comes first.
- The control node now reboots five minutes after the run instead of two, so Semaphore is recreated on its new image before that.

## 2026-12-28 — Quality reports follow declared CI artifacts

- `code-quality-report.yml` adds `quality-report-mode`: `legacy` preserves every caller, `on` and `off` are explicit, and `auto` ORs the old boolean with the declared `ci-artifacts` capability. Manual dispatch declares the same defaults and accepts every mode. Install, grading and the 90-day upload share the resolved answer; the always-on measurement upload is unchanged.
- `quality_report.py --print-capability ci-artifacts` reads remote-backed `[[artifact]]` rows without creating report output or fetching artifacts. False, true and malformed input have distinct exit statuses. Malformed schema, UTF-8 and artifact rows fail closed with exit 2, with regression and mutation coverage for the probe and every resolver mode.

## 2026-12-27 — The disk cleanup survives a program that exits

- `Clear-DiskSpace.ps1 -ScratchRoot` read a running program's path twice and stopped with an error when it exited in between.

## 2026-12-27 — RustDesk updates follow GitHub through Ansible

- Existing Linux `rustdesk` and `rustdesk-unattended-wayland` installations now select the newest stable matching `.deb` from GitHub during *Update the fleet*. The selector follows release pages, preserves the package variant and architecture, handles Debian version metadata without downgrades, and verifies the release asset's SHA-256 before `apt` installs it.
- Existing Windows MSI installations follow the same release gate during *Update Windows*, in a PowerShell 7 that the lane looks up on each run: the protected runtime, or the stable Store package installed for all users. The lane fails closed on installation or scheduled-task query errors, backs up nonempty service and found user configuration, refuses active or unverifiable sessions and a running Chocolatey update, and restores the legacy schedule after a failed lane. It installs the matching `.msi`, verifies the version and service after a bounded startup wait, and handles a requested reboot through a bounded disconnect-tolerant poll that requires a changed `LastBootUpTime`. The manual installer uses `$PSHOME\pwsh.exe`; OpenSSH setup checks and persists the protected runtime.
- Windows Update, winget and scoop keep the host's own shell. An earlier state of this change ran all of *Update Windows* through the protected runtime, which `win-1` does not have, and the first live run (Semaphore task 124, 2026-12-28) failed at its first task before any update.
- The build number that RustDesk's Windows executable reports (`1.5.3+71`) counts as the same release. Without that, every successful MSI update would have ended as a version mismatch.
- `linux/ansible/ssh_config` sends keepalives, so a connection left dead by a reboot ends after three minutes. On 2026-12-27 `srv-1` was back seven seconds after its reboot, but *Update the fleet* waited two hours on the old connection, failed, and never reached `pi-1`.
- On Linux an open session is a `--cm` process with an established connection, and it postpones RustDesk instead of ending the serial fleet run. One host's connection manager had outlived its sessions by up to six days and would have blocked every update there.
- The Windows lane names registry hives as `HKLM:\` and passes `msiexec` a path without a forward slash. The first live runs failed on both, before they changed RustDesk.
- `docs/rustdesk-updates.md` owns the configuration, the safety rules and the PowerShell lookup. The offline suite covers selection and wiring; real-Ansible loopback tests cover the lookup and the reboot. Downloaded ARM64 `.deb`, ARM64 `.msi`, and unattended x86_64 `.deb` assets matched their published digests. Real `.deb` and MSI updates to 1.5.5 passed on riscv64 Linux and ARM64 Windows on 2026-12-28; the protected runtime's live ACL and startup remain untested.

## 2026-12-27 — GStreamer's Windows build checks certificates again

- `Build-GstreamerFromSource.ps1` no longer turns off git's certificate check for the whole build (register entry WM19). Other
  clones in the same containers had it on all along. A test keeps the switch out of every Windows build.
- `./vulkansdk` runs with `--skip-deps`, so the SDK stage writes no apt setting that answers every prompt with yes (entry 43).
- Three more entries are gone, each tried first. libffi comes from GStreamer's own hashed wrap (WM23): both versions build with
  clang-cl and pass their tests. cerbero builds its own `m4` (15). OpenCV keeps its CMake policy (WN4), which only warns.
- The OpenVINO plugin ships from its own install rule, without the empty run path entry the packaging pass removed (entry 99).
- The shared `.pre-commit-config.yaml` formats CMake files with gersemi.
- cmake-format is gone from the hub: its locked project, its patched lexer (entry 47), its config and the gate's old branch.

## 2026-12-27 — Snapdragon's NPU for the family's programs

- G6 (`Test-OrtProvenanceTree`) knows the image's QNN plugin as a reference. It called the copy in a program `UNPROVEN`.
- `ort-plugins.json` and the Rust helper name Qualcomm's plugin. `Copy-ChainQnnBeside` puts it into a Windows arm64 package, with
  the NPU files of Snapdragon X and X2 and their licences; `Get-OrtPayloadFinding` knows it as a chain file.
- First run on a real NPU, a Snapdragon X: the detector needs 22 ms a picture there, 34 ms on the CPU and 55 ms on DirectML.
  Measure on the desktop: a program started over SSH needs 152 ms on the CPU.

## 2026-12-27 — A crash in Microsoft's software renderer gets one more run

- `Invoke-StagedTests.ps1` runs a test binary once more when Windows names a module of its `rerun_on_fault` list as the
  place of the crash. The first crash stays visible as a warning, and a second one fails the lane.

## 2026-12-27 — An x64 Windows lane can run its tests in jobs of their own

- `container-ci-windows.yml` uploads a `test-artifact-dir` on amd64 too. BeschleunigerBallett's GPU suites take over two
  hours there, and behind the build they hit the job's limit of four.

## 2026-12-27 — riscv64 cross builds use the image's own clang

- `riscv64_cross_llvm_dir` takes the image's clang 23, the x64 lane's compiler, and Ubuntu's clang 22 only without it.
  Ubuntu's refused three of BeschleunigerBallett's test files that compile with ours.

## 2026-12-27 — Slang goes back to 2026.23.1

- 2026.24.2 writes WGSL that naga 30.0.2 refuses in four of OxidANT's shaders, so the pin is held.
- `Install-PinnedSlang` reads version and hash from `versions.env` alone. An older image set only the version, and the
  download then failed its hash.

## 2026-12-27 — An MSI unpacks in the card test's own folder

- The card test of the Windows AMD package failed with error 1603 before it reached the card. A font lay at 268 characters, and
  Windows Installer writes no path over 259. `windows_installer_payload.py` names its folder shorter, which saves 20.

## 2026-12-27 — A card test on Windows finds CUDA first

- `gpu_hand_run.py` looks for CUDA on `PATH` before it downloads a Windows NVIDIA package, and names the missing library. Such a
  check failed after a download of 456 MB, with a loader error deep in the app's output. `GPU_CUDA_LIBS` now names the folder
  on Windows too.

## 2026-12-27 — One badge set for every repository

- `readme_badge_table.py` writes the same badges with the same labels in the same order everywhere. A badge appears when
  the repository has the workflow; the rest is behind `All workflows`. An override file can no longer rename or add one.
- A status badge counts push runs on the default branch only. A cancelled pull request from `develop` to `main` turned
  seven badges of AccelerANTgine red.
- A platform lane runs inside Nightly, so its badge names the platform instead of the last manual run's result.

## 2026-12-26 — An image pull that hangs in WSL has its entry

- Docker's settings name `wincred.exe`, and `nerdctl` waits for it before the first byte.
  [What to do](docs/windows-failures.md#an-image-pull-hangs-before-the-first-byte).

## 2026-12-26 — Why uploads to the shared cache break on Windows, and the host value against it

- Windows gives up on a lost TCP segment after about 19 s. On a full uplink that broke 14 of 419 test uploads to the
  bucket, and 0 of 461 with a 150 s limit on the socket. sccache does not repeat an upload.
- `TcpMaxDataRetransmissions` = 8 on the host is the answer, not a patch: `docs/sccache-standard.md`. It needs a restart,
  and the test after the restart is still open.

## 2026-12-26 — gersemi formats the CMake files

- gersemi 0.30.0, locked in `quality/gersemi`, replaces cmake-format, whose last release is from 2020 and needs our
  lexer patch on CPython 3.15. The preflight slug `cmake-format` is now `gersemi`, the root `.gersemirc` replaces
  `.cmake-format.yaml`, and the gates image carries the new tool. `docs/cpp-and-python-tooling.md#gersemi`.
- `code_quality_gate_cmake_format` is the one CMake formatter gate, for the hub and for consumers. Where
  `.cmake-format.yaml` exists and `.gersemirc` does not, it still runs cmake-format, as `Invoke-CmakeFormatStep` does on
  Windows, and `Test-CmakeUvProjectWiring.ps1` accepts either project. So this pin alone changes no consumer;
  `shared/config/README.md#from-cmake-format-to-gersemi` has the steps to move.
- `code_quality_ensure_gersemi` accepts only the locked release and never builds one from source.
  `code_quality_run_gersemi` fails on a missing `.gersemirc`, on a key gersemi does not know and on a CR or a BOM, which
  gersemi itself accepts; its rewrite removes both. On both systems each run gets an empty cache of its own, because
  gersemi's cache passes a file by size and time.
- `test-gersemi.sh` (47 assertions) and 26 recipes are new. The recipes `cmake-format.gate-runs`,
  `cmake-format.runs-first-alone` and `cmake-format.uv-missing-refuses-once` are now `gersemi.*`.
- Three commits format 36 of the 40 CMake files, and only whitespace changed. 35 recipes follow the new text;
  `.git-blame-ignore-revs` names the three commits. The next Linux chain compiles ONNX Runtime Web once more, because
  `wasm.cmake` is part of its cache key.
- Not covered: the layout of arguments of a command gersemi does not know, and a CR or a BOM on Windows.

## 2026-12-26 — Windows patches tried one by one

- Each patch was left out of a small build in the toolchain image (clang-cl 23.1.7), not in a full media image.
- Gone: WN21 (IREE's egg-info; both Python builds pack a correct wheel without it), WL11 (protoc's Objective-C and Rust
  generators; protobuf 6.31.1 builds and runs them) and WM26 (graphene's `sse2=false`).
- WM13 shrinks. Our stub `unistd.h` had switched subprojects to their Unix branch, and five POSIX defines repaired that. One
  define remains, and the forced `io.h` is now WM46.
- `nvcodec` is on: GStreamer decodes and encodes on NVIDIA GPUs. opus gets its SIMD code on amd64 (WM27).
- `svtjpegxs` is on for amd64: the wrapped SVT-JPEG-XS 0.9.0 (BSD-2-Clause-Patent). 30 frames of 720p go through encoder and
  decoder at a quarter of the size and come back within 0.03 of 255 on average.
- WN25 stays: without it `iree-profile.exe` misses `__udivti3`. A two-line IREE fix replaces it.
- Three drafts wait in `windows/upstream`: IREE's 128-bit division, GStreamer's flex argument, libnice's `io.h`.
- GStreamer compiles whole for amd64. For arm64 only the four OpenSSL links fail, because the probe skips the step that finds the
  arm64 OpenSSL.
- Not proven: GStreamer's libav, OpenCV, ONNX and LiteRT plugins without the defines, and any image with the changes.

## 2026-12-26 — Two more dead patches go

- Entry 4, libcamera's libtiff dependency: v0.8.0's `cam` and `qcam` name libtiff themselves. A riscv64 cross build of
  `cam` with DNG output links without the patch; arm64 never had it.
- Entry 5, GStreamer's lame probe: header and library come from the same `libmp3lame-dev`, on ports too, so a sysroot with only
  the header does not occur.
- Not proven: a full riscv64 media image without the two.

## 2026-12-26 — Every pin moves, and the patches the new releases carry go

- `renovate-local.sh` reports again: it turns off the preset's `cloneSubmodules`, which Renovate refuses on `platform=local`.
- It counts a named tag of our own published image as nothing to look up. A malformed version of it stays a finding.
- Every pin with a newer release moves. The larger ones: LLVM 23.1.8, ONNX Runtime 1.32.0, GenAI 0.20.0, PyTorch 2.16.0,
  OpenVINO 2026.5.1, IREE 3.15.0, CUDA 13.5.1, DeepStream 9.2.0, QNN 2.53.0, Vulkan 1.4.370.0, Rust 1.101.0, Flutter 3.50.4,
  Flet 1.2.0, Python 3.15.3, Node 26.15.1, CMake 4.5.2, uv 0.14.0, Renovate 45.54.6. No image is built with them yet.
- Held: `PYTORCH_CUDA_INDEX` at cu134 (OrchestrANT's extra names it), DeepStream's SBSA image at 9.1 (NVIDIA has no 9.2 one),
  protoc and protobuf (LiteRT-LM's), and the AMD GPU plugin's commit (the measured one).
- Two patches go: WO17 (ONNX Runtime 1.32.0 brings an onnx whose `ScopedHandle` clang-cl compiles) and 96 (serious_python takes
  the seeded files through `SERIOUS_PYTHON_BUILD_DIST` and `SERIOUS_PYTHON_DART_BRIDGE_DIST`). Entry 97 loses its JDK override,
  because Flet 1.2.0 wants the image's JDK 21.

## 2026-12-25 — sccache 0.23.0, with three small emcc patches

- Windows pins mozilla's 0.23.0. It is a security release: ten advisories, most of them in `sccache-dist`.
- The hub's Linux build moves to v0.23.0. `0001` and `0002` are in it (mozilla/sccache#3119, #3124), so records 30 and 31 are gone.
- The large `0003` gives way to three small patches. It had
  missed `EMCC_CFLAGS` in the preprocessor cache key.
- The owner closed mozilla/sccache#3308, #3309, #3333 and #3334: too narrow for upstream. The three patches stay ours (32), and
  `sccache-launcher.sh` keeps sccache from running twice (34).

## 2026-12-26 — GCC's header units follow their headers

- `gcc_header_unit_launcher.py` builds its units again when a listed header changes. Until now a kept build directory
  went on importing the old header, and GCC called a new function in it undeclared.

## 2026-12-26 — Container images get a disk of their own on WSL

- `New-WslImageDisk.ps1` creates a vhdx and `image-disk.sh` hooks it up for `~/.local/share/containerd`. It comes back at every
  start of the distro, and containerd waits for it: `docs/wsl-image-disk.md`.
- `Repair-WslDisk.ps1 -Rewrite` failed at 97 % because the free room of C: was scattered. After `defrag C: /X` it took the list
  from 92 % to 50 % in 90 minutes. The page says how to measure that first.
- The delete guard exempts `test-image-disk.sh`, whose fake `mkfs` it read as a real one.

## 2026-12-26 — LiteRT-LM 0.21.0 builds with CMake, on arm64 too

- Windows: a chain's second stage keeps the versions the driver passed. `Import-Versions.ps1` took them for baked values and
  put the base image's old ones back.
- The host-tool pass of an arm64 build no longer hides variables of the script it runs. The arm64 LiteRT-LM image build stopped there.
- The arm64 LiteRT-LM build defines `__SEH__` for C files, so clang-cl compiles protobuf's arm64 assembly (WL44).
- XNNPACK's i8mm kernels are built with `fp16` too, as upstream does. LiteRT-LM's newer kernels need it.
- Windows builds `litert_lm_main.exe` with upstream's CMake presets, clang-cl and sccache. The Bazel lane is gone.
- WL12 to WL18 are gone with it: the Highway pin and its AVX-512 switch, the Dawn hash, the minizip mirror, the Android
  edits, the `python3` shim and Bazel's clang-cl setup. Thirteen pins left `versions.env`.
- The arm64 bundle carries LiteRT-LM for the first time.
- **Lost:** LiteRT-LM's WebGPU backend, and on rocm its DLLs with DXC. Upstream's CMake build has no GPU backend yet,
  so callers pass `--backend=cpu` to `litert_lm_main.exe`.
- Every source it fetches is locked by commit in `shared/upstream/litert-lm/`. tokenizers-cpp gets a `Cargo.lock` (WL43).
- The XNNPACK arm64 flags moved to `WindowsXnnpack.Common.psm1`, shared with the LiteRT build.

## 2026-12-26 — Dead workarounds are gone

- FFmpeg's `-U__USE_TIME_BITS64` (61): glibc sets the macro again, and the object files are identical without it.
- TVM's `cxxabi.h` shim (46): no LLVM we use has that header, so it never fired.
- GStreamer's GES `_commit` patch (WM11): GstValidate is off, so the code is never compiled. The second compile attempt stays.
- LiteRT-LM's CMake lane (WL19 to WL42): nothing called it. Two scripts, their patches and shims are deleted.
- `onnxruntime.rc`'s byte filter (WO10): the file is plain ASCII at our pin.
- The zbar and pkg-config redirects (58, 19): both primaries serve the recipe's sha256, and cerbero falls back to the freedesktop mirror.
- LiteRT-LM's edit of bare Android rules (WL15): 0.20 has none. The check that stops on an unknown shape stays.
- OpenCV's FindPythonInterp stub (WN5) and the `CMP0148` half of WN4: our presets skip `find_python`, so neither was reached.
- The MIGraphX plugin's `__HIP_PLATFORM_AMD__` define (106): `hip::host` passes it.
- GenAI's edit of the installed STL (WO31): the onnxruntime-extensions build as C++20 instead, where `<coroutine>` accepts clang-cl.
- FFmpeg's hand-written version files (WM38) stay: the image build without them ended with `Version: ..` in
  `libavcodec.pc`. A test holds them now.
- WO31 builds standalone on x64 with DirectML. The image build still has to prove CUDA, the Python bindings and arm64.

## 2026-12-26 — riscv64 cross builds can scan for header modules

- The CMake toolchain names the riscv64 baseline on the command line. `clang-scan-deps` never runs the compiler wrapper
  that carried it, and refused BeschleunigerBallett's `vulkan.hpp` module.

## 2026-12-26 — The license of libnice and FreeType is chosen

- The packages use libnice under LGPL-2.1, and the notices say so. Upstream's own answer and both texts stay.
- FreeType in Pillow's Windows wheels is used under the FreeType License.

## 2026-12-26 — The WebDAV downloader takes the current client

- `WEBDAVCLIENT_REF` is `4d9f0473`, the head of WebDavClient's `develop`. An install no longer brings NumPy and Cython.
- The client refuses four more names that Windows reserves: `CONIN$`, `CONOUT$`, `COM0` and `LPT0`.

## 2026-12-26 — A crate policy can belong to another folder

- `stage-cargo-licenses.py --policy-root DIR` reads the policy's `workspace` texts from `DIR`, by default from the workspace.
  OrchestrANT, which builds OxidANT's crates with OxidANT's policy, no longer has to rewrite its paths.

## 2026-12-26 — The crate list names where each crate's source lies

- `stage-cargo-licenses.py` writes `source_address` for each crate into `manifest.json`: its archive on crates.io, or the
  repository and commit of a git source. A crate under MPL-2.0 ships with that address, also where only this list travels.
- The third-party notices read it from there, so the rule stands in one place.

## 2026-12-26 — Linux wheels can be built from the checkout, too

- `ci_packaging.sh --binary-wheel-source checkout` builds the GIL and the free-threaded wheel from the checkout, as
  `-BinaryWheelSource` does on Windows. The default, `sdist`, changes nothing.
- OrchestrANT's free-threaded wheel needs it: its Rust engine is not in the sdist
  ([`python-ci.md`](docs/python-ci.md#what-a-binary-wheel-is-built-from)).

## 2026-12-26 — The data fetcher prints the names of a lock

- `fetch-data-lock.py --list` prints the file names that a lock pins and fetches nothing. `--suffix .onnx` prints the one with
  this ending, `--first` the first of several. Bash scripts no longer need a reader of their own.
- `--skip-suffix=-dml` leaves out the archives with this ending. An archive that `--only` names still comes.

## 2026-12-26 — A Python app bundle keeps out a host's versioned GStreamer names

- Its launchers unset `GST_PLUGIN_PATH_1_0`, `GST_PLUGIN_SCANNER_1_0` and `GST_REGISTRY_1_0`, as the other packages' do. The
  Debian dependency scan knows the line now ([why](docs/linux-package-launchers.md#gstreamer-in-a-bundle)).

## 2026-12-25 — a refused download leaves no open response

- `fetch-data-lock.py` closes the server's error answer at each attempt. OrchestrANT's arm64 lane went red on a 503 of
  GitHub's file server, because pytest reports a response that nobody closed.

## 2026-12-25 — The Python lanes no longer start the template's demos

- Each test leg started four profiling demos and a `py-spy` record. OrchestrANT and WebDavClient dropped those files.
- The Windows lane runs `pytest bench/` as the Linux one does, and only warns when it fails. It ran two demos before.

## 2026-12-25 — The images' `cxxbridge` follows OxidANT's lock

- `CXXBRIDGE_CMD_VERSION` is 1.0.206. It stood one version behind, so Corrosion built its own in every fresh tree.
- `bump_versions.py` reads it from OxidANT's `Cargo.lock`. Renovate took the newest crate, which can also run ahead.

## 2026-12-25 — One registry client, and a login stays with its registry

- `linux/scripts/01-core/registry_client.py` holds what five scripts did on their own: split a reference, find the
  login, get a token and read a manifest. Three of them read `~/.docker/config.json`, each in another way.
- `registry-config-label.py` took a stored login when the host was only a part of its key. A login counts for its own
  host alone now, and a redirect does not carry it on.
- The bytes of every answer must match their digest. Only `registry-digest.py` checked that.

## 2026-12-25 — A twin of the GStreamer build config is gone

- Nothing called `write-python-build-config.py`, which equalled `gst-python-build-config.py` in 63 of 65 lines.

## 2026-12-26 — Renovate moves its pull requests at night only

- The shared preset sets `updateNotScheduled` to false, and submodule digests move between 1 and 5 am UTC. Before, every
  push to develop rebased the open hub pin pull request of each repository and started its workflows again.

## 2026-12-25 — The workflow lint sees more ways to make a release by hand

- The rule `gpu-packages` also finds `gh release` with more blanks or with an option before `create`, and a `gh api` call
  that writes to `/releases`.

## 2026-12-25 — The AMD host setup follows the images' ROCm

- [Its commands](docs/linux-host-setup.md#a4b-rocm-user-space-for-the-amd-gpu-packages-therock-the-images-pins) read the
  release from `versions.env`. They named ROCm 10.1 and MIGraphX 2.18.0 after the images had moved to 10.2 and 2.19.0.

## 2026-12-25 — The GPU hand command checks an AMD card under WSL

- `gpu_hand_run.py` runs an AMD check under WSL in `:latest-rocm`, on the first card that is no processor graphics
  ([how](docs/gpu-hand-receipts.md#under-wsl)). The steps are those with which OmniAccelerANT's package passed on an
  RX 9070 XT. The command itself has not run on a card yet.
- One HIP copy goes first. A card that hangs at it ends the run after two minutes, before the download. `GPU_ROCDXG_LIB`
  names a repaired `librocdxg` for an image without one.
- A check with MIGraphX has four hours instead of one. On Linux the profile script gets `PROFILE_GPU_TIMEOUT`, 45 minutes
  for one start of a program.
- `--copy-cuda` copies the libraries of CUDA and cuDNN out of `:latest-nvidia`, once, for an NVIDIA check under WSL.
  Without them, the run stops before the download.

## 2026-12-25 — Every hub mutation recipe starts on a Windows host

- 45 recipes began with `mkdir -p` and 49 with a setting, and `cmd` starts neither. The loader refuses both forms now
  ([what it wants](docs/mutation-gate-windows-lane.md#a-recipe-starts-on-a-windows-host)).

## 2026-12-25 — the delete guard no longer reads `grep -ri` as a delete

- `guard-destructive-deletes.ps1` counts `ri` only as a command of its own, not as an option behind a dash. A test holds
  both sides: the search passes, and `ri` after a pipe, a semicolon or a brace is still stopped.

## 2026-12-25 — the profile's front page keeps its own shape

- `readme-structure.census` holds rows for Kataglyphis: three paragraphs before the first section and six sections of its
  own. It is the account's front page and no project README. The owner decided it.

## 2026-12-25 — A Windows binary wheel can be built from the checkout

- New setting `BinaryWheelSource` of `Invoke-CiPackaging.ps1` and `Invoke-PythonCiBuild.ps1`. With `checkout`, the GIL and the free-threaded wheel are built from the checkout, so a native part the sdist does not carry reaches them. The default, `sdist`, changes nothing.
- OrchestrANT needs it: its Windows x64 wheels lacked the Rust engine, and nothing said so ([`python-ci.md`](docs/python-ci.md#what-a-binary-wheel-is-built-from)).

A second pass over the register removed what has no effect at our pins:

- cerbero's glib and libiconv edit (17): we build for Android API 26, where the recipe declares the dependency itself.
- The onnxruntime-web bundle filter (140): amd64 always builds every WASM variant. A missing one now stops the step.
- The sccache key for C++ module interfaces (36): no build used it, and sccache hashes each interface.
- LiteRT's proto stubs (WL1): 2.5.0 has no such files. GenAI's `RESTORE_PACKAGES` edit (WO26): the download ran anyway.
- Unused parts of WN7 (an i8mm flag OpenCV does not have), WN21 (IREE's runtime `setup.py`), WM19
  (`PYTHONHTTPSVERIFY`, which Python 3 ignores) and WM36 (awk and wildcard rules FFmpeg 9.1 no longer has).
- CUDA's `nv/target` and `crt/host_config.h` stubs (part of WH15): 13.5 ships both. A missing header now stops the install.
- llama.cpp's `vfwmadot` patch (145): the refreshed patch 143 encodes the instruction itself, to the same bytes.
- OpenCV's `/FIcstring` (half of WN8): 5.1.0 with contrib builds without it. The CUDA modules still need an image build as proof.
- ONNX Runtime's CUDA patches WO1, WO5, WO6 and WO19, and `/wd4067`: the CUDA plugin compiles without them, for sm75 and sm86
  with sccache 0.23.0. The nvidia image build still has to prove sm87, sm89 and sm120.
- The review read every record against upstream. 57 records got a new reason, status or next step.

## 2026-12-25 — The patch register matches upstream again

- Every GitHub ref in `docs/patches/` was compared with upstream, and the GitLab, FFmpeg and forum refs by hand.
- Merged upstream: microsoft/onnxruntime#34748 (100), #34747 (WO1) and #29741 (WO2, WO3, WO4), and
  microsoft/onnxruntime-genai#3115 (3). They are `fixed-upstream`; no release has them yet.
- mozilla/sccache#3307 left draft (26).
- `next` and `note` follow the reviews. OpenCV has our build details on #31852 (WN6) and our answers on #31835 and
  #31836 (66, WN2), and approved #31837 (70). IREE has the rework it asked for on #25544 (86). VulkanCapsViewer takes
  no PR written with closed AI models (41).
- WL19 names google-ai-edge/LiteRT-LM#5234, and the LiteRT page names #5235.
- The Linux page's "What to send first" lists only what is still unsent. The consumer page drops the mlflow row.
- sccache 0.23.0 is out. `0003-emcc-launcher-detection.patch` does not apply on it.

## 2026-12-26 — GCC's coverage counts survive threads

- `myproject_enable_coverage` adds `-fprofile-update=atomic` under GCC. Two threads counting one line could leave a
  negative count. gcovr then ended with 64 after 1161 passed tests (BeschleunigerBallett #160).

## 2026-12-26 — A K3's AI cores last a day under full load (CON373)

- 24 hours of language models on all eight A100 cores of the owner's K3: no stall, 50 °C at most, the live camera healthy
  throughout, and the last runs as fast as the first. So SpacemiT's plugin may become a default. The numbers:
  [k3-benchmarks.md](https://github.com/Kataglyphis/OmniAccelerANT/blob/develop/docs/source/k3-benchmarks.md).

## 2026-12-25 — An AMD card beside processor graphics works under WSL

- `Dockerfile.amd` rebuilds `librocdxg` from ROCm 10.2's source with AMD's own later fix. As shipped, a program on the
  second adapter stopped at its first copy. Measured on an RX 9070 XT: copy, kernel and copy back return the right values.
- `gpu_source_profile.py` re-pins `Dockerfile.amd`, which gained that one step.
- `build-rocdxg.sh` builds the library out of an image that does not have it yet.
- The page on AMD under WSL names a second fault of ROCm 10.2, a false hang after a pause, and AMD's switch against it.

## 2026-12-25 — The rocm image leaves NVIDIA's CUDA libraries out

- OrchestrANT locks PyPI's torch, which needs `triton` and 16 CUDA packages. The wrapper replaced that torch with the ROCm
  build but kept the rest: over 2 GB on the wire that no AMD card can use. `hold_out_cuda_stack` leaves them out now.
- ROCm 10.2 keeps its files in `/opt/rocm/core-10.2`, so the check on `hipconfig` failed on our own ROCm. It compares with the
  directory `/opt/rocm/bin` leads to.

## 2026-12-25 — `Add-SshHostKey.ps1` lets this machine into another host

- One password, then every later login from this machine works by key, on Windows and Linux hosts. Used once, on a Windows 11 host
  with a Microsoft account; the Linux half has not run yet.

## 2026-12-25 — A hung WSLService restarts without a restart of Windows

- Dozens of `wsl.exe` calls from the unit suites piled up while WSL was down for a disk repair, and `WSLService` stopped
  answering. New `Restart-WslService.ps1`: a SYSTEM task that can only end and start this one service, and only when it hangs.
- `wsl-disk-repair.md` says why the piece list fills up so fast: `discard` hands freed blocks back to Windows, so 31 GB
  of unpacked layers took the list from 81 % to 97 %.

## 2026-12-25 — A stopped runtime stage goes on from its finished package image

- A rerun with the same `CROSS_RUN_ID` no longer builds base and package again when the local package image carries that
  run id and the same android digest. For ROCm that saves about an hour and 75 GB of writes
  ([the rule](docs/linux-cross-builds.md#a-failed-arch-re-runs-alone)).

## 2026-12-25 — Old runs, artifacts, caches and merged branches go every day

- Nothing cleaned the repositories themselves: tens of thousands of finished runs and artifacts had piled up. `github_cleanup.py`
  deletes them in every active repository; the owner set 30 days for runs and 14 for artifacts.
- `Install-GithubCleanup.ps1` registers the daily task. What stays: [github-cleanup.md](docs/github-cleanup.md).

## 2026-12-25 — The runtime stage no longer downloads the android image

- A resumed runtime stage first pulled `cross-android-<arch>` into the local store: 22.5 GB on the wire and about 70 GB
  unpacked for ROCm. No step read that copy, because BuildKit fetches the same image by digest. The pull and
  `cross_stage_ensure_parent_available()` are gone.
- `Repair-WslDisk.ps1 -Rewrite` stopped at once when a running PowerShell called it: its progress check was a closure
  and could not see the script's own functions.

## 2026-12-25 — The shared plugin helpers name CUDA's and SpacemiT's plugins

- A C++ program registers ONNX Runtime's CUDA plugin with `ort_plugins::cuda`, a Rust one with `CUDA`, and SpacemiT's
  with `SPACEMIT`. The names stood in OxidANT only. Python names neither: the wheel registers CUDA itself.
- `shared/contracts/ort-plugins.json` holds each plugin's name, root variable and file, and each helper's test compares
  its rows with it ([how it works](docs/consumer-image-contract.md#the-cuda-plugin-ep)).
- A plugin without a root variable is found beside ONNX Runtime, and no message names an empty variable.
- The C++ registry takes the card that CUDA counts as N for index N. The plugin lists the cards in the system's order.
- `lacks_cuda_kernel` in all three helpers tells a card without a CUDA kernel. The plugin's error no longer holds the
  name `cudaErrorNoKernelImageForDevice` that the consumers looked for; the contract file holds both texts
  ([the rule](docs/linux-accelerator-images.md#a-card-without-a-cuda-kernel)).
- All three helpers report no device when another library registered the plugin and it lists none. They said "already
  registered".

## 2026-12-25 — renovate-npm pins domutils 4.1.0 (six Dependabot alerts)

- Two high and four medium alerts name `domutils` 3.2.2, which `node-html-parser` 9.0.7 takes in through `css-select` 5. An override takes it to 4.1.0, like `css-what`'s.
- `npm audit` finds nothing any more. A selector over parsed HTML answers as before, and Renovate 45.25.3 starts. Both overrides go once `node-html-parser` moves up.

## 2026-12-25 — Rust build trees go after 6 hours while the Windows drive is short

- Renderer builds wrote over 200 GB of cargo targets into one build volume in a night and filled C:. The reclaim removed a tree only after 3 days.
- Below 100 GB free on the Windows drive, `reclaim-build-space.sh` now takes a cargo target after 6 idle hours. Trees with pictures or logs near the top, mounted volumes and other builds stay.
- `reclaim-rust-trees.timer` checks hourly. `apply-host-config.sh` installs it; enable it once per host.

## 2026-12-25 — The shared C++ headers are linked, never copied

- AccelerANTgine and BeschleunigerBallett read the headers of `shared/native/` from the submodule now, through the one
  CMake target. So the eight `*-native` rows of `shared-assets.manifest` are gone, with their recipe and test case.
  A copy could only go stale.
- [`shared/native/README.md`](shared/native/README.md#each-header) says what each header gives. The page on copied
  configs no longer does.
- The row `ort-plugin-registration-python` is gone too: OrchestrANT's build takes the module from the submodule.
- `kataglyphis_declare_dependencies` no longer pins GSL. AccelerANTgine and BeschleunigerBallett do without it.
- `usable-cpus.json` has a case for a quota that is no number. All three bindings already gave the right count.
- `verify_renovate_entrypoint.py` starts the bash on `PATH`. Under Windows a bare name starts WSL's.
- Four pages follow what the repositories do now: the actionlint config, ANThology's scripts, the Renovate fixture and
  the CPU count.

## 2026-12-25 — The riscv64 image gets SpacemiT's ONNX Runtime plugin

- A program on a K3 can run its ONNX models on the board's AI cores. The media stage `onnxruntime-ep-spacemit` builds
  SpacemiT's plugin over the chain's ONNX Runtime, riscv64 only, and `ORT_SPACEMIT_EP_ROOT` names it
  ([how to use it](docs/riscv64-rva23-baseline.md#using-the-plugin)). Nothing registers it by itself.
- The plugin's source, its kernels, the compiler and all 15 archives are pinned by sha256. An archive that is not in
  `spacemit-ep-deps.txt` loses its address, so the build cannot download one that nobody checked.
- `libspert.so.1` is SpacemiT's finished file without published source; the owner agreed to ship it. The image adds the
  licence text of the mimalloc inside it.
- `gpu_source_profile.py` takes the new hashes of `Dockerfile.package` and `media-payloads.sh`. They gained a variable
  that is empty on amd64 and arm64, and the row of the plugin's folder, which is empty there too.

## 2026-12-25 — The mutation gate's shards are even again

- Shard 0 ran into its 30 minutes. `docs/scripts/mutation-costs.json` was out of date: two suites had grown, and 35
  commands had no row. Rebuilt from four runs, it loads the fullest shard 2 % above the mean, down from 20 %.

## 2026-12-25 — A hub change to a shared file no longer fails the family scan

- The [fleet reuse report](docs/consumer-inventory.md#fleet-reuse-report) compared each repository's shared copies with
  the newest hub. So every hub change to such a file failed it until the last repository had moved its pin. It names the
  waiting copies now and passes. A declared copy that is gone still fails.
- `consumers.json` declares the new [`.github`](https://github.com/Kataglyphis/.github) repository, which holds the
  sponsor button for the whole account.

## 2026-12-25 — The K3's scratch memory comes from the board, not from the image

- CON371 is closed: the package `spacemit-tcm` names no licence, so the image does not ship `libspine_tcm.so`.
  [The K3 section](docs/riscv64-rva23-baseline.md#llamacpp-on-the-k3s-ai-cores) says how a board gets it.
- CON370 now lists what a build of SpacemiT's ONNX Runtime plugin needs.

## 2026-12-25 — Stricter source addresses in the license catalogue

- A package now also stops when the catalogue has only a project's general address for a GNU or Mozilla library, or the
  address of another version. Before, only the hub's own suite saw that.
- A repository whose test answers for `dpkg-query` with the version alone keeps working after a move of its hub pin.
- libcamera's address led to a sign-in page. ONNX Runtime's and GenAI's addresses name the family's patches.
- A pin can no longer move in the catalogue while the files read at the old version stay.
- New notices: the SEED cipher in OpenSSL and the CRC-32 code in libnice.

## 2026-12-25 — Every notice names the source of the shipped version

- The notices of an installed tree gave a project's repository, or only its homepage, for a GNU or Mozilla library. The
  catalogue's new `sources` holds, for each platform, the address of the version that ships and of the family's patches.
- The tree reader fails for such a component without an address, and for a version whose address the catalogue lacks. It
  names a Debian library's source package on Launchpad, and a crate's own archive in place of the registry's index.

## 2026-12-25 — The tiny GenAI model runs on DirectML

- `tiny-genai-model.py --shared-buffer` writes a model whose past and present cache share one buffer. DirectML refuses
  every other one, so a check of an AMD package on Windows always fell back to the CPU.
- Checked on an RTX 2080 with OmniAccelerANT's DirectML package: `abc` becomes `defg` on `dml` and on the CPU. The
  package carried no `D3D12Core.dll`: GenAI then takes Windows' own Direct3D 12 (CON332).

## 2026-12-25 — A CUDA package may carry GenAI's CUDA library

- `stage_ort_wheel_licenses` stopped at `libonnxruntime-genai-cuda.so`, because no ONNX Runtime wheel holds it. It is
  GenAI's own library, so the helper skips it now (CON332).
- `ort_library_without_wheel` is the one list of such names. `ort-package-proof.sh` had its own copy, the current one.

## 2026-12-25 — llama.cpp for SpacemiT's AI cores is in the riscv64 image

- New media stage `llama-cpp`: `llama-server` and `llama-bench` in `/opt/llama-cpp/bin`, built with clang for the A100
  cores of a SpacemiT K3. Empty on the other architectures. [How it works](docs/riscv64-rva23-baseline.md#llamacpp-on-the-k3s-ai-cores).
- Three patches: the open upstream pull requests ggml-org/llama.cpp#32194 and #35658, and `vfwmadot` as its 32-bit
  word, because clang 23.1.7 does not know it.
- `gpu_source_profile.py` takes the new hash of `Dockerfile.package`. The file gained one `COPY`, which brings an empty
  folder on amd64 and arm64.
- The build script ran in the published amd64 image against a K3's C library. The Dockerfile stage itself has not run yet.
- CON375 now holds the measurements of the K3's video encoder and the reason why GStreamer does not find it.

## 2026-12-25 — C++ consumers read the shared headers from the submodule

- `cmake/NativeHeaders.cmake` gives the target `kataglyphis_native_headers`. A program that links it includes the headers
  of `shared/native` by bare name and needs no copies ([using them](shared/native/README.md#using-them)).
- The hub now grades these headers itself. Its first `quality-report.toml` binds them to the rule against throwing
  filesystem calls, and `test-native-headers.sh` builds them without exceptions.

## 2026-12-25 — The shared C++ headers find a library's folder and read UTF-8 paths

- `install_paths::module_directory` gives the folder of the library that holds an address, and `module_path` its file.
- `utf8_paths::path_from_utf8` turns UTF-8 text into a path and never throws. On Windows `std::filesystem::path` reads
  such text as the ANSI code page.
- `ort_plugin_eps.hpp` uses both headers instead of its own code. A copy of it now needs `install_paths.hpp` and
  `utf8_path.hpp` beside it. Its error texts are UTF-8, so a root outside the ANSI code page no longer aborts the program.

## 2026-12-25 — The shared C++ headers are tested on Windows too

- `NativeHeaders.Drivers.Tests.ps1` compiles every driver of `shared/native/tests` with Visual Studio's own `clang-cl`
  and fatal warnings and runs it in the Windows lane. Until now no hub test ran the headers' Windows halves
  ([tests](shared/native/README.md#tests)).
- The drivers now cover the ANSI code page, the CPU mask and a file name too long to ask for.

## 2026-12-25 — The lists of reserved Windows file names are complete

- `file_read.hpp` now refuses `conin$`, `conout$` and a port numbered with a superscript 1, 2 or 3 as well. Windows
  opens each as a device, and a read of one never ends.
- `gpu_artifact_receipt.py` no longer accepts a package named `COM0` or `LPT0`.

## 2026-12-25 — One copy of the rule against throwing filesystem calls

- A pattern row of `quality-report.toml` takes `use = "cxx-throwing-filesystem"` in place of the long regex. The hub
  keeps the rule and its tests ([named rules](docs/shell-and-container-gates.md#pattern-limits-pattern-limits)).
- A row with both keys, with neither, or with an unknown rule fails, so a typo cannot pass a tree.

## 2026-12-25 — One Python source for what several places wrote themselves

- `bash_function` in `linux/scripts/tests/bash_source.py` takes one function out of a Bash file. Eleven test files had
  their own copy of it, and nine more made the same call inline.
- `shared/python/usable_cpus.py` counts the CPUs a thread rule may use. It starts from OrchestrANT's version and also
  reads a `cpu.max` that is no pair of numbers as no limit; `genai-model-threads.py` raised there and now imports it. The
  contract has two more cases.
- `shared/python/dxgi_adapters.py` reads the Windows graphics cards and chooses one of the vendors the caller allows, by
  the rule of `dxgi_adapter.c`. `verify-dxgi-adapter.py` keeps its command line and loads `dxgi.dll` from System32 only.
- `shared/config/ruff-base.toml` holds the Ruff settings that OrchestrANT and WebDavClient both carry. A consumer's
  `pyproject.toml` extends it from the submodule; `shared/config/README.md` § *The Ruff base* says what stays there.
- The weekly reuse report reads Python, C++, CMake and JavaScript as well, one section per language. Declared shared
  copies and files that a tool wrote stay out, and so does YAML: `docs/consumer-inventory.md` § *Fleet reuse report*.
- `docs/scripts/family_uses.py` writes the table of who uses whom in `docs/repository-family.md` from the `.gitmodules`
  and lock files of the checkouts, and the weekly inventory checks it. AccelerANTgine is nobody's submodule any more:
  the docs that said otherwise are corrected, and `linux/docker-compose.yml` mounts the checkout beside this repository.
- The docs name `bench-history.py report` for an app's frame timings by hand. The older `frontend-perf-report.py` goes
  once two apps stop naming it (`docs/refactoring-backlog.md` PY1).

## 2026-12-25 — Consumers stop repeating what the hub already knows

- `ci-image-ref.sh --repository` prints the package without a tag. Eight GPU lanes cut it out of the full reference by hand.
- `readme_badge_table.py` knows the badge labels of six workflows that the hub prescribes, such as Renovate and Disk
  retry. A repository can drop its rows for them; a row it still has works as before.
- `setup-pinned-python` is a new action. It installs the Python minor that `versions.env` pins, from the hub or from a
  consumer's submodule, for the runner's architecture or a named one. Nine hub workflows had looked the pin up by hand, and `ansible.yml` typed 3.15.
- The hub's Pester lane takes `pinned-python: true` and officially runs on Linux too. Three repositories write that job by
  hand.
- The workflow check refuses a caller of `submodule-pins.yml` that sets `cancel-in-progress: true`, because a newer push
  then stops a running check on `develop`. OxidANT and jotrockenmitlocken must correct theirs before their next hub pin.
- `run-lint-gates.sh` without flags reads them from the `[lint-gates]` table of `quality-report.toml`, so the git hooks,
  CI and a call by hand run the same gates. Four repositories without a wrapper can now give their push hook the checks
  that CI runs. A misspelled key stops the run, and a call with flags works as before
  ([the table](docs/shared-script-libraries.md#the-lint-gates-table)).

## 2026-12-25 — webrtcsink encodes on a SpacemiT K3's video unit

- Three patches for GStreamer's `video4linux2` plugin. It registers a device that both decodes and encodes, and its
  encoders offer `constrained-baseline`, which browsers ask for. The third is upstream's own fix.
- On a K3 a viewer costs 0.3 of a core instead of 0.9, and four viewers at once get 30 pictures per second each
  ([numbers](docs/upstream-patches-gstreamer.md#146-to-148-gstreamer-the-video-unit-of-a-spacemit-k3)).
- Tested with the patched plugin in the published riscv64 image. The image itself is not rebuilt yet (CON375).

## 2026-12-25 — The reclaim keeps an image that was never pushed

- The nightly reclaim removed the local `latest-rocm-package-amd64` as "published", although ghcr.io answered 404 for
  its digest. `_runtime_registry_head` printed the headers of the 404, and `registry_has` took any headers for a yes.
  It now prints headers only for an answer that succeeded. The suite's fake `curl` prints a 404 like the real one.

## 2026-12-25 — The WSL disk list can be repaired without a restart

- The ROCm runtime stage filled the piece list of `ext4.vhdx` to 100 % while it wrote and pruned at the same time.
  Windows then counted one compaction as running and refused every new one with error 809, for hours and with WSL
  stopped. An hour of `-Apply` took the file from 1,030,941 to 896,709 pieces, and the list stayed at 100 %.
- `Repair-WslDisk.ps1 -Rewrite` copies, frees and writes back one region at a time, the most scattered first. In a
  rehearsal on a file of 60,000 pieces the list fell from 710 records to 38. The rewrite was killed four times in the
  middle of writing, went on from its copy, and every byte was the same.
- On the real disk the list fell from 100 % to 73 % in 90 minutes. The file system had no errors, and 111 stored image
  parts matched their checksums. It rose for a while in between, so the free room on the drive matters.
- `-Apply` no longer gives up when an older compaction hangs.

## 2026-12-25 — Why four C++ dependencies stay submodules

- FuzzTest, Google Benchmark, spdlog and nlohmann/json do not move into `FamilyDependencies.cmake`. Renovate follows
  release tags only there, and parts of both C++ builds read the folders before CMake could fetch them:
  [`docs/dependency-updates.md`](docs/dependency-updates.md#four-c-dependencies-stay-submodules).

## 2026-12-25 — One Gradle script puts an app on the image's Android SDK

- New `shared/native/android/image-sdk.gradle`: it gives every Android module of an app the compile SDK, build tools, NDK
  and CMake the image ships. It reads them from the image's variables, elsewhere from `versions.env`.
- OmniAccelerANT and the website each typed these numbers. The website still asks for NDK 29.0.14206865, which the image
  no longer has, and no lane builds its APK:
  [`docs/addon-images.md`](docs/addon-images.md#an-app-builds-on-the-images-sdk-parts).

## 2026-12-25 — Every repository times the same benchmark

- New `shared/contracts/perf-host.json`: the prompt, the reply's length, the follow-up questions and the run counts of
  `quality-report.sh --perf-host`. Three repositories typed the text, and OrchestrANT timed 40 captures where the
  others time 30. The number is 30 for all.
- Bash reads it with `perf_text_contract` from `perf-text.sh`, and a command in `quality-report.toml` gets
  `QUALITY_PERF_DETECTOR_RUNS`: [`docs/fleet-health.md`](docs/fleet-health.md#the-shared-load).

## 2026-12-25 — One CMake module proves the chain's ONNX Runtime

- New `cmake/ChainOnnxRuntime.cmake`: `kataglyphis_assert_chain_onnxruntime` and `kataglyphis_assert_chain_genai`
  refuse a library that the family did not build, on Linux and on Windows. `kataglyphis_amdgpu_ep_module` finds AMD's
  plugin module. AccelerANTgine and OmniAccelerANT carried both, with GenAI markers of different length.
- The proof is one whole source path below the chain's checkout, as the image's census asks. A bare folder no longer
  counts: [`docs/chain-onnxruntime-in-cmake.md`](docs/chain-onnxruntime-in-cmake.md).

## 2026-12-25 — The FuzzTest module lists targets with the shared collector

- `KataglyphisFuzzTest.cmake` includes `MsvcRuntime.cmake` and calls `kataglyphis_collect_compiled_targets`. It carried
  the same function under a second name. Its suite now also checks that Abseil and FuzzTest take the tree's ASan.

## 2026-12-25 — The browser's chat client reads what the Dart one reads

- `endpoint-generate.mjs` takes over what OmniAccelerANT's Dart client did better, so its Chat can move onto it
  ([docs-sites.md](docs/docs-sites.md#generating-text-over-an-endpoint)). The 300 s limit now counts the server's
  silence: a long answer is no longer cut. An answer from a server that ignores `stream: true` is read.
- The 1 MiB line limit counts bytes, as the native client's does, and holds for a whole answer too. With `stream: false`
  there was no limit. A field of a wrong type reads as missing, and an answer without choices is `generation_failed`. An
  answer that breaks off is told from a server that cannot be reached.
- An empty finish reason counts as none, so a stream that gives no other fails. It ended as `stop`.
- A finished answer lets its request go, also when the server keeps the connection open. No text follows a cancel.
- `prompt_tokens` is null without usage, no longer 0. An error's `message` is the detail alone, since OxidANT's loop adds
  the words for its `code`: `HTTP 503: ` no longer stands there twice.
- The shared contracts hold 16 more cases: six streams, four whole answers and six think splits.

## 2026-12-25 — One WiX source builds the family's MSIs

- `Invoke-MsiPackage` builds from `windows/scripts/wix/product.wxs` unless `-WxsFile` names another source. A project
  passes its product's facts and, for what only it has, an extras file ([msi-packages.md](docs/msi-packages.md)).
- A Python app's MSI comes from it too: `New-PythonAppMsi` takes the place of `New-PythonAppWxs`. A build now replaces an
  installed one of the same version; before, both stayed installed. The upgrade code, folder, registry keys and `PATH`
  entry are unchanged.
- `-LicenseFile` takes `LICENSE` itself and turns it into the MSI's `License.rtf`, with the encoder CPack's MSIs use.
- `WindowsAppFolder.Common` packs a finished app folder as an MSI and a signed MSIX. OmniAccelerANT's module did this for
  one manufacturer.
- `Install-Wix.ps1` installs the pinned WiX on a runner, and `Assert-MsiInstall -PreviousMsi` checks that an MSI replaces
  another build. The new `msi-frame` job of `windows-x64.yml` uses both.
- `upgrade-released-msi: true` makes `container-ci-windows.yml` install the MSI of the caller's latest release first, which
  the new one must replace. Only OmniAccelerANT tested that so far.

## 2026-12-25 — GPU packages ship with a receipt from the owner's machine

- A repository names its GPU packages in `.github/gpu-packages.json`. Then it uploads them with `upload-gpu-candidate`,
  checks them with `clean-host.yml` or `windows-clean-host.yml`, and promotes them with `gpu-promote.yml`
  ([the whole way](docs/gpu-hand-receipts.md)).
- `gpu_hand_run.py RUN_ID VARIANT` is the one command for the check on your own GPU, on Linux and Windows. It files the
  receipt through `gpu-receipt.yml`. After a stop, give the same command again: it keeps a whole download and a receipt
  that is not filed yet. The check sees only the chosen GPU and no GitHub token, and ends after an hour.
- Each scope of a run has a receipt of its own. Of several the newest counts, also after a rerun, and the promotion's log
  names the others.
- `WindowsGpuPackageCheck.Common.psm1` has the steps that the repositories' own checks on Windows share
  ([list](docs/gpu-hand-receipts.md#shared-steps-of-a-windows-check)). `check_detector_parity.py` leaves its results in
  the evidence of a run by hand.
- No job waits for a self-hosted runner any more ([decision](docs/decisions.md)). The older actions keep working.
- The workflow lint gains `gpu-packages`, for a repository with that file. Every other upload beside a candidate must
  have a name that no release takes, and no upload elsewhere may be named like a GPU package. Each job that publishes must
  ask for the success of the promotion and of all its other needs
  ([what it compares](docs/gpu-hand-receipts.md#what-the-lint-compares)).
- `verify_clean_host_commands.py` runs a repository's clean-host commands with stand-ins. A command fails there when it
  hides a failure, or never starts what `clean-host` in `gpu-packages.json` lists
  ([how](docs/gpu-hand-receipts.md#prove-the-commands)).
- `gpu_packages.py matrix` fails in the first job when the pinned hub lacks something that the repository calls. For
  `shipped` it gives the variants with a release name.
- `resolve-gpu-producer` waits up to two minutes for an upload that GitHub does not list yet.
- `compare_detector_parity.py` also takes a program's own report that holds the result under `detected`.

## 2026-12-25 — Two shared checks of a GPU package's ONNX Runtime

- `check-gpu-image-runtime.sh` checks a GPU image before the build: its ONNX Runtime is one chain wheel's, and AMD's
  plugin and its texts are there ([how](docs/linux-gpu-package-checks.md#check-the-image-first)).
- `check-packaged-ort.sh` checks a package on a host without a GPU. The package must load its own ONNX Runtime, refuse the
  GPU by name and go on with the CPU ([how](docs/linux-gpu-package-checks.md#check-which-onnx-runtime-loads)). Only a
  library of the vendor's runtime may be missing.
- The commands of the `clean-host-package-check` action find the hub at `$ANTFRASTRUCTURE_DIR`. A clean-host job can call
  both without a submodule.

## 2026-12-25 — A proof of GPU packages before their upload

- New `gpu_producer_proof.py`: a build records its packages, checks them, and proves that it uploads the same bytes
  ([steps](docs/gpu-hand-receipts.md#prove-the-bytes-before-the-upload)). It works before an artifact id exists. The
  receipt checks refuse such a proof.

## 2026-12-25 — One table of the GPU variants

- `shared/contracts/gpu-variants.json` holds platform, architecture, vendor, image tag and provider of each GPU variant.
  Python, Bash and PowerShell each have a small reader ([how](docs/gpu-hand-receipts.md#the-gpu-variants)). All of them
  refuse the same broken tables.
- `verify-gpu-packages.sh` reads it instead of its own table. A variant that no image builds still exits 2, with a
  message that lists the known ones.

## 2026-12-25 — The hub is called at develop and nowhere else

- The workflow lint gains `hub-ref`, armed in every repository: a hub action or reusable workflow at any reference but
  `develop` fails, and so does an `actions/checkout` of the hub. A path into the submodule stays allowed
  ([rule](docs/consumer-workflow-refs.md)).
- Two repositories pinned nine GPU steps to one commit. OxidANT still has six of them, and moves them before its next
  hub pin.

## 2026-12-25 — A sweep step returns its result alone

- `Invoke-SweepStep` handed the step's own output back beside its result. BeschleunigerBallett's `Test-AllConfigs.ps1` counted it
  as failed steps and ended with exit 1 after a passing container run. The output now goes to the console.

## 2026-12-25 — PowerShell's container runner can start a whole CI lane

- `Invoke-InLinuxContainerBuild` takes `-ArgumentList` (a program and its arguments, without a shell), `-User` and `-Replace`,
  which removes a leftover container of the same name. OmniAccelerANT's `Invoke-LinuxLane.ps1` builds its own `nerdctl run`
  because these were missing ([the options](docs/linux-containers-on-windows.md#the-powershell-runner)).
- Every run gets `KATAGLYPHIS_IN_CONTAINER=1`, as in the CI action. A caller's `-Env` still wins.
- On a rootless Linux engine the run is root by default. As the image's user it could not write the checkout.
- A named volume changes its owner once, not with a `chown -R` before every run. If that fails, the run stops.
- `-NamedVolumes` refuses a third part such as `:ro`. It was dropped without a word, so the volume stayed writable.

## 2026-12-25 — A PowerShell reader for data locks

- `Get-DataLockFile` returns the file names that a data lock pins: all of them, the one with a given ending, or a model with its
  licence texts. OxidANT, OmniAccelerANT and OrchestrANT each have a reader of their own for this
  ([the calls](docs/data-repositories.md#names-from-the-lock)).
- It refuses malformed rows as the fetcher does. The three readers skip them or take what stands in the second column.

## 2026-12-25 — GStreamer plugins and the VC++ runtime for Windows packages

- `Copy-GStreamerPlugin` copies plugins by name and stops when one is missing. `Get-GStreamerPluginFile` and
  `Get-GStreamerPluginScanner` return the paths. AccelerANTgine, OxidANT and OmniAccelerANT each have their own loop for this
  ([the functions](docs/windows-package-runtime.md)).
- They look beside `GSTREAMER_BIN`. `GSTREAMER_PLUGIN_DIR` still works.
- `Copy-MsvcRuntime` copies the VC++ runtime DLLs that a package imports from Visual Studio's redistributable, and throws for
  one that is not there. `Copy-PythonAppRuntimeClosure` uses it, so a Python app fails there already and no longer at the
  import walk.
- `Get-MsvcRedistSearchPath` takes the newest installed toolset. With two of them it took the first one listed, the older.

## 2026-12-25 — One script puts GStreamer into a Linux package

- `gstreamer-bundle.sh` gets three steps: `scanner`, `nss` and `env`. They copy `gst-plugin-scanner`, copy the NSS modules that
  WebRTC's encryption opens at run time, and print the launcher lines. A missing file fails the build. AccelerANTgine and
  OmniAccelerANT have their own copies of these steps, which skip a missing NSS module without a word
  ([the steps](docs/linux-package-launchers.md#gstreamer-in-a-bundle)).
- `env` also unsets the `_1_0` names, which GStreamer reads first. A host that sets `GST_PLUGIN_PATH_1_0` no longer replaces the
  package's plugins.
- `python-app-bundle.sh` takes its launcher lines from `env`, all but that one. They are the same bytes as before.

## 2026-12-25 — A package's launcher can set and unset variables

- `bundle-loader.sh --default-env NAME=VALUE` sets a variable that the user has not set, and `--unset-env NAME` removes
  one. `kataglyphis_install_linux_closure` takes `UNSET_ENV <names>`. OxidANT and AccelerANTgine can drop the scripts
  that rewrite the finished launcher for this. Without the options a launcher is unchanged
  ([the options](docs/linux-package-launchers.md#the-launchers-environment)).
- Two defaults for one name are refused, and so are names that the launcher needs or that Bash keeps readonly.

## 2026-12-25 — One list of glibc's libraries

- `elf-closure.sh`, `bundle-loader.sh` and `patchelf-keep-glibc.sh` read the names from `glibc-sonames.txt`. Each had its
  own list, and no two were the same ([what is listed](docs/linux-package-launchers.md#one-list-of-glibcs-libraries)).
- What changes in a package: a program that needs `libmvec.so.1` gets glibc's own, no longer a copy in the package's
  `lib/`. The bundled glibc brings `libnsl.so.1`, `libnss_compat.so.2` and `libnss_hesiod.so.2` too, together 171 KB on
  amd64 and 269 KB on arm64.
- `elf-closure.sh --glibc-system` leaves glibc to the host and still carries the GL dispatch libraries.

## 2026-12-25 — One license catalogue for the native libraries

- `shared/licenses/` holds the name, license, copyright and texts of 95 native libraries that the family's packages
  ship. Each answer comes from the license files of the version that ships, and names the file. A row of a repository's
  inventory now needs only an `id` and its files ([native-license-catalogue.md](docs/native-license-catalogue.md)).
- A Python app copies those texts into its bundle with one `catalogue` row in `app.json`, on Linux and on Windows.
  `Test-NvidiaOpenCvRuntime.ps1` finds NVIDIA's texts there too.
- A library that is linked into another one is listed too: dav1d, libvpl, x264 and x265 in FFmpeg's libraries, and libvpx
  in GStreamer's vpx plugin, and OpenSSL, SQLite and others in the Python that uv installs. A package that ships those
  files gets their licenses and texts without a row.
- `test-native-license-catalogue.sh` fails when a pinned version moves whose license files were read, and names it. The
  same holds for the fallback fonts of `fallback-fonts.lock`.
- `verify_native_licenses.py` checks a repository's inventories. It names an answer or a text that the catalogue has too.
- `deps.json` takes 21 licenses from the catalogue. GStreamer now lists its LGPL 2.0 and 2.1, BSD, MIT, ISC and Apache 2.0
  parts, oneDNN its BSD and Boost parts, and FFmpeg, OpenCV, ONNX Runtime, GenAI, OpenVINO, the Rust plugins and AMD's
  MIGraphX plugin the code linked into them, on the license pages and in the SBOM. `generate_sbom.py` declares a license
  id outside SPDX's list with the text that the catalogue stores.
- A package's list says which part of a library has which license. Thirty-two libraries also carry a notice that stands
  only in a source file, such as the libjingle code in libnice. The suite fails for a part outside the GNU and Mozilla
  licenses whose notice is not stored for each platform that builds it.
- An inventory that has only full rows keeps working unchanged.

## 2026-12-25 — The ROCm media stage proves its free-threaded torch

- Media final failed on `libopenblas.so.0` when it loaded the `+rocm` torch twin. The 2026-12-14 fix covered the CPU
  image's `+openblas` torch only. `install-deps.sh` now adds `libopenblas0` when a `+rocm` wheel is there.
- It no longer names `libc6` from FFmpeg's package list. With an Ubuntu update out, that name failed the batch install, and
  the one-by-one retry took 351 seconds.

## 2026-12-25 — The Dart reaper test waits for its race

- `test-ort-plugin-rust.sh` turned red at random. Its probe needs Dart to take a child's status once, and gave that
  chance 64 children. It now starts more, for up to 15 seconds, until that happened. Every child must still succeed.

## 2026-12-24 — The ROCm torch compiles with GCC 16

- The first ROCm media build with torch 2.15 and GCC 16.2 stopped after 50 minutes. AMD's HIP header blanks
  `__noinline__`, and libstdc++'s `<format>` does not parse after that, in 42 files of torch. The torch stage now turns
  that line of the header into a comment ([row 142](docs/upstream-patches-ml.md#142-pytorch-amds-header-blanks-__noinline__)).
- The amd64 chain torch builds with `ninja -k0`: one red run names every broken file, and the compiler cache keeps the rest.

## 2026-12-24 — The ROCm stage records its .deb hashes before the repos go

- The first ROCm build since the record exists failed with `no .deb hash for 264 amd package(s)`, 14 minutes in.
  `setup-rocm-repo.sh` had removed AMD's apt sources before `gpu_vendor_debs.py` ran, and apt forgets an index with its
  sources. The script now runs the recorder as its command, before it removes them.
- `gpu_vendor_debs.py` asks apt once for all packages. One call per package took 7 of those minutes.

## 2026-12-24 — The disk reclaim keeps the Forgejo mirror's data

- `reclaim-build-space.sh` keeps the volume `forgejo-bb-data`. It carries no compose label, so the volumes step
  counted it as unused whenever the mirror's container was gone and the disk was below its floor.

## 2026-12-24 — sqlite3.wasm is the 3.9.4 build

- `SQLITE3_WASM_VERSION` and its checksum follow the `sqlite3` Dart package. A consumer moves its lock to 3.9.4 in the
  commit that moves its gitlink here.

## 2026-12-24 — App packages say what they are and where their update is

- `app-packaging.sh` writes AppStream data, `Homepage`, `Recommends`, `Installed-Size`, a copyright and a changelog, the
  flatpak's runtime address and the AppImage's update information with its `.zsync` file. Each one is a setting, and an
  unset one changes nothing ([app-package-metadata.md](docs/app-package-metadata.md)).
- `appimagetool` no longer gets `NO_APPSTREAM=1`, which it never read; its option is `--no-appstream`.

## 2026-12-24 — A release page can say which file to download

- `publish-github-release.sh` and `release-publish.yml` put a template above the CHANGELOG text: `.github/release-notes.md`,
  or the file `notes-template` names, with `{version}` filled in. A repository without one sees no change.
- A template link to a file the release lacks stops the release, and a dry run shows the finished notes in its summary.
- `collect-release-assets.sh --zip` takes `ROOT/NAME`: the zip then holds one folder instead of loose files.

## 2026-12-24 — The web apps' shared sheets wear the kataglyphis-theme

- `shared/web/css/brand.css` follows DocumANTation: the shared button is square, as on the slides. The cookie notice is
  square too. `test-shared-web-css.sh` keeps both that way. An app takes them with
  `sync-shared-config.sh --repo-root <app> --write`.
- The hub's own docs site gets the square look with the new DocumANTation pin.

## 2026-12-24 — No build waits for an upload any more

- `family-run.sh --split-arches` builds one arch at a time for a disk that cannot hold them all. Each arch
  uploads beside the next build and then frees its wrapper; one index follows the last arch.
- Before, the nvidia arches were started by hand one after the other. The amd64 chain then sat idle for over an hour
  while it uploaded 20.6 GB at 5 MB/s, and arm64 could not start.

## 2026-12-24 — The live check runs after every publish

- `build-docs.yml`'s `live-check` job was skipped whenever a caller did not ask for `await-green`: GitHub skips a job
  whose ancestor was skipped unless its condition has a status function. OmniAccelerANT's develop demo was published
  four times without a check.

## 2026-12-24 — Agents delete merged branches without asking

- `AGENTS.md` has the rule for every family repository, and `docs/repository-family.md` § Merged branches the
  conditions. An agent still asks about every branch with unmerged work.
- *Automatically delete head branches* is on in every active family repository.

## 2026-12-24 — A dropped connection no longer turns a nightly red

- `deploy-over-ftp` uploads a second time, one minute after a failed upload. A second failure still fails the job.
- The Windows patch check waits 30 and 60 seconds before it repeats a refused clone. GitHub had answered
  `v2.15.0` of PyTorch with 429 three times in a row.

## 2026-12-24 — Windows compiles Slang with the Linux image's release

- `WindowsSlang.Common` fetches the `SLANG_VERSION` release for Windows, checks `SLANG_WINDOWS_X86_64_SHA256` and keeps it
  in the temporary folder. It took the Vulkan SDK's `slangc` before. The Linux image moved to 2026.23.1 on 2026-12-23,
  its WGSL is worded differently, and BeschleunigerBallett's Windows lane failed its text comparison (run 51454032512).
- `$env:SLANGC` names another one. No image has to be rebuilt.
- `clone-into-short-path` clones without a checkout, then takes the ref. It checked out the default branch first, so a
  branch that changes only `.gitattributes` kept that branch's line ends (OxidANT #168, run 51451623685).

## 2026-12-24 — The installer check reads any number of licence texts

- `verify_package_license.py` hands 7-Zip its members in a list file. OxidANT's setup carries 863 licence texts, and
  their paths exceeded Windows' command line (`WinError 206`), so its Windows lane failed after a complete build.
- `test-sccache-host-server.sh` waits until its refused server's port is closed. Under load the port was still open when
  the script looked, so the script tried the bucket again and the preflight failed.

## 2026-12-23 — IREE fetches its ROCm device bitcode itself

- The Windows rocm lane no longer points IREE at TheRock's `ocml.bc` and `ockl.bc` (WN20). IREE v3.14.0 downloads
  AMD's package and checks its SHA256. Its download step ran on a Windows host: fetched once, reused by the second
  configure. No rocm image was built yet; the `iree-compile rocm gate` checks that at the next one.
- `BACKLOG.md` lists which local patches go at which version bump.

## 2026-12-24 — A WSL disk that refuses writes or does not start is repaired by a script

- A build lost data at 01:57: NTFS had no room left in the piece list of `ext4.vhdx` (256 KB, about 1.27 million
  pieces). Eight hours of `defrag` stood still at 956,622 pieces for the same reason. Compacting the list took
  6 seconds and brought it from 100 % to 63 %; `Repair-WslDisk.ps1` does that and compacts while it defragments.
- WSL then failed with `ERROR_FILE_CORRUPT`: two freed blocks named the same place in the file. A replica with the
  same table failed the same way and attached after the repair. `-FixTable` clears such entries, never one with data.
- One image export filled the list from 72 % to 97 % in half an hour. `-Watch` now compacts beside a build.
- Page: `docs/wsl-disk-repair.md`.

## 2026-12-24 — The android stage survives a libc6 update that reaches ports first

- Both arches of the nvidia android stage failed on `libc6:i386`: ports had 2.43-2ubuntu2.9, the archive still 2.8.
  `android-sdk.sh` now names `libc-gconv-modules-extra:i386` in the same install. Proven on both media images while
  the drift lasted.

## 2026-12-24 — An OBS setup whose blurred background follows you

- `shared/obs/` holds a profile, the scenes and a filter that shows the room only as a blurred area around the person,
  which follows every move. Now and then an ant walks along the edge. `Install-ObsSetup.ps1`
  finds the webcam and the microphone and leaves other scenes alone.
- The installed template recorded a moving test picture in OBS 33.0.3 with an RTX 2080, with no lost frames reported.

## 2026-12-23 — A running CUDA build can use the idle cores

- ONNX Runtime's CUDA step ran two jobs on 32 cores: 5 files in nine minutes. `lend-make-jobs.sh` adds jobs to the
  running `make` while memory allows and takes them back when it does not. With eight jobs the same step finished 44
  files in nine minutes and kept 22 GB available.
- `CUDA_MB_PER_CICC` stays at 3500. It was measured on a 61 GB host that ran out of memory with 23 `cicc`.

## 2026-12-23 — Every user can run the Android SDK

- **The first `:latest-android` stopped at its own smoke.** Uid 1001 could not start `ndk-build`, `aapt2`,
  `zipalign` or `apksigner`: 1,953 of the SDK's 2,086 executables were `-rwxr--r--`. The Android CLI, in use since
  2026-12-11, installs them so. The chain's Android smoke runs as root and passed.
- `android-sdk.sh` opens the tree after every install and every cache restore. The add-on's `COPY` opens it as well,
  because the published `cross-android-amd64` is older than the fix.
- `smoke-android.sh` reads the mode bits, tells a closed tool from a missing one, and fails when adb, CMake or an
  NDK clang cannot run. It used to skip those without a finding.
- **The add-on's ABI gate refused flet's emulator Python.** Its smoke requires `python/x86_64`, and its ABI gate held
  the whole payload to `arm64-v8a`. The gate now holds each `python/<abi>` tree to the ABI its directory names, which
  also catches an arm64 object in the x86_64 tree.

## 2026-12-23 — The add-ons follow every promotion of `:latest`

- `build-runtime-manifest.sh` builds the Android add-on right after it promotes `:latest`, before it starts the
  consumers' lanes. Only `build-cross-chain.sh` did that, behind a knob, and not for a promotion that ran on its own.
  The promotion of 2026-12-23 therefore left the Android lanes without an SDK.
- `CROSS_ANDROID_IMAGE` is on by default. Slim, gates and ESP keep their knobs until their first published run.
- A failed add-on fails the run; `:latest` stays promoted and the lanes are dispatched.

## 2026-12-23 — The reclaim script removes the leftovers of test runs

- `reclaim-build-space.sh --leftovers` removes containers that stopped more than a day ago, and the checkouts
  of finished image acceptances. An agent could reclaim the build cache, but had to hand the owner delete
  commands for these. Services, volumes, receipts and logs stay.
- `docs/automatic-reclaim.md` says how an agent runs it, and which settings entry a new host needs.

## 2026-12-23 — The riscv64 GCC's std module map names a file that exists

- `swap-native-gcc.sh` linked `libstdc++.modules.json` into GCC's libsubdir. CMake counts the map's source paths from
  the folder the driver names, so AccelerANTgine's riscv64 lane stopped at its first compiler check once `:latest`
  carried the link: `Cannot find source file: .../bits/std.cc`. The map is now a file with paths of its own.
- `riscv64-sysroot.sh` does the same to a linked map in the sysroot it builds, so the cross lanes need no new image.
- The shipped image's compiler battery looks for the source the map names, on every arch. The published riscv64 image
  fails that row until it is built again (CON369).

## 2026-12-23 — riscv64's `:latest` ships Flutter

- `:latest` is the index `sha256:235032a18e1d` of the chain of 2026-12-22, built from commit ed28b11f4. For the first
  time riscv64 has Flutter and both Flet clients, like amd64 and arm64. The six consumers of the acceptance plan
  passed on it.
- The runtime smoke now asserts `flutter` and `flet-client` on every arch. An image without them no longer ships.
- The app smoke's floors rise to the counts of these images: arm64 14 → 15, riscv64 13 → 14.
- The chain stopped during the second consumer because `C:` was nearly full. The local copies of the three Android
  stage images, which the runtime lane does not read, took 100 GB. The acceptance ran again over the same candidate.

## 2026-12-23 — The web console capture takes expected errors

- `flutter_capture_console_errors.py --expect-error TEXT` lets a console error with that text pass. OmniAccelerANT's
  Stream page looks for a signalling server, which the capture's own server does not have. The new image is the first
  with Playwright, so the capture ran there for the first time and turned the web lane red.
- It leaves a page only once nothing loads any more. It used to move on after two seconds, and Firefox reports a
  download that this cuts off as an error. On a slowed-down CPU two of three runs failed, now none of four.

## 2026-12-23 — Five more workarounds go after a test run each

- **Vulkan SDK** (record 38): the compiler wrappers that appended `-Wno-error` to every call of the host build are
  gone. They came in for GCC 16's warning in SPIRV-Tools' `timer.h`, silenced since SDK 1.4.363.0; all 21 components
  build without them on x86-64. `CC` and `CXX` now name our GCC for `./vulkansdk`. The wrappers had done that by
  accident: CMake alone takes the distro's `c++` once apt unpacks `g++` again.
- **DXC** (the rest of 39): its cross build no longer passes `-DSPIRV_WERROR=OFF`. The SPIRV-Tools copy in DXC
  builds with `-Werror` for arm64 and riscv64, and fails again without SPIRV-Tools#6807. `LLVM_ENABLE_WERROR=OFF`
  repeated DXC's default and goes too.
- **libcamera** (59, 60): the native `-Wno-error=array-bounds` and the cross `-Dwerror=false` are gone. Both hid a
  false warning in `std::shared_ptr` that GCC 16.2.0 no longer gives (GCC PR 122197). v0.8.0 builds without a warning
  for amd64, arm64 and riscv64. Its own `werror=true` also makes a linker warning fatal. A floor with a recipe holds
  `GCC_VERSION` at 16.2.0 or later.
- **gst-plugins-rs** (8, 9): Meson's cross file now lists rustc with its `--target`, which is where upstream's
  `cargo_wrapper.py` looks. `meson-rust-wrapper.sh`, the patches 003 and 004 and the second patch run after
  `meson setup` are gone. The webp, dav1d, sodium and json plugins build for arm64, and for riscv64 with Meson 1.11.2.
- The cross-triplet lookups in `ffmpeg-probe-framework.sh` and `install-rice-proto.sh` are one line each: with
  libcamera's compiler probe gone, the duplicate-code gate counted them as a copied block.
- No chain build has run with these changes. The next one rebuilds from the toolchain stage, whose steps mount
  `cross-meson.sh`.

## 2026-12-23 — Each arch is gated right after its build

- An arch's content gate and smoke used to wait for the last arch's build. On 2026-12-22 all three arches were red, and
  the first had been ready for hours. A worker now runs both beside the next build and prints each result at once
  ([page](docs/linux-cross-builds.md#each-arch-is-gated-right-after-its-build)). `RUNTIME_EARLY_GATES=0` restores the old order.
- The two phases after the last build still decide. They take over the worker's verdicts. A gate that was red beside a
  build runs once more, so a failure that comes and goes can pass; the first red stays in the log as a WARN.
- Reused children are gated beside the last built arch. The index comes earlier only when that arch has quick gates.
- A lane stopped beside its builds leaves no gate behind. Smoke containers run under an init process, because bash as the first process
  ignores TERM. The content gate removes its container and its extracted file, and the heartbeat ends within ten
  seconds of its lane. A second Ctrl-C no longer cuts the stop off.
- A gate that is killed no longer keeps its slot under `RUNTIME_GATE_JOBS`. A bad value stops the chain at its start, not
  after its last build, and `chain-latest.sh` and `family-run.sh` pass both switches on.
- After a failed build the report no longer says that nothing was checked: an arch with another build after it may have
  passed its gates.
- Not proven: no chain has run with the worker.

## 2026-12-22 — riscv64 builds GStreamer with meson 1.11.2 again

- From 1.12 on, meson also configures the forced glib fallback for the build machine. With 1.13.0 and the full
  riscv64 options the prebuild then stops with ``Can't invoke target `glib-2.0`: ambiguous name``. Both copies also
  write the same `meson-uninstalled/*.pc` files, so gst-plugins-rs no longer links the target's glib.
- The pin retired in the entry on meson 1.13.0 is back; 1.11.2 passes both. No chain build has run on this tree.

## 2026-12-22 — CI installs the MSIX of every Windows product

- New `Assert-MsixInstall` in `WindowsPackageInstall.Common` installs a finished MSIX, checks it and removes it. It
  trusts the package's signer only meanwhile, and signs a copy of an unsigned one.
- `Test-InstalledPackages.ps1`, and so `container-ci-windows.yml`, installs each `*.msix` in `packages/` and the
  `msix/` folder beside it. The arm64 device job does so for every product, an x64 lane once its hub pin has this.
- `New-PythonAppPackage.ps1` installs its MSIX on a hosted runner; `Invoke-SdkTool` moved from there to `WindowsMsix.Common`.

## 2026-12-22 — MSI tables are read by one export

- The MSI checks export a whole table instead of fetching each row. For the 8340 files of OrchestrANT's MSI one lookup
  took 21 seconds and now takes 0.6; its whole licence check takes 3.3 seconds instead of 25.5 (`windows-2025`). The
  functions keep their names and results: `Get-MsiInstalledFileId`, `Get-MsiDirectoryFileNames`,
  `Get-MsiInstalledFileNames` and `Get-MsiCabinetPattern`.
- File names outside ASCII are read in the database's own code page.

## 2026-12-22 — One entry point for the Windows detector parity check

- `check_detector_parity.py` now checks a whole extracted package: model files, photo, runtime and adapter first, then
  the three runs. A repository's `check_gpu_detector_parity.py` only names its executable, its command line and where
  OxidANT's sources lie, and calls `main`. OmniAccelerANT and OxidANT each kept their own copy of this part.
- A run that hangs fails after three minutes; OxidANT's had no limit.

## 2026-12-23 — One assertion for scripts that only run in the CI image

- `t_assert_container_only <script>...` in the shared bash harness starts each script without the image's marker and
  wants `container-guard.sh` to stop it. Five repositories each tested the guard anew, and three of them only searched
  their scripts for the call.

## 2026-12-23 — Two more shared C++ headers

- `shared/native/environment.hpp` reads, sets and restores environment variables. `shared/native/temp_files.hpp` gives
  a test its files and folders. BeschleunigerBallett and AccelerANTgine had two readers, six setters and eight
  temp-file classes between them. Assets `environment-native` and `temp-files-native`.

## 2026-12-23 — Finished Linux packages are checked for hardening and started as a Flatpak

- `verify-elf-hardening.sh --in PACKAGE... -- SPEC...` grades programs inside finished `.deb`, `.tar.gz` and `.AppImage`
  files. AccelerANTgine had a script of its own for this, and BeschleunigerBallett unpacked only its `.deb` in the workflow.
- New `verify-flatpak-install.sh BUNDLE APP_ID START...` installs a finished Flatpak, starts its programs in an empty
  folder and removes it. BeschleunigerBallett and OmniAccelerANT each had their own copy, and AccelerANTgine's Flatpak was
  never started.

## 2026-12-23 — One command checks the finished Linux GPU packages

- `verify-gpu-packages.sh` checks a tarball, a DEB and an AppImage in one call: the image's ONNX Runtime files and texts,
  the locked model, the programs and the DEB's identity. The caller only says where its files lie. AccelerANTgine, OxidANT
  and OmniAccelerANT each had a script for this, with 610 lines of tests between them.
- `gpu-package-fixture.sh` builds stand-in packages in a repository's own layout, so its suite tests that layout alone.
- `verify-ort-appimage-payload.sh` is gone: the new command also takes a single AppImage. AccelerANTgine's CMake hook
  must move to it together with its next hub pin.

## 2026-12-23 — The C++ repositories share their Doxygen settings

- `cmake/Doxyfile.base.in` holds the settings AccelerANTgine and BeschleunigerBallett have in common. A project's
  `Doxyfile.in` includes it and names only what is its own. Both had a copy of Doxygen's whole template, 5,774 lines
  together, of which about 20 settings each differed from the default. A complete `Doxyfile.in` still works.
- `doc_doxygen` is no longer part of `ALL`. Every debug build ran Doxygen, and only the docs jobs read the result.
- Doxygen writes no LaTeX any more. On both projects the XML and the graphs stay the same, and a run takes a third less time.

## 2026-12-23 — One set of stand-in analysis tools for the C++ repositories' tests

- `linux/scripts/tests/analysis-tools-fixture.sh` has stand-ins for clang-format, cmake-format, clang-tidy, IWYU and
  scan-build, and a small tree to run them in. The hub and AccelerANTgine each wrote their own. BeschleunigerBallett had
  no test for its analysis script, whose scan-build step graded nothing until 2026-12-22.

## 2026-12-23 — One stand-in GPU image for the Windows suites

- `WindowsOrtGpu.Fixture.psm1` builds an ONNX Runtime install and its wheel from stand-in DLLs. The suites of the hub,
  AccelerANTgine and OmniAccelerANT each built their own, and the two products graded the hub's proof a second time.

## 2026-12-23 — The mutation shards share their work evenly again

- `mutation_shards.py --from-log` reads the folder of recipe fragments. Since the manifest is a folder, the documented
  refresh of the cost table stopped with an error, and 199 of 1,418 test commands had no recorded cost.
- The table is refreshed from 75 job logs. By their costs the slowest shard had 27 % more work than the average; two
  shards took 28 of their 30 minutes.

## 2026-12-23 — A PGO training on Windows finds its DLLs

- `Build-Windows.ps1 -PgoTrain` puts the build's `bin\` first on the path of each training run, and of the benchmark
  step. AccelerANTgine's first nightly training stopped with `0xC0000135`: its benchmark lies beside `bin\`, which holds
  the engine, ONNX Runtime and GStreamer.

## 2026-12-23 — Compiled Python modules are hardened like the C++ programs

- `kataglyphis_wheel.py` builds Linux modules with a stack protector, `-z now` and `_FORTIFY_SOURCE`, as `Hardening.cmake`
  does for C++. OrchestrANT's 101 modules had none of them. They grow by 0.4 % and run as fast as before.
- `verify-elf-hardening.sh --in` also takes a path pattern, such as `'site-packages/x/*.so:library:no-fortify'`.
  It grades every module on it, and a package without one fails.

## 2026-12-23 — Pull requests run the strict PowerShell lint

- The new gate `powershell-lint` runs the Windows lane's analyzer and complexity limits over the PowerShell files a
  branch changes, and over all of them when the rules or the analyzer's version change. That lane runs nightly and
  stops at its first finding, so three of the last six nights ran no Pester suite.
- The seven warnings and three complexity findings on `develop` are fixed.
- CON361 is done: AccelerANTgine's Release build on `develop` reads the profile its training workflow wrote.

## 2026-12-23 — One check for the files of a finished Windows GPU package

- `Assert-PackagePayload -Path <package> -File @{ path = source }` wants every given file unchanged in a ZIP, MSIX or
  MSI, and no other ONNX Runtime DLL in any folder of it. Four products made the same three calls for each format, and
  OmniAccelerANT's installers were checked for their provider DLLs only.
- `Assert-PackageOrtFamily` finds all DLLs of an MSI in one query.

## 2026-12-23 — One runner for the script suites of every repository

- `run-tests.sh --root <repo>` runs a consumer's script suites like the hub's own: side by side, each with its own temp
  folder, git config and time limit. It finds them itself. A suite that another lane runs names that lane, which must
  name it back. The rules come from OmniAccelerANT. On Git Bash the run moves into the CI image. A Python suite that
  never starts its tests fails the run.
- The reusable `lint-gates.yml` has the switch `script-suites`. It runs `scripts/linux/pre-push-checks.sh --lane` after
  the gates, the file the push hook runs. Before, two repositories had a job of their own for this, one listed its
  suites by hand and missed one, and one ran them only before a push.
- Git starts no background maintenance in a suite's repositories any more. Its lock file came and went while
  `test-reclaim-work-clones.sh` walked a clone, and failed that suite on a busy runner.

## 2026-12-23 — The older Windows licence checks are gone

- All five products use `Assert-PackageLicenses -Text`. Its old form with `-Pattern` goes, and with it
  `Assert-PackageLicense`, `Assert-MsiPackageLicense`, `Assert-MsiPackageLicenses`,
  `Assert-OrtWheelLicensesInPackage`, `Get-WixSourceFileId` and `Get-MsiLicenseFileId` (CON368).
- `Assert-PackagePayload` replaces `Assert-PackageOrtProviderSet` and `Get-PackageOrtProviderNames`. Both go, and
  `Get-MsiDirectoryFileNames` and `Resolve-MsiDirectoryFileNames` with them.
- `Read-SafeXmlDocument` has no `-DtdPolicy` any more: it always skips a document type.

## 2026-12-22 — One licence check for every finished Windows package

- `Assert-PackageLicenses` takes a table of texts, each a file or a folder, and finds them in a bundle folder, ZIP,
  MSIX, NSIS setup or MSI. An MSI's texts are found by installed path, so hundreds of crate texts named `LICENSE` can
  be checked, and no WiX source is needed. The older functions stay until the five products have moved (CON368).
- `verify_package_license.py` decodes an MSIX's percent-encoded names. Before, no pattern with the `@` of a crate folder
  matched. `--require -` reads the rules from standard input, and no rule at all now fails.
- An MSI's file table is read once for all paths, and a file's cabinet is found by one keyed query. The 58 texts of
  OrchestrANT's MSI, which holds 8340 files, took 40 seconds and now take 16.
- `New-PortableBundle` compares every licence text of the install tree with each ZIP, MSI and NSIS setup, and the CMake
  product driver does the same with the MSIX it stages. BeschleunigerBallett checked only its MSIX until now, and
  AccelerANTgine compared three texts and never opened its setup.
- `New-PythonAppPackage.ps1` checks each package in one function. Its test now runs that function on small packages.

## 2026-12-22 — One licence check for every finished Linux package

- New `06-packaging/verify-package-licenses.sh PACKAGE MEMBER=TEXT...` checks all texts of a package in one call,
  whatever its format. An AppImage unpacks itself once, not once per text. It replaces
  `verify-native-appimage-license.sh`, which took one text per call and AppImages only.
- A folder in place of a text stands for every text below it, also in `verify_package_license.py`.
- `verify_ort_wheel_package_licenses` reads an AppImage too, so `verify_ort_wheel_appimage_licenses` is gone.
- The bundle packagers in `app-packaging.sh` report the file they wrote and the bundle's folder inside it, as
  `APP_PACKAGING_ARTIFACT` and `APP_PACKAGING_PREFIX`.

## 2026-12-22 — CI installs the MSI and the setup of every Windows product

- New `WindowsPackageInstall.Common`: `Assert-MsiInstall`, `Assert-NsisInstall` and `Assert-InstalledProgram` install a
  finished package on a throwaway Windows, start its program on a bare `PATH`, and uninstall it. Nothing may stay.
  `Test-InstalledPackages.ps1` does that for a folder ([page](docs/windows-installed-package-check.md)).
- `container-ci-windows.yml`: `installed-run-command` now installs an x64 product too, on the runner. The arm64 device
  job installs each MSI as well, not just the setup `.exe`, and `run-command` can call `Assert-InstalledProgram`.
- `New-PythonAppPackage.ps1` installs its MSI on hosted runners as well, not just in a container.
- `Get-MsiRow` reads an MSI's tables, and `Invoke-NativeProbeProcess` takes `-WorkingDirectory`.
- BACKLOG: CON360 is done; AccelerANTgine and OrchestrANT use the shared notices core.

## 2026-12-22 — The patch register follows its pull requests

- WN1 is merged upstream as opencv#31834 and goes with the OpenCV release that has it.
- Records 7, WO8 and WO26 are out of draft.
- Consumer rows 1, 3, 4a and 5 name their pull requests: tract#3972 is merged, llguidance#505, cargokit#16 and onnxruntime#34750 are open.

## 2026-12-22 — The Arm NN waiver goes, and the patch register matches upstream again

- `build-armnn.sh` no longer passes `-Wno-array-bounds`: Arm NN v26.12 compiles for arm64 without it. The Compute Library keeps `Werror=0`. No chain build has confirmed this.
- Patch register: records 37, 40, 75, WN6, WN14, WN15 and WO26 are filed, WL17 is wont-file, and the stored pull-request states match upstream.

## 2026-12-22 — Windows OpenCV bundles libpng 1.6.59

- Windows builds OpenCV's bundled libpng, 1.6.57, which has CVE-2026-46675. A patch takes the source files of
  opencv#31381. An x64 build reads and writes PNGs and the arm64 sources compile; no chain build has run.

## 2026-12-22 — Three more workarounds retire after a test run each, and meson moves to 1.13.0

- meson 1.13.0 carries the build-only subproject fixes: the riscv64 pin of 1.11.2 and the Windows rewrite of
  `interpreter.py` are gone. The rewrite throws on 1.13.0, so the bump and the removal travel together.
- llama.cpp's HIP build drops `-Wno-error=incompatible-pointer-types`.
- FFmpeg on Windows no longer forces `EXTRALIBS-lib*`, a variable FFmpeg never reads.
- riscv64 OpenCV keeps the external libpng, now for CVE-2026-46675 in the vendored 1.6.57.
- WO8 is filed as onnxruntime#34777. No chain build has run with these changes.

## 2026-12-22 — Five build workarounds retire, and a second upstream batch is recorded

- FFmpeg riscv64 no longer links with `-z notext`: the shipped libraries have no text relocation.
- OpenCV no longer links with `--allow-multiple-definition`, and the Android riscv64 build keeps the RVV HAL on.
- ONNX Runtime's Dawn gets no `invalid-constexpr` flags any more, and LiteRT no `c2y` waiver.
- No chain build has run with the five removed.
- The register records the drafts and issues of the second batch. onnxruntime-ep-amdgpu takes PRs from
  collaborators only.

## 2026-12-22 — ONNX Runtime no longer kills arm64 apps on the Android emulator

- cpuinfo inside `libonnxruntime.so` wrote through a null pointer where only sysfs knows a core's L2 cache. An arm64 app on
  the x86_64 emulator died as it loaded the library. `005-cpuinfo-l2-count.patch` takes pytorch/cpuinfo#457 on Linux and Android.
- Until an image has it, `AVD_CORES=2` avoids the crash: an arm64 app reads two cores there, whatever the emulator has.
- The bug and the fix are reproduced with the pinned cpuinfo source and on the emulator; no chain has built the library
  with the patch. LiteRT's own cpuinfo has the same bug (CON364).

## 2026-12-22 — A refused endpoint answer ends its request

- `endpoint-generate.mjs` aborts the request when it refuses an answer, such as an error chunk or an overlong line.
  It left the response open, so the server went on generating for nobody.

## 2026-12-22 — One set of GPU package checks for every repository

- New page [linux-gpu-package-checks.md](docs/linux-gpu-package-checks.md). Four repositories opened, proved and ran
  the same three formats with copies of their own, and their lists of settings to clear had drifted apart.
- `ort_package_verify_gpu_tree` proves one unpacked package, and `verify-ort-appimage-payload.sh` uses it. On AMD every
  in-tree provider beside the plugin now fails. The new `--plugin-notices` also proves the plugin's texts.
- `gpu_package_open`, `gpu_package_env` and `gpu_package_only` in `gpu-profile-env.sh` open a package and start its
  programs without the host's settings.
- `compare_detector_parity.py` takes any number of GPU results and compares every pair.
- `gpu_artifact_metadata.py` passes an upload's identity from one job to the next.
- `Assert-ChainOrtGpuRuntime` in the new `WindowsOrtGpu.Common` proves a Windows image's GPU runtime before a build
  relies on it. It replaces three copies, and it needs no scratch folder. An NVIDIA image's `DirectML.dll` counts too.
- `-Bundle` compares a package's DLLs with that runtime, and `-LicenseDirectory` its texts with the wheel's. The list
  has the DNNL provider, which `Copy-ChainOrtBeside` adds since 2026-12-02 and one repository's check still refused.
- `verify_locked_files.py` checks every pinned file when `--file` names none, and finds the hub's fetcher itself. It
  refuses a model pinned without its texts. `--before-staging` checks a directory before files go into it.
- Removed: `ort_package_stage_amdgpu_licenses` and `ort_package_verify_amdgpu`, which no repository called.

## 2026-12-22 — The CI-image runner leaves a volume's files in the volume

- Under a rootless engine `run-in-ci-image.sh` copies the checkout in and the changed files back. It took a `--volume`
  inside the checkout along, so a 21 GB cargo `target/` landed in each clone, and the next run copied it in again. Both
  copies leave the volumes out now, as a bind mount does.
- The runner's memory-cap test no longer pulls a newer 39 GB image: it keeps the local copy, as its sibling suites do.

## 2026-12-22 — The clean-host check knows what stays the host's

- `clean-host-package-check` takes `host-libraries`, globs of sonames a package leaves to the host on purpose. The `ldd`
  scan names a missing one and goes on; a library that is there but lacks a symbol version still fails. OmniAccelerANT's
  arm64 packages carry the GStreamer plugin for a Pi's CSI camera and no libcamera, which has to match the host's kernel
  and tuning files, so their job was red although every package started, decoded text and found the cats.

## 2026-12-22 — The security audit runs without the family image

- `security-audit.yml` pulled the 39 GB image wherever a `Cargo.lock` is tracked, to record what `cargo audit` and
  `cargo deny` say. Nothing read that record, and since the pins passed the image's tools both had only failed to
  install. The audit is osv-scanner alone now, which covers the RustSec advisories, and takes about a minute instead of
  eight. The two cargo tools gate in each Rust repository's own lane, as before.
- `cargo_install_pinned` replaces an older tool of the image (`cargo install --force`). Cargo refused, so those lanes
  stopped at every pin that was newer than the image.

## 2026-12-22 — One look for the docs sites and the apps' web shell

- The start page's tagline is a `hero-section` directive, from which the theme builds the hero. A card no longer
  repeats the page's title in its text, and its link has a name for a screen reader.
- `shared/web/` takes its colours, button, sky compass and start screen from DocumANTation: the new rows
  `web-brand-css` and `web-sky-js`. `loading_animation.css` (`web-loading-css`) is gone, and the cookie notice is a
  card that follows the light or dark mode. An app that moves its hub pin runs `--write` and takes the markup of
  `shared/web/README.md`; the smoke test asks for it.
- CI compares those two files with the pinned theme (`shared/web/theme.manifest`).
- `cargo_build_doc.sh` passes the theme's `rustdoc.css`. A repository's own `resources/web/rustdoc-mapping.css` is no
  longer read.
- The docs sites' 404 page carries the same look.

## 2026-12-22 — A finished backlog row fails the drift gate

- `agents-drift` fails on a `- [x]` row in a consumer's `BACKLOG.md` (`backlog-done`). The backlog protocol prunes such
  rows, but only the agentic loop did it: OmniAccelerANT had kept 23 and OxidANT 5.

## 2026-12-22 — One tool for the GitHub settings the family shares

- `linux/scripts/repo_settings.py` reports, and with `--apply` sets, the settings every family repository holds: private vulnerability reporting, Dependabot alerts, secret scanning, a read-only workflow token, no CodeQL default setup beside `codeql.yml`, and the `standard` ruleset on the default branch and `main`.
- Its first run found nine repositories with the default setup on beside the hub's CodeQL lane, so GitHub refused every upload, and nine with the advisory form the family page points to switched off.
- `develop_red.Client` reads an empty `204` answer as `{}`; it raised a JSON error before.

## 2026-12-22 — One Windows Pester lane for the CMake products

- `cmake-product-pester.yml` is the Pester job that AccelerANTgine and BeschleunigerBallett each copied, about 35
  lines apiece. The job checks out the caller without recursion and runs the caller's suites. On request it also runs
  `Test-CmakeUvProjectWiring.ps1` over the driver's format step and the hub's `Repo.GeneratedArtifacts` and
  `CMakePresets.Integrity` suites. Each check is a boolean input, and every suite runs at `pester-version`, the hub's
  `PESTER_VERSION` by default. `docs/cmake-product-build.md#the-pester-lane`.
- `test-cmake-product-pester-workflow.sh` (7 assertions) and three recipes.

## 2026-12-22 — The pull request check sees fixtures that a helper reads

- `mutation_scope.py` looked for a fixture's name only in the suite a recipe runs. When a helper or the
  suite's Python half read the file, a pull request that changed only the fixture proved no recipe. It now
  reads the scripts beside the suite too, which covers 15 more of the 125 fixtures.
- BACKLOG: CON365 to CON367, three gaps found while reviewing the cpuinfo patch.

## 2026-12-22 — The consumer scan no longer names a private repository

- The weekly consumer inventory printed an undeclared private repository's name into a public run log and integrity issue. CI now marks private repositories in the owned list, and the scan reports a marked one by its line number.

## 2026-12-22 — run-pester-suite runs the hub's Pester unless told otherwise

- `run-pester-suite`'s `version` input defaults to empty. The script then reads `PESTER_VERSION` from the hub's
  `versions.env` at the ref the action was called at, and prints the version it installs. The old default was 3.4.0,
  which no caller used. All eleven consumer calls copy `6.2.0`, while the hub pins 6.3.0. They can drop the line and
  follow the hub; a 3.x suite still passes `3.4.0`. A checkout without the pin fails instead of guessing.
- `actions-selftest.yml` runs its modern suite through the default. `Ci.PesterActionExit.Tests.ps1` gains the
  default case, the refusal and the input's default; three new recipes prove them. Both Pester action suites read
  the pin through the harness's `Get-TestVersionPin`.

## 2026-12-22 — One median for the perf-host text metrics

- `linux/scripts/lib/perf-text.sh` holds the loop that AccelerANTgine's and OxidANT's `perf-host.sh` each wrote.
  `perf_text_median RUNS COMMAND...` runs a text CLI RUNS times, reads the `<n> tokens, <ms> ms to the first,
  <rate> tokens/s` line from each run's stderr and prints the median of both figures as one JSON object.
- It fails closed. The copies ignored a crashed run unless it was the last, and a run with no figure line silently
  moved the median to another run. Now either fails the command, so `quality-report.sh --perf-host` reports the run
  incomplete.
- `test-perf-text.sh` replays a plan through a stub CLI, and five recipes back it. `docs/fleet-health.md#perf-host`
  documents the function.

## 2026-12-22 — The CMake product driver takes -ContinueOnError

- `Invoke-CmakeProductBuild.ps1 -ContinueOnError` opens the build context without `-StopOnError`, so a failed critical
  step no longer ends the run. Every later step still runs, the summary lists each failure, and the exit code stays 1.
  AccelerANTgine's `Build-Windows.ps1` had this switch before CON350, and the port lost it.
- `CmakeProductBuild.Tests.ps1` runs a plan with a failed critical step under the switch, and a recipe backs it.
  `cmake-product-build.md` lists the switch.

## 2026-12-22 — One Cython wheel build

- `shared/python/kataglyphis_wheel.py` now also sets up clang, holds the compiler directives and provides the
  `build_ext` and `bdist_wheel` commands that OrchestrANT's and WebDavClient's `setup.py` each spelled out.

## 2026-12-22 — One run-in-container.sh for every consumer

- `shared/linux/templates/run-in-container.sh` is the wrapper five consumers each wrote for themselves. It sources the
  copied bootstrap, refuses a run with no command or with `-h`, and hands the repo root, this repo's runner options and
  the command to `run-in-ci-image.sh`. The options sit on one line, `RUN_IN_CONTAINER_ARGS=(...)`.
- `shared-assets.manifest` enrols it as `run-in-container-sh`, a body-mode asset whose knob is that line, so the
  drift gate lets each copy keep its own header and volumes and compares the rest.
- `test-run-in-container-template.sh` runs the copy over a stub runner and through the drift gate. Four recipes.

## 2026-12-22 — The pin suite's Pester follows the hub pin

- `submodule-pins.yml` gets an empty `pester-version` default. A new step then reads `PESTER_VERSION` (6.3.0) from the
  checked-out hub's `versions.env`: the hub-checkout path, `third_party/ANTfrastructure`, or the hub itself. Before,
  the default was 3.4.0, so four consumers passed 6.2.0 by hand. A caller that pins a version keeps it, and a
  checkout whose `versions.env` names no `PESTER_VERSION` fails the step.
- `windows-script-reference.md` says the version follows the hub; the section's anchor in `windows-builds.md` follows.

## 2026-12-22 — One MSI test fixture

- `windows/scripts/tests/WindowsMsiDatabase.Fixture.psm1` builds the MSI packages that AccelerANTgine, OrchestrANT
  and two hub suites each built by hand. The hub's suites use it now; both consumers switch with their next pin bump.

## 2026-12-22 — BACKLOG: one third-party notices generator, and profile-guided Release builds

- `BACKLOG.md` CON360 plans one hub generator for the notices that AccelerANTgine and OrchestrANT write today with
  two unrelated programs. It covers the shared core, a tree reader and an archive reader, one inventory schema, and
  the order of the moves. The owner said to build it.
- CON361 plans real PGO in the CMake product driver: a training workflow uploads the profile, and the Release build
  uses the newest one, or warns without one.

## 2026-12-22 — One third-party notices core and tree reader for the packaging repos

- `linux/scripts/06-packaging/third_party_notices_core.py` holds what the family's notice tools share: ELF and PE
  detection by magic, license-text reading that refuses missing, empty, dangling and oversized texts, name and package
  path matching, `versions.env` reading, and a Python distribution's license from its metadata.
- `third_party_notices_tree.py` is AccelerANTgine's tree stager, moved here on top of that core. It now takes
  `--project` as a required option instead of defaulting to AccelerANTgine. AccelerANTgine's own fixture suite passes
  against it unchanged.
- `docs/third-party-notices.md` covers the inventory, the options and the outputs. `test-third-party-notices.sh` runs
  14 unit tests, and 13 `packaging.notices-*` recipes prove the refusals. CON360's next step moves OrchestrANT's
  archive reader onto the same core.

## 2026-12-22 — The CMake product driver trains and reads PGO profiles (CON361)

- `cmake/ProfileGuidedOptimization.cmake` adds `KATAGLYPHIS_PGO`. GENERATE instruments the target, and on clang-cl it
  also links `clang_rt.profile`. USE reads `KATAGLYPHIS_PGO_PROFILE` and turns off a stale profile's warnings.
  `ProjectOptionsCommon.cmake` calls it as `myproject_apply_pgo`. Coverage now finds the clang-cl profile runtime
  through the same function, which links the aarch64 runtime on arm64.
- `Invoke-CmakeProductBuild.ps1 -PgoTrain` builds only the new `Pgo.Row`, instrumented, and packages nothing. It runs
  each `Pgo.Train` binary with one profile per process, and merges the profiles into `Pgo.Profile`. A normal build
  passes USE when that profile exists. When it does not, the build passes OFF and logs a warning. `-PgoProfile`
  overrides the path. `docs/cmake-product-build.md#pgo`.
- `container-ci-windows.yml` takes `input-artifact` and `input-artifact-dir`. Before the build they unpack an artifact
  that an earlier job of the same run uploaded. Such a download needs no `actions: read`, so no caller has to grant
  more. A missing artifact is only a warning. AccelerANTgine hands its newest training profile to the Release build
  this way. `docs/cmake-product-build.md#pgo`.
- `test-cmake-pgo.sh` (17 assertions), `test-container-ci-windows-input-artifact.sh`, seven Pester cases and sixteen
  recipes; two coverage recipes follow the moved code. The CMake fixture now owns `cmake_fixture_joined` and
  `cmake_fixture_refused`, which three suites had each copied. `CmakeProductBuild.Tests.ps1` gains shared helpers for
  lifted cases, plan checks and fixture settings. CON359 makes the duplicate scanner read that file as one unit, so a
  budgeted `code-dupes.allow` row covers its pair with `Consumer.SharedLifecycles.Tests.ps1` until CON359 is fixed.

## 2026-12-22 — The CMake product driver reports Windows coverage

- `Invoke-CmakeProductBuild.ps1 -Coverage` instruments `Tests.Row` with the new `Coverage.ConfigureArgs` and runs its
  tests with one LLVM profile per process and binary. A Coverage step then merges the profiles with `llvm-profdata` and
  writes `report.txt` and `coverage.lcov` from `llvm-cov` to `<LogDir>\coverage`. `Coverage.MinLinePercent` can set a
  floor. The step fails on no profile, on a missing object, and on cover under the floor.
- AccelerANTgine's Windows coverage before CON350 read a profile that no build wrote; this replaces it.
  `docs/cmake-product-build.md#coverage`. A Pester case for each part, six recipes.

## 2026-12-22 — Both C++ consumers build on Windows through the hub's driver (CON350)

- AccelerANTgine #70 and BeschleunigerBallett #122 cut their `Build-Windows.ps1` to the thin wrapper over
  `Invoke-CmakeProductBuild.ps1`. Their steps live in `Build-Windows.config.psd1`, and what only they do in a hook
  module. Both merged on their PR checks. AccelerANTgine's Windows run 50916802853 passed x64 and the arm64 cross
  lane, and BeschleunigerBallett's run 50914392694 its arm64 cross build and its run on `windows-11-arm`.
- `gpl-windows-installers.md` names those hook functions and the driver's bundle step. `windows-cross-builds.md`
  says both consumers run the driver, that AccelerANTgine asks for `Bundle.RequireCompleteInstall`, and that the
  driver writes `debug_crt` into the `StageTests.DebugSuite` entry in place of the debug CRT the run jobs put on PATH.
- BACKLOG: CON350 and CON348 (the consumer adoption, not the docs wave) are done.

## 2026-12-22 — A slow host can cap what its push proves

- `git config kataglyphis.prePushBudget <seconds>` makes the hub's pre-push hook run only the cheapest suites and
  mutation commands that fit, and name the ones it leaves to the pull request's checks. Pushes to `develop`
  and `main` still prove everything, and without the setting nothing changes
  ([the push budget](docs/push-budget.md)).

## 2026-12-22 — A Python app can ship a Flatpak

- `python-app-package.sh --formats flatpak` wraps the app bundle for `org.freedesktop.Platform`, installs it on a private
  bus and runs the app's self-test inside the sandbox. It needs `flatpak_id` in `packaging/app.json`
  (`flatpak_finish_args` for more grants) and a privileged container.
- `python-ci-linux.yml` takes `flatpak: true` for that step; GPU and riscv64 rows get no Flatpak.

## 2026-12-22 — The C++ products share more of their build policy

- `ProjectOptionsCommon.cmake` has `myproject_set_exceptions` and `myproject_require_cpp_modules`. AccelerANTgine and
  BeschleunigerBallett each held a copy of both, in different words.
- `myproject_apply_compiler_build_flags(<ASan>)` also names the Debug build's `CMAKE_MSVC_RUNTIME_LIBRARY` under
  clang-cl: the release DLL with ASan, else the debug DLL. Until now each consumer had to match the `/MDd` it strips.
- `MYPROJECT_PROJECT_OPTIONS_COMMON_VERSION` is 2, so a consumer that calls the new names can ask for it.
- `kataglyphis_add_test_suites(DEBUG <suite>... RELWITHDEBINFO <suite>... RELEASE <suite>...)` in
  `KataglyphisFuzzTest.cmake` adds the `Test/<suite>` directories of the build type. Release needs
  `KATAGLYPHIS_RELEASE_TESTS`, and `fuzz` a tree that builds FuzzTest. Both products spelled that out in 30 lines.
- `shared/native/log_level.hpp` has `to_spdlog<spdlog::level::level_enum>(Level)`, a switch both products held.

## 2026-12-22 — Whole C++ quality gates, and a scan-build that analyses

- `linux/scripts/lib/code-quality.sh` has five whole gates, `code_quality_gate_clang_format`, `_cmake_format`,
  `_clang_tidy`, `_iwyu` and `_scan_build`. A project names its roots, logs and preset; AccelerANTgine and
  BeschleunigerBallett each held the rest as script text. Every gate is red when it graded nothing.
- The scan-build gate builds in a fresh, uncached tree of its own and fails on a finding, or on a unit the analyzer could
  not parse. BeschleunigerBallett ran scan-build over the tree its job had just built, so it compiled no file and
  reported "No bugs found"; its `clang++ --analyze` step stopped at a missing header in 59 of 65 files.
- `scan-build-cxx.sh` came from AccelerANTgine. It restores the module map and `-pthread` that ccc-analyzer drops.
- The library's default file lists hold the module interfaces, which AccelerANTgine had to add by hand.
- `preflight.sh` checks the hub's own CMake files through the same gate.
- `docs/cpp-and-python-tooling.md#whole-gates-for-a-project`.

## 2026-12-22 — A test program that cannot start names its missing DLL

- `Invoke-ManualTestExecutable` reads the imports of a program the Windows loader refused, and of that program's DLLs.
  It logs each DLL that was not found with the file that imports it, and the paths and versions of the C++ and
  sanitizer runtimes it did find. The exit code names none of them. The report came from AccelerANTgine's
  `Start-Windows.ps1`.

## 2026-12-22 — The container starter creates the `HOME` it is given

- `run-in-ci-image.sh` creates the `HOME` a caller names. Git wrote no config into a missing one, so with
  `--env HOME=/tmp/home` its `safe.directory` was lost without a word.
- Two suites failed on a host that exports `RUN_IN_CI_IMAGE_MEMORY` or `_CPUS`; they no longer read them.

## 2026-12-22 — A fork's `develop` is no baseline

- The benchmark history, the quality report's `previous-develop` comparison and the fleet health read the newest artifact
  of a develop run. They told it by the branch name alone, so a fork's pull request from its own `develop` could have
  handed in the numbers develop is judged against. `own_run` in `quality_report_github.py` now asks for this
  repository's own branch, and all three use it. No artifact on record came from a fork.

## 2026-12-22 — A CMake Flatpak gets a display, GPU and network

- `app_packaging_package_cmake_install_flatpak` wrote a manifest without `finish-args`, so the app ran with no
  display, no GPU and no network (AccelerANTgine's released bundle). It now takes the same four as the other
  Flatpak path, plus whatever `KATAGLYPHIS_FLATPAK_FINISH_ARGS` adds.

## 2026-12-22 — The pre-push hook passes on an arm64 host again

- On a Raspberry Pi 22 unit suites failed on a clean `develop`, in the CI image too, so every push needed `--no-verify`. The causes were in the suites: the image's `/opt/scripts`, exported variables and `cc` wrapper leaked into fixtures, and several cases assumed an x86-64 host.
- The hook now runs the suites that are red on a host again through `kataglyphis.imageRunner`, as an ordinary user. A suite that only lacks a tool there is named and left to CI ([Suites red on a host](docs/test-tiers.md#suites-red-on-a-host)).

## 2026-12-22 — The riscv64 FT seed gives Meson its interpreter LIBDIR

- Run `20261222-012855-fe90aef5` stopped in the riscv64 wrapper's free-threaded NumPy build. A minimal Python-linked `sizeof(Py_intptr_t)` probe in the original image returned 127 with `libpython3.15t.so.1.0` not found and printed 8 with `/opt/python-freethreaded/lib` on `LD_LIBRARY_PATH`; real GIL and FT venvs reported `/usr/local/lib` and `/opt/python-freethreaded/lib` as `LIBDIR`.
- `seed_sync()` now derives that directory from each venv and prepends it only for uv, preserving existing entries and covering build and proof syncs. The shipped ENV, sysconfig and package stage are unchanged. `test-uv-cache-seed.sh` passes 76/76; against the original script exactly the new loader assertion fails (1/76). The mechanism and failure lookup are in `docs/riscv64-uv-cache-seed.md`.
- This source fix alone publishes nothing. The next runtime run must rebuild all three arches because the closure key changed; no manifest repair or gate bypass was used.

## 2026-12-22 — A doubled ccache no longer stalls the Android GStreamer build

- vvdec's CMake launches `ccache` on top of the `ccache` cerbero sets, so each compile wanted two of the governor's
  slots. Once the outer launchers held them all, nothing compiled until the 1800 s limit: twice per arch, three hours
  in the full chain of 2026-12-20. The shim now drops the second `ccache`, and sccache sees the compiler itself.
- `test-cerbero-compiler-cache.sh` gains the case, with one recipe. The symptom is in `docs/sccache-standard.md#traps`.
- `sccache-launcher.sh` exports `KATAGLYPHIS_COMPILE_GOVERNOR_ADMITTED` once it has been through the governor, and a
  launcher that finds it set takes no second slot. Any other nesting would have locked up the same way. The marker is
  not part of sccache's key: entries the old launcher wrote are hits for the new one, in C++ and in Rust.
- `test-compile-governor.sh` gains two nested cases and two recipes. Its helper now waits for its own jobs only: in
  bash 5.3 a bare `wait` in a command substitution spins forever on a job the parent shell started before.

## 2026-12-22 — CPython's configure no longer sees the Android API level

- `build_python.sh` unsets `ANDROID_API_LEVEL` once its modules are loaded. Since 2026-12-11 it sources `common.sh`,
  which exports every pin, and CPython's configure takes this one as the sign of an Android build. It then sets
  `LIBPYTHON`, so both Pythons told everything built against them to link libpython, on all three arches.
- The sysconfig gate refuses a `LIBPYTHON` that is not empty, after the native install and after each cross stage.
  It refuses both Pythons of the amd64 image of the day.
- In that image the real configure of 3.15.2, run through `build_python.sh`, wrote `-lpython3.15t` before the change
  and nothing after it. This re-keys the toolchain stage, so a full CPython build waits for the next rebuild.
- `test-build-python-variants.sh` runs the native and the cross configure call of both variants with the variable set,
  and `test-python-cross-cache.sh` fails when a cross stage stops calling the gate. Six new recipes.
- Rebuild wheels for the GIL 3.15 that an image built since 2026-12-11 made with Meson or `python3.15-config`: all 19
  modules of numpy 2.5.5 needed `libpython3.15.so.1.0`, and outside the image uv's 3.15.2 could not import them.

## 2026-12-22 — The image's two Pythons no longer link libpython into other programs

- The riscv64 wrapper died in `free-threaded-probe-deps`: numpy 2.5.5's Meson build could not run a probe program,
  because `/opt/python-freethreaded` told every build to link a libpython that the loader does not find there.
  `free-threaded-sysconfig-tools.py fix` now empties that entry in the `.pc` file, the sysconfig data, its JSON twin,
  the config Makefile and the `-config` script. `check` names each file and value that is left, and each file it
  should read and cannot find.
- The torch stage runs it on `/usr/local`'s 3.15 as well, so a wrapper on an older toolchain stage ships two clean
  Pythons. In all three images of the day it cleaned both, and a module built with each then needed no libpython.
- On riscv64, numpy 2.5.5 compiled against the repaired 3.15t from an empty cache in 18 minutes, with no library path
  set. None of its 19 modules needs libpython.
- The caches `uv-seed` and `ft-probe-deps` start again as `-v2-<arch>`, because uv reuses a built wheel without looking
  at the interpreter's link flags. The seed in the riscv64 image of the day held linked numpy, matplotlib and contourpy
  wheels for 3.15 and 3.15t. The probe's cache held a linked numpy that was put there by hand. The next riscv64 wrapper
  compiles them once more ([what a cold seed costs](docs/consumer-image-contract.md#the-riscv64-uv-cache-seed)).
- `/opt/venv` on riscv64 keeps such wheels from its own uv cache until their versions move. That is harmless: the
  image's Python loads the same libpython itself.
- `test-free-threaded-sysconfig-tools.sh` (56 assertions) and sixteen recipes, three of them for `Dockerfile.torch`.

## 2026-12-22 — The final image check judges the torch the chain builds

- The amd64 image failed its own torch check twice, though its torch was right. The version probe still asked for
  `+cpu`, and the chain has built `+openblas` since CON263. The smoke looked for `USE_MKLDNN=ON`, and torch prints `=1`.
- The probe now asks for `+openblas` on amd64 and for `+cpu` on arm64. The smoke profiles one convolution, wants oneDNN
  to have run it, and wants no MKL. Mounted over the image of the day, both pass; with oneDNN switched off the smoke fails.
- The probe no longer takes a pre-release for its release. That let riscv64's `2.15.0a0` pass where the tag was local.
  A torch without a variant, such as PyPI's plain `2.15.0`, now fails on amd64 and arm64.
- Both scripts run from inside the image, so the images of the day fail until their package stage is built again.

## 2026-12-22 — riscv64's torch carries its release version

- Its wheel called itself `2.15.0a0+gitunknown`, so nothing that needs `torch>=2.15` could install beside it. Since
  2026-12-07 torch is built from the release tarball, which has no `.git`, and upstream's own CI stamps the version.
- `build-app-wheelhouse.sh` stamps a release tag's version for both interpreters. A git ref keeps its `a0+git<sha>`.
- A torch wheel under another version now stops the media stage, not the final check hours later. Three recipes.
- No riscv64 media stage has run with it yet.

## 2026-12-22 — arm64 ships no x86-64 Flutter file

- Google's `linux-arm64` engine archive holds an x86-64 `frontend_server_aot.dart.snapshot` (flutter/flutter#156309).
  The image has carried it since the package stage builds the Flet client, and the tree-arch gate refused the image.
- `install-flet-client.sh` puts the Dart SDK's own copy in its place and checks its arch
  ([why](docs/artifact-copy-completeness.md#flutters-arm64-engine-archive-holds-an-x86-64-file)). Two recipes.
- The gate's message names both causes: a tree installed on the build host, or a vendor's archive.

## 2026-12-22 — The disk watch sees the Windows drive below WSL

- WSL's disk is one file on C:. On 2026-12-21 that drive ran full in the runtime lane while the guest still showed 188 GB
  free, and 225 minutes were lost. Every disk check read the guest only.
- The in-stage watch reads the Windows drive as well (`CROSS_HOST_DRIVE`, `/mnt/c`). When it falls below
  `CROSS_DISK_GUARD_GB`, the watch frees in the guest what the drive lacks. The lane entry names a drive with less room
  than the lane needs, and starts: unused room inside the disk file cannot be read from the guest.
- The lane's need counts 50 GB for the image acceptance of a run that publishes the index. OxidANT's build tree alone took
  49 GB there, while every wrapper was still local.
- `reclaim-build-space.sh` says when nerdctl refuses to list the unused volumes. nerdctl 2.4.4 does, so the step had
  never removed one and looked as if there were none.

## 2026-12-22 — riscv64 gets Flutter and Flet's client, and the smoke gate grades the real package

- The final gate of the last image run failed on riscv64: the image had no Flutter SDK and no Flet client. The engine
  stage existed, but nothing put its result into the image, and its store could not start the tool. The owner decided:
  no exemption, and `:latest` waits for both (CON70).
- The engine store is laid out by the engine's content hash, the name the flutter tool asks for. What our build does
  not make in full comes from Google's host, each file against a sha256 in the new `riscv64-engine.lock`: the riscv64
  Dart SDK, the web SDK, `sky_engine`, `flutter_gpu`, the fonts, the Gradle wrapper and `engine_stamp.json`. So gn's
  `--full-dart-sdk` and two ninja targets are gone. `relock-riscv64-engine.sh` prints the next lock.
- The SDK holds the checkout's tracked files and its `.git`, without the x86-64 tools and the githooks setting that
  gclient leaves there. HEAD carries the version as a tag, the only place the tool reads it from.
- The package stage takes `/opt/flutter` from riscv64's flutter image. The store is mounted into the two RUNs that
  start flutter and no longer ships (about 304 MB); `/opt/flutter` is about 1 GB on riscv64 after the first start. A
  missing SDK stops the stage on every arch. It was a silent return, which is how the gap stayed hidden.
- riscv64's Flet client has its own lock, `flet-client.riscv64.pubspec.lock`, because its Flutter pins a newer
  `test_api` and `vector_math`. Its stamp names the Flutter commit. `.flet-client-off` is gone, and
  `flutter-storage-mirror.py` replaces `flet-engine-mirror.py`.
- The consumer contract re-checks each exemption by its own fact. `flatpak-runtimes` and `appimage-runtime` hung on
  `flutter-sdk`, so shipping Flutter would have turned both red. `flet-client` is compared with
  `FLUTTER_RISCV64_MAIN_COMMIT` on riscv64.
- The package names riscv64's flutter image by digest, and the reuse key contains that digest. A wrapper built on
  another engine is never reused.
- The `wrapper-smoke` gate runs on the exported package image, the one the wrapper reads. It used to rebuild the whole
  package from the base directory (905 s and 1306 s in the last lanes) and graded that sibling. With a stand-in image
  on the host it takes 2 to 3 s, passes a good one, fails a bad one and leaves no image behind. Base's directory now
  goes right after the package build, and the package's layout after the smoke verdict.
- `verify-artifact-copy-parity.sh` also reads the COPYs from `flutter-engine-src`, the stage that picks the flutter
  image.
- A run that starts behind `flutter` now checks riscv64's flutter image as well. The resume check walked only the
  parent line, so the package could be built on an outdated engine without a word.
- The order test of the package stage reads each RUN by name. It compared two sorted line numbers, which can never
  fail.
- The licence list names riscv64's Flutter commit and its Flet lock, and the SBOM names the commit.
- Measured under emulation in the current riscv64 image: the tool's first start takes 11.5 min from zero, 7.6 min with
  resolved packages, and a second one 4 s. It starts offline as uid 1001. `flutter build linux --release` of Flet's
  client takes 11.4 min.
- A chain has built it from the pushed engine stage. Under emulation the desktop client took 14 min, the web client
  10 min and the whole package stage 57 min, and riscv64's `wrapper-smoke` gate passed. Not proven: the final gates.

## 2026-12-22 — The acceptance can pass again, and C++ programs can use DNNL

- `image-acceptance.py` starts each consumer with `KATAGLYPHIS_IN_CONTAINER=1`. AccelerANTgine, OxidANT and WebDavClient
  refuse a run without it since the container guard, so no image could have passed and `:latest` could not have moved.
  A failed fetch of a consumer's sources is tried once more.
- `/opt/opencv5/lib` names no ONNX Runtime in the image any more. `LD_LIBRARY_PATH` reads that folder, and ONNX Runtime
  looks for its provider libraries beside the name the loader took, so an explicit DNNL session of a C++ program ended in
  `Failed to load library /opt/opencv5/lib/libonnxruntime_providers_shared.so`. OpenCV, GStreamer and FFmpeg still find the
  chain's file.
- Our GCC's `libgomp.so.1` stays loaded. ONNX Runtime unloads DNNL with a program's last environment while OpenMP's threads
  still run, so every real C++ program that had used DNNL crashed at its end ([why](docs/ort-run-paths.md#the-openmp-runtime-stays-loaded)).
- The amd64 smoke compiles and runs a C++ program on DNNL, and the contract row `ort-crate-env` reads where the loader takes
  `libonnxruntime.so.1` from. AccelerANTgine's two DNNL tests fail in the amd64 image of 2026-12-22 and pass with both changes.
- 23 files of the LiteRT.js payload were readable for root only, as npm packed them. The installer opens them for every user, the
  package stage does so for each media payload it copies, and the media smoke checks the web payloads.

## 2026-12-21 — WSL compaction refuses a UNC-hosted entry point

- The first rerun used `\\wsl.localhost\Ubuntu-26.04\home\jonas\ANTfrastructure-parser-fix` and shut down successfully, but Ubuntu restarted at 22:51:11 and the wait timed out after 120 s. diskpart and the final manage were not reached; the previous local-disk run had no such restart.
- `Assert-LocalScriptPath` now refuses `\\wsl.localhost\` and `\\wsl$\` before module import. A real Windows PowerShell 5.1 invocation through UNC exits 1 with the local-drive message and leaves WSL running. `Host.WslDiskCompact` passes 18/18 and `Bootstrap.Ps51Compat` 15/15; mutations `host.wsl-compact-unc-path-refused` and `host.wsl-compact-unc-guard-wired` bite.

## 2026-12-21 — WSL compaction passes the distro name, not the step label

- `Compact-WslDisk.ps1` compacted the VHDX but its final `wsl --manage --set-sparse true` failed with `WSL_E_DISTRO_NOT_FOUND`: the caller's `$name` resolved case-insensitively to `Invoke-NativeStep`'s `$Name` label. It now uses `$distroName`.
- The fake-`wsl.exe` regression failed before the fix with `--manage wsl --manage --set-sparse true --set-sparse true` and passes now. `Host.WslDiskCompact` passes 15/15 and `Bootstrap.Ps51Compat` 15/15; mutation `host.wsl-compact-manage-uses-distro-name` bites.

## 2026-12-22 — Four workarounds go after a test run each, because the pinned versions carry the fix

- **SPIRV-Tools** (record 39): the cross build no longer passes `-DSPIRV_WERROR=OFF`. SPIRV-Tools#6807 silences the
  GCC 16 warning; arm64 and riscv64 build with `-Werror`, and fail again without that fix. The DXC row keeps the
  flag: DXC has not been built with `-Werror`.
- **LiteRT** (77): the C API build gets no `tensorflow/lite` link and no `TF_SOURCE_DIR`. On amd64 the library is
  byte-identical with and without them.
- **dartdoc** (WH16): `Invoke-FlutterApiDocs` runs `dart doc --validate-links` and no longer fetches the newest
  dartdoc on every run. The old crash needs CRLF sources, as in the Windows SDK zip. On a CRLF copy the bundled
  dartdoc writes all of OmniAccelerANT's pages. The page text differs slightly from dartdoc 10.0.0's.
  It lacks dartdoc#4294, so a doc comment that names the bare prefix of a prefixed `@docImport` stops it.
  On Windows the function documents a small CRLF package with Dart 3.14.2.
- **FFmpeg on Windows** (WM35): our copy of `makedef` is gone, with its suite and five recipes. Upstream's script
  reads response files. One edit of `config.mak` names `llvm-ar` and `llvm-nm` for it and fails a DLL whose export
  list is empty. All seven export lists are byte-identical with both scripts, on x64 and arm64.
- Each removal rests on a pin, so four floors with recipes hold them: `VULKAN_VERSION` 1.4.363.0, `LITERT_VERSION`
  v2.4.0, `FLUTTER_VERSION` 3.50.0 and `FFMPEG_VERSION` n9.0.
- No chain build has run with these changes, and neither Windows part has run in a Windows image.

## 2026-12-21 — Consumer inventory drops the retired requirements classes

- #980 failed because `linux-shared-requirements` and `linux-requirements` still declared exports deleted on 2026-12-17. Both classes are removed; the zero-match guard stays, and the stage-local Flet inputs are not reclassified as shared entry points.
- The new real-inventory regression failed before the fix with the reported empty-glob error and passes now. The two obsolete class recipes are removed with their classes; all 10,954 remaining anchors apply and parse, and the six remaining inventory/class guards bite. The full inventory suite passes 64/64 assertions and UV lock single-source 52/52.

## 2026-12-21 — The riscv64 docs fallback respects the dartdoc parser pin

- The first default runtime run published no new `:latest` manifest: its riscv64 docs fallback resolved `myst-parser 5.2.1` and `markdown-it-py 4.4.0`, then the dartdoc lock installed `markdown-it-py 4.2.0` and the mandatory `uv pip check` failed. The fallback now exports that lock as constraints before resolution, so the resolver chooses a compatible parser instead of breaking it afterward.
- Proof: a real two-venv reproduction fails `uv pip check` without the constraint and passes with it. `test-dartdoc-python.sh` fails 8/66 assertions against the original script and passes 66/66 with the fix; removing only the constraint makes exactly 1/66 fail. The chain-wheel suite passes 12/12 and the loader suite 43/43. The separate CRLF lock-reader finding is CON362.
- The sharded mutation proof exposed a second, independent defect: `version-snapshot.shell-fallback-versions-only` made the version writer broaden its edits, and the symlink farm wrote 86 files back into the mirror, poisoning later baselines. Every `sync_versions.py --write` path and the website license generator now refuse a resolved target outside their root. The isolated reproduction went from 86 unintended diffs to only the intentional target; `test-version-snapshot.sh` passes 99/99 without changing the checkout, and the new `version-snapshot.write-stays-inside-root` mutation bites. The formerly poisoned LiteRT and sccache baselines pass beside it.
- A permission-denied `TMPDIR` then exposed a false-green preflight: `oj_run` returned 1, but its unchecked call site printed `All preflight checks passed` although no recorded gate had run. The recorded-run call now exits 1 on scheduler setup or transport failure. `test-preflight-parallel.sh` forces `mktemp` to fail, passes 27/27 with the fix and proves no green summary follows; `crlf-guard.ordered-runner-failure-is-fatal` bites. The false-green journal is preserved under ignored `logs/` and is not counted as evidence.
- Independent review proved two more gaps: the license generator resolved `__file__` through a farm symlink and rewrote the original assets (their mtime changed despite green tests), and `oj_run` returned 0 after an injected late `rm -rf` failure. Farms now copy the generator and both assets as real files, the generator writes only changed content, and `oj_run` returns cleanup and trap-restore failures. `test-version-snapshot.sh` passes 102/102 with original mtime and hashes unchanged, lifecycle passes 51/51, preflight 27/27, and `ordered-jobs.cleanup-status-returned` bites. The real dartdoc export test now verifies `mdurl` too and passes 69/69; all 10,955 mutation anchors apply and parse.
- Follow-up review found the nested `run-tests.sh` consumer discarding that same late status. Its recorded-run call is now checked too: lifecycle passes 54/54 with a passing suite beside an injected cleanup failure, no green aggregate is printed, and `script-tests.ordered-runner-failure-is-fatal` bites. Moving the cleanup block into `_oj_finish` keeps `oj_run` within the complexity gate (0 offenders). All 10,956 mutation anchors apply and parse.
- The complete non-mutation rerun then caught two test-fixture defects: duplicated nested-runner setup and an intentionally retained `ordered-jobs.*` directory outside the fixture's cleanup root. The five failure cases now share one fixture and one late-cleanup injection, with nested `TMPDIR` inside that root. Lifecycle passes 54/54 and leaves the fresh TMPDIR empty, code-dupes passes 90/90, and the final full preflight is green: 856 script suites, 40,475 assertions, no failed gate. A separate long-TMPDIR Chrome socket-limit reproduction is CON363.

## 2026-12-21 — One container guard for the consumers' lane scripts

- `linux/scripts/lib/container-guard.sh` owns `require_container_run`. Six repositories each held their own copy of the function that reads the marker the hub's runner sets. They switch to this one with their next pin bump.

## 2026-12-21 — The Windows CMake driver's MSIX input checks have a test

- `CmakeProductBuild.Tests.ps1` runs `Invoke-CmakeProductMsix` over fakes. It refuses a missing makeappx and a
  manifest template or logo that is missing or a directory, and it hands only a signed package to `MsixVerify`.
  AccelerANTgine's own suite tested these checks until its port moved them into the driver (CON350). Five more recipes.
  CON359 records that the duplicate scanner reads that test file as one unit.
- BACKLOG: CON349 (the base presets, not the docs wave) and CON352 are done. Both C++ consumers inherit the base
  presets with the agreed names, and the hub's Windows lane has run the presets suites.

## 2026-12-21 — 26 patch records are filed upstream as draft PRs

- Each fix was checked against the current upstream branch. The records carry the draft
  refs: ONNX Runtime 6, GenAI 2, OpenCV 4, opencv_contrib 2, IREE 5, libvpl 2, and one each for CUTLASS, llguidance,
  VulkanCapsViewer, tvm-tirx and onnxruntime-qnn. The notes name what was not rebuilt.
- Record WN7 shares the draft of WN2, which now also passes the clang-cl flags and detects the features.
- Records 26, 28, 32 and 40 wait as branches on our forks: sccache, LLVM and slang-rhi want the PR from a person.
- Records 87 and WM25 point at other authors' open PRs. Record 86 and WO8 carry what `main` does today.
- OpenCV fixes now target `5.x` everywhere in the docs; the 4.x advice was wrong for a chain that builds OpenCV 5.

## 2026-12-21 — The Windows CMake driver keeps the CI compiler cache

- `Invoke-CmakeProduct` moves `CI_COMPILER_CACHE`'s sccache into the container before the first step and back after the
  last, through `Restore-CiCompilerCache` and `Save-CiCompilerCache`, as both C++ consumers' `Build-Windows.ps1` do.
  Without it a consumer that adopts the driver compiles cold on every CI run (CON350). Two more recipes.

## 2026-12-21 — The test report verifier grades every report of a leg, skips included

- `verify-test-reports.py` takes `--junit` more than once, and `--coverage` is optional. A floor without a report
  fails. With `--no-skips`, any skipped, disabled or not-run testcase fails and is named, ctest's `status`
  attribute included. The Python legs call it as before. AccelerANTgine's own `check-junit-skips.py` can go
  (CON348 (c)). `test-verify-test-reports.sh` grows from 16 to 36 assertions, with six more recipes.

## 2026-12-21 — The crash handler reaches every directory that calls it

- `kataglyphis_add_crash_dump` reads the handler's path at call time from `CMAKE_CURRENT_FUNCTION_LIST_DIR`. Before, the
  path was a variable set when the module was included. A sibling directory whose `include()` the guard skipped got an
  empty path, and its executable silently carried no handler, as BeschleunigerBallett's Debug `compileTestSuite` did.
  `test-cmake-crash-dump.sh` adds the sibling case, with one more recipe (CON348 (a)).

## 2026-12-21 — `brotli` in `/opt/venv`, so fontTools writes WOFF2

- `install_image_python_tools` adds `brotli` at `PY_BROTLI_VERSION` (1.2.1, MIT) to `/opt/venv` on every arch. PyPI has no cp315 wheel, so it builds with `--no-build-isolation` against the venv's pinned setuptools rather than a fetched one.
- Without it fontTools stops at "No module named brotli" when it saves a WOFF2: jotrockenmitlocken ships the engine's Noto Color Emoji chunks whole, 739 KB on a page with a few emoji, instead of subsetting them (CON359).
- Contract row `woff2` checks the version and saves and reopens a WOFF2 built with `fontBuilder`. In the current image the probe prints `woff2=no`; with brotli 1.2.1 on its path it writes a 244-byte font. `runtime-consumer-cases.sh` turns the row red when the image reports no brotli.

## 2026-12-21 — One pin for the C++ consumers' fetched dependencies

- `cmake/FamilyDependencies.cmake` declares Abseil, googletest, GSL and Corrosion for FetchContent. AccelerANTgine and BeschleunigerBallett each held the same four pins, and OmniAccelerANT holds googletest twice. One Renovate update here now moves them all.
- googletest is the release asset, whose digest GitHub publishes, not a generated tag archive. Its SHA256 is checked, so its bump stays manual: the URL and the hash move together.

## 2026-12-21 — the consumer inventory drops its two empty requirements classes

- `linux-shared-requirements` and `linux-requirements` matched nothing after the uv-export refactor deleted their last files, so the nightly *Consumers · inventory* run refused to grade anything (develop-red #980). `.github/consumers.json`, their two mutation entries and `consumer-inventory.md` drop them.
- `test-consumer-inventory.sh` now expands every class of the real inventory against the hub checkout, so deleting a class's last file fails the PR instead of the next nightly run. The filename-alias cases keep a fixture class of their own.
- With that fixed, the run stopped on an owned repository the hub did not declare. `consumers.json` lists `gardien-du-velo` like the other repositories that vendor no hub.

## 2026-12-21 — `setup-uv` keeps no cache on GitHub

- Every `astral-sh/setup-uv` step sets `enable-cache: 'false'`. Its default stored about 95 MB per lock file and branch: 8.9 of the 10.6 GB in this repository's Actions cache and 5.3 of 8.3 GB in AccelerANTgine's, next to the compiler caches GitHub then evicts.
- It saved no time. In AccelerANTgine and OmniAccelerANT the uv step took 2 to 3 s without a cache (14 jobs) and 3 to 4 s with one (60 jobs), and the step after it took the same time in both. This repository's own Linux lane had no run without the cache to compare.
- `test-compiler-cache-action-defaults.sh` fails when a `setup-uv` step keeps a cache again.

## 2026-12-21 — Native builds on a developer host use disk plus S3

- `linux/host-config/sccache-host-server.sh` and `windows/scripts/host/Set-SccacheHostServer.ps1` keep the host's own sccache server on `disk,s3` while the bucket answers and on disk alone otherwise, checked at logon and every 5 minutes. A static config with S3 was measured first: with the bucket down, a start took about 34 s against the client's 10 s limit, so compiles failed, and each miss waited at least 31 s.
- `WindowsScripts.Shared` owns two pieces the new script shares: `Get-HostSccacheS3Setting`, which `Get-HostSccacheS3ExecEnv` now calls for the container runs, and `Register-HostUserTask`, which `Install-WslcMaintenance.ps1` now calls.
- `docs/sccache-standard.md` gains the section "Native builds on the host". `test-sccache-host-server.sh` and `Host.SccacheHostServer.Tests.ps1` cover the choice of level, the restart rules and that the key reaches only the server.
- The systemd service now starts with the session. The timer alone came 5 to 15 s late, so a build in a cold WSL started a disk-only server first, and a busy one keeps that until a quiet check. A compile that takes the port during the start no longer costs the S3 level.

## 2026-12-21 — CI saves a compiler cache as one stream

- The new action `compiler-cache-pack` writes the sccache entries as one zstd stream before the save and rebuilds them after the restore. OmniAccelerANT's Linux cache falls from 1,355 to 734 MB, a part of OxidANT's Windows cache from 600 to 376 MB, for 8 to 15 s on four cores. `compiler-cache-restore`, `compiler-cache-save` and `container-ci-windows.yml` call it.
- A cache that shrinks by less than a fifth is saved as before: BeschleunigerBallett's C++20 module files give 7 %.
- With the disk cache alone, sccache missed nothing in rebuilt entries: 314 hits in AccelerANTgine's debug build and 40 in OxidANT's `kataglyphis_vision_core` tests.
- `test-compiler-cache-pack.sh` covers the round trip, damaged streams and the wiring; `actions-selftest.yml` proves the hits with a real sccache on a runner.

## 2026-12-20 — WL36 retired: the `dynamic_loading.cc` narrowing hunk is deleted

- LiteRT v2.4.0 stopped compiling `core/dynamic_loading.cc` under WIN32 (`litert/core/CMakeLists.txt` sets it `HEADER_FILE_ONLY`; `dynamic_loading_windows.cc` takes over), and the pin is already v2.5.0. The hunk in `windows/scripts/patches/litert-lm/litert-patcher-winfix.cmake` still rewrote that dead file on every build; it is deleted, the WL36 record is retired (294 records now), and the `Add-FileBlockOnce` marker in `Build-LitertLmFromSource.ps1` moves from `LiteRTLM-winfix dynamic-loading` to `LiteRTLM-winfix`. Verified against the pinned v2.5.0 tree with the real `patch_file_content`: patcher runs with and without the hunk differ in exactly one file (`dynamic_loading.cc`), which the Windows build does not compile, and every other hunk applies unchanged.

## 2026-12-20 — Test discovery strips CR from selector output (#973)

- Windows python writes CRLF into pipes, and `run-tests.sh` kept the trailing CR in each picked key, so no key matched a suite basename; command substitution strips the final CR with the newline, which let exactly the last selected suite leak through — a CRLF selection could report green on 1 of 851 suites. The runner now strips the CR, `test-run-tests.sh` gains a CRLF-emitting selector case, and an end-to-end run over the real 851-suite ALL range discovered 851 blocks with the fix against 1 without.

## 2026-12-20 — Five LiteRT-family fixes are filed upstream; the dormant CMake-lane issue is closed

- WL2, WL3, WL5, WL14 and WL17 are now `filed` with their pull requests: google-ai-edge/LiteRT#13398 (C-API export macro order), google/XNNPACK#12490 (Windows ARM64 asm `.arch`), google-ml-infra/rules_ml_toolchain#390 (`base_url = ""` vs rules_python 2.2.0), google-ai-edge/LiteRT#13397 (Dawn source sha256) and tensorflow/tensorflow#131532 (dotted `ANDROID_NDK_VERSION`). Each was verified on the upstream default branch before filing with a positive and a negative build check; all six LiteRT-family PRs including LiteRT-LM#5234 pass `cla/google`.
- The 13 records referencing google-ai-edge/LiteRT-LM#3245 now store the issue as `closed` (owner-closed as completed after LiteRT-LM#5234 was published); their `next` becomes `keep local while the lane stays dormant`. No verdict changed: the CMake-lane patches stay local. The gate `patch-register` passes (295 records, 72 patch files).

## 2026-12-20 — Delegated one-shot reclaims 318.55 GiB and returns to recurring cleanup

- The recurring reclaim selector now protects Final/SDK/merge and unrelated tags explicitly; `Stevedore.Delegation.Portable.Tests.ps1` covers those cases and the `windows-lane.delegation-selector` mutation fails without the guard.
- The shared test harness no longer depends on `New-TemporaryDirectory`: lifted-module cleanup can remove the shared export, and Ubuntu's pwsh 7.6 lacks the 7.7 cmdlet that masked it. `New-TestDir` now uses a self-contained .NET wrapper returning the established string path; the install suite passes 8/8 on both pwsh 7.6.10 and 7.7.1, and all four formerly vacuous mutations are caught. The remaining nested-module cleanup issue is CON358.
- The push retry classifier now treats GHCR's `ingest ref … is locked: unavailable` as transient. The real media-arm64 push produced it; the new regression was red before the fix, and `cross-build.ingest-lock-is-transient` is caught.
- Whole-tree duplication history moves out of the allow rows: Test-LayerRename/Test-ProcessIsolationCommit measured 52 → 13 on 2026-10-23 and 13 → 12 now; Build-FfmpegFromSource/Build-TvmFromSource measured 16 → 12 on 2026-11-13 and 12 → 11 now. No exception was added or raised; each allow row keeps only its current residual overlap.
- The Windows canary contract is complete: `Driver.PreflightContract.Tests.ps1` requires `Assert-BkCanaryArgs`, and `ImageEnv.PublishGate.Tests.ps1` lifts the real `Resolve-BkCanaryTag`. Both suites failed before those entries and pass with them, including the retry mutants.
- Owner self-ran the reviewed elevated schema-3 install (bundle `ebf4081289d807837e75d374727f137948421bb0abcfdc538ade9f2e1c15fb6d`). Ordinary preview run `20261220T0242360972872Z-a1ea24367b6e46eb8864680d64e23c53` matched all 17 exact tuples. A live non-admin direct one-shot start was refused with `0x80070005` and zero owner artifacts. Readback validated the fixed SYSTEM actions, recurring GRGX, one-shot GR without TASK_EXECUTE and canonical hash `f9315a35867d9ff25182a4b88952c56e71bb6211a2da342aa2cd8839c4c88b77`.
- Separately approved Apply run `20261220T0245235001254Z-ead9dfab1c194a8bb0d633b37f26f3ed` completed with raw exit 0 and consumed preview hash `ae82274383abc2f2eaaf47e5d11ebd124d5fdb808376ae8e3b5f97d32b922ff5`. Exactly the 17 selected tags were removed (26 → 9 images); every other tuple and all six cache mounts were preserved, with no container, husk, issue or BuildKit restart. Free space rose from 217.53 to 536.09 GiB, reclaiming 342043967488 bytes (318.55 GiB). The consumed `owner-approval.json` and `approval-preview.json` were retained; the preview's raw SHA256 is `0e06ee01fca00c82a93fcadb5933254c5aeeeb8ed60c1d1d949d0d377a669bf7`.
- Owner cleared the completed plan by elevated `-Replace` without a plan (bundle `f5207c8052cb896cbdc15c6d6b6857c17a978c6f289b37c725ab8af9c4633e08`). Current schema 3 has `one_shot=[]`, only the two recurring tasks and no third task or plan file. `C:\Program Files\ANTfrastructure Maintenance v2.revoked-20261220T0748342956196Z` retains the consumed evidence. Recurring preview run `20261220T0754022421229Z-737fa661d0504b6696c7108d812207b9` succeeded with empty one-shot hashes, no artifacts or restart and every step skipped: 9 images, 534.41 GiB free and zero unused regular cache. Evidence: `logs/one-shot-apply-verification.json`, `logs/recurring-clear-archive-verification.json` and `logs/recurring-preview-verification.json`.

## 2026-12-20 — Windows-host suites: injectable bench clock and an apt-fixture skip (#974)

- `bench-torch-cpu.py` divided by zero when instant fake-environment ops left every perf_counter sample at 0.0; the clock is now injectable and the run-flow tests drive a deterministic ticking clock, 42 tests OK on Windows and Linux. `test-apt-update-selection.sh` skips with rc=77 off Linux because its fixture embeds POSIX absolute paths a Windows python cannot execute; the guard reason joins the documented skip list in `docs/cross-build-verification.md`.

## 2026-12-19 — Delegated maintenance accepts a reviewed one-shot image plan

- Owner approved one-time removal of the current 17 GPU images. Schema 3 adds optional `Install-StevedoreMaintenance.ps1 -OneShotPlanPath`: exact Tag + Manifest + Config tuples are validated, hashed into the bundle, installed as `one-shot-images.json` and repeated in `installed.json`. The worker refuses older schemas, malformed or changed payloads and any disagreement between both files. `-Replace` without the parameter clears an earlier plan.
- The ladder is now one-shot → leftovers → cache → intermediates. Missing pinned tags skip idempotently; changed identities, duplicate matches and kept-container references refuse. Only disposable referrers are removed before images, and an applied one-shot refreshes the husk list for leftovers. The recurring selector still covers only the seven media-branch families below 150 GiB; Final/Torch/merged Media/SDK/TensorRT/toolchain/base/handoffs, ROCm Llama/MigraphX and unrelated tags stay protected. No timer was added.
- Independent review found an automatic-Apply approval gap, prefix-sensitive matching and a Config-only final recheck. The build gate uses `-RecurringOnly`; client and recurring worker refuse an installed plan. The conditional third task gives the reader GR without TASK_EXECUTE, and one-shot Apply requires an elevated Owner shell. Its fixed action carries the canonical `one_shot_approval_sha256`; Apply instead takes `one_shot_preview_approval_sha256` and `run_id`. The client writes a protected ten-minute `logs\one-shot-approval-<run_id>.json`, binding both hashes, the run ID and the raw preview SHA256. The worker requires that artifact even for an elevated direct Scheduler start, then revalidates and consumes it with the preview under the maintenance lock as `owner-approval.json` and `approval-preview.json`. Latest-receipt publication shares that lock, so one preview cannot authorize two Applies. Report-only previews carry no one-shot hash, and the worker rejects an artifact lifetime over ten minutes. Matching normalizes only `docker.io/` and rejects normalized duplicate aliases; final removal rechecks Manifest and Config. Preview rows project earlier selections and mark `ladder_estimate`.
- Proof: full `Invoke-Tests.ps1` passed 3758/3758 tests with 16 coverage reports and no skipped or broken suites (`logs/windows-tests/summary-20261220-013052-25260.json`). Lint passed 747 files with zero errors or warnings; strict complexity passed 4642 units with zero findings. Code and docs duplication, prose, links, comment size and version gates are green. Independent turn-7 review found no release blocker. The non-destructive installer preview selected 17 identities with bundle SHA256 `ebf4081289d807837e75d374727f137948421bb0abcfdc538ade9f2e1c15fb6d` and removed nothing; independent hash recomputation matched, and the installed manifest remains schema 2. Live non-admin ACL/UAC proof, elevated reinstall and delegated preview/Apply remain pending; nothing from the new policy has been installed or applied.

## 2026-12-20 — The two IREE fixes are filed as draft PRs and build-verified on current main

- WN14 (ELF trampoline: `MATCHES 64` also matches ARM64) and WN15 (i8mm tile: `ALWAYS_INLINE inline` on an address-taken function) are filed as drafts [iree-org/iree#25531](https://github.com/iree-org/iree/pull/25531) and [iree-org/iree#25532](https://github.com/iree-org/iree/pull/25532). Both defects were re-verified on current main with real toolchains: the CMake condition evaluates true on ARM64 before and false after, `ml64`+`lib.exe` reproduce the LNK1112 machine-type conflict, and clang-cl for aarch64 shows the missing tile symbol unpatched and a clean link patched. Real MSVC cl.exe is affected too, not only clang-cl; GNU/C99 compilers are unaffected. The register records moved from draft-ready to filed with the PR refs; the pins still carry the local inline edits until a release carries the fixes (v3.15.0 does not).

## 2026-12-20 — The delegated maintenance payload ships the elevation guard module

- `Clear-DiskSpace.ps1` has imported `modules\WindowsHostElevation.Common.psm1` since the 2026-12-15 host-elevation refactor, but `Get-DelegatedMaintenancePayload` never listed it: the installer shipped a payload missing a module its own script imports, and every preview receipt recorded the load failure as an `Issue`, which stops a reclaim run. The payload list now includes the module, and `Stevedore.Delegation.Manifest.Tests.ps1` pins the closure at 11 files. Verified live on the build host: after one elevated `Install-StevedoreMaintenance.ps1 -Apply -Replace`, the non-elevated preview returns zero `Issues`.

## 2026-12-18 — The Windows final stage builds and passes its smoke gate

- The Flet client failed under the ClangCL toolset: `battery_plus`, `connectivity_plus` and `share_plus` hold C++ that only MSVC accepts. Three patches in `windows/scripts/patches/flet-plugins/` (WN51 to WN53) fix it, each bound to the plugin version the lock pins. `-Wno-error` after the projects' own options keeps the template's `/WX` off clang-cl's extra warnings on upstream code.
- Smoke section 26 failed every clean image: `Get-RichHeaderFinding` returned a wrapped empty array, which `@()` counted as one finding. The test helper now collects findings as the gate does.
- Section 14's floor counted the default-toolchain pair, which section 15 asserts: 14 is 3 again and 15 is 4.
- WN51 to WN53 are ready to send as three plus_plugins PRs in `windows/upstream/`. They compile with both clang-cl and MSVC `cl` under `/W4 /WX`.

## 2026-12-17 — The ~141 s LSM boot hang is gone with the host update; Windows-Containers#647 is closed

- The build host now runs Windows 11 26H2, build 26300.10253. On it `docker run --rm --isolation=process mcr.microsoft.com/windows/servercore@sha256:eeaa17ae… cmd /c echo hi`, the exact image from #647, takes 2.0 / 1.8 / 1.9 s, down from about 141 s. Inside it LSM is `RUNNING`, no event 7022 is logged and all 121 services settle. The current `servercore:ltsc2025` (`sha256:ff9b3cd9…`, 10.0.26100.34034) takes 1.5 to 1.8 s. The image is unchanged, so the host update fixed it; which KB between 26200.9278 and 26300.10253 did is unknown. A BuildKit `RUN` step through `buildctl` printed its output 7.6 s into the step, not after the ~141 s floor.
- #647 is closed with that evidence. The closing comment also corrects the issue's image `lsm.dll` version: 10.0.26100.6725 (image build 26100.33296), not 26100.9278, which was the host's revision.
- Updated: the #647 rows in `docs/upstream-windows-host.md` (status and the verification verdict, now `fixed`) and `docs/upstream-windows-patches.md`, the header of the filed draft `docs/upstream/windows-containers-lsm-session-event-hang.md`, its line in `docs/upstream/README.md`, and the `Find-LsmEventHolder.ps1` section of `docs/windows-diagnostic-probes.md`.
- Not changed: the teardown workaround. The patched `containerd-shim-runhcs-v1` (hcsshim#2855), `CONTAINERD_SHIM_RUNHCS_V1_TEARDOWN_TIMEOUT=5m` and the `Assert-ShimPatch` gate stay. The lost exit notification predates the boot hang and hit filesystem-heavy containers. Trivial `--rm` containers now tear down in about 2 s, but heavy stages are not retested with the stock shim. The LSM diagnostics stay for a regression; nothing local was ever shipped against the boot hang.

## 2026-12-17 — The BuildKit driver runs a teardown canary, and -NoCacheStage works on cache-mount stages

- `Build-Buildkit.ps1 -CanaryTarget <target> -CanaryTag <diag- tag>` solves only that target, from the existing stage images, to a `diag-` tag. Every other solve is skipped, so no stage tag is replaced; publish gates still run. `Assert-BkCanaryArgs` refuses a target without a tag, a tag without a target, and a tag outside `docker.io/local/kataglyphis:diag-*`. This is the live form of the OpenCV teardown canary in `docs/windows-build-lanes.md`, whose old command named a target that no longer exists.
- Fixed: `-NoCacheStage` crashed on every Dockerfile with cache mounts, such as `Dockerfile.media-builder`. `Get-BkFreshRunArguments` read `$script:BkFreshRunId` before anything set it, which StrictMode turns into an error, so a fresh run of one media stage never started. It now mints the id on first use.
- `windows/scripts/tests/BuildKit.TeardownCanary.Tests.ps1` covers the routing, the guard and the fresh-run id; its three mutation cases each go red when their fix is reverted.
- `test-wsl-quality.sh` now skips on Git Bash (`t_skip_unless` a Linux shell). There Windows resolves the real `pwsh.exe` ahead of the suite's stub, so its interop cases failed for the host's sake and blocked every pre-push from Git Bash that selected it. It still runs in full under WSL and Linux.
- Not changed: the shim patch and its gate. The canary is how a later change proves whether they are still needed.

## 2026-12-18 — The GHCR cleanup runs every third day and deletes stale candidate tags

- `ghcr-cleanup.yml` runs on days 1, 4, … 31 instead of Sundays, and first runs the new `ghcr-prune-candidates.sh`. That deletes versions older than 30 days that carry only `candidate-*` tags and that no tracked file names outside `CHANGELOG.md` and its archives, through `ghcr-candidate-tags.py --unreferenced-tags-file` and `ghcr-delete-tags.sh`. A dry run on 2026-12-18 selected 11 versions (13 tags) and kept the five plugin-proof receipts and two tags `BACKLOG.md` names.
- Tests: `ghcr_candidate_tags_tests.py` (`UnreferencedTests`) and `ghcr_cleanup_workflow_tests.py` (cadence, step order, confirm and token).

## 2026-12-18 — The Windows S3 re-upload recovers a failed sccache write

- One transient S3 write failure stopped a Windows chain in media-merge on 2026-12-18. `Get-SccacheS3FailedPath` took every `service=s3` log line, read misses included, and named 4,403 objects instead of 1. It now takes only lines with `written=`, as the Linux lane's `write … failed` filter does.
- Every re-upload failed before it left the host: `Invoke-WebRequest` rejects the SigV4 `Authorization` value for its commas. The PUT now passes `-SkipHeaderValidation`. `SourceBuild.SccacheS3Check.Tests.ps1` covers both, with two mutants.

## 2026-12-18 — The chain autopilot builds one pinned commit while develop moves on

- `chain-autopilot.sh run --sha <full-sha> [--arches …]` builds that commit for each arch instead of develop's tip, skips an arch already attempted or published there, lets the last publish try the index through every gate, and ends once every arch is published. The pin must be 40 hex and reachable from `origin/develop` ([pinned run](docs/chain-autopilot-pin.md)).
- New guard: neither the pinned run, the hand-off to a publish unit nor the publish pushes a commit older than one the published `:latest` ships, read from its children's revision labels. An unreadable index or an unorderable revision is refused. The manifest lane had no such check.
- 12 new `test-chain-autopilot.sh` cases against a real throwaway git remote and stubbed builds and registry, and 16 mutants (`cross-build.autopilot-pin-*`, `-behind-index-*`, `-index-*`, `-published-pair-skipped`, `handoff.reuse-published-index-absent`).
- `lib-runtime-reuse.sh`'s `runtime_published_index` now owns the registry read, 404 included, that `runtime_published_arches` and the autopilot share.

## 2026-12-18 — A `--no-push` wrapper extracts its wheels through the android tag

- The a16ee54 amd64 `--no-push` chain failed its wrapper build after 3 s with `failed to resolve image: <repo>@sha256:49e10d00…: not found`, after its package build had copied the same digest from the layout. `runtime_android_store_ref` tried the pin first; `nerdctl image inspect` finds a `<repo>@sha256` by digest, so it passed, and `nerdctl create` in `runtime_wheels_context_dir` then tried to pull the unpushed ref.
- `runtime_android_store_ref` now names only the android tag, after checking that its digest equals the pin, and fails naming both digests otherwise. The pin stays in the parent-digest label ([failure](docs/linux-cross-failures.md#a-no-push-wrapper-build-resolves-its-android-pin-in-the-registry)).
- The fake nerdctl of the runtime-wheels suites now behaves like containerd: inspect matches by digest, create refuses `<repo>@sha256`. `test-no-push-android-pin.sh` runs the real extraction under the lane; mutants `wheels-source.no-push-store-ref-digest` and `wheels-source.no-push-store-ref-local-name`. Proved against the chain's local `cross-android-amd64`: create on the pin fails as in the log, the tag path exports 11 wheels and 7 free-threaded twins.

## 2026-12-18 — The delegated reclaim retires unused `diag-*` images

- `ReclaimBuildStorage`'s leftovers step now also selects `local/kataglyphis:diag-*` images that no kept container uses, so canary and probe images go without an elevated `Clear-DiskSpace.ps1`. Lookalike tags in other repositories stay. `Stevedore.Delegation.Policy.Tests.ps1` covers it with six mutants.
- An installed host picks this up after the one elevated `Install-StevedoreMaintenance.ps1 -Apply -Replace`.

## 2026-12-18 — The patched runhcs shim is retired: Windows build 26300.10253 fixed the teardown

- On Windows 11 build 26300.10253 with the stock shim (23,279,616 bytes), the media-core stages ran as `diag-` canaries from current develop: ONNX, FFmpeg, and OpenCV 3 times with `-NoCacheStage opencv` (about 1,415 objects compiled each). All five exported and unpacked with no `ExportLayer 0x3`; OpenCV's export took 12–15 s, where the 2026-08 teardown took 117 s.
- Removed: `Assert-ShimPatch` and its state-file helpers, `Publish-ShimPatch.ps1`, `Install-NewHost.ps1`'s shim step (`-ShimPath`, `-SkipShim`, the pinned hcsshim fork build), `Test-HostSetup.ps1`'s shim checks, `windows/upstream/hcsshim-teardown-timeout/`, and the suites `NewHost.ShimFork` and `NewHost.ShimRecord`. Only hosts on that build or later are supported; there is no fallback.
- `Set-ContainerdConfig.ps1` drops `CONTAINERD_SHIM_RUNHCS_V1_TEARDOWN_TIMEOUT` from the containerd service, and `Test-HostSetup.ps1` warns while it is still set. `Host.MaintenancePhases.Tests.ps1` proves the drop.
- microsoft/hcsshim#2855 stays open upstream; whether to comment or close it is the owner's call.

## 2026-12-18 — One generated, gated register for every local upstream change

- The upstream inventories become 292 records in `docs/patches/*.json` (174 workaround, 71 required, 40 policy, 7 optimisation; 118 wont-file, 97 not-filed, 35 fixed-upstream, 32 filed, 8 draft-ready, 2 withdrawn). `docs/scripts/patch_register.py --write` renders the register tables between `generated:patch-register.*` markers on the Linux and Windows project pages ([schema](docs/patch-register.md)).
- Each Verification verdict is folded into its record, the newer evidence-backed verdict winning; the Verification tables are gone and their evidence prose sits in the detail sections. Owner-verified states: sccache #3119 and #3124 merged (retired by `SCCACHE_SOURCE_REV` at or after b12d0face), SPIRV-Tools #6807 in Vulkan SDK 1.4.363.0, FFmpeg makedef fixed in n9.1, IREE #25133 in v3.14.0, no LiteRT C-API symlink needed since v2.4.0, gst 003 and 004 withdrawn.
- The duplicate Windows inventories are gone: the `.patch` table and per-patch notes in `windows-sources-and-smoke.md`, and the catalogue in `windows/scripts/patches/README.md`, now only the patch-versus-inline policy. The ML half of `upstream-patches-media.md` moved to `upstream-patches-ml.md`, and OpenCV and IREE to `upstream-windows-opencv-iree.md`, to stay under the word cap. One filing checklist remains, on `patch-register.md`.
- Newly recorded: the ORT web `build.ts` rewrite (140), LiteRT's `002-tensorflow-headers-pybind11-lib.patch` against google-ai-edge/LiteRT#13371 (126), and LiteRT-LM's `rust-lib-stage.cmake` and `cpu-affinity-rust-syslibs.cc`. The registered `tokenizers_libname_patch.cmake` did not exist; its record now names the inline edit.
- New preflight gate `patch-register`: a patch file without a record, a gone path or symbol, an empty field, an unknown pin in `retired_by` or a stale table fails. 16 `test-patch-register.sh` cases and 24 mutants (`patch-register.*`).
- The nightly workflow's `upstream-staleness` job runs `docs/scripts/upstream_staleness.py`: it compares every GitHub ref with `gh api` and keeps one hub issue listing the drifted records. 9 `test-upstream-staleness.sh` cases against a fake `gh`, 11 mutants under the `patch-register` gate (`patch-register.staleness-*`); the gate imports the job's state vocabulary, so the gate registry counts the job as its own file.
- Left as on develop for open PRs #938 and #924: the hcsshim section of `upstream-windows-host.md`, its Verification rows, and the "Already filed" table of `upstream-windows-patches.md`.

## 2026-12-18 — The LiteRT 2.5 wheel finds `pybind11_lib.h` and compiles through sccache

- The amd64 chain failed in `[litert 3/4]`: `interpreter_wrapper_pybind11.cc` includes `tensorflow/python/lib/core/pybind11_lib.h`, which LiteRT v2.5.0's CMake no longer fetches. v2.5.0 replaced its TensorFlow download with single hashed headers in `Findtensorflow_headers.cmake` and left this one out; the Bazel shim still fetches it. `patches/litert/002-tensorflow-headers-pybind11-lib.patch` adds it at the shim's TensorFlow v2.21.0 hash ([patch 126](docs/upstream-patches-ml.md#126-litert-the-cmake-header-list-lacks-pybind11_libh), [failure](docs/linux-cross-failures.md#litert-wheel-tensorflowpythonlibcorepybind11_libh-file-not-found)).
- The same wheel compiled through the image's real `/usr/bin/ccache` 4.12.3: its configure got no `CCACHE_BINARY` pin, so pthreadpool and XNNPACK forced the distro ccache. `litert-wheel.sh` now passes the pin and gates the wheel's `CMakeCache.txt` with `cmake_assert_compiler_cache_pin` ([the trap](docs/build-cache-tiers.md#a-subproject-that-forces-its-own-launcher)).
- `test-litert-wheel-build.sh` covers the pin, the gate, the patch's apply site and its entry; mutants `lib.litert-wheel-cache-pin-dropped`, `lib.litert-wheel-cache-pin-unchecked`, `lib.litert-wheel-pybind11-patch-unapplied` and `lib.litert-patch-002-entry-dropped` prove it.

## 2026-12-18 — The test-impact summary names the tier that runs

- `run-tests.sh` passes `RUN_TESTS_TIER` to `test_impact.py select`. A unit-only pre-push run used to print `tier all`; it now prints `tier unit` and names the suites it leaves to the nightly integration job ([selector](docs/test-tiers.md#how-the-selector-picks)).
- `test-test-impact.sh` checks the summary's tier with and without `RUN_TESTS_TIER`, and that a unit run through `run-tests.sh` names the integration suite it leaves out; mutation `script-tests.selector-tier` proves it.

## 2026-12-18 — A Ctrl-C under load no longer loses an ordered job's report or its caller's trap

- `test-ordered-jobs-lifecycle.sh` failed 3 of 288 runs side by side at load 60 to 126, and 0 of 384 after the fix at load 100 to 130. Three races in `lib-ordered-jobs.sh`, all a SIGINT arriving at the wrong moment:
  - the wait loop's `sleep` and `$(_oj_ended)` children: Bash drops a caller's SIGINT trap that lands as a foreground child exits, and a SIGINT that killed the substitution emptied the count, ended the loop and dropped the job's report;
  - the supervisor's trapped INT and QUIT: one that interrupted its `wait` as the command exited made Bash lose the status, so a passing command reported 127.
- The wait loops now count rc files in the shell and pause with `read -t` on a FIFO, forking nothing. The supervisor ignores INT and QUIT around its `wait` and releases its command only then; it still spawns its children under a handler, so they restore INT.
- Regression cases: the supervisor's ignored-signal mask, and no child exit in the caller during the wait loop. Mutants `ordered-jobs.wait-ignores-interrupts` and `ordered-jobs.poll-forks-nothing`; `ordered-jobs.interrupted-wait-retries` is gone with the retry loop.

## 2026-12-17 — Four workarounds whose upstream fix is in our pins are removed; the sccache stall watchdog stays

- **sccache nvcc opt-in (W-SCC-02).** `Get-SourceCmakeLauncherArgs` passes the CUDA launcher with C and C++ to every configure; `SCCACHE_CUDA_LAUNCHER`, `OPENCV_CUDA_LAUNCHER` and `GENAI_CUDA_LAUNCHER` are gone from `Dockerfile.media-builder`, with their mappings and the deadlock probe's build arg. mozilla/sccache#2811 ships in 0.18.0; the pin is 0.21.0.
- **sccache C++20 module gate (W-SCC-03).** `Test-SccacheModuleSafe` and the cache refusal in `Restore-CiCompilerCache` are gone. mozilla/sccache#2876 (merge `1bd7432`) is an ancestor of `v0.19.0` and `v0.21.0`, checked with `gh api .../compare`. `-RequireModuleSafeSccache` stays as an obsolete switch that warns, because OmniAccelerANT's `Build-Windows.ps1` passes it.
- **OpenCV `complex.h` shim (L20).** At the 5.1.0 tag, no file under `modules/` in opencv or opencv_contrib includes `<complex.h>`; 5.0.0's `hal_internal.cpp` did at line 50. `build-opencv.sh` now scans both module trees before a cross configure and dies on such an include.
- **CPython `get_platform()` patch (W-PY-02).** At v3.15.2, `PC/pyconfig.h` gives clang the `64 bit (AMD64)` and `64 bit (ARM64)` markers, and `sysconfig.get_platform()` returns `_sysconfig.get_platform()`, compiled from `_M_X64` or `_M_ARM64`. The shim keeps its DLL directories and the cross `EXT_SUFFIX` pin; `Test-Container.ps1`'s platform assertion now checks the native name.
- **Kept: the stall watchdog (W-SCC-04).** #2808 was closed as a broken BuildKit cache mount, not fixed in sccache, and 0.21.0's stall fix (#3047) is rustc's jobserver tokens. Nothing upstream shows the cause gone.
- Guards: `Build.CiCompilerCache.Tests.ps1` fails below sccache 0.19.0; `SourceBuild.CompileCacheRouting.Tests.ps1` refuses a CUDA launcher switch; the new `SourceBuild.PythonPlatformShim.Tests.ps1` refuses a `get_platform()` patch; `test-opencv-riscv64-seams.sh` covers the `<complex.h>` scan. Six new mutation recipes; the Dockerfile recipes lose the removed lines. Not covered: a consumer runner with its own older sccache, and an include of `<complex.h>` reached through a system header.

## 2026-12-17 — Windows builds keep the RDNA4 GPU enabled; the log clip never deadlocked

- AMD driver 26.11.2 fixed docker/for-win#14977, and the issue is closed. On a Windows 11 build 26300 host with Adrenalin 26.20.29.02 (driver package 32.0.32029.2010) and an enabled RX 9070 XT, `docker run --rm --isolation process` on the `:winamd64` image passed 3 of 3, and a BuildKit RUN step through `buildctl` passed 3 of 3, with no `ActivateLayer 0x20`.
- `Assert-NoActiveRdna4Gpu` is replaced by `Assert-Rdna4DriverFloor` (W-HOST-07): an enabled RDNA4 GPU now fails the preflight only when Adrenalin's release, read from `CNVersion` under `HKLM:\SOFTWARE\AMD\CN`, is older than 26.11.2, missing, or a 32.0.x driver package version in its place. `-SkipRdna4Gate` keeps its name and meaning. `Set-Rdna4Gpu.ps1`, `Test-Rdna4LayerLock.ps1`, `Set-Rdna4DeviceState` and their tests and mutation recipes are deleted; no family repository names them. hcsshim#2553 (W-HOST-06) is closed by the same driver.
- New suite `BuildDriver.Rdna4DriverFloor.Tests.ps1`, 12 tests; four new mutation recipes (the comparison, the floor value, the package-scheme guard and the `CNVersion` read) and the reworked in-suite case are all caught.
- W-BK-01: `windows-failures.md`, `windows-host-setup.md`, `windows-diagnostic-probes.md` and `windows-build-lanes.md` no longer say the 2 MiB step-log clip deadlocks a step. BuildKit's `util/progress/logs/logs.go` drops the bytes past the clip, and a RUN that printed 200,000 lines (about 10 MiB) through `buildctl` on the Windows host finished in 178 s. `BUILDKIT_STEP_LOG_MAX_SIZE=-1` and `Assert-BuildkitdStepLogEnv` stay, so a heavy step's verdicts and stats still reach the log.

## 2026-12-17 — Workarounds whose fix is already in our pins are gone

- Each removal was re-read at our pinned tag first. Windows: OpenCV builds `dnn_superres` again (opencv_contrib 5.1.0 has #4166); x265 configures without `CMAKE_POLICY_VERSION_MINIMUM` (4.2 declares `2.8.8...3.10`), and `Assert-X265CmakeCompatible` stops a pin that falls below CMake 4's 3.5 floor; the dormant LiteRT-LM CMake lane drops the tokenizers-cpp library rename and sentencepiece's `-fPIC` strip and `error.cc` edit (v0.20.1 fetches tokenizers-cpp c586c52 and sentencepiece v0.2.2). Stevedore's Fix 2 is retired: 3.3.1 ships the right default runtime.
- Linux: the riscv64 torch cross wheel no longer gets an injected `torch/_C`; PyTorch 2.15.0 tags it, and `_torch_require_c_extension` fails a wheel without `_C.cpython-<abi>-*.so`. The host protoc moved from the toolchain file to `CMAKE_ARGS`. The GIL pass now fails on `BUILD_PYTHON:BOOL=OFF`, as the twin did.
- Kept: FFmpeg's replacement `makedef`, because n9.1's own runs MSVC's `lib.exe` and `dumpbin.exe` on win32 and writes an empty export list unchecked. IREE's local ROCm bitcode path, because IREE's fetch is ROCm 10.1's bitcode against our 10.2, hashed outside `versions.env`. The toolchain file's target Python, which IREE's FindPython reads too. Stevedore's Fix 1, a Docker Desktop leftover.
- Guards: pin floors in `SourceBuild.UpstreamFixPins.Tests.ps1`, `SourceBuild.FfmpegCodecs.Tests.ps1` and `test-torch-wheelhouse.sh`, each with a mutation recipe. Not covered: no Windows chain or riscv64 torch build ran, so the removals are proved against upstream source and unit fixtures only.

## 2026-12-18 — A `--no-push` chain's runtime lane reads only this run's android

- The amd64 chain at 0bdd398 shipped stale `onnxruntime_dnnl` wheels and IREE 3.13.0 while
  3.14.0 was pinned: the run threaded no android pin, so the torch RUN mounted `/opt/wheels` from
  the published `cross-android-amd64` while the package copied this run's layout, and both images
  recorded the published digest as their parent. Owner decision: use this run's android.
- `cross_no_push_android_pins` exports each arch's `RUNTIME_ANDROID_PIN_<arch>` from the android
  layout this run exported. Under `ARTIFACT_CONTEXT_ROOT`, `runtime_android_pin` never falls back
  to the registry and refuses a pin the layout does not hold; the wheel extraction starts from a
  local image holding that digest. A pushing chain is unchanged.
- New suite `test-no-push-android-pin.sh` replays the 0bdd398 case; `test-runtime-wheels-source.sh`
  and `test-runtime-wheels-context.sh` run the real pin function. Eight new mutation recipes;
  `wheels-source.nopush-published-ref` now guards the pinned export ref.

## 2026-12-18 — The ORT core leaves the media build with its final run path (CON307)

- The amd64 chain on 0bdd398 went red in the runtime smoke. The packaging pass dropped the trailing empty entry
  of the core's `$ORIGIN:<build dir>/dnnl/install/lib:` run path, one byte, after the WebGPU receipt and the
  genai, openvino-ep, opencv, gstreamer and ffmpeg `ort-provenance` stamps had hashed it.
- Root cause: the 2026-12-16 oneDNN `$ORIGIN` rewrite split readelf's row with `read`, but the ORT build's
  `lib/common.sh` sets `IFS` to newline and tab. The value came out empty, the rewrite skipped every library
  without a word, and its fixture test sourced the helper alone under the default `IFS`.
- By owner decision ("fix at build time"), `finalize_onnx_native_output` now sets every run path in the output's
  `lib/` before strip, proof and stamps: oneDNN's build dir becomes `$ORIGIN`, and empty and repeated entries go.
  The repacked DNNL wheel's `capi/` gets the same step. `assert_onnx_final_run_paths` fails the build on an empty
  entry or a build-tree path that is left.
- `normalize-ort-run-paths.sh` stays as the safety net for the plugins and refuses a dirty library beside a chain
  core instead of rewriting it. `test-onnx-dnnl-runtime.sh` reproduces the miss on the `build_native_cpu` layout
  under the build's `IFS`; the new and retargeted mutation recipes bite. The rules: `docs/ort-run-paths.md`.

## 2026-12-18 — The runtime smoke expects the Vulkan SDK revision, and the add-ons own their stacks' checks

Four expectations of the amd64 chain at 0bdd398 failed on a correct image. The owner approved
each change for this round.

- Vulkan: SDK 1.4.363.1 reads 1.4.363 from the loader. The advertised-version row compares
  major.minor.patch against a three-part reading, and a new `VULKAN_SDK_DIR` verdict requires
  exactly `/opt/vulkan/<VULKAN_VERSION>`.
- ARCH-PARITY: `android` and `android-sdk` left `:latest`'s table. `smoke-android-image.sh`
  asserts both prefixes in `:latest-android`.
- Consumer contract: the `esp32` row skips an image without `/opt/esp32`, as the Android rows
  do, and fails one that still sets `ESP32_ENV`. `smoke-esp-image.sh` judges the row in
  `:latest-esp` with the checkout's pins.
- ORT census: Playwright's Firefox ORT and `libxul.so` are a registered browser-private ORT.
  `install-playwright-browsers.sh` hashes them from the verified zip, and the census holds
  them to those hashes and the header to the Firefox pins. An importer that resolves to the
  copy is `LINKED`.
- `_rt_env_pin`, `_rt_versions_env_pin` and `_consumer_contract_fact` moved to
  `runtime-consumer-contract.sh`, which the ESP add-on's smoke sources.
- Regression tests cover each 0bdd398 shape, and new mutation recipes prove the remaining
  assertions.

## 2026-12-18 — Flutter extracts its artifacts without restoring owners in the package stage

- The amd64 chain went red in the package stage: Flutter, running as root, failed to extract
  the Gradle wrapper because tar could not restore an owner id that rootless BuildKit does not
  map. `fc_flutter` now runs Flutter with `TAR_OPTIONS=--no-same-owner`.
- `test-flet-client.sh` checks that every Flutter call carries it; a new mutation recipe
  proves the check.

## 2026-12-17 — The package build selects riscv64's engine store through a stage

- The amd64 chain went red in the runtime lane: the Dockerfile frontend refused
  `COPY --from=${FLUTTER_ENGINE_FROM}` ("variable expansion is not supported for --from"),
  because the ARG was stage-scoped. `FLUTTER_ENGINE_FROM` is now a global ARG, and
  `FROM ${FLUTTER_ENGINE_FROM} AS flutter-engine-src` names the selected store for the COPY.
- `test-flet-client.sh` fails if the ARG leaves the global scope or any Linux Dockerfile
  expands a variable in `--from`; two new mutation recipes prove it.

## 2026-12-17 — uv.lock is the only copy of its pins: the committed uv exports are gone

- `linux/scripts/cmake-format.requirements.txt` and `linux/scripts/lib/dartdoc-guides.requirements.txt` are deleted. The hosted Renovate App bumps a `uv.lock` but cannot regenerate an export, so every lock bump turned `verify-uv-exports.sh` red. A reader now makes the hashed file where it reads it with `linux/scripts/01-core/uv-lock-export.sh <project> <output>` (`uv export --frozen`, overrides cleared, every pin hashed).
- Readers moved: `Dockerfile.torch` copies `quality/dartdoc/` and the helper, and `setup-torch-venv.sh` installs a temporary export with `--require-hashes`. `dartdoc-build.sh` and the runtime smoke read the parser pin from such an export. The four `linux-x64.yml` installs export into `RUNNER_TEMP`, and setup-uv installs the `versions.env` uv. `uv_pip_install_locked_project` exports through the same helper (`--locked --python <venv>`), so one function runs `uv export`, and an export's own exit code reaches the caller. cmake-format already installed from `quality/cmake-format` on both platforms; no consumer read either file by path.
- Retired with the exports: `.github/renovate-uv-exports.json`, `renovate-uv-exports.sh`, `renovate_uv_exports.py`, the planner's `uv-exports` mode, the `--apply` regeneration step and its suite, and the `pip_requirements` exclusion in `.github/renovate.json`.
- `verify-uv-exports.sh` keeps its gate name. It now runs `uv_lock_single_source.py check`, which fails on a committed export of any tracked lock, a live file that names a retired export, or a reader of a path that is gone. Then it exports each lock a reader names with `--locked`. `tests/test-uv-lock-single-source.sh` covers the helper and the guard. The torch image takes effect at its next rebuild.

## 2026-12-17 — The upstream inventories carry the verification pass's verdicts

- Today's verification pass re-checked 175 rows of the Linux, Windows and consumer upstream inventories against upstream's current code: 80 send, 13 filed, 29 unclear, 20 fixed, 33 skip. Each owning page now ends with a Verification table (verdict, a one-line reason, the evidence link), and `docs/upstreamable-patches.md` defines the five verdicts once.
- Facts the pass proved wrong are corrected: BuildKit's 2 MiB log clip drops bytes and never blocks (W-BK-01); cargokit's `build_pod.sh` was a lint finding, not a build break (4d); the arm64 `vcruntime140_1.dll` is ARM64EC by Microsoft's intent, and CPython closed #109669 as not planned; the LSM boot hang is already filed as Windows-Containers#647; the libstdc++ `-nostdinc++` patch is already on `gcc-patches@`, so the step is a reply; TVM's FindLLVM moved to apache/tvm-tirx with the defect intact; entries 90 to 94 belong to NVIDIA/DeepStream; ORT's empty `RUNPATH` (99) and missing CMake package (103) are ours; entry 26 belongs in sccache's nvcc argument table; cerbero's pkg-config fallback works, so that report is withdrawn (19).
- The pages now say how each upstream takes contributions where it matters: Hailo only on its forum, onnxruntime-ep-amdgpu as issues with the patch (pull requests are for collaborators), IREE with a DCO sign-off, and LiteRT's maintainers do not support CMake pip builds.
- Not changed: no build script or patch; nothing was filed upstream. `windows-failures.md`, `windows-host-setup.md` and `windows-diagnostic-probes.md` still describe an observed log-clip deadlock, which the pass's code reading contradicts; that needs a re-test, not an edit.

## 2026-12-17 — LiteRT v2.5.0 on both lanes, with its vendor switches in place of our patches

- `LITERT_VERSION` moves from v2.3.0 to v2.5.0, with the Windows source commit, the cp314 wheel URL and its two sha256 pins. Every vendor edit was re-derived against the v2.5.0 tree.
- The vendor SDK downloads (QAIRT, NeuroPilot, LiteCore) now sit behind upstream's `LITERT_ENABLE_<VENDOR>` switches. Both lanes pass them off instead of rewriting `if()` lines or staging stub header dirs, and `litert_vendor_off` fails the stage when a switch no longer gates its download. Android now also keeps NeuroPilot's unhashed S3 fetch off.
- `LITERT_SAMSUNG_DISPATCH=0` passes `LITERT_ENABLE_SAMSUNG=OFF` and patches nothing; the cross lane passes the same switch in place of the stubbed Samsung directory.
- The Linux lane builds `vendors/` only with a staged QAIRT, so amd64 and riscv64 no longer build the Google Tensor and Arm dispatch libraries; nothing shipped or gated them.
- The Eigen mirror regex takes v2.5.0's hashed TensorFlow-mirror URL as well as GitLab's.
- Windows: patch `004` declares the `x64_windows-clang-cl` platform, since `@org_tensorflow` is now a shim. Patch `001` (OpenVINO) and the absl, highwayhash and snappy rewrites are dropped as fixed upstream or no longer fetched. The injected `tensorflowlite_c` adds `c_api_create.cc`, and `Assert-LitertCapiSourceParity` fails on a C API source upstream adds later.
- LiteRT-LM stays at 0.20.1: its Bazel lane pins its own LiteRT commit and never reads `LITERT_VERSION`.

## 2026-12-17 — The consumer upstream inventory is tracked, and MIGraphX's zero-pad fix is merged

- `docs/upstream-consumer-patches.md` takes the consumer audit out of the ignored `logs/`: one table of the 21 local changes the consumer repositories make to non-family upstream code (tract, burn, llguidance, cargokit, ONNX Runtime, opencv-python, mlflow, corrosion, nlohmann/json, Abseil, fmt, esp-who, GenieX), graded like the Linux page, with the send-first order and one detail section each. `docs/INDEX.md` lists it beside the chain registers.
- The Windows register said no MIGraphX pull request existed for the zero-pad max-pooling patch. Upstream merged it as ROCm/AMDMIGraphX#5537, 46 commits after the `rocm-10.2` tag, so the row and the send-first list now say drop at the ROCm bump. The Linux copy matches #5537; the shared copy the Windows lane applies has the same source change and older test hunks.
- Not changed: no build script, patch or upstream tracker; nothing was filed.

## 2026-12-17 — The rm deny rules name exact targets

- `.claude/settings.json` no longer denies every `rm -rf` under `/` or home: it denies the roots,
  home itself and the critical trees under it (`GitHub`, `.ssh`, `.config`, `.claude`, the
  BuildKit and containerd stores, `/etc`, `/usr`, `/var`, `/boot`, `/opt`). The owner's allow
  rules for build artifacts in `settings.local.json` now take effect; the guard hook still
  denies the bare-glob forms. `test-claude-deny-rules.sh` checks both sides.

## 2026-12-17 — Windows rustup-init.exe is pinned by version and SHA256

- `Install-RustToolchain.ps1` downloaded the unversioned `https://win.rustup.rs/x86_64` with only an `MZ` check. It now fetches `static.rust-lang.org/rustup/archive/<RUSTUP_VERSION>/x86_64-pc-windows-msvc/rustup-init.exe` and refuses it unless it matches the new `RUSTUP_INIT_WIN_X64_SHA256`, which equals the archive's published `.sha256`. `Dockerfile.base` and the base stage pass both pins. `spec_rustup` moves the hash with the version, checked against that `.sha256`. No Windows path fetches an arm64 rustup-init, so there is no arm64 pin. Suites `Host.RustupInitPin.Tests.ps1` and `test-bump-rustup.sh`, which also takes over `test-bump-versions.sh`'s `spec_rustup` case and its recipe; eight new recipes ([Rust toolchain](docs/windows-build-matrix.md#rust-toolchain-rustup-with-a-default-toolchain--never-toolchain-less-rustup)).

## 2026-12-17 — The Linux upstream inventory covers the whole chain

- `docs/upstreamable-patches.md` is now one inventory table of every Linux change to upstream code, each row with its upstream status checked read-only that day, a grade and the next step. The sweep covered the patch files, `sed` and Python rewrites of fetched sources, workaround flags and waivers, shims and pinned forks across `01-core` to `06-packaging`, `lib/`, the Dockerfiles and `shared/upstream/`. Entries 28 to 113 are new. The per-entry detail moved to four pages, `upstream-patches-toolchain.md`, `-gstreamer.md`, `-media.md` and `-onnxruntime.md`, and the old page shrank from 5953 to under 3000 words.
- Status changes: GStreamer's OpenCV 5 port (!12338) keeps the cascade elements, so `005c` joins `005a`, `005b` and `006` as drop-after-the-bump; cerbero fixed the soundtouch source (#587); MIGraphX merged the zero-pad fix (#5537) after `rocm-10.2`; OpenCV fixed the ORT download condition (#31339) after 5.1.0; slang's `[vk::invariant]` (#15222) is on master. `linux/upstream/README.md` records the Flutter cherry-pick request as posted.
- Not changed: no build script, patch or upstream tracker. Code comments that cite entries 4, 13, 17 and 22 keep resolving through short sections on the inventory page; the Windows register is untouched.

## 2026-12-17 — The Windows upstream register lists every local change, by upstream

- `docs/upstream-windows-patches.md` is now the index of a complete Windows inventory: five pages by upstream group (`upstream-windows-onnxruntime.md`, `-media.md`, `-litert.md`, `-native.md`, `-host.md`) list each patch, inline edit, shim, option workaround and pinned fork with its file, status (filed, draft ready, not filed, superseded, fixed upstream, local) and next step. The sweep covered `windows/**` and the shared patches the Windows lane applies; upstream state was checked read-only with `gh` and the GitLab API.
- Found fixed upstream, to drop on the next bump: GStreamer's onnxinference wide path, DTLS retry and Vulkan library dir (the prepared Vulkan draft moves to superseded in `windows/upstream/README.md`); both meson interpreter rewrites (meson 1.13.0rc3); onnx's `ScopedHandle` (onnx 1.23); Slang's `Invariant` decoration (slang#15222); CPython's `get_platform()` marker; three sccache workarounds; the former `Assert-NoActiveRdna4Gpu` gate (AMD driver 26.11.2; `Assert-Rdna4DriverFloor` stays local). LLVM #219275 is merged but not on `release/23.x`, so `llvm/001` stays.
- Newly listed upstream candidates include the AMDGPU EP lifetime patches, CUTLASS's `_udiv128` guard, the DML redist casing, HailoRT's four patches, IREE's genrule, egg-info and abi3 fixes, graphene, x265, libvpl and FFmpeg's clang-cl gaps. Nothing was filed.

## 2026-12-17 — The chain autopilot waits only for a real chain, and a red pair can be retried

- `chain-autopilot.sh` held at "a chain is running" with no chain running: `pgrep -f` matched a `shellcheck` process whose file arguments listed `build-cross-chain.sh`. `ap_argv_is_chain` now reads each candidate's argv and counts only a `bash` or `sh` whose script argument is `build-cross-chain.sh`; a tool that names the file and a `bash -c` string do not count. The new `retry --sha --arch` command clears one red attempt so a human-approved rebuild needs no hand edit of the state directory. Cases in `test-chain-autopilot.sh`, four recipes ([autopilot](docs/linux-cross-builds.md#the-chain-autopilot)).

## 2026-12-17 — rustup-init comes from the pinned rustup tag, not sh.rustup.rs

- The amd64 chain failed in the compiler stage: sh.rustup.rs started serving rustup-init 1.29.4, whose script no longer matched `RUSTUP_INIT_SHA256`, the second such rotation. The new `RUSTUP_VERSION=1.29.3` pin names rust-lang/rustup's immutable tag: `install-rust.sh` fetches `rustup-init.sh` from it, still checked by `RUSTUP_INIT_SHA256` (unchanged), and runs it with `RUSTUP_VERSION` exported so it installs that rustup binary. The runtime preflight hashes the same URL. `bump_versions.py`'s `spec_rustup` moves the pair, and `RUSTUP_INIT_SHA256` leaves the sha-pair exemptions. Cases in `test-verified-installers.sh`, `test-runtime-input-preflight.sh` and `test-bump-versions.sh`, five recipes ([failure](docs/linux-cross-failures.md#rustup-init-script-does-not-match-pinned-rustup_init_sha256)).
- Not changed here: the Windows `Install-RustToolchain.ps1` still downloaded the unversioned `https://win.rustup.rs/x86_64`; the entry above pins it.

## 2026-12-17 — A --no-push chain frees each handoff layout once its readers are built

- The amd64 autopilot run died with ENOSPC while exporting android's handoff layout: every earlier stage's layout (base, compiler, sdk, media, about 31 GiB of blobs) was still on disk, and android was written twice, once for its children and once as the runtime lane's artifact. `01-core/cross-handoff-lifetime.sh` derives each layout's readers from the stage graph, removes a layout when its last reader is built, writes no layout that no stage of the run reads, and has the runtime lane read android's one layout. Before a no-push build and before each export, a check sized from the image's blobs refuses cleanly. Suite `test-cross-handoff-lifetime.sh`, ten recipes there and one in `test-cross-oci-handoff.sh` ([lifetime](docs/linux-cross-builds.md#the-handoff-layouts-lifetime)).

## 2026-12-17 — The sccache installer probe's leftover fix has a regression case

- `test-sccache-pinned-install.sh` gains a case whose stubbed installer writes 200 kB after the first line, more than a pipe buffer holds, so a probe that closes its pipe early always kills the installer before it removes its work directory. Recipe `sccache.probe-reads-whole-output` restores `head -n 1`, and the case goes red on every run.

## 2026-12-17 — The changelog archiver cuts interleaved dates

- `archive-changelog-date.py` no longer needs contiguous date sections. It takes every `## YYYY-MM-DD` section on or before `--through`, wherever parallel merges put it, and writes the archive newest date first, in file order within a date. `## [x.y.z]` release sections stay in the root for `publish-github-release.sh`. Relative links are rebased as before ([local proof](docs/local-proof-workflows.md)).
- Before and after writing, it checks that every section is in the root or the archive with only link targets changed, that the root keeps no archived date, and that the archive is ordered. Replayed on the pre-#896 `CHANGELOG.md`, it rebuilds #896's root byte for byte.
- `test-local-proof-tools.sh` gains an interleaved fixture, the refusals and the check's own failure cases.

## 2026-12-17 — The LLVM assembler probe fetches only pinned, verified sources

- `Test-LlvmAssemblers.ps1` no longer downloads ORT's and KleidiAI's tarballs unchecked. It clones ORT through `Invoke-OrtSourceClone` at `ONNXRUNTIME_WINDOWS_SOURCE_COMMIT`, and takes KleidiAI through the new `Save-OrtKleidiaiArchive`, which checks the SHA1 in that tree's `cmake/deps.txt`. `Dockerfile.probe` mounts `tool-pins.env` for the mirror fallback ([probe](docs/windows-diagnostic-probes.md#test-llvmassemblersps1)).
- `Get-OrtDepsRow`, `Get-OrtKleidiaiDepsEntry` and `Assert-OrtDependencyArchiveSha1` move from `Build-OnnxFromSource.ps1` into `WindowsSourceBuild.Common.psm1`, so the build and the probe share one checked fetch.
- `SourceBuild.OrtKleidiai.Tests.ps1` fails when the probe calls a raw downloader, skips either pinned helper, or keeps a mismatched archive.

## 2026-12-17 — A test fixture can no longer run git in the real checkout

- When `CB="$(_fam_repo ...)"` came back empty under load, `test-renovate-fleet.sh` ran `git -C ""` in the cwd, which is the real hub checkout under `run-tests.sh`. It made a local `main`, committed the deletion of every file, switched `HEAD`, and set `core.bare = true` in the config every worktree shares ([failure](docs/linux-cross-failures.md#a-push-leaves-the-repo-bare-corebare-and-coreworktree-do-not-make-sense)).
- `test-harness.sh` puts a `git` shim first on `PATH`. The shim refuses an empty `-C` path, for the suite and its children alike, and `t_summary` fails the suite. A shim, not a function, because suites resolve git with `command -v`.
- `run-tests.sh` records the starting checkout's `core.bare`, `HEAD` ref and `HEAD` commit, and fails the suite whose report finds them changed.
- The renovate fixtures (`_init_repo`, `_repo`, `_fam_repo`) fail instead of printing an empty path, `t_git_commit` refuses an empty path, and every single-line fixture-repo assignment in the renovate suites is followed by a `:?` check.
- `test-harness-guards.sh` runs `git -C ""` and the fleet's `_add_sub` with an empty `CB` inside a stand-in checkout and proves it untouched. `test-run-tests.sh` proves the state check. Recipes `gate-fixture.git-empty-path-refused` and `script-tests.repo-state-checked` drop each guard, and both cases go red.

## 2026-12-17 — A pr-mutations receipt proves only the pull request's own scope

- Since #868 a `pr-mutations` receipt recorded by hand could skip the mutation shards of a pull request whose scope is `full`: CI matched only the receipt's base tree. `--print-scope` now prints `selection_sha256`, the digest of the ids a `--push-range` run proves; `prove-locally.sh` records it with the scope, and `proof_receipt.py record` refuses a `pr-mutations` receipt without both or with a full scope.
- `ci-proof-receipt.sh` computes the pull request's scope with the base branch's selector over `HEAD^1...HEAD`. On a `full` scope only a full mutation run counts, so the shards run; on `selected` the receipt's digest must match. [`proof-receipts.md` § What CI accepts](docs/proof-receipts.md#what-ci-accepts).
- Proved with the suite's fixture keys: a matching receipt skips, a narrower receipt on a full-scope pull request and a loosened selector do not. Eight new mutants bite, and all 38 mutants of the four files were proved.

## 2026-12-17 — The sudo-policy suite runs in seconds

- `test-sudo-policy.sh` took 35 s alone (28 s user CPU) on the build host, so its 24 mutation baselines hit the 300 s entry timeout under the pre-push hook's parallel jobs. Each of its 928 receipt cases loaded the whole `versions.env`; the fixture now copies only the pins its sourced scripts name, and the receipts and cold cases run on shared fixture trees in parallel. Alone it now takes about 2.4 s wall. Every assertion and receipt is kept; no timeout changed.
- Two new mutants, `lib.sudo-policy-pin-subset-kept` and `lib.sudo-policy-receipt-tree-carries-policy`, bite. All 41 `lib.sudo-policy-*` mutants were proved with `--jobs 4` in 77 s under a load average of about 100. A slow suite is fixed at its source: [`mutation-gate.md` § The mutation gate in CI, sharded](docs/mutation-gate.md#the-mutation-gate-in-ci-sharded).

## 2026-12-17 — A CI lane asks for an add-on image with `addon:`

- `prepare-linux-ci-host` and `run-in-linux-container` take `addon: <name>` and run `:latest-<name>`. A lane that needs the ESP toolchain no longer runs `:latest`, which has none, and needs no EXCUSED row ([add-on images](.github/actions/README.md#add-on-images)).
- `linux/scripts/01-core/addon-images.txt` is the one list of add-ons: `build-addon-image.sh`, `ci-image-ref.sh --addon` and `verify_ci_image_refs.py` read it.
- The `workflow-lint` gate accepts `:latest-<name>` for each listed add-on. It refuses a typo, an arch-suffixed add-on and any other tag, grades a literal `addon:` against the list, and reports a spelled-out add-on ref as a copy.
- `test-resolve-ci-image.sh` is new, `test-ci-image-ref.sh` has the gate's add-on cases, and a mutant of each new rule bites.

## 2026-12-17 — run-in-ci-image.sh hands a cache volume's whole tree to the run's user

- `hand_volumes_to()` chowned only a named volume's mount root, so entries an earlier root run wrote stayed root-owned; a consumer's uv cache volume then failed with `failed to open file /uv-cache/sdists-v10/.git: Permission denied`. The root container now walks the tree with `find` and changes only what the run's user and group do not own yet, as `uid:gid` ([run-in-ci-image.sh](docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image)).
- `test-proof-workflows.sh` runs the recorded hand-over against a nested tree and a symlink; two mutation recipes restore the root-only chown and drop the owner filter, and both are caught.
- `test-sccache-pinned-install.sh` took its probes' first line with `head -n 1`; under load the probe's second write met the closed pipe and died before removing its work directory, so the runner failed the suite for a TMPDIR leftover. `sed -n 1p` reads every line.

## 2026-12-17 — The fleet's per-repo budget case no longer races the host

- `test-renovate-fleet.sh` case F16 ran the real `renovate-local.sh` for its two fast repos under a 5 s budget, and under host load a fast repo could outrun it (rc 124). It now runs the fleet beside a stub `renovate-local.sh`: the `slow` repo sleeps six times past the budget and only the budget ends it, while the others exit at once and record that they ran. The budget stays 5 s. The suite drops from about 67 s to 24 s, because an orphaned `sleep 20` no longer holds the captured output.
- Five runs beside 64 `yes` CPU burners on 32 cores passed. A new recipe, `lib.fleet-per-repo-budget`, drops the `timeout` runner and the case goes red.

## 2026-12-17 — AccelerANTgine and BeschleunigerBallett build FuzzTest from the hub's module (CON343)

- AccelerANTgine #56 and BeschleunigerBallett #105 adopt `cmake/KataglyphisFuzzTest.cmake`: one ctest-registered `fuzzTestSuite` each, the consumers' own FuzzTest blocks, header overlays and force-includes gone, and `fuzz.yml` one `uses:` of the hub's reusable lane. Both pin a hub `develop` commit with the Abseil floor and FuzzTest `main` `9a8a0332`, with `branch = main` in `.gitmodules`.
- BeschleunigerBallett's `release.yml` waits for its `fuzz.yml`, as AccelerANTgine's does, so a fuzz finding stops a release.
- BeschleunigerBallett's riscv64 Debug tree has no sanitizer, so it now builds the fuzz suite and runs its seeds under QEMU in unit mode; its row in [`riscv64-cross-test-lanes.md`](docs/riscv64-cross-test-lanes.md#status) says so.

## 2026-12-16 — A safe pull request runs only the suites it can break; the browser suites run nightly

- `preflight-ci.sh` runs a pull request `pr_risk.py` calls safe with `RUN_TESTS_RANGE=origin/<base>...HEAD` and the unit tier (T1); a risky or unreadable one keeps every suite (decision D4 of the test-tiering plan).
- The new `integration` job of `linux-x64.yml` runs the real-Chrome and container-engine suites off a pull request, so nightly and by dispatch. Its red opens the `develop-red` issue like any nightly job.
- The pre-push hook runs the unit suites its ranges can break before the mutation gate.
- `test-preflight-ci.sh`, new cases in `test-prepush-hook.sh` and `test-hub-nightly.sh`, and seven `script-tests.ci-*` and `script-tests.push-*` mutants prove it.

## 2026-12-17 — The compiler-cache suite ignores the host's S3 key

- On a host with `~/.config/kataglyphis/sccache-s3.env`, `test-compiler-cache.sh` let its fake sccache 0.17 find that key, so the S3 level recorded `degraded` in `sccache-s3-<uid>.state` inside the suite's TMPDIR. `run-tests.sh` counts such a leftover as a failed suite, so every local preflight and every push that runs the unit suites went red there; CI has no key. The suite now points both S3 key paths into its own scratch directory.

## 2026-12-16 — One selector picks the script suites a change can break

- `linux/scripts/test_impact.py` (decision D2 of the test-tiering plan) maps changed paths to the suites that reach them, through names, `source` chains, imports and the new `# test-deps:` / `# test-scope:` declarations. It runs every suite for a core file, an unknown path, an empty diff or any error of its own.
- `run-tests.sh` takes `RUN_TESTS_RANGE` and `RUN_TESTS_TIER`; neither is set yet, so every lane still runs every suite. The pre-push hook and CI wiring follow in a second pull request.
- The declarations come from an `strace` of every suite; the new `test-deps` preflight slug refuses an undeclared tree walk, a stale glob or a browser suite outside `# test-tier: integration`.
- Against the red pull request runs the plan measured, it selects 15 of the 17 failing suites; both misses were not caused by their diff. Over the last 40 merged pull requests the median selection is 37% of the suite CPU.
- `test-test-impact.sh` and 16 `test-deps.*` and `script-tests.*` mutants prove it.

## 2026-12-16 — A pull request's mutation scope fails open to the twelve shards

- `docs/scripts/mutation_scope.py` is the one selection behind the pre-push hook and `pr-mutations`. An entry is in scope when the diff changes its target, a file its test command names, or its recipe. A Windows suite passed to `-Only` now counts as named, which the old substring match missed. Selection is deterministic from the diff, so CI still never samples ([the pull request check](docs/mutation-gate.md#the-pull-request-check)).
- `pr-mutations` prints its scope first (`verify_mutations.py --push-range … --print-scope`). A core file, an unknown path or a failed selection sets `scope=full`; the `mutations` shards then run on the pull request, and `PR verdict` needs them green. On a `selected` scope it needs them skipped. The hook prints why CI goes full and still proves only the selection.
- Unread workflows, test fixtures, Pester suites and compose files select nothing instead of failing open. Unread is proved per path on every run: no test command, nor a suite one names (`-Only` included), spells the file name. A member a recipe reads is an unknown path again. Over the plan's 40 merged pull requests, full runs fall from 24 to 21; the remaining unknown paths are Dockerfiles, `quality/` locks, `.allow` lists, `Makefile`, the docs submodule and code no recipe names.
- A [proof receipt](docs/proof-receipts.md) sets `scope=receipt`, and `PR verdict` accepts its skipped shards. `prove-locally.sh` reads `--print-scope` and runs the whole manifest unless the scope is `selected`, so a receipt never stands in for the shards a full scope owes (`test-prove-locally.sh`).
- A changed fragment under `docs/scripts/mutations.d/` selects only its changed recipes; it no longer reads as an unknown path that sends every recipe change to the shards (`test-mutation-manifest.sh`).
- `test-mutation-scope.sh` drives each class over real git ranges; `test-pr-verdict.sh` and `test-hub-nightly.sh` hold the verdict and the wiring.

## 2026-12-16 — `:latest-gates`, the T0 and T1 gate image

- New profile `:latest-gates` (decision D11 of the test-tiering plan): `:latest-slim` plus shellcheck, actionlint, hadolint, gitleaks, the locked `quality` venv (ruff, ty, pytest, PyYAML, markdown-it-py) and cmake-format, all at the hub's pins, and no pwsh. `linux/Dockerfile.gates` builds it from the published `:latest-slim` with `build-addon-image.sh --addon gates`, for amd64 and arm64; `CROSS_GATES_IMAGE=1` builds it in the chain after slim.
- `install-gates-tools.sh` fills it through the gates' own bootstraps. `smoke-gates-image.sh` checks every tool against its pin; `check-gates-image.sh` then runs every T1 preflight slug inside the image with no network, so a tool the image lacks turns the build red.
- The slim and gates smokes share their row helpers in the new `smoke-rows.sh`.
- Fix: `slim-closure.py` read dpkg-query's diversion lines for the usrmerge loader as package names, so the first slim build failed its apt install.
- `test-gates-image.sh`, a new `test-slim-image.sh` case, eleven `packaging.gates-*` mutants and `slim.closure-diversion` prove it; five slim and esp mutants follow the moved lines. Page: [`docs/gates-image.md`](docs/gates-image.md).

## 2026-12-17 — The consumer inventory knows the portfolio repository

- The weekly inventory failed: its reuse scan found the owned repository `portfolio` without a declared checkout. `.github/consumers.json` lists it now.

## 2026-12-17 — The esp add-on installs on the target arch

- The first `:latest-esp` build past the closure fix recorded no toolchain, and `esp-smoke` failed with `asserted nothing`: `:latest` ships `ENV BUILD_MODE=cross`, which `install-esp32-toolchain.sh` reads as a cross artifact build. The install RUN now sets `BUILD_MODE=native`, as it runs on the target arch; `test-addon-image.sh` and the `lib.addon-esp-native-build-mode` mutant keep it ([ESP add-on](docs/addon-images.md#the-esp-add-on-latest-esp)).

## 2026-12-17 — The crash dump test runs on the build host only

- `CrashDump.Native.Tests.ps1` builds its fixture in the local `bk-windows-toolchain` image, which a GitHub runner does not have, so the nightly Windows lane failed. On a runner it now prints why it is skipped; on any other Windows host a missing image still fails.

## 2026-12-16 — The consumer inventory uses GHCR_TOKEN

- Both jobs of the consumer-inventory workflow read the existing `GHCR_TOKEN` secret instead of a dedicated one that was never created (owner decision). The pull request job no longer has a fallback to the workflow token.
- A classic token without the `repo` scope (inventory) or `repo`/`public_repo` (pull request job) fails before any clone or push, naming `GHCR_TOKEN` and the scope. With a fine-grained token, a refused clone, push or pull request call names `GHCR_TOKEN` and the permission it needs ([permissions](docs/consumer-inventory.md#hub-pages-consumers-link)).
- A failed clone no longer prints the token spliced into its URL, which reached the integrity issue's body.
- `test-consumer-doc-links.sh` and `test-consumer-inventory.sh -k token` prove it, with eight new mutants.

## 2026-12-17 — `test-family-run.sh` orders its cases by events, not sleeps

- Under heavy host load the suite's sleep-window cases failed unmutated, so the pre-push gate reported every `test-family-run.sh` recipe as a vacuous bite. Its stub builds and pushes now wait on the event they must follow, each build probes that it holds the heavy lock, and a wait that stalls 30 s logs `AWAIT-TIMEOUT`, which every case asserts absent. Every recipe of the suite still bites, and the suite passes five runs in a row at load 205 to 218 on 32 cores.

## 2026-12-16 — An add-on runs this checkout's libraries, not `:latest`'s

- `build-addon-image.sh --addon esp` died with `installer_pin_defaults: command not found`: `Dockerfile.esp` mounted the installer alone, so it sourced the libraries and `tool-pins.env` baked into `:latest`, three weeks older. The esp RUN and both `Dockerfile.android-addon` installer RUNs now mount the `esp-addon` and `android-addon` script-closure plans, which `build-addon-image.sh` stages as `hub-scripts` in the checkout's layout, so each installer finds this checkout's `01-core` beside it; the android add-on no longer copies `versions.env` over `:latest`'s. The first build past that then stopped with `mkdir: Permission denied`: `:latest` ends as uid 1001, so the esp install now runs as root and the image ships the runtime user ([failure](docs/addon-images.md#installer_pin_defaults-command-not-found)).
- The new `addon-closure` gate (`verify_addon_script_closure.py`) fails an add-on RUN whose script reads a library or pin not mounted from the same checkout. `test-addon-script-closure.sh` and 15 `addon-closure.*` mutants prove it ([gate](docs/addon-images.md#the-addon-closure-gate)).

## 2026-12-16 — The pre-push hook refuses a push onto a red develop

- Batch 2 was pushed to develop while #797, #815 and #831 were open: the WSL shell had no `gh` to ask with, so the AGENTS.md rule was skipped, not checked.
- `develop_red_guard.py` asks the hub before any other pre-push check. A push to develop or main of a repository with an open develop-red issue is refused unless `KATAGLYPHIS_DEVELOP_RED_ACK` names every one; no answer from GitHub refuses too. Other branches are told and go on.
- `develop_red.py` reads an issue's mark through one `issue_mark()`, which the guard shares.
- Six mutants: the repository filter, the full acknowledgement, numbers-only acknowledgement, main guarded, unreadable refuses, and the hook honouring the refusal.

## 2026-12-16 — The sdist compiler check accepts empty lines

- `Assert-ClangClSdistBuild` refused uv's output once it held an empty line, so WebDavClient's Windows x64 lane failed after its packages were installed. The suite and the mutant `sdist-compiler.empty-line-refused` cover it.
- Two suites no longer warn in PSScriptAnalyzer, which fails the Windows lint: the `New-Item` stub says why it exists, and `Driver.FreshRun` sets the variables its functions read with `Set-Variable`.

## 2026-12-16 — A repository's submodule digests move in one daily pull request

- The shared preset groups every `third_party/*` submodule digest except the hub pin into one `submodule digests` pull request per repository, opened before 6 am ([dependency-updates.md](docs/dependency-updates.md#submodule-digests-move-in-one-daily-pull-request)). The hub pin keeps its own self-merging pull request, and every repository still clones its submodules.
- `test-renovate-submodule-group.sh` applies the preset's rules to sample digests; four `renovate.submodule-group-*` mutants prove it.

## 2026-12-16 — a hub pin waits only for tier 1

- Owner decision 2026-12-16: a consumer pins a hub commit once tier 1 is green on it, and Renovate automerges the pin daily. `AGENTS.md` § Version Bumping says so and links the long form in `ci-build-triggers.md` § The tiers. AGENTS.md keeps its word count.

## 2026-12-16 — CI in three tiers: pull request, nightly, release

- Owner decision 2026-12-16: about 180 queued runs waited on the account's concurrent-job cap, and gates that compute in under a minute waited 80 to 155 minutes for a runner. Tier 1 (a pull request, a push to `develop` or `main`) runs the cheap gates and one fast build; tier 2 (nightly, when `develop` moved) runs every heavy lane; tier 3 (a push to `main`) runs every lane and releases. This replaces the rule that tier 1 has no build ([the rule](docs/branch-and-release-strategy.md#the-rule)).
- `verify_workflow_conventions.py` gains, through the new `workflow_trigger_checks.py`, `push-scope` (an `on: push` without a branch or tag filter) and `concurrency` (a push or pull request workflow without a group); both armed in every repository, with no census row. `test-workflow-tier-triggers.sh` and seven `workflow-lint.*` mutants prove them.
- `verify_gate_registry.py` credits a shell gate with the modules its Python helper imports, so `workflow-lint` owns `workflow_trigger_checks.py` (`gate-registry.helper-imports-owned`).
- `renovate-entrypoint.yml`, `security-audit.yml` and `submodule-pins.yml` get a `hub-` prefixed group: a called workflow sees its caller's `github.workflow`, and every consumer's caller has the same file name.
- New reusable `codeql.yml` (`languages` and an optional `config-file` input, `build-mode: none`, `codeql-action` v4.39.7 by SHA). The hub runs it Sundays at 03:07 UTC and on a push to `main`; each consumer calls it on its own minute and replaces GitHub's default setup.
- `default.json`: the ANTfrastructure gitlink PRs come daily before 6am and merge themselves on a green tier 1.
- `verify_consumer_lanes.py` counts `mutation-gates` and `code-quality-report` as called when a scheduled `nightly.yml` reaches them; three `consumer-lanes.nightly-*` mutants.
- `mutation-gates.yml` names its upload `mutation-gates-<run id>-<manifest>[-<shard>]`, so a nightly run can call it once per manifest; `test-mutation-workflow.sh` proves two calls get two names.

## [1.0.0] - 2026-12-17

The first release of the hub itself. From here on a tag names a state of the hub that passed every gate; `develop` stays what the family's repositories pin.

- **CI images** for Linux (amd64, arm64, riscv64) and Windows, with the toolchains, SDKs and inference runtimes the family builds on.
- **Reusable workflows** for builds, tests, security audits, docs and releases ([how to adopt them](docs/adopting-in-a-new-project.md)).
- **Shared gates**: lint, types, licences, docs prose and a mutation gate that proves the tests can fail.
- **One docs structure and look** for every repository ([docs site structure](docs/docs-site-structure.md)).
- **One versioning rule** with a release badge in every README ([versioning](docs/versioning.md)).
- `release.yml` publishes this and every later version. The sections below are the changes by date.

## 2026-12-16 — A signed local proof receipt stands in for a pull request's preflight and pr-mutations jobs

- A passing `preflight.sh` run on a clean tree, and `prove-locally.sh`, sign a receipt for the exact git tree with the owner's SSH key and keep it at `refs/proofs/<tree>/<id>` ([proof-receipts.md](docs/proof-receipts.md)).
- `linux-x64.yml`'s `preflight` and `pr-mutations` run `ci-proof-receipt.sh` first, as the base commit has it. On the owner's own pull request into `develop`, with no `.github/` change, a receipt that verifies against the owner's GitHub signing keys, names the merge tree and covers the job's gates skips the remaining steps; the summary says "Proved locally by receipt". Everything else runs as before, and the nightly run and promotion to `main` never read a receipt.
- `preflight.sh --list-gates` prints the gate list before any host check. The pre-push hook skips `refs/proofs/*`.
- `test-proof-receipt.sh` proves each fallback red; 17 new mutants cover the checks, the workflow guard and the hook.

## 2026-12-16 — The reaping suite leaves no fixture runner behind

- 34 orphaned processes in 16 trees, up to 25 hours old, were `test-run-tests-reaping.sh`'s nested fixture. Its `setsid` runners sit outside every group a runner kills. A broken fixture runner (`ordered-jobs.reap-job-group`) or a failed `_require_*` check left them alive, and `t_summary` deleted the pid and group records before the EXIT trap read them ([failure](docs/linux-cross-failures.md#a-reaping-fixtures-runner-tree-lives-on-under-pid-1)).
- The suite now keeps each runner's session in memory and kills every group left in it through the new harness helper `t_kill_sessions`, which `test-ordered-jobs-lifecycle.sh` now shares. A new case breaks a fixture runner on purpose and asserts that its session is empty; `ordered-jobs.reaping-suite-kills-runner-sessions` and `lib.t-kill-sessions-kills` prove it.

## 2026-12-16 — `registry_pin_ref` pins an index, not its first child

- `registry-digest.py` took the first entry of `nerdctl manifest inspect --verbose`, which for an index is a child, so `build-addon-image.sh --addon esp --push` pinned `:latest`'s arm64 manifest and stopped with `has no linux/amd64 child`. An index's own digest now comes from the registry, checked against the bytes and the children nerdctl saw; a single manifest pins as before ([failure](docs/addon-images.md#has-no-linuxamd64-child)).
- The add-on dry run prints the pinned index and each arch's child. `test-registry-digest.sh` drives a loopback registry; six `lib.registry-*` mutants prove it.

## 2026-12-16 — A stale consumer doc-links list becomes a pull request

- The weekly consumer inventory no longer fails when a consumer links a hub page that `consumer-doc-links.txt` does not record. `verify_consumer_inventory.py --doc-links-refresh` writes the list regenerated from every clone, and `linux/scripts/consumer_doc_links_pr.py` opens or updates one pull request from `bot/consumer-doc-links`, or closes it once `develop` is current ([hub pages consumers link](docs/consumer-inventory.md#hub-pages-consumers-link)).
- A consumer link to a page or heading the hub does not have now fails the run and files the integrity issue; it was a warning.
- The pull request job needs the `CONSUMER_INVENTORY_TOKEN` secret: a pull request the workflow token opens starts no checks. Without it the job fails before it pushes.
- `test-consumer-doc-links.sh`, `test-consumer-inventory.sh` and eight new `consumer-inventory.doc-link*` mutants prove it.

## 2026-12-16 — A risky pull request is one that touches a gate, a hook, a workflow or a Dockerfile

- `pr_risk.py` follows the owner's list (decision D1 of the test-tiering plan): a suite or fixture under `linux/scripts/tests/`, `mutations.json`, a `*.census` or an `*.allow` no longer makes a pull request risky. The gate scripts (`linux/scripts/verify*`, `lint-*.sh`, `lib/code-quality.sh`, `docs/scripts/mutation_*.py`) and the harness (`run-tests.sh`, `test-harness.sh`) are named instead, since the old `tests/*` pattern had covered them only by accident. `test-pr-risk.sh` checks both sides, with three new mutants.

## 2026-12-16 — ORT Web's emsdk is pinned and its archives sha256-checked

- `versions.env` pins emsdk for the Media stage's ORT Web build: `ORT_EMSDK_VERSION=4.0.23`, the submodule commit `c0bb220c…`, release `aaa43392…`, node `22.16.0`, and SHA256s of the two linux-x64 archives emsdk installs (owner decision 2026-12-16). Both hashes match an upstream digest: node's `SHASUMS256.txt`, and Google Cloud Storage's MD5 for the release binaries.
- `lib/emsdk-pin.sh` checks the commit, version, release and node, fetches each archive through `download_verified_file`, and runs `emsdk install` with `EMSDK_KEEP_DOWNLOADS=1` behind a refused proxy. `20-fetch.sh` loses its unchecked `emsdk install latest || true` fallback; `40-build-wasm.sh` refuses to start without the pinned SDK and passes `--emsdk_version`.
- `bump_versions.py` gains `spec_ort_emsdk`, held with `ONNXRUNTIME_VERSION`. New suite `test-emsdk-pin.sh`; 16 mutants bite.

## 2026-12-16 — No pull request commits a derived doc number

- A page writes `{derived:<name>}` for a number a gate measures, and the docs build fills it in through `docs/scripts/doc_numbers.py` (decision D8 of the test-tiering plan). The mutation totals, the per-prefix family counts, the hook's fast-slug count and spans and the dead-function census figures are tokens now; `docs/code-quality-gates.md` is a stub whose table `verify_gate_registry.py --print` renders at build time.
- `doc_numbers.py check` fails a page that types one of those numbers instead, or a token that resolves to nothing. The commit hook checks the staged pages and the push hook the tree; `test-doc-numbers.sh --update` turns a typed number into its token.
- The `pre-merge-commit` hook, the merge driver's totals masking and `mutation-gate.md`'s `merge=append-only` line are gone: a merge has no committed number left to refuse.
- `test-doc-numbers.sh` is rewritten around the tool; 12 new mutants, 5 re-pointed, 14 dropped with the code they guarded.

## 2026-12-16 — The mutation manifest is one fragment per target

- `docs/scripts/mutations.json` is split into `docs/scripts/mutations.d/`, one JSON list per target (`linux/scripts/x.sh` → `linux__scripts__x.sh.json`), so two pull requests that guard different files no longer edit the same file (decision D9 of the test-tiering plan). The split is lossless: every id, entry and key order is kept, and each target keeps its recipes' order; only the order across targets is now the fragment names' order.
- `mutation_manifest.py` is the one loader and writer. It refuses a recipe in another target's fragment, an empty fragment, a stray file, and a tree that holds both forms. `--manifest` still takes one file, so consumers' manifests are unchanged, and a revision from before the split still loads (push selection, `source_ci`, the local proofs).
- Every reader moved to it: `verify_mutations.py`, `mutation_push.py`, `merge_mutation_recipes.py`, the gate registry, the pre-commit and pre-merge-commit hooks, `test-doc-numbers.sh`, `seal-mutation-unit.py`, `source_ci` and the `local-proof` tools. The append-only merge driver covers every fragment. The gate registry now credits a gate with the modules its imports import too, so `strict_json.py` stays the mutation gate's.
- New suite `test-mutation-manifest.sh`, with 12 new mutants; 7 recipes re-pointed at the moved text.

## 2026-12-16 — The doc-prose census is one file per page

- `docs/scripts/doc-prose.census` is split into `docs/scripts/doc-prose/`, one file per page (`docs/x.md` → `docs__x.md.census`, the `*` row in `_all-pages.census`), so two pull requests share a census file only when they edit the same page (decision D9 of the test-tiering plan). The split is lossless: the loaded rows are identical, 462 rows in 119 files.
- `verify_doc_prose.py` reads and writes either form: the hub's directory, or a consumer's single `doc-prose.census`, which is unchanged. It refuses a row in another page's file, a stray file and an empty file, and `--write` deletes the file of a page that is gone. `test-doc-prose.sh -k fragments` covers it, with five new mutants.

## 2026-12-16 — Android GenAI reads its ORT from the AAR layout

- The first chain to reach `build-genai-android.sh` (riscv64 autopilot at `d1408c6`) stopped in GenAI's configure: on Android GenAI's `ortlib.cmake` reads `ORT_HOME/headers` and `ORT_HOME/jni/<ABI>`, and the script staged `include/` and `lib/`. `genai_android_stage_ort` now stages the AAR layout for `ANDROID_ABI`; `test-genai-android-ort-layout.sh` checks it, with two mutation entries.

## 2026-12-16 — The Windows complexity gate is green again

- `Invoke-FreeDiskSpace` in `Clear-DiskSpace.ps1` (17) and `Add-SpirvInvariantPosition` in `WindowsSlang.Common.psm1` (26) had grown past the cyclomatic limit of 15, so the nightly's `windows-x64 / lint-and-test` failed. The argument refusals and the SPIR-V instruction split, fact scan and decoration choice are now functions of their own; no limit moved.
- `DiskCleanup.UserScope.Tests.ps1` no longer fails on a host with a live `buildctl` or a long `TEMP`: every run passes `-AllowDuringBuild`, and the report case reads full paths from `-PlanJson` instead of the cut table.

## 2026-12-16 — The consumer inventory files its issue again

- The weekly inventory's report had grown to 90138 characters, past the 65536 an issue body holds, so filing the integrity issue crashed. `linux/scripts/issue_body.py` now writes the body: the checker's `FAIL` lines first, the report cut at a line, and the run that holds it whole.
- The failure it tried to file: consumers had added links to six hub anchors that `consumer-doc-links.txt` did not record. The list is regenerated from every family consumer's `develop`.

## 2026-12-16 — The docs-links gate reads BACKLOG.md

- The site renders `BACKLOG.md`, but the source gate `verify_doc_links.py` did not read it. Its moved-section links therefore failed only in the site build, after the merge. The gate now reads it, and two cross-repository section names in it are written out in words.

## 2026-12-16 — `:latest-esp` installs Xtensa Rust 1.100.0.0

- `ESP_RUST_TOOLCHAIN_VERSION` goes from 1.97.0.0 to 1.100.0.0, by owner decision: the esp-hal crates a firmware
  lock now resolves (esp-sync 0.4, xtensa-lx-rt 0.24) need Rust 1.100. The SBOM and both licence pages follow.

## 2026-12-16 — the rocm image's ORT and MIGraphX plugin name no image path on their run path

- OrchestrANT's AMD bundle failed: the byte-graded chain ORT searched ORT's build tree for `libdnnl.so.3`, and the
  plugin searched `/opt/rocm`. The DNNL staging now points those entries at `$ORIGIN`; the plugin links no RUNPATH.

## 2026-12-16 — Renovate clones submodules for every repository

- The shared preset (`default.json`) sets `cloneSubmodules`, by owner decision: a consumer lock that reads a package by path from a submodule (OmniAccelerANT's `pubspec.lock` from ANThology, its firmware `Cargo.lock` files from OxidANT) failed Renovate's artifact update without it. The hub's own `.github/renovate.json` drops its copy and takes the preset's.
- `test-renovate-submodule-locks.sh` asserts the preset clones; the `renovate.hub-clones-the-docs-submodule` mutant now removes the preset's line.

## 2026-12-16 — A risky pull request merges only after its preflight ran

- Three pull requests merged red the night before: their base predated the commit that runs `preflight` on a pull request, so it showed as skipped. `linux/scripts/pr_risk.py` now holds the risky path set: Dockerfiles, hooks, gates, script tests, quality lists and workflows.
- `PR verdict` diffs the base. On a risky pull request it requires `preflight` and `pr-mutations` to succeed, and a diff it cannot take counts as risky ([risky pull requests](docs/ci-build-triggers.md#risky-pull-requests)).
- `test-pr-risk.sh` and nine `linux-lane.pr-risk-*`/`pr-verdict-*` mutants prove it.
- Develop's red gates on the way: `lib/clone-eol.sh` sources `log-bootstrap.sh`, two Python scripts get the executable bit their shebang needs, and the cmake-format uv export follows the PyYAML 6.0.5 lock.

## 2026-12-16 — The hub's sccache caches em++ behind the launcher

- `shared/upstream/sccache/patches/0003-emcc-launcher-detection.patch`: with the launcher in front of em++, sccache probed it with `em++ -E`, whose `EM_COMPILER_WRAPPER` sccache inherited the server's `SCCACHE_START_SERVER=1` and exited, so every ORT Web compile failed with `Compiler not supported: ""` and the bypass gate failed media. The detection probes now drop the server's two start-up variables. emcc and em++ key as clang with a version naming clang and Emscripten, `-s NAME=VALUE` is an argument rather than a second input, and `EMCC_CFLAGS` and `EMCC_STRICT` are hashed. No upstream change covered either part; the upstream text is drafted, not filed.
- The CMake launcher stays in front of em++; PR #837's unset is not taken. `sccache-launcher.sh` clears `EM_COMPILER_WRAPPER` for an emcc or em++ it wraps; emcc's link-time system-library builds keep the wrapper. With both layers on one server, ORT Web's `-j32` build deadlocked at 676 executed requests: the em++ compiles held all 32 server job tokens while their inner clang calls waited for one. On a small project the nested layer only stored each object twice. Measured on the small project below, with a fresh emscripten cache and a warm sccache: 21.8 s without the wrapper, 17.6 s with it (122 system-library hits), 32.2 s with `EMCC_BATCH_BUILD=0` (1347 hits), so batching stays on.
- `SCCACHE_BUILD_ID` and `SCCACHE_LINUX_VERSION` move to `0.21.0-3d067ce-iwithsysroot-plainasm-emcc`.
- `sccache-release.yml` (run 49811918270) published `sccache-v0.21.0-3d067ce-iwithsysroot-plainasm-emcc` with `--latest=false`, and the three Linux sha256 pins move to its archives, each checked against `SHA256SUMS` and fetched again by the installer's URL; the x86_64 binary prints `sccache 0.21.0+3d067ce.iwithsysroot.plainasm.emcc` and passes the small emcmake project (3 hits warm, no unsupported compiler).
- Tests: seven sccache library tests in the patch (757 pass), `test-sccache-hub-build.sh` checks the fix is in `0003`, `test-sccache-launcher.sh` the cleared wrapper, `test-onnx-wasm-passes.sh` that every pass keeps the CMake launcher. Four new mutants, four re-pointed.
- Proven here with emsdk 4.0.23: a CMake project of two library sources, one with `-s DISABLE_EXCEPTION_CATCHING=0`, and an executable failed every em++ compile behind the launcher on the two-patch build; with `0003` its 3 compiles miss, then hit. ORT Web 1.31.1's pass-1 configure plus `onnxruntime_common` and `onnxruntime_mlas`, each pass on a fresh build tree and emscripten cache, through the hub launcher: the two-patch build bypassed the cache on all 290 em++ compiles of each pass; with `0003`, 410 misses cold and 410 hits warm, no bypass, and the warm pass took 164 s instead of 268 s. 158 batched system-library calls stay not cacheable either way.

## 2026-12-16 — Batch 2: five branches merged onto develop

- Merged: `run-in-ci-image.sh` runs as the image user, `FRESH_RUN_ID` replaces `--no-cache` over cache mounts (`no-cache-guard`), the `crlf-blobs` commit gate, the pre-push range from develop's merge-base, and `family-run.sh`.
- `preflight.sh` quotes 52 slugs. `no-cache-guard` joins the commit hook's fast slugs; `crlf-blobs` stays the hook's staged-only block, as its branch built it.
- The pre-push hook keeps develop's deletion-only exit and log trap, and takes the merge-base range; its suite asserts both.
- `gpu_source_profile.py` re-pins `Dockerfile.amd` and `Dockerfile.package`: they differ from develop only by the `ARG FRESH_RUN_ID` lines and their one-line comment.
- `test-precommit-hook.sh` moves the stub exit choice into `_rc_if`, so `_abort_rig` is back under the complexity limit.
- Merge fallout: four `lib.windows-module-view-arch-*` mutants re-point past `ARG FRESH_RUN_ID`, the revived `lib.sccache-launcher-plain-asm-only-s` goes again, the Windows torch app golden gains `ARG FRESH_RUN_ID`, the `build-cross-chain.sh` help receipt gains `--disk-check`, `test-git-hooks-check.sh` copies `lib/clone-eol.sh` into its hub, and the staged-shell span reads `:179-196`.

## 2026-12-16 — The 2026-12-15 batch passes the gates develop's merge broke

- `lib/git-hooks-check.sh` and `lib/needs-verdict.sh` source `log-bootstrap.sh`, as every `lib/` module must; the verdict jobs' sparse checkouts carry it.
- `pester-lane` gets its row in the slug table of `cross-build-verification.md`.
- `merge_append_only.py` and `test-merge-append-only.sh` pass the full ruff ruleset and the type check.
- Two develop gaps: the nvidia `cuda-repo-cleanup` RUN and the slim package RUN mount `platform.sh` beside `ubuntu-mirror.sh`, and the slim RUN mounts the `asset_mirror` secret (`test-layer-order`, `test-asset-mirror`); the `Dockerfile.package` pin in `gpu_source_profile.py` follows the 48G cache cap.

## 2026-12-16 — The Linux family run: :latest, nvidia, rocm in a row

- Owner decision 2026-12-16: one command builds the Linux image family, and each variant uploads while the next builds, as `Invoke-BkVariantChain.ps1` does on Windows. No commit-watching loop.
- `family-run.sh` drives `chain-latest.sh --run` once per variant in one user unit. `CROSS_RUNTIME_DEFER_PUBLISH=1` keeps the gated wrappers local; the upload pins their digests, runs the image-env gate, pushes them and publishes the index. A build starts beside an upload only when the new `build-cross-chain.sh --disk-check` passes; the index step shares a lock with the builds. `--from-variant`, `--no-push`, `--dry-run`, `make family-run`.
- `chain-latest.sh` gains `CHAIN_PUSH` and `--prepare`; the autopilot's image-env gate moves to `runtime_image_env_gate`.
- `test-family-run.sh` (stub builds, pushes and index; the real `--disk-check`), new cases in `test-chain-latest.sh` and `test-gpu-variant.sh`, `lib.family-run-*` mutants; [`linux-cross-builds.md` § The family run](docs/linux-cross-builds.md#the-family-run).

## 2026-12-16 — `run-in-ci-image.sh` gives CI's verdicts

- Under a rootless engine the command runs as the image's user, as CI does, on a copy of the checkout. Files the run writes go back by ctime ([how](docs/shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image)). Running as root, the renovate refusal cases, `test-uv-lock-in-image` and `test-proof-workflows` passed CI and failed here, and the `lib.packaging-execution-*` mutants survived.
- The S3 level is off unless `KATAGLYPHIS_SCCACHE_S3=on` or `--secret-file` asks for it. CI has none, and the server the runner started failed `test-cache-readiness`.
- The runner pulls when the registry's manifest no longer names the local digest, and the start line names that digest.
- Still red in the image, green on CI's bare runner: suites that see the image's environment, tools or `/opt/scripts` (`test-gpu-variant` through `TARGET_ARCH`, `test-sudo-policy`, `test-download-loader`, `test-uv-cache-seed`, `test-uv-chain-ort`, `test-security-audit`, `test-fixture-tool-portability`), and `test-appimage-inspect`, which needs squashfs-tools.

## 2026-12-16 — The hub's docs site publishes again

- Five links in `BACKLOG.md` named sections that had moved to `linux-cross-failures.md` and `windows-build-matrix.md`. The built-site link gate refused the site, so nothing was published.

## 2026-12-16 — Two image steps mount what their apt retry needs

- `Dockerfile.slim` and `Dockerfile.nvidia` mounted `ubuntu-mirror.sh` without `platform.sh`, so `is_truthy` was undefined there and the fast-mirror switch did nothing. `test-layer-order.sh` is green again, and with it four mutation entries of the nightly.

## 2026-12-16 — The mutation gate runs in twelve shards

- Shards 4 and 5 of nine hit their 30-minute limit in nightly run 49778992787; shard 5 had proved 1,119 of its 1,124 entries. Five others took 27 to 29 minutes. `linux-x64.yml` now splits the same plan twelve ways, which brings a job back under the 24 minutes [the gate's page](docs/mutation-gate.md#the-shard-plan) asks for.

## 2026-12-16 — The launcher drops its plain-assembler waiver

- The hub's sccache no longer adds the colour flag to a plain `.s` compile (patch `0002`), so `sccache-launcher.sh` loses `_plain_asm_clang` and its `-Wno-unused-command-line-argument`. Its four launcher cases and three mutants go with it. ORT Web stays mandatory on amd64.

## 2026-12-16 — One docs structure, one versioning rule, a release badge

- **One versioning rule, and the newest release in every README** ([versioning](docs/versioning.md)): tag `v<version>`,
  title `<repository> <version>`, notes from the CHANGELOG. `readme_badge_table.py` writes the badge, so each consumer runs
  it with `--write` when it takes this hub. `release-publish.yml` takes `source-only: true` for a repository without packages.
- `stage_markdown_site.py --beside` writes the start page, the sidebar and the project pages next to the Sphinx
  sources a repository tracks. `docs-build.sh`, `ci_build_docs.sh` and the hub's `build-docs.sh` call it; a site
  that tracks an index page keeps it. The hub's hand-kept `docs/index.rst` is gone: `docs/INDEX.md` groups its sidebar.
- `lib/graphviz-page.py` writes the page of Doxygen's graphs, in place of a copy in each C++ repository.
- Four links in `BACKLOG.md` named sections that had moved to another page.
- The markdown builder now lays out the whole site from the README: cards from its documentation table, a sidebar
  in the table's order under Guides, Reference and Project, and no link from the start page to itself. A repository
  with an API needs no docs code of its own any more (`api: rustdoc` or `api: dartdoc`).
- A Markdown file nobody links to is no page. Images outside `images/` and HTML images are published. A `# comment`
  in a code block no longer counts as the README's title, which kept AssetANT's logo and header on the page.
- New page: [docs-site-structure.md](docs/docs-site-structure.md).
- `docs-site.sh build <site>` puts the docs theme's family menu on every dartdoc and rustdoc page (OxidANT,
  OmniAccelerANT, ANThology, jotrockenmitlocken). Until now only Sphinx sites had it. The new
  `lib/docs-family-menu.py` renders the theme's own template, so the list of sites stays in `family.json`.
- The menu's files sit once in `kataglyphis-family/`; a page gets one link and one script tag. Checked on real pages
  of both generators at 1300 and 400 px; `check-docs-sidebars.js` finds every toggle free.
- **`flutter-web-isolated.htaccess` sets `FileETag None`.** OmniAccelerANT's `/app/` sent its 1.7 MB `main.dart.wasm` again on every visit: Apache adds `-gzip` to the ETag and then never matches it. By date the answer is a 304.
- **`05-frameworks/flutter/version-web-build.py`**, from jotrockenmitlocken: each file a web build starts from gets its hash into its address, because `flutter-web.htaccess` lets a browser keep `.js` and `.wasm` for a year. [How to use it](linux/webserver/README.md#versioned-addresses-for-a-web-build).
- `shared/web/README.md` names the Kataglyphis greens. White on the old mint had a contrast of 1.4 on the cookie button.
- `test-version-web-build.sh` is new and `test-flutter-web-isolated-htaccess.sh` gains a case; four mutations.

## 2026-12-16 — The PythonCiBuild and PythonWheel.Suite suites pass on Linux too

- `PythonCiBuild` passed 1 of 5 cases on Linux and `PythonWheel.Suite` 2 of 6: the fake uv printed a `python.cmd`, `PATH` was joined with `;`, and expected paths were `\`-joined.
- `New-PythonCiFixtureTools` hands each uv body `$FakePython`, the python shim `New-FakeToolShim -PassThru` wrote. The suites join `PATH` with `[IO.Path]::PathSeparator` and build expected paths with `Join-Path`.
- Off Windows the wheel suite's fake `uv venv` links the `Scripts\python.exe` a Windows venv has to the venv's `bin/python`, so the driver's GIL refusal still runs end to end.
- `Sync-UvChainOpenCv` (`WindowsUv.Common`) probes its `C:\temp\cpython` default with `[IO.Path]::Join`: `Join-Path` threw on a missing `C:` drive off Windows. On Windows the probed path is the same.
- `code-dupes.allow` drops the `PythonWheel.Suite` / `Rocm.LlamaCpp` row: the pair now shares 7 shingles, under the threshold of 10.
- `cross-build-verification.md` quotes 48 preflight slugs, `doc-moves` included; the doc-moves merge had kept 47.

## 2026-12-16 — The mutation gate's mirrors move off the RAM-backed /tmp

- Three pushes failed with `No space left on device`: the pre-push gate copied about 32 mirrors of the tree into `/tmp`, tmpfs on the build host, and 116 abandoned `mutation-gate-*` dirs (4.6 GB) sat beside them. They came in whole runs: on SIGTERM the gate's thread pool joined shards that kept draining the queue, so the stop timeout's SIGKILL skipped the `finally` that removes the mirrors.
- `mutation_workspace.py` puts each run's dir under `KATAGLYPHIS_SCRATCH_DIR`, by default `~/.cache/kataglyphis/scratch`, holds a `.lock` in it for the run's lifetime, and first reaps this user's `mutation-gate-*` dirs older than 6 h that no live run holds, in the scratch and in the temp dir. `verify_mutations.py` empties the queue and kills running tests before the pool joins, and refuses before copying when one mirror does not fit a quarter of the scratch's free space.
- The pre-push hook runs no check for a push that only deletes refs, and removes its logs in an `EXIT` trap.
- `test-mutation-workspaces.sh` and `test-prepush-hook.sh` cover each part; ten new mutants (`mutations.scratch-*`, `mutations.push-delete-only-skips-gates`, `mutations.push-mixed-runs-gates`, `mutations.push-logs-removed-on-exit`), and `mutations.workspace-cleanup` and `mutations.push-stale-check-aborts` re-anchored. [`mutation-gate.md` § The mirrors live on disk](docs/mutation-gate.md#the-mirrors-live-on-disk).

## 2026-12-16 — The hub's sccache carries the plain-assembler colour fix

- `shared/upstream/sccache/patches/0002-plainasm-no-diagnostics-color.patch` (mozilla/sccache#3124): sccache no longer appends `-fdiagnostics-color=always` to a plain assembler compile unless the user asked for colour. clang leaves the flag unused on a `.s`, and emcc's `-Werror` system-library builds failed on it.
- `SCCACHE_BUILD_ID` and `SCCACHE_LINUX_VERSION` move to `0.21.0-3d067ce-iwithsysroot-plainasm`, one label word per patch in `git am` order; `install-sccache.sh` takes an id with several label words.
- `test-sccache-hub-build.sh` holds the id's label words to the patch list and checks the fix is in `0002`; `test-install-sccache.sh` loads a two-word id. Four new mutants, two re-pointed.
- `sccache-release.yml` published `sccache-v0.21.0-3d067ce-iwithsysroot-plainasm`, and the three Linux sha256 pins move to its archives.
- Proven here: both patches apply with `git am` on `v0.21.0`, 750 library tests pass, and ORT Web's wasm configure through the patched binary, without the launcher's waiver, finds Threads and Iconv. The released x86_64 archive matches its `SHA256SUMS`, prints `0.21.0+3d067ce.iwithsysroot.plainasm`, and compiles a plain `.s` under `clang -Werror`, a hit the second time.

## 2026-12-16 — No hub build passes `--no-cache` over a cache mount

- BuildKit 0.35 resets every cache mount a `--no-cache` build touches; the sccache seed emptied the
  chain's `sccache-amd64` and `sccache-arm64` that way. An audit found the same flag in `NO_CACHE=1`
  (`cross-stage-build.sh`), `RUNTIME_NO_CACHE=1` (the package, wrapper and wheels-export builds),
  `Build-Buildkit.ps1 -NoCache`/`-NoCacheStage` and `Test-CudaCache.ps1`.
- Each now re-runs on a per-run `FRESH_RUN_ID` build arg where the Dockerfile has a cache mount
  (`append_fresh_run_args`, `Get-BkFreshRunArguments`) and keeps the flag where it has none.
  Every cache-mount Dockerfile declares `ARG FRESH_RUN_ID` without a default, so a normal build keys
  nothing new. The CUDA cache probe takes a `PROBE_NONCE` instead.
- New preflight gate `no-cache-guard` (commit hook's fast set) fails the flag over a cache-mount
  Dockerfile or one it cannot name, and a cache-mount stage without the ARG. 29 new mutants.

## 2026-12-16 — The `:latest-android` add-on forwards `LITERT_SAMSUNG_DISPATCH`

- `Dockerfile.android-addon` copies the litert android scripts but declared no switch, so `build-android.sh` in the add-on failed with `LITERT_SAMSUNG_DISPATCH is not 0 or 1`. It now declares the ARG and forwards it as an ENV; `build-addon-image.sh` already passes it through `append_version_build_args` (owner decision).
- `test-litecore-pin.sh` derives every 0/1 `versions.env` switch the litert android scripts read and requires its ARG and ENV in both android Dockerfiles; mutant `android-env.addon-samsung-switch-dropped`. [`qnn-linux.md` § The Samsung Exynos dispatch is off](docs/qnn-linux.md#the-samsung-exynos-dispatch-is-off).

## 2026-12-16 — A commit cannot turn an LF file CRLF, and agent clones are LF

- On 2026-12-15 a commit from a `core.autocrlf=true` Windows clone stored `docs/scripts/mutations.json` and `linux/scripts/tests/binfmt-probe-receipts.json` as CRLF (89,000 lines). The same clones gave the hooks false mutant survivors and broke an extension-less fixture's shebang.
- New preflight slug `crlf-blobs` (`linux/scripts/verify_blob_eol.py`): a text blob that carries CR where its base blob is LF fails. It grades committed blobs, so Linux CI gives the Windows verdict. Preflight grades `HEAD` against its merge-base with `origin/develop`, or against `HEAD^1` on develop; no base at all exits 2. The pre-commit hook runs it with `--staged`, over the staged files only, through the commit's own index. `-text`, `eol=crlf`, binary and new files pass; a base that already had CR passes. `linux-x64.yml`'s preflight checkout fetches two commits for the parent.
- `linux/scripts/lib/clone-eol.sh` tells a CRLF checkout by its bytes as well as its config. `dev-doctor.sh` reports it as stale; `run-in-ci-image.sh` warns before it mounts such a clone from a Windows drive. Agent clones on Windows use `git -c core.autocrlf=false clone`, then `git config core.autocrlf false`; the global config stays as it is.
- `test-blob-eol.sh` (new), `test-precommit-hook.sh`, `test-dev-doctor.sh` and `test-run-in-ci-image-wsl.sh` cover it; 20 mutants (`crlf-blobs.*`, `host.clone-eol-*`, `host.run-image-eol-*`). [`line-endings.md`](docs/line-endings.md) is the new page.
