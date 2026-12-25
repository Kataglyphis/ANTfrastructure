<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Prove a GPU package on your own machine

No hosted runner has a GPU, and the family runs no self-hosted ones. A GPU package is therefore proven by a run on
the owner's own machine. [gpu-artifact-receipts.md](gpu-artifact-receipts.md) says what a receipt binds and what it
does not prove.

## The GPU variants

[`shared/contracts/gpu-variants.json`](../shared/contracts/gpu-variants.json) lists each platform, architecture and
vendor that the family's images can build GPU packages for. A row also has the image's tag and the ONNX Runtime
provider. A variant's name is `PLATFORM-VENDOR-ARCH`, such as `linux-nvidia-x64`. Artifacts, receipts and commands use
that name.

| Caller | One fact of a variant |
| --- | --- |
| Python | `gpu_variants.variant("linux-nvidia-x64").image_tag` |
| Shell command | `python3 -I shared/python/gpu_variants.py linux-nvidia-x64 image_tag` |
| Bash | `gpu_variant_fact linux-nvidia-x64 provider`, from `linux/scripts/lib/gpu-variants.sh` |
| PowerShell | `(Get-GpuVariant -Vendor amd).provider`, from `WindowsGpuVariants.Common.psm1` |

A row says what an image can build. It promises no release: each repository names the variants it ships. Windows
packages for AMD run on DirectML there, and a repository may choose DirectML for NVIDIA too.
