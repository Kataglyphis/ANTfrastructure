# The hub's sccache build

Nothing installs this build now. Both lanes used to, because no mozilla release carried both
fixes below. v0.20.1 carries both, so `versions.env` pins mozilla's release again:

| Bug | Effect here | Fix |
|---|---|---|
| mozilla/sccache#2862: a PTX-only gencode (`code=compute_90`) fails with `Missing "cubin" file output` | ORT's `-virtual` targets, and every CUDA compile on a Blackwell arch list, had to run nvcc bare | mozilla/sccache#2809, merged 2026-11-02, in [`patches/`](patches/) |
| clang-cl C++20 named modules: an importer's cache key ignored the interfaces it imports, so sccache served stale objects | no Windows lane could keep its cache across CI runs | mozilla/sccache#2876, merged 2026-10-17 into `main` |

`SCCACHE_SOURCE_REV` (upstream `main` at #2876's merge) and `SCCACHE_BUILD_ID` named this build's
source and release. Its `sccache --version` printed `0.19.0+965c019.pr2809`.

## Building

```bash
bash shared/upstream/sccache/build-sccache.sh x86_64-unknown-linux-musl dist
```

[`sccache-release.yml`](../../../.github/workflows/sccache-release.yml) runs that for
x86_64, aarch64 and riscv64gc musl, in the musl cross containers upstream's own release uses,
pinned by digest, and for `x86_64-pc-windows-msvc`. It publishes the archives and a
`SHA256SUMS`, never as the hub's latest release. The asset names and layout are upstream's
(`sccache-v<id>-<target>.tar.gz` holding `sccache-v<id>-<target>/sccache`). The installers
therefore only change their download base and version.

## Verified (2026-10-17, CUDA 13.2, an RTX 2080)

- Unpatched `main` reproduces #2862 on Linux: `compute_80` passes, a PTX-only `compute_90`
  fails with the issue's message.
- With the patch, a kernel with an `__CUDA_ARCH__`-guarded template and a `-D`-guarded one
  was compiled for `sm_75`, `sm_86` and PTX `compute_90`: once bare, once cold (14 misses),
  once warm (14 of 14 hits). The cached objects' host symbols (`nm`), SASS and PTX were
  identical to the bare build's. The objects linked, and the kernels gave the right results
  on the GPU. That was the failure shape of 2026-08-10: missing instantiations, visible
  only at link time.

## Verified on Windows (2026-11-06, CUDA 13.4, the nvidia toolchain image)

`sccache 0.19.0+965c019.pr2809` compiled a kernel for `sm_86` plus PTX-only `compute_120`
(`-gencode arch=compute_120,code=compute_120`, the shape of ORT's `120-virtual`) without
`Missing "cubin" file output`. The warm rerun took 5 of 5 cacheable steps from the cache, 2 of
them PTX; the 2 ptxas verification passes ran uncached, as the patch intends. ORT's
`onnxruntime_providers_cuda_llm` therefore keeps the launcher since then.

## What stays here

- `build-sccache.sh` and `sccache-release.yml`: the hub build, still buildable, installed by nothing.
- `patches/`: #2809 as a patch, redundant with 0.20.x.

Delete them when the consumer inventory names neither (AGENTS.md § Contributing reusable work here).
