#!/usr/bin/env bash
# lib/slang-compile.sh's combined-WGSL emit with a fake slangc; see docs/slang-shader-compilation.md#the-combined-emit-outcomes
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
LIB="${TESTS_DIR}/../lib/slang-compile.sh"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT
mkdir -p "${_work}/shaders/common" "${_work}/bin" "${_work}/crate"
printf 'void main() {}\n' > "${_work}/shaders/main.slang"

cat > "${_work}/bin/slangc" <<'FAKE'
#!/usr/bin/env bash
[ "${1:-}" = "-version" ] && { printf '%s\n' "${FAKE_SLANGC_VERSION}"; exit 0; }
_out=""
while [ $# -gt 0 ]; do
  case "$1" in -o) _out="$2"; shift 2 ;; *) shift ;; esac
done
[ "${FAKE_SLANGC_RC:-0}" -ne 0 ] && exit "${FAKE_SLANGC_RC}"
# Waits until FAKE_SLANGC_TOGETHER of them run, so a driver that starts one at a time fails here.
if [ -n "${FAKE_SLANGC_TOGETHER:-}" ]; then
  touch "${_out}.running"
  for _ in {1..100}; do
    [ "$(find "${_out%/*}" -name '*.running' | wc -l)" -ge "${FAKE_SLANGC_TOGETHER}" ] && break
    sleep 0.1
  done
  [ "$(find "${_out%/*}" -name '*.running' | wc -l)" -eq "${FAKE_SLANGC_TOGETHER}" ] || exit 7
fi
case "${_out}" in *"${FAKE_SLANGC_FAILS:-no such entry}"*) echo "error in ${_out##*/}"; exit 1 ;; esac
cat "${FAKE_WGSL_PAYLOAD}" > "${_out}"
FAKE
chmod +x "${_work}/bin/slangc"

cat > "${_work}/valid.wgsl" <<'W'
struct VSOut
{
  @builtin(position) pos : vec4<f32>,
  @location(0) uv : vec2<f32>,
}
var shadowMap : texture_depth_2d;
W
cat > "${_work}/invalid.wgsl" <<'W'
struct VSOut
{
  @builtin(position) pos : vec4<f32>,
  uv : vec2<f32>,
}
W

# $1 = wgslMap src (a name that may not exist), $2... = patch rows as JSON
_manifest() {
  local src="$1" patches="${2:-[]}" floor="${3:-2026.8}"
  cat > "${_work}/manifest.json" <<J
{
  "manifest": [],
  "wgslMap": [ { "src": "${src}", "out": "shader.wgsl", "dst": "crate" } ],
  "depthTexturePatches": { "shader.wgsl": ${patches} },
  "minSlangcVersionForWgsl": "${floor}"
}
J
}

_run() {
  (
    cd "${_work}" || exit 9
    export FAKE_SLANGC_VERSION="${VER}" FAKE_SLANGC_RC="${RC}"
    export FAKE_WGSL_PAYLOAD="${_work}/${PAYLOAD}"
    export VULKAN_SDK="" SLANGC="" PATH="${_work}/bin:${PATH}"
    export SLANG_COMPILE_SOURCE_ROOT="${_work}/shaders"
    export SLANG_COMPILE_MANIFEST="${_work}/manifest.json"
    export SLANG_COMPILE_DEST_ROOT="${_work}"
    SLANG_COMPILE_EXTRA_SOURCE_ROOTS=("${_work}/shared")
    set -e
    # shellcheck source=../lib/slang-compile.sh
    source "${LIB}"
    slang_compile_main
  ) > "${_work}/out.txt" 2>&1
  _rc_v=$?
  _out="$(cat "${_work}/out.txt")"
}

# Resets the fake-slangc knobs too: a leaked knob turns a case green on the wrong path.
_reset() {
  rm -rf "${_work}/crate" "${_work}/shaders/build"
  mkdir -p "${_work}/crate"
  mkdir -p "${_work}/shared/common"
  VER=2026.8 RC=0 PAYLOAD=valid.wgsl
}
_dst="${_work}/crate/shader.wgsl"
# Compared with t_assert_eq: t_assert_ok takes no message, and one would become an argument to test(1).
_dst_state() { if [ -f "${_dst}" ]; then echo present; else echo absent; fi; }

t_case "a valid emit is patched, validated and COPIED to the manifest's dst"
_reset
_manifest main.slang '[ { "pattern": "texture_depth_2d", "replacement": "texture_2d<f32>" } ]'
_run
t_assert_eq "0" "${_rc_v}"
t_assert_eq "present" "$(_dst_state)"
t_assert_contains "${_out}" "1 combined WGSL file(s)"
t_assert_contains "$(cat "${_dst}")" "texture_2d<f32>" "the patch table rewrites the emit before the copy"

t_case "a patch that matches NOTHING warns: slangc output moved under the pattern"
_reset
_manifest main.slang '[ { "pattern": "this_token_is_not_in_the_emit", "replacement": "x" } ]'
_run
t_assert_contains "${_out}" "matched nothing"
t_assert_eq "present" "$(_dst_state)"  "a dead patch is a warning, not a refusal"

t_case "a FAILED emit is reported and nothing is copied"
_reset
RC=1
_manifest main.slang
_run
t_assert_contains "${_out}" "Combined WGSL emit failed for 1 file(s)"
t_assert_eq "absent" "$(_dst_state)"  "a failed slangc must never leave a stale destination file"

t_case "an emit with an unattributed varying member is REJECTED and exits 1"
_reset
PAYLOAD=invalid.wgsl
_manifest main.slang
_run
t_assert_eq "1" "${_rc_v}" "an invalid emit is a toolchain regression, not a warning"
t_assert_contains "${_out}" "shader.wgsl: slangc"
t_assert_contains "${_out}" "NOT overwritten"
t_assert_eq "absent" "$(_dst_state)"  "the checked-in WGSL must survive a bad emit"

t_case "a wgslMap row naming a source that is not there is skipped silently"
_reset
_manifest gone.slang
_run
t_assert_eq "0" "${_rc_v}"
t_assert_contains "${_out}" "0 combined WGSL file(s)"
t_assert_eq "absent" "$(_dst_state)"

t_case "below the manifest's slangc floor the emit is SKIPPED, not attempted"
_reset
VER=2026.1-52-gc8ddf20bb
_manifest main.slang '[]' 2026.8
_run
t_assert_eq "0" "${_rc_v}"
t_assert_contains "${_out}" "SKIPPING the combined WGSL emit"
t_assert_eq "absent" "$(_dst_state)"  "the checked-in WGSL is left untouched below the floor"

t_case "at or above the floor the emit runs"
_reset
VER=2026.9
_manifest main.slang '[]' 2026.8
_run
t_assert_eq "0" "${_rc_v}"
t_assert_eq "present" "$(_dst_state)"

t_case "a source owned by another pinned root is compiled and emitted"
_reset
printf 'void main() {}\n' > "${_work}/shared/owned.slang"
_manifest owned.slang
_run
t_assert_eq "0" "${_rc_v}"
t_assert_eq "present" "$(_dst_state)"

t_case "an imported WGSL manifest supplies its entries, destination and patches"
_reset
_manifest owned.slang
cp "${_work}/manifest.json" "${_work}/owner.json"
cat > "${_work}/manifest.json" <<'J'
{"manifest": [], "wgslManifest": "owner.json", "wgslDestinationPrefix": "owner"}
J
_run
t_assert_eq "0" "${_rc_v}"
t_assert_ok test -f "${_work}/owner/crate/shader.wgsl"

t_case "a missing imported manifest is a failed prerequisite"
_reset
printf '{"manifest": [], "wgslManifest": "missing.json"}\n' > "${_work}/manifest.json"
_run
t_assert_eq "2" "${_rc_v}"

t_case "changes in additional roots invalidate compiled shaders"
_reset
_manifest main.slang
printf 'void helper() {}\n' > "${_work}/shared/common/helper.slang"
touch -d '2030-01-01 UTC' "${_work}/shared/common/helper.slang"
_stamp="$(
  # shellcheck source=../lib/slang-compile.sh
  source "${LIB}"
  SLANG_COMPILE_SOURCE_ROOT="${_work}/shaders"
  # shellcheck disable=SC2034 # Read by slang_compile_newest_source_stamp in the sourced library.
  SLANG_COMPILE_EXTRA_SOURCE_ROOTS=("${_work}/shared")
  SLANG_COMPILE_MANIFEST="${_work}/manifest.json"
  slang_compile_newest_source_stamp
)"
t_assert_contains "${_stamp}" "1893456000"

