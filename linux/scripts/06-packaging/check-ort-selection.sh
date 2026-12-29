#!/usr/bin/env bash
# CON196: a program linked in the image loads the ONNX Runtime that ort-select.sh picked, and an absent provider is refused. docs/linux-gpu-package-checks.md#choose-the-onnx-runtime

# Sourced by check-gpu-runtime.sh; sets no shell options.

# The in-image probe: one ORTSEL line per fact and provider. dlopen loads the provider, as registering it needs the GPU.
ort_selection_probe_script() {
  cat <<'PROBE'
set -uo pipefail
w="$(mktemp -d)"
cat > "${w}/p.c" <<'C'
#include <dlfcn.h>
#include <onnxruntime_c_api.h>
#include <stdio.h>
#include <string.h>
int main(int argc, char **argv) {
  const OrtApi *api = OrtGetApiBase()->GetApi(ORT_API_VERSION);
  OrtEnv *env = NULL;
  if (!api || api->CreateEnv(ORT_LOGGING_LEVEL_ERROR, "probe", &env)) { puts("ERROR ONNX Runtime made no environment"); return 1; }
  // The CUDA provider needs the driver's libcuda; without a GPU the SDK's stub answers to that soname.
  if (!dlopen("libcuda.so.1", RTLD_NOW)) dlopen("/usr/local/cuda/lib64/stubs/libcuda.so", RTLD_NOW);
  if (argc > 1 && !dlopen(argv[1], RTLD_NOW)) { printf("ERROR %s\n", dlerror()); return 1; }
  char line[4096], last[4096] = "";
  FILE *maps = fopen("/proc/self/maps", "r");
  while (maps && fgets(line, sizeof line, maps)) {
    char *path = strchr(line, '/');
    if (!path || !strcmp(path, last)) continue;
    strcpy(last, path);
    if (strstr(path, "/libonnxruntime.so")) printf("CORE %s", path);
    if (argc > 1 && !strncmp(path, argv[1], strlen(argv[1]))) printf("PROVIDER %s", path);
  }
  return 0;
}
C
for p in cpu cuda migraphx; do
  (
    source /opt/scripts/packaging/ort-select.sh "${p}" 2> "${w}/refused" || { echo "REFUSED $(head -1 "${w}/refused")"; exit; }
    if ! gcc "${w}/p.c" -I"${ORT_LIB_LOCATION}/../include" -L"${ORT_LIB_LOCATION}" -lonnxruntime -ldl -o "${w}/${p}" 2> "${w}/link"; then
      echo "ERROR does not link: $(grep -m1 -i error "${w}/link")"; exit
    fi
    echo "LIB ${ORT_LIB_LOCATION}"
    timeout 60 "${w}/${p}" ${ORT_PROVIDER_LIBRARY:+"${ORT_PROVIDER_LIBRARY}"} 2>&1 || echo "ERROR exit $?"
  ) | sed "s/^/ORTSEL ${p} /"
done
PROBE
}

# <probe> <provider> <key>: the values, one per line.
_ortsel() { printf '%s\n' "$1" | sed -n "s/^ORTSEL $2 $3 //p" | LC_ALL=C sort -u; }

# <probe> <provider> <lib-dir> <provider-library or ->: the requested core alone, from its own directory, and the provider beside it.
_ort_selection_shipped_verdict() {
  local probe="$1" p="$2" lib="$3" ep="$4" error cores
  error="$(_ortsel "${probe}" "${p}" '\(ERROR\|REFUSED\)' | head -1)"
  [ -z "${error}" ] || { echo "BAD ONNX Runtime for ${p}: ${error}"; return 0; }
  [ "$(_ortsel "${probe}" "${p}" LIB)" = "${lib}" ] || { echo "BAD ort-select.sh gives '$(_ortsel "${probe}" "${p}" LIB)' for ${p}, not ${lib}"; return 0; }
  cores="$(_ortsel "${probe}" "${p}" CORE)"
  case "${cores}" in
    ""|*$'\n'*) echo "BAD a program for ${p} loads $(printf '%s' "${cores}" | grep -c .) ONNX Runtime cores: ${cores//$'\n'/ }"; return 0 ;;
    "${lib}"/*) ;;
    *) echo "BAD a program for ${p} loads the foreign ONNX Runtime ${cores}, not one from ${lib}"; return 0 ;;
  esac
  if [ "${ep}" != - ] && [ "$(_ortsel "${probe}" "${p}" PROVIDER)" != "${ep}" ]; then
    echo "BAD a program for ${p} does not load ${ep}"; return 0
  fi
  echo "OK a program linked for ${p} loads ${cores} alone$([ "${ep}" = - ] || printf ', with %s' "${ep##*/}")"
}

# <probe> <provider>: a provider the image does not ship is refused by name.
_ort_selection_absent_verdict() {
  case "$(_ortsel "$1" "$2" REFUSED)" in
    *"'$2' needs "*) echo "OK ort-select.sh refuses ${2}, which this image does not ship" ;;
    *) echo "BAD ort-select.sh does not refuse ${2}, which this image does not ship" ;;
  esac
}

# <probe> <ENABLE_NVIDIA> <ENABLE_AMD>
ort_selection_verdict() {
  local root=/usr/local/lib
  _ort_selection_shipped_verdict "$1" cpu "${root}/onnxruntime-cpu/lib" -
  if [ "$2" = true ]; then
    _ort_selection_shipped_verdict "$1" cuda "${root}/onnxruntime-gpu/lib" "${root}/onnxruntime-gpu/lib/libonnxruntime_providers_cuda.so"
  else _ort_selection_absent_verdict "$1" cuda; fi
  if [ "$3" = true ]; then
    _ort_selection_shipped_verdict "$1" migraphx "${root}/onnxruntime-cpu/lib" "${root}/onnxruntime-ep-amdgpu/lib/libmigraphx-ep.so"
  else _ort_selection_absent_verdict "$1" migraphx; fi
}
