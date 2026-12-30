#!/usr/bin/env bash
# smoke-web-engines.sh: the container it starts, the arches it skips, and what a browser run must answer. See docs/web-ai-runtimes.md#the-image-gate
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SUBJECT="${TESTS_DIR}/../06-packaging/smoke-web-engines.sh"
t_private_tmpdir
w="$(t_mktemp -d)"

mkdir -p "${w}/bin"
printf '#!/bin/sh\necho "nerdctl $*"\n' > "${w}/bin/nerdctl"
printf '#!/bin/sh\nprintf "%%s\\n" "$*" >> "${ASKED}"\ncase "$*" in *"${BROKEN:-no such script}"*) exit 1 ;; esac\n' > "${w}/bin/python3"
# Answers like a healthy image, less the text DROP names; FAIL names the run that exits 1.
cat > "${w}/bin/node" <<'SH'
#!/bin/sh
case "$*" in *--plain*) name=plain ;; *"--browser webnn"*) name=webnn ;; *"--browser webgpu"*) name=webgpu ;; *) name=isolated ;; esac
printf '%s\n' "$*" >> "${ASKED}"
case "${name}" in
  isolated) printf '%s\n' 'opencv/cpu: computes (cpu, threads)' 'litert/cpu: computes (wasm, litert_wasm_threaded_internal)' 'ort/auto: computes (wasm, cpu)' 'iree/cpu: computes (cpu, threads)' 'litert/npu: no-webnn' ;;
  plain) printf '%s\n' 'opencv/cpu: computes (cpu, simd)' 'litert/cpu: computes (wasm, litert_wasm_internal)' 'iree/cpu: computes (cpu, simd)' ;;
  webnn) printf '%s\n' 'ort/npu: computes (webnn, jspi)' 'litert/npu: computes (webnn, x)' ;;
  webgpu) printf '%s\n' 'iree/gpu: computes (webgpu, simd)' ;;
esac | grep -vF -e "${DROP:-no such text}"
[ "${name}" != "${FAIL:-}" ]
SH
chmod +x "${w}"/bin/*

_inside() { : > "${w}/asked"; PATH="${w}/bin:${PATH}" ASKED="${w}/asked" bash "${SUBJECT}" --inside 2>&1; echo "RC=$?"; }

t_case "amd64 starts the image offline, with the hub's scripts read-only"
out="$(NERDCTL_BIN="${w}/bin/nerdctl" bash "${SUBJECT}" example:latest-amd64 amd64)"
for text in "--platform linux/amd64 --network none" "/linux/scripts:/gate/linux/scripts:ro" "/shared/web/javascript:/gate/shared/web/javascript:ro" \
  "example:latest-amd64 bash /gate/linux/scripts/06-packaging/smoke-web-engines.sh --inside"; do
  t_assert_contains "${out}" "${text}"
done

t_case "an arch without Chrome for Testing starts nothing and says so"
for arch in arm64 riscv64; do
  t_assert_eq "[web-engines] ${arch}: skipped, this image has no Chrome for Testing" "$(NERDCTL_BIN="${w}/bin/nerdctl" bash "${SUBJECT}" example:latest "${arch}")"
done

t_case "four healthy browser runs pass, and each names the engines it needs"
out="$(_inside)"
t_assert_contains "${out}" "RC=0"
t_assert_contains "$(cat "${w}/asked")" "--require ort/auto,ort/cpu,opencv/cpu,litert/cpu,iree/cpu"
t_assert_contains "$(cat "${w}/asked")" "--plain --require ort/cpu,opencv/cpu,litert/cpu,iree/cpu"
t_assert_contains "$(cat "${w}/asked")" "--browser webnn --require ort/npu,litert/npu"
t_assert_contains "$(cat "${w}/asked")" "--browser webgpu --require iree/gpu"

t_case "a red browser run fails the gate, whichever it is, and prints its report"
for name in isolated plain webnn webgpu; do
  out="$(FAIL="${name}" _inside)"
  t_assert_contains "${out}" "RC=1" "${name}"
  t_assert_contains "${out}" "[web-engines] ${name}: " "${name}"
done

t_case "the image's own compiler makes the IREE module, and one that does not compile is red"
t_assert_contains "$(cat "${w}/asked")" "/lib/compile-iree-web.py "
t_assert_grep "${w}/asked" 'lib/iree-web-probe.mlir --out [^ ]*/iree$'
t_assert_eq 4 "$(_inside > /dev/null; grep -c -e '--iree-models [^ ]*/iree ' "${w}/asked")" "each run gets the compiled modules"
for name in compile-iree-web stage-web-engines; do
  t_assert_contains "$(BROKEN="${name}" _inside)" "RC=1" "${name}"
done

t_case "a run that passes on another build than it must is red"
out="$(DROP="(cpu, threads)" _inside)"
t_assert_contains "${out}" "RC=1"
t_assert_contains "${out}" "isolated: missing 'opencv/cpu: computes (cpu, threads)'"

t_summary