# A vertex module's skeleton: Output Position %5, Input Position %6, and an Output block %7 whose member 0 is Position.
_spirv_fixture() {
  python3 - "$1" <<'PY'
import struct
import sys

words = [0x07230203, 0x00010500, 0, 9, 0,
         4 << 16 | 71, 5, 11, 0,
         4 << 16 | 71, 6, 11, 0,
         5 << 16 | 72, 7, 0, 11, 0,
         3 << 16 | 22, 1, 32,
         4 << 16 | 23, 2, 1, 4,
         4 << 16 | 32, 3, 3, 2,
         4 << 16 | 32, 4, 1, 2,
         3 << 16 | 30, 7, 2,
         4 << 16 | 32, 8, 3, 7,
         4 << 16 | 59, 3, 5, 3,
         4 << 16 | 59, 4, 6, 1]
with open(sys.argv[1], "wb") as handle:
    handle.write(struct.pack(f"<{len(words)}I", *words))
PY
}

# Prints each Invariant decoration as "decorate <id>" or "member <struct> <member>".
_spirv_invariants() {
  python3 - "$1" <<'PY'
import struct
import sys

with open(sys.argv[1], "rb") as handle:
    data = handle.read()
words = struct.unpack(f"<{len(data) // 4}I", data)
index = 5
while index < len(words):
    op, count = words[index] & 0xFFFF, words[index] >> 16
    inst = words[index:index + count]
    if op == 71 and inst[2] == 18:
        print(f"decorate {inst[1]}")
    if op == 72 and inst[3] == 18:
        print(f"member {inst[1]} {inst[2]}")
    index += count
PY
}

