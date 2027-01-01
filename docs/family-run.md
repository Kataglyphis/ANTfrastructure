# The family run

`linux/scripts/family-run.sh` builds `:latest`, `nvidia`, then `rocm`, one build at a time. It runs in the
user unit `family-run` on the `chain-latest.sh` worktree. Each finished image uploads while the next one
builds, as `Invoke-BkVariantChain.ps1` does on Windows.

**No build may wait for an upload.** An upload needs no CPU, and a 20 GB wrapper takes over an hour at 5 MB/s.

```bash
bash linux/scripts/family-run.sh --dry-run                               # print the plan
bash linux/scripts/family-run.sh                                         # all three
bash linux/scripts/family-run.sh --from-variant nvidia                   # resume there
bash linux/scripts/family-run.sh --from-variant nvidia --split-arches    # one arch at a time
bash linux/scripts/family-run.sh --split-arches --resume <state dir>     # go on after a stop
```

`--no-push` uploads nothing. A variant then needs `CROSS_NO_PUSH_FORCE=1`.

## How it works

- A build runs `--push` with `CROSS_RUNTIME_DEFER_PUBLISH=1`. Its stages
  [upload beside the build](stage-uploads.md), and its wrappers pass every gate and stay local.
- The upload pins the wrappers' digests, runs the image-env gate and pushes them. Then it runs
  `build-runtime-manifest.sh --manifest-only --push`.
- No guard removes the wrappers of a pending upload. So the next build overlaps it only when
  `build-cross-chain.sh --disk-check` passes; otherwise it waits.
- The index step runs consumer builds, so it shares a lock with the builds.
- A red build stops the family, and running uploads finish. The verdict waits for every upload.
- A failed [add-on](addon-images.md#how-it-is-built) turns the verdict red, but the variants still build.
- State lives in `logs/family-run/<stamp>/`. Retry an upload with
  `CROSS_VARIANT=<v> family-run.sh --upload <v> --state <dir>`.

## Going on after a stop

`--resume DIR` takes the state directory of a stopped run and that run's other options. The plan names what it skips.

- An uploaded build is skipped, index included.
- A build that was green but not uploaded is only uploaded. If its wrapper is gone, that upload fails, and the next
  resume builds it again.
- Any other build starts anew, and its old digest pins go.

The commit may differ: `CHAIN_REF` names the one with the fix. An index can then hold arches of two commits.

## A disk too small for all arches

Use `--split-arches` when `--disk-check` refuses a variant's arches together.

- It builds one arch at a time. Each arch uploads beside the next build, then frees its local wrapper.
- One index follows the variant's last arch. It waits until every arch is in the registry. A failed upload
  stops it.
- The index step pulls a freed wrapper again.
- After each green build, the layers made since its SDK stage leave BuildKit's store, a stopped try's included. No later
  build reads them, and the registry has the stages. For amd64 that is more than two thirds of the store. Cache mounts and
  everything up to the SDK stay.
- The package and wrapper builds pack their layers as zstd on every core, so the upload has nothing left to convert.
- Retry one arch with `--upload <v>.<arch>`.
- It writes no [local stage export](build-cache-tiers.md#1-the-tiers), because BuildKit's store holds the steps already. On a
  WSL disk one media export made 350,000 pieces in 35 minutes, and the [full piece list](wsl-disk-repair.md) ended the
  build. `CROSS_NO_LOCAL_CACHE_EXPORT=` (empty) turns the export on again.

## Starting an arch by hand

Do not run `build-cross-chain.sh --push --target-arches <arch>` for one arch of a published image. That chain
lives until its own upload ends, so the next one cannot start. Then the completeness gate refuses its one-arch
index.

Set `CROSS_RUNTIME_DEFER_PUBLISH=1` instead. The chain ends after its gates, and the upload runs on its own.

## Waits that look like work

Each of these once cost minutes in every run, with an idle CPU. Look for the next one in the stage's
`resources-*.csv`: a long step with a mean CPU below 10 %.

| Wait | Cause | What the chain does |
|---|---|---|
| Each target package takes about a minute to install | Ubuntu's image turns apt's parsed index off (`docker-clean`), so every query parses the lists of all arches | `cross-apt.sh` calls apt through `_cross_apt`, which keeps the index on the `/var/cache/apt` mount. Without that mount it changes nothing, so no layer holds an index |
| The compiler stage stops at `Importing GCC release signing key` | gpg's own first contact with a key server waits over two minutes | `build-gcc.sh` fetches the key over plain HTTPS; gpg's fetch is the fallback. The accepted fingerprints decide, not the source |
| GCC compiles on half of the cores | The cap reserved 2500 MB per job; 14 compilers together used 9.1 GB, the system included | `GCC_BUILD_MB_PER_JOB` is 1200; the [compile governor](build-parallelism-memory-tuning.md#the-compile-governor) still admits by free memory |
| LLVM compiles with 9 jobs | The cap reserved 3500 MB per job; the largest files need 1.75 GB each | `LLVM_CROSS_MB_PER_JOB` is 2000, which gives 19 jobs on a host with 38 GB free |
| ONNX Runtime GenAI announces its jobs and compiles one file at a time | Its `build.py` calls `cmake --build` without a job count, and make then uses one | `detect_jobs` also exports `CMAKE_BUILD_PARALLEL_LEVEL`, which a bare `cmake --build` reads |
| IREE compiles with 9 jobs for three hours | It took torch's estimate of 4096 MB per job; its compilers average 1.3 GB at most, and the largest needs 4.8 GB | `build-app-wheelhouse.sh` counts 2500 MB per job for IREE; the compile governor holds the rest |
| The chain waits two minutes for the [disk watch](wsl-disk-repair.md) | A log redirect hands the caller's pipes to the detached process | The watch writes its log itself |
