#!/usr/bin/env bash
# Bash access to shared/contracts/gpu-variants.json. See docs/gpu-hand-receipts.md#the-gpu-variants

# gpu_variant_fact PLATFORM-VENDOR-ARCH platform|arch|vendor|image_tag|provider: prints that fact, and fails for a variant no image builds.
gpu_variant_fact() {
  python3 -I "$(dirname "${BASH_SOURCE[0]}")/../../../shared/python/gpu_variants.py" "$1" "$2"
}