# Runs the Invariant pass over $1 and prints how many decorations it added.
_invariant_pass() {
  # shellcheck source=../lib/slang-compile.sh
  (source "${LIB}"; slang_compile_spirv_invariant_position "$1")
}

cat > "${_work}/bin/spirv-val" <<'FAKE'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_SPIRV_VAL_LOG}"
exit "${FAKE_SPIRV_VAL_RC:-0}"
FAKE
chmod +x "${_work}/bin/spirv-val"
_spirv_fixture "${_work}/vertex.spv"
_spv="${_work}/shaders/build/spirv/./main.vs_main.spv"

# $1 = the manifest's spirvInvariantPosition value
_spirv_manifest() {
  cat > "${_work}/manifest.json" <<J
{
  "spirvInvariantPosition": $1,
  "manifest": [ { "file": "main.slang", "entry": "vs_main", "stage": "vertex", "targets": [ "spirv" ] } ],
  "wgslMap": [],
  "minSlangcVersionForWgsl": "2026.8"
}
J
}

t_case "spirvInvariantPosition decorates each Output Position Invariant, once, and validates the module"
_reset
PAYLOAD=vertex.spv
export FAKE_SPIRV_VAL_LOG="${_work}/spirv-val.log"
rm -f "${FAKE_SPIRV_VAL_LOG}"
_spirv_manifest true
_run
t_assert_eq "0" "${_rc_v}"
t_assert_eq "decorate 5
member 7 0" "$(_spirv_invariants "${_spv}")" "the Input Position stays undecorated"
t_assert_contains "$(cat "${FAKE_SPIRV_VAL_LOG}")" "--target-env vulkan1.3"
_once="${_work}/once.spv"
cp "${_spv}" "${_once}"
t_assert_eq "0" "$(_invariant_pass "${_once}")" "a decorated module gains nothing"

