# ANTfrastructure — agent guardrails

The rules an agent must not break, and the canonical commands. How a thing works is on the `docs/`
page that owns it: [`docs/INDEX.md`](docs/INDEX.md) maps topic to page, and
[`docs/glossary.md`](docs/glossary.md) defines family terms such as lane, chain and floor.

| Before you… | Read |
|---|---|
| Edit anything under `windows/` | [`windows-build-invariants.md`](docs/windows-build-invariants.md) |
| Debug an error message | [`failure-modes.md`](docs/failure-modes.md): symptom, cause, fix |
| Launch or debug a Windows chain | [`windows-build-lanes.md`](docs/windows-build-lanes.md) |
| Wire a new project to this repo | [`adopting-in-a-new-project.md`](docs/adopting-in-a-new-project.md) |
| Add or bump a dependency | [`third-party-licenses.md` § Maintaining this list](docs/third-party-licenses.md) and [`dependency-updates.md`](docs/dependency-pins-and-lockfiles.md#version-bumping-as-agentsmd-carried-it) |

## Common tasks

| Task | Command | Runs in |
|---|---|---|
| Install the git hooks, once per clone | `make hooks` | host |
| All no-build gates | `bash linux/scripts/preflight.sh` (`make preflight`) | host or `:latest` |
| Some gates only | `PREFLIGHT_ONLY=<slug>,<slug> bash linux/scripts/preflight.sh` | host or `:latest` |
| One test suite | `bash linux/scripts/tests/test-<name>.sh` | host |
| Lint changed Python | `bash linux/scripts/lint-python.sh` | host |
| Prove mutation recipes | `python3 docs/scripts/verify_mutations.py --only <id> --jobs 1` | host |
| Build the Linux chain | `bash linux/scripts/build-cross-chain.sh --target-arches amd64,arm64,riscv64 --log-dir ./logs/build-logs --push` | Linux host |
| Stop a chain | `bash linux/scripts/stop-cross-chain.sh` | Linux host |
| Build the Windows image | `.\windows\Build-Buildkit.ps1` (`-Gpu` for nvidia) | Windows host, non-admin `pwsh` |
| Propagate a version pin | `python3 docs/scripts/sync_versions.py --write` | host |
| Build the docs | `bash linux/scripts/build-docs.sh` | `:latest` or host |

More commands: [`linux-cross-builds.md`](docs/linux-cross-builds.md#the-command-reference-agentsmd-used-to-carry).

## Rules for every family repository

A consumer's `AGENTS.md` links here.

- Branch from `develop`; open pull requests against it. CI has three tiers: a PR or push runs
  cheap gates and one build, nightly runs the heavy lanes, `main` releases
  ([the rule](docs/branch-and-release-strategy.md#the-rule)). Only the owner fast-forwards `main`.
- Delete [merged branches](docs/repository-family.md#merged-branches); ask before deleting others.
- Write commit messages as `type(scope): what changed`, with `feat`, `fix`, `docs`, `refactor`,
  `test`, `ci` or `chore`.
- Fix a red `develop` first: before you push, look for an open `develop-red` issue in the hub.
- Run every check locally first, in the family image or on the host, then on a runner
  ([run it locally first](docs/consumer-image-contract.md#run-it-locally-first)).
- Read each job's conclusion: `gh run view` ticks a skipped job like a passed one
  ([monitoring](docs/github-cli-pipeline-monitoring.md)).
- Reuse the hub before writing a helper. Search the repo and its submodules, extend the canonical
  implementation, and pass project values as parameters
  ([adoption](docs/adopting-in-a-new-project.md#reuse-before-adding-functionality)).
- Search with `rg`, not `grep -r` or `findstr`. Add `-uu` for ignored trees and binaries. A script that may run without `rg` keeps `grep` or checks `command -v rg`.
- Run PowerShell in `pwsh` 7, never Windows PowerShell 5.1; run Bash scripts on Windows in Git Bash.
- Upgrade dependencies through Renovate. The GitHub App opens the pull requests; a pin it proposed
  is merged, not re-applied. The local CLI reports, and applies only what the owner asks for in that
  turn ([dependency-updates.md](docs/dependency-updates.md)).
- Shrink quality exceptions. Refactor to satisfy a duplication, complexity or size gate; never add
  an allowlist entry, raise a budget or narrow a scan unless the owner authorizes it
  ([allowlist contract](docs/gate-operations.md#the-allowlist-contract)).
- Keep machine names, home addresses and secrets out of public repositories; real addresses go in
  the ignored `site.local.env`.
- Change the docs in the same commit as the behaviour, by the
  [writing rules](docs/writing-docs.md). Each fact has one owning page; link it, never restate it.
- Keep `AGENTS.md` to rules and commands: at most 3000 words in the hub and 1500 in a consumer. A
  page holds at most 3000 words. A README follows
  [the README rule](docs/repository-family.md#the-readme-rule). Dates, decision ids, run ids and
  hashes go only in `CHANGELOG.md`, `BACKLOG.md` and [`decisions.md`](docs/decisions.md).

### Comments: one line, only the why

- One line. No comment blocks.
- Only the why: a non-obvious reason, a trap, a load-bearing constraint. Code that needs a
  what-comment needs a better name.
- No narration, restated code, incident history, dates, decision prose or commented-out code.
- A longer trap goes on the owning `docs/` page; the code keeps a pointer:
  `# See docs/build-cache-tiers.md § 5.1`.
- API docs stay short: a one-line docstring, `///` or `.SYNOPSIS`, parameters only where not obvious.
- Not comments: licence headers, shebangs, tool directives (`# shellcheck`, `# noqa`, `#requires`,
  `// NOLINT`) and markers a tool or test reads.

The `comment-size` gate holds every tracked source file to this
([code-quality-tooling.md](docs/code-quality-tooling.md#comment-size-comment-size)).

## Project priorities

Optimize for all of them at once.

1. Fastest build: cache first, and re-measure before citing a number. Correctness bounds every
   shortcut.
2. Maximum stability: digest-pinned handoffs, checksummed pins, gates that fail loudly. A pass
   without an assertion, or a warning a green step swallows, is a defect.
3. Many tests: every fix ships a regression test where testable, as a suite under
   `linux/scripts/tests/`, a lint gate or a smoke assertion. Mutation-test every new gate: break what
   it guards, watch it go red, and say in its docs what it does not cover.
4. Docs follow the change, in the same work unit (§ Rules for every family repository).
5. Our build wins over the distro copy. Where an `/opt` tree and a distro package ship the same
   soname, write `000-<name>.conf` into `/etc/ld.so.conf.d` (read in sort order); never rely on a
   purge. The same holds for `PATH`, `PKG_CONFIG_PATH` and `PYTHONPATH`. The soname-precedence gate
   checks the shipped bytes.

The one-line invariants under each priority are on the page that owns their topic:
[INDEX.md § Invariants by topic](docs/INDEX.md#invariants-by-topic).

## Images and tags

One Dockerfile per stage: base, toolchain, sdk, media, android, package, torch, with an optional
`gpu` layer between sdk and media. Each stage is pushed on its own and pinned into its child by
digest. Stages, outputs and the repo map: [`overview.md`](docs/overview.md#repo-map).

### Image and tag naming (published tags)

- One published tag is one manifest with every architecture its variant supports. Linux owns the
  bare `:latest`; Windows keeps its lane qualifier (`:winamd64`)
  ([tag naming](docs/overview.md#tag-naming)).
- Tags are `<version>[-<variant>][-<arch>]`, parsed by position. A variant names a feature, never an
  architecture. A profile (`slim`) is a subset of `:latest`.
- A feature tag is for a stack most lanes skip. An add-on builds from the published `:latest`, pinned
  by digest.
- `:latest-cross` is retired. Move a lane still at `@main` to `@develop`.
- The platforms are `linux/amd64`, `linux/arm64`, `linux/riscv64` and `windows/amd64`. The Windows
  arm64 output is a bundle under its own `:winarm64` tag; never publish it as `windows/arm64` or add
  it to `:winamd64`.
- Take every local Windows intermediate tag from `Get-BkTag` and keep its `-<variant>` infix, so a
  variant run never overwrites a default image
  ([local tags](docs/windows-build-lanes.md#local-intermediate-tags)).

### GPU architecture coverage (how to turn an arch on or off)

`CUDA_ARCHITECTURES` in `versions.env` is the one source of the CUDA arches. Changing the set is an
owner decision, never a speed lever
([how](docs/linux-accelerator-images.md#gpu-architecture-coverage)).

## Build Workflow

```
build-cross-chain.sh → base → compiler → sdk → media → android → runtime → manifest
CROSS_VARIANT=nvidia|rocm       → (shared sdk) → gpu → media → android → runtime → manifest
```

- A variant chain is the only way to build a GPU image. Set `CROSS_VARIANT`, and run chains one at a
  time ([a variant chain](docs/linux-cross-builds.md#a-variant-chain-starts-at-gpu--and-inherits-the-shared-sdk)).
- Builds never wait for uploads: use [`family-run.sh`](docs/family-run.md).
- Stop a chain with `stop-cross-chain.sh`, never `pkill`: `pkill` orphans the children.
- Never edit a file in a running chain's closure or its orchestrator's script.
- Only `build-cross-chain.sh` and `build-cross-stage.sh` take `--log-dir`; pipe the rest through `tee`.
- Keep `verify-shipped-wrapper.sh` gating `build-runtime-manifest.sh`: verify the shipped bytes,
  never the push ([why](docs/cross-build-verification.md#verify-the-shipped-bytes)).
- Re-register QEMU binfmt after a host reboot or a containerd restart, or an emulated leg fails with
  `exec format error` ([host setup](docs/linux-host-setup.md)).
- Resume Windows with `-Stages @('media-merge','torch','final')` only after all three media
  branches complete, and keep every reused-parent publish gate
  ([merge boundary](docs/windows-build-lanes.md#resume-from-completed-media-branches)).
- Keep every host operation a tracked script with tests. Run artifacts go under the ignored
  `logs/`; live `chain-status*.json` stays at the root
  ([toolkit](docs/local-proof-workflows.md#run-artifacts-and-operational-scripts)).
- Measure before and after: `quality-report.sh --perf-host` ([fleet-health.md](docs/fleet-health.md)).

## Caching and stage handoff

- Freeze the closure between cache-hitting runs, keep `buildkitd.toml`'s GC budget, and restart
  buildkitd only between runs.
- Mount files, not directories ([exceptions](docs/build-cache-tiers.md#14-whole-directory-mounts-the-named-exceptions)).
- `compiler_cache_launcher()` alone decides the compiler cache. It is sccache, or the stage fails.
  Never name a cache tool at a call site. Keep the sccache mount on every RUN that compiles.
- A host with the S3 file fails its build when that level is unreachable;
  `KATAGLYPHIS_SCCACHE_S3=off` is the only opt-out
  ([caching discipline](docs/build-cache-tiers.md#caching-discipline)).
- Never export the cache-prefixed compiler strings into package assembly
  ([python-ci.md](docs/python-ci.md)).
- Pin a stage's parent by digest, never by tag: a moved tag once shipped a stale parent green.
- A partial run refuses a stale ancestor, which `org.kataglyphis.parent-digest` reveals;
  `CROSS_VERIFY_ANCESTRY=0` is a deliberate override only
  ([why](docs/linux-cross-builds.md#why-the-handoff-must-be-pinned-by-digest)).
- `CROSS_ARCH_PIPELINE=1` is opt-in. Its disk guard removes only named tags of finished arches;
  never prune with a lane in flight ([one pipeline per arch](docs/linux-cross-builds.md#one-pipeline-per-arch)).
- Keep the five critical fixes; `verify-critical-fixes.sh` checks them
  ([`linux-cross-builds.md`](docs/linux-cross-builds.md)).

## Linux Build Rules

- Build with `nerdctl`, and keep both the QEMU multi-platform lane and the cross-build lane working
  ([rules for the Linux lane](docs/linux-cross-builds.md#rules-for-the-linux-lane)).
- Never remove LLVM or Clang features to pass a foreign-arch build, and never swap the source-built
  clang or GCC for the distro copy.
- Keep libsanitizer in `build-gcc.sh`'s target list
  ([why](docs/cross-build-verification.md#the-native-gcc-ships-libsanitizer)).
- Check every network fetch against a sha256 in `versions.env`, pin every Python build executor,
  never `curl | sh`. Exceptions: a git source pinned by its full commit
  ([rule](docs/dependency-pins-and-lockfiles.md#version-bumping-as-agentsmd-carried-it)), the riscv64 Flutter
  engine ([rule](docs/consumer-image-contract.md#the-riscv64-flutter-engine)) and the android CLI's
  first-run build ([rule](docs/linux-cross-builds.md#android-sdk-install-policy)).
- Keep the optional runtime payloads and the LLVM normalization in `Dockerfile.package` (Android is
  the `:latest-android` add-on).
- Read the call site before escalating a miss from `install_target_packages`: only an unguarded miss
  is a missing library.
- Put `-I${PREFIX}/include` ahead of the multiarch entries, and test each arch: one green arch proves
  nothing for the others.
- The arm64 GPU lane is SBSA CUDA, built with the image's GCC and with `87` in
  `CUDA_ARCHITECTURES` ([SBSA](docs/linux-accelerator-images.md#nvidia-on-arm64-sbsa-one-image-for-servers-and-jetson)).
- Never give one nerdctl build two `oci-layout://` contexts
  ([failure](docs/linux-cross-failures.md#a-no-push-wrapper-build-cannot-find-its-own-android-image)).
- riscv64 builds `onnxruntime-genai` itself; never re-add an arch guard.
- Keep the native `PKG_CONFIG_PATH` out of `riscv64_cross_env`.
- Record a feature-parity exemption only in `_parity_exempt` in `06-packaging/smoke-runtime-image.sh`.
- The runtime VENV-SET probe skips only when `packaging` or the app distribution is absent.
- Keep the ISA floors: riscv64 with the vector extension, amd64 at `x86-64-v3`, both through
  `--with-arch` in `build-gcc.sh` ([riscv64](docs/riscv64-rva23-baseline.md),
  [amd64](docs/amd64-x86-64-v3-baseline.md)).
- Ship Intel's free GPU user space; never install `intel-media-va-driver-non-free`
  ([Intel](docs/linux-accelerator-images.md#intel-gpu-user-space)).
- Keep both build paths of riscv64's web-lane tools
  ([web-lane tools](docs/consumer-image-contract.md#building-the-web-lane-tools-from-source)).
- Keep both deliveries of the wrapper's `/opt/wheels`, with no fallback between them
  ([wheelhouse](docs/linux-cross-builds.md#the-wrappers-wheelhouse-two-deliveries)).
- Keep both Hailo switches, and never soften either check
  ([Hailo](docs/hailo-support.md#the-nested-build-cache-and-pyhailort-two-switches)).
- DeepStream is on in every amd64 nvidia build; never put its `lib` on `ld.so.conf`
  ([DeepStream](docs/linux-accelerator-images.md#deepstream-nvidia-variant)).
- TensorRT 11 is on in every amd64 nvidia build, and a published image ships only its runtime files
  ([TensorRT 11](docs/linux-accelerator-images.md#tensorrt-11)).
- `CHROME_EXECUTABLE` names the `/usr/local/bin/chrome` wrapper, never the binary
  ([browser tests](docs/consumer-image-contract.md#browser-tests-run-in-chrome-for-testing)).
- Nothing under `/opt` or `/usr/local` may need `libunwind.so.8`
  ([failure](docs/linux-cross-failures.md#an-exception-through-stdcall_once-segfaults-in-libunwind)).
- ONNX Runtime has one source on both lanes, the chain build, and every EP with a plugin is the
  plugin ([Linux](docs/onnxruntime-single-source.md#the-rules-on-linux),
  [Windows](docs/windows-build-invariants.md#onnx-runtime-has-exactly-one-source-the-chain-owner-rule-2026-09-23)).
- The rocm image ships one ROCm, ours; its torch is built against `/opt/rocm`
  ([one ROCm](docs/linux-accelerator-images.md#the-rocm-image-ships-one-rocm-ours)).
- riscv64's Python lane gets a uv cache seed, never a `--find-links` wheel store
  ([seed](docs/consumer-image-contract.md#the-riscv64-uv-cache-seed)).
- A free-threaded media wheel goes to `/opt/wheels-free-threaded`, as
  `03-media/free-threaded-twins.txt` decides
  ([free-threaded wheels](docs/consumer-image-contract.md#the-free-threaded-wheels)).
- Read the media strategy before editing `Dockerfile.media`: a change that serialises its fan-out
  costs hours per run ([parallelism](docs/build-parallelism-memory-tuning.md)).
- Never exclude `linux/` in `.dockerignore`: Linux Dockerfiles copy from it. `linux/.dockerignore`
  is a separate allowlist for the `linux/` context: every `COPY` source in `webserver/Dockerfile`
  needs a negation there. `context_closure.py --write` generates the others
  ([how](docs/build-cache-tiers.md#141-the-generated-ignore-files)).

## Windows

- Run `pwsh` 7 everywhere: no `powershell.exe`, no `cmd` SHELL directives. Use
  `wslc` for Linux containers, never `docker` ([wslc](docs/linux-containers-on-windows.md)).
- Every BuildKit chain ends with its smoke gate; `-SkipSmokeGate` is for chain iteration only.
- Keep write-heavy work off the bind mount, and keep the CPU clamp
  ([resources](docs/windows-build-resources.md)).
- The `-Gpu` lane downloads the pinned TensorRT zip and checks its SHA256. A missing TensorRT fails
  the lane; never restore the graceful skip. ORT's CUDA and TensorRT EPs are plugins; never restore
  `USE_TENSORRT` or the provider-bridge CUDA EP
  ([plugin EPs](docs/windows-cross-builds.md#the-cuda-and-tensorrt-plugin-eps)).
- Windows and Linux arm64 fetch the public QNN zip at `QNN_SDK_VERSION`. A zip staged in
  `windows/qnn-sdk/` or `linux/qnn-sdk/` must match the pin ([qnn-linux.md](docs/qnn-linux.md)).
- Install Stevedore and reboot, apply its post-install fixes, run nerdctl from admin shells with the
  CNI nat conf, and run images with `--isolation process`
  ([fixes](docs/windows-stevedore-and-docker.md)).
- Build only on Windows 26300.10253 or later, with the stock runhcs shim and `TcpTimedWaitDelay` = 30 s
  ([C6](docs/windows-host-setup.md#c6-tcptimedwaitdelay--30-s-required-for-a-chain-without-idle-tails)).
- Reclaim storage only through the delegated maintenance tasks
  ([rules](docs/windows-stevedore-and-docker.md#delegated-maintenance-invariants)) and
  `Clear-DiskSpace.ps1` ([reclaim](docs/windows-host-setup.md#host-disk-reclaim)).
- Never add an exception or raise a limit to silence a PowerShell lint, test or complexity finding
  ([complexity](docs/code-quality-tooling.md#windows-powershell-complexity)).

## Scripts and shared code

- Write Bash against the five bug classes: no `trap … RETURN` in a function; `|| true` on a pipeline
  whose empty result is legitimate; comma lists split with `IFS=',' read -r -a`; vendor scripts
  sourced with nounset suspended; no function ending in a bare `[ cond ] && action`. When you
  measure a run, use `grep -e`, sort both `comm` inputs with `LC_ALL=C`, and never count warnings in
  a BuildKit log ([shell safety](docs/shared-script-libraries.md#shell-safety-conventions)).
- Every script starts with `#!/usr/bin/env bash`. Only entry points set `set -euo pipefail`; a
  sourced file sets no shell options ([why](docs/shared-script-libraries.md)).
- A script that can run in a container loads through `source_module`; host-only orchestration
  sources `artifact-common.sh`. Mixing them breaks at `/opt/scripts`.
- Use the shared helpers, never a local copy: `run()`, `parse_shared_orchestrator_args()`,
  `parse_shared_runtime_args()`, `resolve_arch_list()`, `is_dry_run()`,
  `append_mirror_build_args_from_env()`, `append_version_build_args()`,
  `normalize_target_arches()`. Call `cross_stage_init_pins()` before the build loop
  ([key utilities](docs/shared-script-libraries.md#key-shared-utilities)).
- A new environment knob takes the prefix of whoever owns the decision; the `env-knobs` gate checks
  it ([§ 8](docs/adopting-in-a-new-project.md)).
- Put a change in its stage: OS packages in `Dockerfile.base`, compilers in `Dockerfile.toolchain`,
  SDKs in `Dockerfile.sdk`, media in `Dockerfile.media` and `03-media/build/`, Android in
  `Dockerfile.android`, GPU in `Dockerfile.nvidia` or `Dockerfile.amd`.
- Add an architecture to `CROSS_DEFAULT_ARCHES`, the cross-target lists, `platform.sh` and the
  `versions.env` checksums, and verify QEMU binfmt.
- Start a background job with `linux/scripts/run-user-unit.sh`, never `setsid nohup` or a bare
  `systemd-run`. No child outlives what started it
  ([B11](docs/linux-host-setup.md#b11-background-jobs-and-test-processes)).
- Every `.ps1` and `.psm1` declares `#requires -Version 7.0` and has one of the three documented
  name shapes. Export a function a build script calls in `Export-ModuleMember` and the re-export list
  ([reusable work](docs/repository-family.md#contributing-reusable-work)).
- Never rename a frozen snake_case Bash file or a reusable workflow file: consumers resolve them by
  path.
- Delete a hub file only when the consumer inventory reports it named by nobody. Grade a deletion in
  `lib/`, `02-toolchain/` or `06-packaging/` with it first ([inventory](docs/consumer-inventory.md)).
- Review a patch from `refactor-python.sh` before committing it.
- LLM stack: `backends.json` names a key's environment variable, never the key. Bump APISIX only
  when `GATEWAY_E2E=1 pytest linux/llm-stack/tests/gateway_e2e` passes, and change the gateway config
  only through `scripts/serve-stack.sh` ([gateway](linux/llm-stack/README.md#gateway)).

## Version Bumping

- `linux/scripts/01-core/versions.env` is the single source of every version. Never hardcode one in
  a script or Dockerfile.
- A host-tool pin that no stage from base through android reads goes in `01-core/tool-pins.env`:
  an edit to `versions.env` rebuilds the compiler image.
- Never hand-edit a derived file: `sync_versions.py --write` propagates a pin, and its `--check` is a
  preflight gate.
- A version with a checksum moves with its checksum; `bump_versions.py` owns those pairs.
- Keep `dart doc` overrides out of consumers: the builder uses the pinned generator
  ([generator](docs/shared-script-libraries.md#the-api-generator)).
- `renovate-local.sh .` reports; `--apply --dry-run` prints the plan; `--apply` writes. Its rules:
  [Renovate driver invariants](docs/dependency-updates.md#renovate-driver-invariants).
- `git-sync-branches.sh` puts checkouts on their branch tips and commits no gitlink
  ([branch tips](docs/adopting-in-a-new-project.md#putting-every-checkout-on-its-branch)).
- Pin a hub commit once tier 1 is green on it. Renovate automerges the pin daily
  ([rule](docs/ci-build-triggers.md#the-tiers)).

## Push And Publish Rules

- Push only the final wrappers and manifest; `--push-all` only when asked.
- A manifest run never shrinks a published index, and a published image's environment names
  nothing outside the container ([publish rules](docs/linux-cross-builds.md#push-and-publish-rules)).
- The `wrapper-smoke` gate is mandatory: nothing of an arch is pushed before it passes
  ([wrapper-smoke](docs/linux-cross-builds.md#the-wrapper-smoke-gate-runs-beside-the-wrapper-build)).
- Never delete all untagged ghcr versions by hand ([B8](docs/linux-host-setup.md#b8-ghcr-registry-hygiene)).

## Validation

The commit hook, the push hook, `make preflight` and CI nightly on `develop` run the gates
([hook costs](docs/mutation-gate.md#the-pre-commit-hooks-cost-budget)).

- Push with `--no-verify` only with a by-hand `--changed` proof named in the report; after
  `git commit --no-verify`, run `make preflight`.
- CI samples the mutation gate only on pull requests, by their files
  ([why](docs/mutation-gate.md#the-pull-request-check)). Fix a slow suite; never raise its
  timeout ([sharded](docs/mutation-gate.md#the-mutation-gate-in-ci-sharded)).
- Keep the hub workflow's ref-scoped concurrency ([lanes](docs/ci-build-triggers.md#this-repositorys-lanes)).
- Never close, reopen or edit a `develop-red` issue to push
  ([develop-red](docs/github-cli-pipeline-monitoring.md#a-red-develop-opens-an-issue)).
- Never retype a number a gate can measure ([doc numbers](docs/code-quality-tooling.md#doc-numbers-are-derived)).
- `preflight.sh` is the single source of the gate list; never copy its slugs into a page or a caller
  ([gates](docs/gate-operations.md#the-gates-run-side-by-side)).
- Keep new Ansible shell scripts in the default ShellCheck scan
  ([ratchet](docs/code-quality-tooling.md#shellcheck-warning-ratchet-shellcheck-warnings)).
- Reconcile Linux host drift through `linux/host-config/`, never by editing `~/.config` alone
  ([Phase B](docs/linux-host-setup.md#phase-b--container-runtime-host-config)).
- Reclaim disk [yourself](docs/automatic-reclaim.md#an-agent-reclaims-the-space-itself) with
  `reclaim-build-space.sh` or `prune-safe.sh`, never `nerdctl builder prune -f`
  ([B7](docs/linux-host-setup.md#b7-reclaiming-disk-without-losing-the-compile-caches)).
- Remove QA environments only with `cleanup-qa-venvs.py` and a reviewed list
  ([QA environments](docs/local-proof-workflows.md#unused-qa-environments)).
- Install or upgrade the host toolchain only from the nerdctl-full bundle
  ([B3b](docs/linux-host-setup.md#b3b-install-or-upgrade-nerdctl-full); riscv64:
  [source builds](docs/linux-host-setup.md#d4-python-cli-tools-that-build-from-source-on-riscv64)).
- Verify a runtime image inside a container, never with `readlink -f` against
  `out/linux-runtime/*/rootfs` ([runtime verification](docs/cross-build-verification.md#runtime-verification)).

## Documentation Maintenance

- Add a row to `docs/INDEX.md` when you add a page; the `doc-links` gate fails a page no row names.
- Change the theme and brand in DocumANTation's `custom.css`, not here
  ([theme](docs/project-info.md)).
- Change `docs/pyproject.toml` and `docs/uv.lock` together
  ([docs build](docs/project-info.md#building-the-hubs-docs)).
- A new dependency needs a `docs/deps/deps.json` entry with an `spdx` id, and a `source` block for a
  copyleft licence. Never hand-edit a block between `generated:` markers.

How each docs gate decides: [readme-and-docs-gates.md](docs/readme-and-docs-gates.md).
