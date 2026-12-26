#!/usr/bin/env bash
# Stand-in GPU packages for the suites of verify-gpu-packages.sh, here and in the repositories that call it. See docs/linux-gpu-package-checks.md#test-your-layout
# shellcheck source=linux/scripts/tests/test-harness.sh
source "$(dirname "${BASH_SOURCE[0]}")/test-harness.sh"
t_skip_unless 'dpkg-deb, which builds the DEB' command -v dpkg-deb
GPU_FIXTURE="$(realpath -e -- "$(t_mktemp -d)")"

# What a suite says about its product: the application's directory in each format, the files, the DEB's fields, the cores and the programs.
declare -A GPU_FIXTURE_AT=([tar]=app [deb]=opt/app [appimage]=usr/lib/app)
declare -A GPU_FIXTURE_FILE=([tar]=app.tar.gz [deb]=app.deb [appimage]=app.AppImage)
declare -A GPU_FIXTURE_DEB=([Package]=app [Version]=1.0 [Architecture]=amd64)
declare -A GPU_FIXTURE_PLACE=([lib]=lib [notices]=licenses/onnxruntime [plugin]=licenses/onnxruntime-ep-amdgpu [models]=models)
GPU_FIXTURE_CORES=(libonnxruntime.so.1) GPU_FIXTURE_PROGRAMS=() GPU_FIXTURE_FORMATS=(tar deb appimage)

# gpu_fixture_library FILE: an ELF header and the file's name, so no two libraries have the same bytes.
gpu_fixture_library() {
  t_fake_elf "$1" 62
  printf '%s\n' "${1##*/}" >> "$1"
}

# gpu_fixture_wheel: packs image/onnxruntime as the image's one chain wheel.
gpu_fixture_wheel() {
  python3 - "${GPU_FIXTURE}/image" <<'PY'
import sys
import zipfile
from pathlib import Path

image = Path(sys.argv[1])
with zipfile.ZipFile(image / "wheels/onnxruntime_fixture-1.whl", "w") as wheel:
    for path in filter(Path.is_file, (image / "onnxruntime").rglob("*")):
        wheel.write(path, path.relative_to(image))
PY
}

# gpu_fixture_start: the image's side, which every check reads: the wheel, AMD's plugin, and the models with their lock.
gpu_fixture_start() {
  local image="${GPU_FIXTURE}/image" name
  mkdir -p "${image}/onnxruntime/capi" "${image}/wheels" "${image}/plugin/lib" "${image}/plugin/licenses/fmt" "${GPU_FIXTURE}/models" "${GPU_FIXTURE}/packages"
  printf 'license\n' > "${image}/onnxruntime/LICENSE"
  printf 'notices\n' > "${image}/onnxruntime/ThirdPartyNotices.txt"
  for name in libonnxruntime.so.1 libonnxruntime_providers_shared.so libonnxruntime_providers_cuda.so; do
    gpu_fixture_library "${image}/onnxruntime/capi/${name}"
  done
  gpu_fixture_wheel
  gpu_fixture_library "${image}/plugin/lib/libmigraphx-ep.so"
  printf 'plugin text\n' > "${image}/plugin/licenses/fmt/LICENSE"
  printf 'plugin provenance\n' > "${image}/plugin/provenance.txt"
  for name in detector.onnx detector.LICENSE detector.NOTICE; do
    printf 'fixture %s\n' "${name}" > "${GPU_FIXTURE}/models/${name}"
    printf '%s  %s  https://example.invalid/%s\n' "$(sha256sum < "${GPU_FIXTURE}/models/${name}" | cut -d' ' -f1)" "${name}" "${name}"
  done > "${GPU_FIXTURE}/models.lock"
  export ORT_CHAIN_WHEEL_DIR="${image}/wheels" ORT_AMDGPU_EP_ROOT="${image}/plugin"
}

# gpu_fixture_repo ROOT LOCK: GPU_FIXTURE/repo, a copy of the repository's scripts/linux with this hub and, at LOCK, the fixture's lock.
gpu_fixture_repo() {
  local repo="${GPU_FIXTURE}/repo"
  mkdir -p "${repo}/scripts" "${repo}/third_party" "$(dirname -- "${repo}/$2")"
  cp -R "$1/scripts/linux" "${repo}/scripts/"
  cp "${GPU_FIXTURE}/models.lock" "${repo}/$2"
  ln -s "$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)" "${repo}/third_party/ANTfrastructure"
  # Exported by a caller, these would lead the copy back to the real repository.
  unset ANTFRASTRUCTURE_DIR KATAGLYPHIS_REPO_ROOT
}

