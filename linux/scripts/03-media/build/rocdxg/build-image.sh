#!/usr/bin/env bash
# Rebuild ROCm's WSL library with AMD's fix for a card beside processor graphics. docs/linux-amd-wsl.md#the-rebuilt-librocdxg
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ "$#" -eq 1 ] || { echo "usage: build-image.sh ROCM_ROOT" >&2; exit 2; }
rocm="$1"
source "${SCRIPT_DIR}/../../core/common.sh"
media_common_init "${SCRIPT_DIR}"
[ "${ROCDXG_ROCM_VERSION}" = "${ROCM_VERSION}" ] || {
  echo "ERROR: ROCDXG_* is for ROCm ${ROCDXG_ROCM_VERSION}, the image has ${ROCM_VERSION}. Drop the patch if that release has the fix, else re-pin" >&2
  exit 1
}
shipped="$(readlink -e "${rocm}/lib/librocdxg.so.1")" || { echo "ERROR: ${rocm}/lib/librocdxg.so.1 is missing" >&2; exit 1; }
work="$(mktemp -d)"; trap 'rm -rf "${work}"' EXIT
source_tree="${work}/rocm-systems"
interop=shared/amdgpu-windows-interop
# The repository's archive holds every ROCm library, so only the three directories are fetched.
git init --quiet "${source_tree}"
git -C "${source_tree}" remote add origin https://github.com/ROCm/rocm-systems.git
git -C "${source_tree}" sparse-checkout set projects/rocr-runtime/libhsakmt projects/rocr-runtime/runtime/hsa-runtime "${interop}/wkmi"
git -C "${source_tree}" fetch --quiet --depth 1 --filter=blob:none origin "${ROCDXG_SOURCE_COMMIT}"
git -C "${source_tree}" checkout --quiet --detach "${ROCDXG_SOURCE_COMMIT}"
bash "$(_media_find_core_dir "${SCRIPT_DIR}")/apply-patch.sh" \
  "${SCRIPT_DIR}/../../../patches/rocdxg/001-map-system-memory-on-every-gpu.patch" "${source_tree}"
# AMD keeps this archive in its data store; the .dvc file beside it names the MD5, which is the address.
wkmi="${source_tree}/${interop}/wkmi/lnx/lib/libwkmi.a"
wkmi_md5="$(sed -n 's/^- md5: //p' "${wkmi}.dvc")"
download_verified_file "https://therock-dvc.s3.amazonaws.com/rocm-systems/files/md5/${wkmi_md5:0:2}/${wkmi_md5:2}" "${ROCDXG_WKMI_SHA256}" "${wkmi}"
# Microsoft's driver interface headers, for this build only: nothing of them stays in the image.
sdk="${ROCDXG_WINDOWS_SDK_VERSION}"
download_verified_file "https://api.nuget.org/v3-flatcontainer/microsoft.windows.sdk.cpp/${sdk}/microsoft.windows.sdk.cpp.${sdk}.nupkg" \
  "${ROCDXG_WINDOWS_SDK_SHA256}" "${work}/sdk.zip"
python3 -I - "${work}/sdk.zip" "${work}/headers" <<'PY'
import sys
import zipfile
from pathlib import Path

out = Path(sys.argv[2])
out.mkdir()
with zipfile.ZipFile(sys.argv[1]) as sdk:
    for name in sdk.namelist():
        if "/shared/" in name and name.endswith(".h"):
            (out / Path(name).name).write_bytes(sdk.read(name))
PY
library="${source_tree}/projects/rocr-runtime/libhsakmt"
mv "${library}/CMakeLists_wsl.txt" "${library}/CMakeLists.txt"
# AMD's version script names a function that is not there, which lld refuses unless told.
cmake -S "${library}" -B "${work}/build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_SKIP_RPATH=ON "-DWIN_SDK=${work}/headers" \
  -DCMAKE_SHARED_LINKER_FLAGS=-Wl,--undefined-version
cmake --build "${work}/build" --parallel "${JOBS:-2}"
bash "${SCRIPT_DIR}/replace-library.sh" "${work}/build/librocdxg.so.1" "${shipped}"
