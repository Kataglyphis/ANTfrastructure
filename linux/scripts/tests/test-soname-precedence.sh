#!/usr/bin/env bash
# Our build must win the ld.so lookup over any distro rival; see docs/cross-build-verification.md#which-shared-library-a-consumer-actually-gets
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SMOKE="${TESTS_DIR}/../06-packaging/smoke-runtime-image.sh"
eval "$(sed -n '/^_smoke_probe_values()/,/^}/p' "${SMOKE}")"
eval "$(sed -n '/^_smoke_read_probe_records()/,/^}/p' "${SMOKE}")"
eval "$(sed -n '/^_soname_record()/,/^}/p' "${SMOKE}")"
eval "$(sed -n '/^_soname_verdicts()/,/^}/p' "${SMOKE}")"

_GST=libgstreamer-1.0.so.0

t_case "a distro copy winning the lookup FAILS"
t_assert_contains \
  "$(_soname_verdicts "SONAME ${_GST} /usr/lib/aarch64-linux-gnu/${_GST} /opt/gstreamer/lib")" \
  "BAD ${_GST}" "this is exactly what the 2026-09-01 image did"

t_case "our copy winning passes"
t_assert_contains \
  "$(_soname_verdicts "SONAME ${_GST} /opt/gstreamer/lib/${_GST} /opt/gstreamer/lib")" \
  "OK ${_GST}"

t_case "our OTHER prefix counts as ours: /usr/local, not just /opt"
# Resolving to our /usr/local ORT install is ours, not a distro win.
t_assert_contains \
  "$(_soname_verdicts "SONAME libonnxruntime.so.1 /usr/local/lib/onnxruntime-cpu/lib/libonnxruntime.so.1 /opt/opencv5/lib")" \
  "OK libonnxruntime.so.1"

t_case "ArmNN counts too, now that it ships"
t_assert_contains \
  "$(_soname_verdicts "SONAME libarmnn.so.33 /opt/armnn/lib/libarmnn.so.33 /opt/armnn/lib")" \
  "OK libarmnn.so.33"

t_case "a probe that found nothing is NONE, never a silent pass"
t_assert_contains "$(_soname_verdicts "")" "NONE"
t_assert_contains "$(_soname_verdicts "PKG numpy")" "NONE" \
  "unrelated probe lines must not look like coverage"

t_case "the probe reads /opt/gstreamer's multiarch dir (CON129), and the GCC dir past the absent trees before it"
_probe="$(eval "$(sed -n '/^_probe_elf_and_sonames()/,/^}/p' "${SMOKE}")"; _probe_elf_and_sonames)"
_sb="$(mktemp -d)"
mkdir -p "${_sb}/bin" "${_sb}/opt/gstreamer/lib/x86_64-linux-gnu"
: > "${_sb}/opt/gstreamer/lib/${_GST}"
: > "${_sb}/opt/gstreamer/lib/x86_64-linux-gnu/libgtk-4.so.1"
mkdir -p "${_sb}/opt/gcc-16.2.0/lib64"
: > "${_sb}/opt/gcc-16.2.0/lib64/libstdc++.so.6"
ln -s x86_64-linux-gnu "${_sb}/opt/gstreamer/lib/multiarch"
printf '#!/bin/sh\nprintf "\\t%%s (libc6,x86-64) => %%s\\n" %s %s libgtk-4.so.1 /usr/lib/x86_64-linux-gnu/libgtk-4.so.1 libstdc++.so.6 /usr/lib/x86_64-linux-gnu/libstdc++.so.6\n' \
  "${_GST}" "/opt/gstreamer/lib/${_GST}" > "${_sb}/bin/ldconfig"
printf '#!/bin/sh\nexit 0\n' > "${_sb}/bin/gcc"
chmod +x "${_sb}/bin/ldconfig" "${_sb}/bin/gcc"
_run_probe() { PATH="${_sb}/bin:${PATH}" bash -c "${_probe//\/opt\//${_sb}/opt/}" 2>/dev/null; }
_out="$(_soname_verdicts "$(_run_probe)")"
t_assert_contains "${_out}" "BAD libgtk-4.so.1 /usr/lib/x86_64-linux-gnu/libgtk-4.so.1" "a distro GTK 4 beating ours in the multiarch dir"
t_assert_contains "${_out}" "OK ${_GST}"
t_assert_contains "${_out}" "BAD libstdc++.so.6 /usr/lib/x86_64-linux-gnu/libstdc++.so.6" "a distro libstdc++ beating the GCC runtime dir is BAD"
rm "${_sb}/opt/gstreamer/lib/multiarch"; ln -s . "${_sb}/opt/gstreamer/lib/multiarch"
t_assert_eq "1" "$(_run_probe | grep -c "^SONAME ${_GST} ")" "a multiarch link to lib itself is read once"
rm -rf "${_sb}"

t_case "the gate is wired into the smoke run"
t_assert_contains "$(cat "${SMOKE}")" 'check_soname_precedence "${image_tag}" "${target_arch}"'

t_case "every /opt tree with a distro rival gets a 000- prefixed ld.so conf"
_conf="$(cat "${TESTS_DIR}/../03-media/runtime/configure-runtime.sh")"
for _t in gstreamer ffmpeg opencv libcamera armnn gcc; do
  t_assert_contains "${_conf}" "000-${_t}.conf" "${_t} must sort before the multiarch dir"
done

t_case "tensorrt.conf names TensorRT's lib dir only where a TensorRT build put one (CON31)"
_cr="${TESTS_DIR}/../03-media/runtime/configure-runtime.sh"
_fns="$(t_fn_src "${_cr}" write_conf)"$'\n'"$(t_fn_src "${_cr}" write_tensorrt_conf)" || exit 1
_trt="$(mktemp -d)"
mkdir -p "${_trt}/with/lib"; printf 'stale\n' > "${_trt}/old.conf"
TENSORRT_HOME="${_trt}/with" bash -c "${_fns}"$'\n''write_tensorrt_conf "$1"' _ "${_trt}/with.conf"
t_assert_eq "${_trt}/with/lib" "$(cat "${_trt}/with.conf")"
TENSORRT_HOME="${_trt}/none" bash -c "${_fns}"$'\n''write_tensorrt_conf "$1"' _ "${_trt}/old.conf"
t_assert_fails test -e "${_trt}/old.conf"
t_assert_contains "${_conf}" "  write_tensorrt_conf" "the nvidia branch calls it"
rm -rf "${_trt}"

t_case "ArmNN + ACL actually reach the package image"
_pkg="$(cat "${TESTS_DIR}/../../Dockerfile.package")"
t_assert_contains "${_pkg}" "artifact-source /opt/armnn /opt/armnn" \
  "they were built and dropped here until 2026-09-01"
t_assert_contains "${_pkg}" "artifact-source /opt/acl /opt/acl"

t_summary
