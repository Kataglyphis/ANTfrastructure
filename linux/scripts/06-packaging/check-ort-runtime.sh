#!/usr/bin/env bash
# Shared native-binding transport preserves raw failures; the WebGPU gate proves registration, not a usable device.

_rt_run_python_probe() {
  local variable="$1" tag="$2" program="$3"
  shift 3
  _rt_run -e "${variable}=${program}" "$@" bash -lc "$(smoke_python_probe_command "${variable}" "${tag}")"
}

# Both probes require an OK sentinel; only GenAI may be absent from an image.
_rt_native_python_verdict() {
  local kind="$1" out="$2" rc="$3" target_arch="$4" sentinel tag
  local -A _rt_native_tags=([onnx]=ONNX-EP [genai]=GENAI-BIND)
  local -A _rt_native_names=([onnx]='onnxruntime session check' [genai]='onnxruntime-genai binding check')
  local -A _rt_native_nouns=([onnx]=provider [genai]=binding)
  local -A _rt_native_successes=([onnx]='onnxruntime executed a real graph on-target' [genai]='onnxruntime-genai native binding exercised on-target')
  local -A _rt_native_failures=([onnx]='onnxruntime InferenceSession FAILED on the generated Add graph' [genai]='onnxruntime-genai binding check FAILED')
  tag="${_rt_native_tags[${kind}]}"
  printf '%s\n' "${out}" | sed 's/^/  /'
  sentinel="$(printf '%s\n' "${out}" | grep -Eo "${tag} (OK|FAIL|SKIP|ABSENT):.*" | head -1 || true)"
  if [ -z "${sentinel}" ]; then
    fail "${_rt_native_names[${kind}]} exited ${rc} but printed NO ${tag} sentinel (${target_arch}) -- the generated program did not run; an exit 0 here means python got an EMPTY stdin, not a working ${_rt_native_nouns[${kind}]}"
  elif [ "${rc}" = 0 ]; then
    case "${sentinel}" in
      "${tag} OK:"*) pass "${_rt_native_successes[${kind}]} (${target_arch}) -- ${sentinel}" ;;
      *) fail "${_rt_native_names[${kind}]} exited 0 but reported '${sentinel}' (${target_arch}) -- a non-OK verdict must never pass" ;;
    esac
  elif [ "${rc}" = 3 ]; then
    case "${kind}" in
      onnx) fail "onnxruntime/numpy not importable in the runtime image (${target_arch}) -- the HEALTHCHECK imports onnxruntime, so this is a defect: ${sentinel}" ;;
      genai) echo "  SKIP: onnxruntime_genai not installed in this image (${target_arch}); presence is asserted by ARCH-PARITY, not here" ;;
    esac
  else
    fail "${_rt_native_failures[${kind}]} (${target_arch}, rc=${rc}): ${sentinel}"
  fi
}
# A pass needs the ONNX-EP OK: sentinel: an empty SMOKE_ONNX_PY makes `python -` exit 0 having run nothing.
check_onnx_execution_provider() {
  local image_tag="$1"
  local target_arch="$2"
    echo "--- Functional: onnxruntime InferenceSession (generated Add graph) ---"
    local out rc
    out="$(_rt_run_python_probe SMOKE_ONNX_PY ONNX-EP "$(smoke_minimal_onnx_py)" 2>&1)" \
      && rc=0 || rc=$?
    _rt_native_python_verdict onnx "${out}" "${rc}" "${target_arch}"
    echo ""
}

# Only amd64 builds the DNNL provider; the image compiles and runs the program. See docs/ort-run-paths.md#the-openmp-runtime-stays-loaded
check_ort_dnnl_from_cpp() {
  # shellcheck disable=SC2034  # _rt_run reads image_tag and target_arch by dynamic scope.
  local image_tag="$1" target_arch="$2" out rc verdict
  [ "${target_arch}" = amd64 ] || return 0
  echo "--- Functional: a C++ program computes on ONNX Runtime's DNNL provider (${target_arch}) ---"
  out="$(_rt_run_shell_probe ORT_DNNL_SH ORT-DNNL-EMPTY "$(cat "${_SCRIPT_DIR}/ort-dnnl-probe.sh")" 2>&1)" && rc=0 || rc=$?
  verdict="$(grep -E -m 1 '^ORT-DNNL (OK|SKIP|FAIL): ' <<< "${out}" || true)"
  case "${rc}:${verdict}" in
    '0:ORT-DNNL OK: '*) pass "${verdict#*OK: } (${target_arch})" ;;
    '0:ORT-DNNL SKIP: '*) echo "  SKIP: ${verdict#*SKIP: } (${target_arch})" ;;
    *) fail "ONNX Runtime's DNNL provider from C++ (${target_arch}, rc=${rc}): ${verdict:-no verdict: ${out:0:400}}" ;;
  esac
  echo ""
}

