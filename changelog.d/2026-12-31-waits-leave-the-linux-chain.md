# 2026-12-31 — Three waits leave the Linux chain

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
- PyGObject's build in the amd64 image waited 134 s for the same reason: Meson found sccache on its own and asked a server that
  did not run. The step names its compiler now.
