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

## Prove the bytes before the upload

A build that checks its own Linux packages can prove that it uploads the very bytes it checked. There is no artifact
id yet, so this proof is not a receipt, and no receipt check accepts it. Run three steps of
`shared/python/gpu_producer_proof.py`, inside the image or outside:

```bash
proof=third_party/ANTfrastructure/shared/python/gpu_producer_proof.py
python3 -I "$proof" capture build before.json                      # right after the packages are made
bash scripts/linux/verify-gpu-packages.sh build "$GPU_VENDOR" "$GPU_ARCH"
python3 -I "$proof" seal build proof.json --before before.json     # the checks changed nothing
python3 -I "$proof" verify build proof.json                        # still the same, just before the upload
```

The directory needs one DEB, one tarball and one AppImage, and may hold other build output. The proof belongs to one
commit, run attempt and variant, read from `GITHUB_*`, `GPU_VENDOR` and `GPU_ARCH`. It is never overwritten.