# A pass needs the GENAI-BIND sentinel in the output, not exit 0 (docs/gen1-riscv64-genai.md).
check_genai_binding() {
  local image_tag="$1"
  local target_arch="$2"
    echo "--- Functional: onnxruntime-genai native binding (GEN1) ---"
    local expect_version out rc tiny_py="${_SCRIPT_DIR}/../lib/tiny-genai-model.py" tiny_src=""
    expect_version="$(_rt_versions_env_pin ONNXRUNTIME_GENAI_VERSION)"
    if [ -s "${tiny_py}" ]; then tiny_src="$(cat "${tiny_py}")"; else fail "no tiny GenAI model generator at ${tiny_py}"; fi
    out="$(_rt_run_python_probe SMOKE_GENAI_PY GENAI-BIND "$(smoke_genai_py)" -e "GENAI_TINY_MODEL_PY=${tiny_src}" \
      -e "GENAI_EXPECT_VERSION=${expect_version}" -e "GENAI_EXPECT_ARCH=${target_arch}" 2>&1)" && rc=0 || rc=$?
    _rt_native_python_verdict genai "${out}" "${rc}" "${target_arch}"
    echo ""
}

# Globs the probe expands inside the image, so the host never matches them against its own files.
_ORT_RUN_PATH_ROOTS=('/usr/local/lib/onnxruntime-*' '/opt/venv/lib/python3*/site-packages/onnxruntime*')

# Library paths per root, NUL-separated: roots in argument order, each directory in C order.
ort_run_path_libs() {
  local root dir
  for root in "$@"; do
    for dir in ${root}; do
      find "${dir}" -type f \( -name '*.so' -o -name '*.so.*' \) -print0 2>/dev/null | LC_ALL=C sort -z -u
    done
  done
}

# The in-image program: a RUNPATH-ENTRY row per run path of each library under its root arguments, then how many it read.
ort_run_path_probe() {
  declare -f ort_run_path_libs
  cat <<'SH'
command -v readelf >/dev/null 2>&1 || { echo "RUNPATH-PROBE NO-READELF"; exit 0; }
libs=()
while IFS= read -r -d '' lib; do libs+=("${lib}"); done < <(ort_run_path_libs "$@")
[ "${#libs[@]}" -gt 0 ] || { echo "RUNPATH-PROBE DONE 0"; exit 0; }
# One readelf for every library, not one per file (minutes under qemu); it heads each readable ELF with "File:" only when given several.
LC_ALL=C readelf -dW "${libs[@]}" 2>/dev/null | awk -v one="${libs[0]}" -v total="${#libs[@]}" '
  NR == 1 && total == 1 { lib = one; n = 1 }
  /^File: / { lib = substr($0, 7); n++; next }
  /\((RUNPATH|RPATH)\).*: \[.*\]$/ {
    tag = ($0 ~ /\(RUNPATH\)/) ? "RUNPATH" : "RPATH"
    value = $0; sub(/^.*: \[/, "", value); sub(/\]$/, "", value)
    printf "RUNPATH-ENTRY\t%s\t%s\t%s\n", lib, tag, value
  }
  END { printf "RUNPATH-PROBE DONE %d\n", n }'
SH
}

