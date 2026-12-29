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
AMD's. The pins are `ROCDXG_*` in `versions.env`, and another `ROCM_VERSION` stops the build. At a later
release, verify the fix and drop the step and pins only after a clean WSL multi-adapter copy/runtime A/B;
otherwise re-pin. Native Linux goes through `/dev/kfd` instead.

### An image without the fix

`linux/scripts/build-rocdxg.sh NEW_DIR` builds the same library out of a published image. Mount it over the old one
with `-v NEW_DIR/librocdxg.so.1:/opt/rocm/lib/librocdxg.so.1:ro`: ROCm finds it by its run path, so
`LD_LIBRARY_PATH` does not replace it. AMD's nightly library of a later ROCm is no substitute; the one of 10.4 crashes
on 10.2.

## A false hang after a pause

ROCm 10.2's `librocdxg` watches for 30 seconds without progress, and it counts the time in which the queue was empty.
The first kernel of over 0.1 seconds after such a pause then ends the program: `GPU stall detected`, with a write
index just ahead of the read index. A model that compiles between two kernels meets this now and then. Measured on an
RX 9070 XT: a pause of 35 seconds before a kernel of half a second failed two times out of two.

Set `ROCR_DISABLE_WAIT_TIMEOUT=1`, AMD's own switch; with it both runs passed. A real hang then needs a limit of its
own, such as `timeout`. AMD fixed the watch in
[rocm-systems pull request 15432](https://github.com/ROCm/rocm-systems/pull/15432), after 10.2.

## ONNX Runtime under WSL

ONNX Runtime lists graphics cards from `/sys`, and WSL shows no AMD card there. [The hand command](gpu-hand-receipts.md#under-wsl)
therefore mounts a PCI entry with the ids `rocminfo` reads from the card. The app itself uses the CPU there.

A first MIGraphX compile takes minutes and looks like a hang. It works as long as `/root/.cache/comgr` grows.