t_case "without the flag the module is left as slangc wrote it"
_reset
PAYLOAD=vertex.spv
rm -f "${FAKE_SPIRV_VAL_LOG}"
_spirv_manifest false
_run
t_assert_eq "0" "${_rc_v}"
t_assert_eq "" "$(_spirv_invariants "${_spv}")"
t_assert_eq "absent" "$(if [ -f "${FAKE_SPIRV_VAL_LOG}" ]; then echo present; else echo absent; fi)"

t_case "a patched module spirv-val rejects fails the run and is removed"
_reset
PAYLOAD=vertex.spv
_spirv_manifest true
export FAKE_SPIRV_VAL_RC=1
_run
unset FAKE_SPIRV_VAL_RC
t_assert_eq "1" "${_rc_v}"
t_assert_contains "${_out}" "Invariant Position"
t_assert_eq "absent" "$(if [ -f "${_spv}" ]; then echo present; else echo absent; fi)" "the next run must compile it again"

# $1... = the entry points of main.slang
_entries_manifest() {
  python3 - "${_work}/manifest.json" "$@" <<'PY'
import json
import sys

rows = [{"file": "main.slang", "entry": entry, "stage": "vertex", "targets": ["wgsl"]} for entry in sys.argv[2:]]
with open(sys.argv[1], "w", encoding="utf-8") as handle:
    json.dump({"manifest": rows, "wgslMap": [], "minSlangcVersionForWgsl": "2026.8"}, handle)
PY
}

t_case "as many slangc run at once as the machine takes, and the log keeps the manifest's order"
_reset
_entries_manifest one two three
export SLANG_COMPILE_JOBS=3 FAKE_SLANGC_TOGETHER=3
_run
t_assert_eq "0" "${_rc_v}" "${_out}"
t_assert_eq "one two three" "$(sed -n 's/.*Compiling main.slang (\([a-z]*\) .*/\1/p' <<< "${_out}" | paste -sd' ')"
t_assert_contains "${_out}" "3 SPIR-V/WGSL artifact(s)"
_reset
export SLANG_COMPILE_JOBS=1 FAKE_SLANGC_TOGETHER=1
_entries_manifest one
_run
t_assert_eq "0" "${_rc_v}" "one at a time still compiles: ${_out}"
unset SLANG_COMPILE_JOBS FAKE_SLANGC_TOGETHER

t_case "one failed entry point among others is named with its output, and fails the run"
_reset
_entries_manifest one two three
export SLANG_COMPILE_JOBS=2 FAKE_SLANGC_FAILS=main.two
_run
unset SLANG_COMPILE_JOBS FAKE_SLANGC_FAILS
t_assert_eq "1" "${_rc_v}"
t_assert_contains "${_out}" "error in main.two.wgsl"
t_assert_contains "${_out}" "Slang compilation failed for 1 entry point(s):
  ${_work}/shaders/main.slang (two -> wgsl)"
t_assert_ok test -f "${_work}/shaders/build/wgsl/main.three.wgsl"

t_case "a module that is not SPIR-V fails the pass"
printf 'not spirv' > "${_work}/bad.spv"
t_assert_eq "1" "$(_invariant_pass "${_work}/bad.spv" >/dev/null 2>&1; echo $?)"

t_case "SLANGC wins over the Vulkan SDK's slangc, and a SLANGC naming nothing falls through"
mkdir -p "${_work}/pinned/bin" "${_work}/sdk/bin"
touch "${_work}/pinned/bin/slangc" "${_work}/sdk/bin/slangc"
chmod +x "${_work}/pinned/bin/slangc"
_resolve() {
  # shellcheck source=../lib/slang-compile.sh
  (VULKAN_SDK="${_work}/sdk" SLANGC="$1"; source "${LIB}"; slang_compile_resolve_slangc)
}
t_assert_eq "${_work}/pinned/bin/slangc" "$(_resolve "${_work}/pinned/bin/slangc")"
t_assert_eq "${_work}/sdk/bin/slangc" "$(_resolve "${_work}/missing/slangc")" "riscv64 has no pinned slangc and keeps the SDK's"

t_summary
