<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# An AMD card under WSL

WSL has no `/dev/kfd`. ROCm reaches the GPU through `/dev/dxg` and `librocdxg`, which `/opt/rocm` ships. Start the
`:latest-rocm` image as uid 1001 with:

```bash
--device /dev/dxg -v /usr/lib/wsl:/usr/lib/wsl:ro -e LD_LIBRARY_PATH=/usr/lib/wsl/lib
```

`ROCR_VISIBLE_DEVICES=N` leaves one GPU visible, in `rocminfo`'s order.

## What runs

| Check | Result |
| --- | --- |
| `rocminfo` | the Ryzen 9 9950X's iGPU (gfx1036) and the RX 9070 XT (gfx1201) |
| A HIP program from `hipcc`, roots set | builds and runs on gfx1036: 64 of 64 values right |
| The same, roots unset (as published) | does not link |
| The smoke's Add graph through ORT's MIGraphX EP | MIGraphX compiles and serves it, roots set or not |
| torch 2.14.1+rocm7.14 (the image then took pytorch.org's wheels) | sees the iGPU, then `hipErrorInvalidImage`: its wheels carry no gfx1036 kernels. The chain torch builds them |
| The same HIP program on the RX 9070 XT | hangs with AMD's `librocdxg`; with ours all values are right |
| The OmniAccelerANT package's detector on the RX 9070 XT | runs with every operator on MIGraphX, after a first compile of nine minutes |

## The rebuilt librocdxg

ROCm 10.2's `librocdxg` maps system memory for the first adapter only. With processor graphics as the first one, the
graphics card stops at its first copy: `GPU stall detected`, then `HSA_STATUS_ERROR_MEMORY_APERTURE_VIOLATION`. AMD
fixed it in [rocm-systems pull request 13442](https://github.com/ROCm/rocm-systems/pull/13442), after 10.2.

[`build/rocdxg/build-image.sh`](../linux/scripts/03-media/build/rocdxg/build-image.sh) rebuilds that one library from
the 10.2 source with the fix. `replace-library.sh` puts it in place only if it has the same soname and every symbol of
AMD's. The pins are `ROCDXG_*` in `versions.env`, and another `ROCM_VERSION` stops the build. Then check whether that
release has the fix: if so, drop the step, else re-pin. Native Linux goes through `/dev/kfd` instead.

ONNX Runtime lists graphics cards from `/sys`, and WSL shows no AMD card there. A package check under WSL
therefore mounts a PCI entry with the ids `rocminfo` reads from the card. The app itself uses the CPU there.
