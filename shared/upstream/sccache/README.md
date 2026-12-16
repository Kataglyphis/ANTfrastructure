# The hub's sccache build

mozilla's v0.21.0 breaks every emcc build, twice. This build is v0.21.0 plus the two fixes in
[`patches/`](patches/), each proposed upstream:

| Patch | Id label | Upstream | Fixes |
|---|---|---|---|
| `0001` | `iwithsysroot` | mozilla/sccache#3119 | emcc passes `-Xclang -iwithsysroot/include/fakesdl`, which the clang parser does not know, so every emcc compile is non-cacheable. |
| `0002` | `plainasm` | mozilla/sccache#3124 | sccache appends `-fdiagnostics-color=always`, which clang leaves unused on a plain `.s`; emcc builds its system libraries with `-Werror`, so every cold-cache emcc configure fails. |

The Linux images and hosts install it from the hub release (`SCCACHE_LINUX_DOWNLOAD_BASE`,
`SCCACHE_LINUX_VERSION` = `SCCACHE_BUILD_ID`); Windows keeps mozilla's zip, and runs no emcc. Linux
goes back to mozilla's release when one carries both fixes (BACKLOG). Until then Renovate watches
only the Windows pin, and the Linux pins are in `bump_versions.py`'s `MANUAL` list.

`SCCACHE_SOURCE_REV` is the `v0.21.0` tag's commit, and `SCCACHE_BUILD_ID` names the release
(`sccache-v<id>`): `<version>-<rev7>-<label>`, with one label word per patch in `git am` order.
`sccache --version` prints `0.21.0+3d067ce.iwithsysroot.plainasm`. `test-sccache-hub-build.sh`
holds the id to the rev and the patch list, and checks each fix is in its patch.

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

With `0001`, emsdk 4.0.23's emcc compiled through `EM_COMPILER_WRAPPER=<sccache>`: the object
was byte-identical to a bare compile, the second compile was a hit, and a CMake configure with
`find_package(Iconv)` had no non-cacheable call. Unpatched, every one of those was non-cacheable.
A real ORT web build (threads, simd, jsep, webgpu flavors) has not run through it yet.

With both patches, `git am` applies them on `v0.21.0`, all 750 library tests pass, and ORT Web's
wasm configure with `EM_COMPILER_WRAPPER=<sccache>` on a cold emscripten cache finds Threads and
Iconv. With `0001` alone, that configure fails both probes on the unused colour flag.

## What stays here

- `build-sccache.sh` and `sccache-release.yml`: the hub build.
- `patches/`: the two fixes, until a mozilla release carries them.