# gpu_fixture_app nvidia|amd: a correct application directory, GPU_FIXTURE/app, in the suite's layout.
gpu_fixture_app() {
  local app="${GPU_FIXTURE}/app" image="${GPU_FIXTURE}/image" core place program
  rm -rf -- "${app}"
  for place in lib notices models; do mkdir -p "${app}/${GPU_FIXTURE_PLACE[${place}]}"; done
  cp "${image}/onnxruntime/LICENSE" "${image}/onnxruntime/ThirdPartyNotices.txt" "${app}/${GPU_FIXTURE_PLACE[notices]}/"
  cp "${GPU_FIXTURE}/models/"* "${app}/${GPU_FIXTURE_PLACE[models]}/"
  for core in "${GPU_FIXTURE_CORES[@]}"; do cp "${image}/onnxruntime/capi/libonnxruntime.so.1" "${app}/${GPU_FIXTURE_PLACE[lib]}/${core}"; done
  for program in "${GPU_FIXTURE_PROGRAMS[@]}"; do
    mkdir -p "$(dirname -- "${app}/${program}")"
    printf '#!/bin/sh\n: %s\n' "${program}" > "${app}/${program}"
    chmod +x "${app}/${program}"
  done
  if [ "$1" = nvidia ]; then cp "${image}/onnxruntime/capi/"libonnxruntime_providers_* "${app}/${GPU_FIXTURE_PLACE[lib]}/"; return; fi
  cp "${image}/plugin/lib/libmigraphx-ep.so" "${image}/onnxruntime/capi/libonnxruntime.so.1" "${app}/${GPU_FIXTURE_PLACE[lib]}/"
  mkdir -p "${app}/${GPU_FIXTURE_PLACE[plugin]}"
  cp -R "${image}/plugin/licenses" "${image}/plugin/provenance.txt" "${app}/${GPU_FIXTURE_PLACE[plugin]}/"
}

# gpu_fixture_pack FORMAT [FIELD=VALUE...]: packs the application as that format's package; the pairs change the DEB's fields.
gpu_fixture_pack() {
  local format="$1" tree="${GPU_FIXTURE}/tree" package="${GPU_FIXTURE}/packages/${GPU_FIXTURE_FILE[$1]}" field
  local -A control=()
  shift
  rm -rf -- "${tree}"
  mkdir -p "${tree}/${GPU_FIXTURE_AT[${format}]}"
  cp -a "${GPU_FIXTURE}/app/." "${tree}/${GPU_FIXTURE_AT[${format}]}/"
  case "${format}" in
    tar) tar -czf "${package}" -C "${tree}" . ;;
    deb)
      for field in "${!GPU_FIXTURE_DEB[@]}"; do control["${field}"]="${GPU_FIXTURE_DEB[${field}]}"; done
      for field in "$@"; do control["${field%%=*}"]="${field#*=}"; done
      mkdir "${tree}/DEBIAN"
      { for field in "${!control[@]}"; do printf '%s: %s\n' "${field}" "${control[${field}]}"; done
        printf 'Maintainer: Test <test@example.invalid>\nDescription: fixture\n'; } > "${tree}/DEBIAN/control"
      dpkg-deb --root-owner-group --build "${tree}" "${package}" >/dev/null ;;
    appimage)
      # One file, as the real thing is: a script that unpacks what follows its fourth line.
      cat > "${package}" <<'IMAGE'
#!/usr/bin/env bash
[ "$*" = --appimage-extract ] && mkdir squashfs-root || exit 9
tail -n +5 "$0" | tar -xzf - -C squashfs-root
exit
IMAGE
      tar -czf - -C "${tree}" . >> "${package}"
      chmod +x "${package}" ;;
  esac
}

# gpu_fixture_packages nvidia|amd: a correct application in every format.
gpu_fixture_packages() {
  local format
  gpu_fixture_app "$1"
  for format in "${!GPU_FIXTURE_AT[@]}"; do gpu_fixture_pack "${format}"; done
}

# gpu_fixture_refused REASON COMMAND...: COMMAND changes the application; each format alone is packed from that, and the suite's check must refuse it by name for that reason.
gpu_fixture_refused() {
  local reason="$1" format output
  shift
  for format in "${GPU_FIXTURE_FORMATS[@]}"; do
    cp -a "${GPU_FIXTURE}/app" "${GPU_FIXTURE}/kept"
    "$@"
    gpu_fixture_pack "${format}"
    rm -rf -- "${GPU_FIXTURE}/app"
    mv -- "${GPU_FIXTURE}/kept" "${GPU_FIXTURE}/app"
    if output="$(check 2>&1)"; then t_assert_eq refused "passed: ${format} after $*"; fi
    t_assert_contains "${output}" "${reason}"
    t_assert_contains "${output##*check failed: }" "/${GPU_FIXTURE_FILE[${format}]}"
    gpu_fixture_pack "${format}"
  done
}

# gpu_fixture_changed FILE: another text, below the application.
gpu_fixture_changed() { printf 'changed\n' >> "${GPU_FIXTURE}/app/$1"; }

# gpu_fixture_places_count nvidia|amd: the complete packages pass, and one changed file in each place of the layout is refused in each of GPU_FIXTURE_FORMATS.
gpu_fixture_places_count() {
  local program
  gpu_fixture_packages "$1"
  t_assert_ok check
  gpu_fixture_refused 'licenses/onnxruntime/LICENSE' gpu_fixture_changed "${GPU_FIXTURE_PLACE[notices]}/LICENSE"
  gpu_fixture_refused 'locked file is missing, linked or changed' gpu_fixture_changed "${GPU_FIXTURE_PLACE[models]}/detector.NOTICE"
  for program in "${GPU_FIXTURE_PROGRAMS[@]}"; do
    gpu_fixture_refused 'nonexecutable packaged program' chmod -x "${GPU_FIXTURE}/app/${program}"
  done
  case "$1" in
    nvidia) gpu_fixture_refused 'expected one wheel' gpu_fixture_changed "${GPU_FIXTURE_PLACE[lib]}/libonnxruntime_providers_cuda.so" ;;
    amd)
      gpu_fixture_refused "is not the image's" gpu_fixture_changed "${GPU_FIXTURE_PLACE[lib]}/libmigraphx-ep.so"
      gpu_fixture_refused "is not the plugin root's" gpu_fixture_changed "${GPU_FIXTURE_PLACE[plugin]}/licenses/fmt/LICENSE" ;;
  esac
}
