# The hub's sccache build

mozilla's v0.21.0 refuses every emcc compile: emcc passes `-Xclang -iwithsysroot/include/fakesdl`,
and sccache's clang parser does not know `-iwithsysroot`, so the call is non-cacheable. This build
is v0.21.0 plus the one-line fix in [`patches/`](patches/), proposed upstream to mozilla/sccache. The
Linux images and hosts install it from the hub release (`SCCACHE_LINUX_DOWNLOAD_BASE`,
`SCCACHE_LINUX_VERSION` = `SCCACHE_BUILD_ID`); Windows keeps mozilla's zip. Linux goes back to
mozilla's release when one carries the fix (BACKLOG). Until then Renovate watches only the Windows pin,
and the Linux pins are in `bump_versions.py`'s `MANUAL` list.

`SCCACHE_SOURCE_REV` is the `v0.21.0` tag's commit, and `SCCACHE_BUILD_ID` names the release
(`sccache-v<id>`). `sccache --version` prints `0.21.0+3d067ce.iwithsysroot`.
`test-sccache-hub-build.sh` holds the id to the rev and the flag to the cache key.

Earlier patches here (#2809, the PTX-only ptxas fix) are in mozilla's releases since 0.20.

## Building

```bash
bash shared/upstream/sccache/build-sccache.sh x86_64-unknown-linux-musl dist
```

[`sccache-release.yml`](../../../.github/workflows/sccache-release.yml) runs that for
x86_64, aarch64 and riscv64gc musl, in the musl cross containers upstream's own release uses,
pinned by digest, and for `x86_64-pc-windows-msvc`. It publishes the archives and a
`SHA256SUMS`, never as the hub's latest release. The asset names and layout are upstream's
(`sccache-v<id>-<target>.tar.gz` holding `sccache-v<id>-<target>/sccache`). The installers
therefore change only their download base and version.

## Verified

With the patch, emsdk 4.0.23's emcc compiled through `EM_COMPILER_WRAPPER=<sccache>`: the object
was byte-identical to a bare compile, the second compile was a hit, and a CMake configure with
`find_package(Iconv)` had no non-cacheable call. Unpatched, every one of those was non-cacheable.
A real ORT web build (threads, simd, jsep, webgpu flavors) has not run through it yet.

## What stays here

- `build-sccache.sh` and `sccache-release.yml`: the hub build.
- `patches/`: the `-iwithsysroot` fix, until a mozilla release carries it.
