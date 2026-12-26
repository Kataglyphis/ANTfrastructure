# The hub's sccache build

mozilla's v0.21.0 breaks every emcc build, three times. This build is v0.21.0 plus the three
fixes in [`patches/`](patches/), each proposed upstream or drafted for it:

| Patch | Id label | Upstream | Fixes |
|---|---|---|---|
| `0001` | `iwithsysroot` | mozilla/sccache#3119 | emcc passes `-Xclang -iwithsysroot/include/fakesdl`, which the clang parser does not know, so every emcc compile is non-cacheable. |
| `0002` | `plainasm` | mozilla/sccache#3124 | sccache appends `-fdiagnostics-color=always`, which clang leaves unused on a plain `.s`; emcc builds its system libraries with `-Werror`, so every cold-cache emcc configure fails. |
| `0003` | `emcc` | ours; the owner closed mozilla/sccache#3308 and #3309 | With sccache as CMake's launcher in front of em++, detection runs `em++ -E`, whose `EM_COMPILER_WRAPPER` sccache inherits the server's `SCCACHE_START_SERVER=1` and exits, so every compile fails with `Compiler not supported: ""`. The detection probes now drop the server's two start-up variables; emcc and em++ key as clang with a version naming both clang and Emscripten, `-s NAME=VALUE` is parsed, and `EMCC_CFLAGS` and `EMCC_STRICT` are hashed. |

The Linux images and hosts install it from the hub release (`SCCACHE_LINUX_DOWNLOAD_BASE`,
`SCCACHE_LINUX_VERSION` = `SCCACHE_BUILD_ID`); Windows keeps mozilla's zip, and runs no emcc. Linux
goes back to mozilla's release when one carries all three fixes (BACKLOG). Until then Renovate watches
only the Windows pin, and the Linux pins are in `bump_versions.py`'s `MANUAL` list.

`SCCACHE_SOURCE_REV` is the `v0.21.0` tag's commit, and `SCCACHE_BUILD_ID` names the release
(`sccache-v<id>`): `<version>-<rev7>-<label>`, with one label word per patch in `git am` order.
`sccache --version` prints `0.21.0+3d067ce.iwithsysroot.plainasm.emcc`. `test-sccache-hub-build.sh`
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

With all three, `git am` applies them on `v0.21.0` and all 757 library tests pass. emsdk 4.0.23's
em++ behind the launcher, with `EM_COMPILER_WRAPPER` set as the ORT Web build sets it, is detected
as em++ and caches every compile, a hit the second time; the same build on the two-patch release
failed each compile with `Compiler not supported: ""`. The layering the build uses, and the
numbers behind it, are in
[build-cache-tiers.md](../../../docs/build-cache-tiers.md#emcc-and-em-behind-the-launcher).

## What stays here

- `build-sccache.sh` and `sccache-release.yml`: the hub build.
- `patches/`: the three fixes, until a mozilla release carries them.
