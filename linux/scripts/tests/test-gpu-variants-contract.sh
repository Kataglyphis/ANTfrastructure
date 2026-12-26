#!/usr/bin/env bash
# shared/contracts/gpu-variants.json through its Python and Bash readers; Gpu.Variants.Tests.ps1 has the PowerShell one.
set -u
# shellcheck source=linux/scripts/tests/test-harness.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test-harness.sh"
# test-deps: shared/contracts/gpu-variants*.json shared/config/image-consumer-lanes.json shared/python/gpu_artifact_receipt.py
root="${_T_SCRIPTS}/../.."

t_case 'the contract, the receipts and the published tags name the same variants'
t_assert_ok "${PREFLIGHT_PYTHON:-python3}" -I "${root}/shared/python/tests/test_gpu_variants.py"

t_case 'Bash reads the same facts, from any directory'
# shellcheck source=linux/scripts/lib/gpu-variants.sh
source "${_T_SCRIPTS}/lib/gpu-variants.sh"
t_assert_eq 'cuda migraphx directml' \
  "$(cd / && for name in linux-nvidia-arm64 linux-amd-x64 windows-amd-x64; do gpu_variant_fact "${name}" provider; done | xargs)"
t_assert_contains "$(gpu_variant_fact linux-amd-arm64 provider 2>&1)" 'no GPU variant linux-amd-arm64'
t_assert_fails gpu_variant_fact linux-amd-arm64 provider

t_case 'the package check refuses a variant no image builds before it opens a package'
check() { bash "${_T_SCRIPTS}/06-packaging/verify-gpu-packages.sh" --lib lib --notices notices --plugin-notices texts "$@" none.deb; }
t_assert_rc 2 check amd arm64
t_assert_rc 2 check intel x64
for known in 'nvidia x86_64' 'nvidia aarch64' 'amd amd64'; do
  # shellcheck disable=SC2086 # a vendor and an architecture
  t_assert_contains "$(check ${known} 2>&1)" 'none.deb: no such package'
done
t_summary