# <file> <RUNPATH|RPATH> <value>: one line per entry that ld.so resolves against the working directory.
ort_run_path_findings() {
  local entry
  local -a entries=()
  case ":$3:" in *::*) printf '%s: %s [%s] has an empty entry\n' "$1" "$2" "$3" ;; esac
  IFS=: read -r -a entries <<< "$3"
  for entry in "${entries[@]}"; do
    case "${entry}" in
      "" | /* | '$ORIGIN' | '$ORIGIN/'* | '${ORIGIN}' | '${ORIGIN}/'*) ;;
      *) printf '%s: %s entry %s is relative\n' "$1" "$2" "${entry}" ;;
    esac
  done
}

# Findings for the RUNPATH-ENTRY lines of probe output on stdin, one per line.
ort_run_path_scan() {
  local tag lib kind value
  while IFS=$'\t' read -r tag lib kind value; do
    [ "${tag}" = RUNPATH-ENTRY ] || continue
    ort_run_path_findings "${lib}" "${kind}" "${value}"
  done
}

# A relative or empty run path entry makes ld.so search the working directory, so only absolute or $ORIGIN ones may ship.
check_ort_run_paths() {
  # shellcheck disable=SC2034  # _rt_run reads image_tag and target_arch by dynamic scope.
  local image_tag="$1" target_arch="$2" out tag lib kind value finding libs bad=0
  echo "--- Functional: ORT and GenAI run paths are absolute (${target_arch}) ---"
  out="$(_rt_run bash -lc "$(ort_run_path_probe)" ort-run-path "${_ORT_RUN_PATH_ROOTS[@]}" 2>&1)" || true
  libs="$(sed -n 's/^RUNPATH-PROBE DONE \([0-9][0-9]*\)$/\1/p' <<< "${out}")"
  while IFS= read -r finding; do
    fail "ORT run path (${target_arch}): ${finding}"
    bad=$((bad + 1))
  done < <(ort_run_path_scan <<< "${out}")
  if [ -z "${libs}" ]; then
    fail "ORT run-path probe printed no RUNPATH-PROBE DONE line (${target_arch}): ${out:0:400}"
  elif [ "${libs}" -eq 0 ]; then
    fail "ORT run-path probe read no library under ${_ORT_RUN_PATH_ROOTS[*]} (${target_arch})"
  elif [ "${bad}" -eq 0 ]; then
    pass "ORT run paths: ${libs} shipped ORT and GenAI libraries name only absolute or \$ORIGIN directories (${target_arch})"
  fi
  echo ""
}

# GenAI links llguidance in statically, so no libllguidance* may ship in its install.
_GENAI_INSTALL_ROOT=/usr/local/lib/onnxruntime-genai
genai_llguidance_probe() {
  cat <<'SH'
for root in "$@"; do
  [ -d "${root}" ] || continue
  echo "LLGUIDANCE-ROOT ${root}"
  find "${root}" -name 'libllguidance*' -printf 'LLGUIDANCE-SHARED %p\n' 2>/dev/null
done
echo "LLGUIDANCE-PROBE DONE"
SH
}

# An image without a GenAI install is a SKIP, as check_genai_binding's is.
check_genai_llguidance_absent() {
  # shellcheck disable=SC2034  # _rt_run reads image_tag and target_arch by dynamic scope.
  local image_tag="$1" target_arch="$2" out shared
  echo "--- Functional: GenAI install ships no shared llguidance (${target_arch}) ---"
  out="$(_rt_run bash -lc "$(genai_llguidance_probe)" llguidance-absent "${_GENAI_INSTALL_ROOT}" 2>&1)" || true
  shared="$(sed -n 's/^LLGUIDANCE-SHARED //p' <<< "${out}")"
  if ! grep -q '^LLGUIDANCE-PROBE DONE$' <<< "${out}"; then
    fail "llguidance probe printed no DONE line (${target_arch}): ${out:0:400}"
  elif [ -n "${shared}" ]; then
    fail "GenAI install ships an unused llguidance shared library (${target_arch}): ${shared//$'\n'/ }"
  elif grep -q '^LLGUIDANCE-ROOT ' <<< "${out}"; then
    pass "GenAI install ships no shared llguidance (${target_arch})"
  else
    echo "  SKIP: no GenAI install in this image (${target_arch})"
  fi
  echo ""
}

check_webgpu_factory_phase() {
  # shellcheck disable=SC2034  # _rt_run reads image_tag and target_arch by dynamic scope.
  local image_tag="$1" target_arch="$2" phase="$3" output status expected sentinels
  expected="$(_rt_versions_env_pin ONNXRUNTIME_VERSION)"
  output="$(_rt_run /opt/venv/bin/python -I /opt/scripts/03-media/final/ort_webgpu_runtime.py \
    --phase "${phase}" --source-ref "${expected}" 2>&1)" && status=0 || status=$?
  printf '%s\n' "${output}"
  sentinels="$(printf '%s\n' "${output}" | grep -c -e '^WEBGPU-FACTORY OK: ' || true)"
  if [ "${status}" = 0 ] && [ "${sentinels}" = 1 ]; then
    pass "WebGPU ${phase} factory and negative control passed (${target_arch})"
  else
    fail "WebGPU ${phase} factory failed (${target_arch}, rc=${status}): ${output}"
  fi
}

check_webgpu_factories() {
  local phase
  for phase in native gil; do
    check_webgpu_factory_phase "$1" "$2" "${phase}"
  done
}
