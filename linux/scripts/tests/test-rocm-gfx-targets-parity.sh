#!/usr/bin/env bash
# ROCM_GFX_TARGETS reads the same on both lanes: the Linux torch build's check and Windows' Get-RocmGpuTargetList agree on every input, and each lane's ARG default is the pin. Needs pwsh.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: windows/scripts/modules/*.psm1
ROOT="${TESTS_DIR}/../../.."
DRIVER="${1:-${ROOT}/linux/scripts/05-frameworks/torch/build-torch-rocm-wheels.sh}"
PSM="${2:-${ROOT}/windows/scripts/modules/WindowsMigraphx.Common.psm1}"
t_skip_unless "pwsh, for the Windows half" command -v pwsh
eval "$(t_fn_src "${DRIVER}" rocm_gfx_targets_valid)" || exit 1
PIN="$(sed -n 's/^ROCM_GFX_TARGETS="\(.*\)"$/\1/p' "${ROOT}/linux/scripts/01-core/versions.env")"

t_case "the pin is RDNA4 and the RDNA2 iGPU, and both lanes accept it"
t_assert_eq "gfx1200;gfx1201;gfx1036" "${PIN}"
t_assert_ok rocm_gfx_targets_valid "${PIN}"

INPUTS=("${PIN}" gfx1201 "gfx1200;gfx1201" "" gfx120X-all "gfx1200,gfx1201" "gfx1200;gfx1200" "GFX1201" "gfx1201;" ";gfx1201" "gfx1201 ;gfx1200" "gfx90a;gfx942")
t_case "bash and PowerShell give the same verdict on every input"
_bash=""
for _in in "${INPUTS[@]}"; do
  if rocm_gfx_targets_valid "${_in}"; then _bash+="ok "; else _bash+="no "; fi
done
t_assert_eq "ok ok ok no no no no no no no no ok " "${_bash}" "the Linux verdicts"
_ps1="$(t_mktemp -d)/verdicts.ps1"
printf '%s\n' 'Import-Module $args[0] -Force' \
  '$out = foreach ($t in $args[1..($args.Count - 1)]) { try { $null = Get-RocmGpuTargetList -Targets $t; "ok" } catch { "no" } }' \
  '($out -join " ") + " "' > "${_ps1}"
t_assert_eq "${_bash}" "$(pwsh -NoProfile -NonInteractive -File "${_ps1}" "${PSM}" "${INPUTS[@]}" 2>&1)" "Get-RocmGpuTargetList"

t_case "every Dockerfile that compiles for or installs ROCm for AMD GPUs defaults ROCM_GFX_TARGETS to the pin"
for _df in windows/Dockerfile.rocm windows/Dockerfile.torch windows/Dockerfile.rocm-migraphx windows/Dockerfile.rocm-llama; do
  t_assert_eq "ARG ROCM_GFX_TARGETS=\"${PIN}\"" "$(grep -e '^ARG ROCM_GFX_TARGETS=' "${ROOT}/${_df}" | sort -u)" "${_df}"
done

t_summary
