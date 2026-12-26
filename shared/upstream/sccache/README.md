# The hub's sccache build

This build is mozilla's v0.23.0 plus three emcc fixes in [`patches/`](patches/). They stay ours: they help
only Emscripten, so the owner closed their upstream PRs.

| Patch | Id label | Closed PR | Without it |
|---|---|---|---|
| `0001` | `version` | mozilla/sccache#3333 | em++ is the same script in every release, so a new Emscripten can hit the old one's objects. |
| `0002` | `setting` | mozilla/sccache#3334 | `-s NAME=VALUE` reads as a second input, so the compile is never cached. |
| `0003` | `env` | mozilla/sccache#3308 | A changed `EMCC_CFLAGS` or `EMCC_STRICT` can return the old object. |

The Linux images and hosts install it from the hub release (`SCCACHE_LINUX_DOWNLOAD_BASE`,
`SCCACHE_LINUX_VERSION` = `SCCACHE_BUILD_ID`); Windows keeps mozilla's zip, and runs no emcc. Linux
has no way back to mozilla's release while it needs them. Renovate watches
only the Windows pin, and the Linux pins are in `bump_versions.py`'s `MANUAL` list.

`SCCACHE_SOURCE_REV` is the `v0.23.0` tag's commit, and `SCCACHE_BUILD_ID` names the release
(`sccache-v<id>`): `<version>-<rev7>-<label>`, with one label word per patch in `git am` order.
`sccache --version` prints `0.23.0+d574a6d.version.setting.env`. `test-sccache-hub-build.sh`
holds the id to the rev and the patch list, and checks each fix is in its patch.

Earlier patches here are in mozilla's releases: #2809 (PTX-only ptxas) since 0.20, and #3119
(`-iwithsysroot`) and #3124 (no colour flag on a plain `.s`) since 0.22.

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

On v0.23.0 with all three, x86_64: `git am` applies them and all 832 library tests pass. With emsdk
4.0.23, against a bare compile, in both cache modes: a changed Emscripten version, `EMCC_CFLAGS` or
`EMCC_STRICT` gives the right object, and `-s NAME=VALUE` hits the second time. sccache as launcher and
as `EM_COMPILER_WRAPPER` still fails every em++ compile; `sccache-launcher.sh` clears the wrapper, and
with that 32 compiles at once pass. The second Emscripten version was a modified copy of
4.0.23. A full ORT Web build has not run through this build. The layering the build uses is in
[build-cache-tiers.md](../../../docs/build-cache-tiers.md#emcc-and-em-behind-the-launcher).

## What stays here

- `build-sccache.sh` and `sccache-release.yml`: the hub build.
- `patches/`: the three fixes, re-applied at each sccache bump.
