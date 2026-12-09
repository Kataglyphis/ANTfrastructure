#!/usr/bin/env bash
# smoke_genai_py only runs in foreign-arch images, so it is driven standalone here; see docs/gen1-riscv64-genai.md
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
SMOKE_COMMON="${1:-${TESTS_DIR}/../06-packaging/smoke-common.sh}"

_WORK="$(mktemp -d)"
trap 'rm -rf "${_WORK}"' EXIT

# smoke-common.sh sets -euo pipefail, so it is loaded in a SUBSHELL.
_emit() { bash -c "source '${SMOKE_COMMON}'; $1"; }

PROG="${_WORK}/genai_smoke.py"
_emit smoke_genai_py > "${PROG}"

# A. Tiers concatenate to the program; compared as files because $(...) eats each tier's trailing blank line.
_TIERS=(preamble tier1_version tier2_elf tier3_native tier4_generate verdict)
: > "${_WORK}/concat.py"
for _t in "${_TIERS[@]}"; do
  t_case "emitter _smoke_genai_py_${_t} produces a non-empty fragment"
  _emit "_smoke_genai_py_${_t}" > "${_WORK}/frag.py"
  t_assert_ok test -s "${_WORK}/frag.py"
  cat "${_WORK}/frag.py" >> "${_WORK}/concat.py"
done
t_case "smoke_genai_py is byte-for-byte the six tier emitters, in order"
t_assert_ok cmp -s "${_WORK}/concat.py" "${PROG}"

t_case "the emitted payload is syntactically valid Python"
t_assert_ok python3 -c "import sys;compile(open(sys.argv[1]).read(),sys.argv[1],'exec')" "${PROG}"

t_case "each tier is anchored by its own sentinel/marker (tiers cannot be silently gutted)"
t_assert_contains "$(_emit _smoke_genai_py_preamble)"      "GENAI-BIND SKIP"
t_assert_contains "$(_emit _smoke_genai_py_preamble)"      "INSTALLED but not importable"
t_assert_contains "$(_emit _smoke_genai_py_tier1_version)" "GENAI_EXPECT_VERSION"
t_assert_contains "$(_emit _smoke_genai_py_tier2_elf)"     "e_machine"
t_assert_contains "$(_emit _smoke_genai_py_tier3_native)"  "og.Tensor"
t_assert_contains "$(_emit _smoke_genai_py_tier4_generate)" "GENAI_MODEL_DIR"
t_assert_contains "$(_emit _smoke_genai_py_verdict)"       "GENAI-BIND OK:"

# ── fixtures ────────────────────────────────────────────────────────────────
EMPTY="${_WORK}/empty"; mkdir -p "${EMPTY}"

# A stub that behaves like a healthy binding.
STUB="${_WORK}/stub"; mkdir -p "${STUB}/onnxruntime_genai" "${STUB}/numpy"
t_fake_elf "${STUB}/onnxruntime_genai/ext_x86_64.so" 62
t_fake_elf "${STUB}/onnxruntime_genai/ext_riscv64.so" 243
cat > "${STUB}/onnxruntime_genai/__init__.py" <<'PY'
import os, sys, types
__version__ = os.environ.get("STUB_GENAI_VERSION", "0.15.2")
_ext = types.ModuleType("onnxruntime_genai.onnxruntime_genai")
_ext.__file__ = os.environ.get("STUB_GENAI_EXT", "")
sys.modules[__name__ + ".onnxruntime_genai"] = _ext
onnxruntime_genai = _ext
class TensorProbeError(ValueError):
    def __format__(self, spec): raise AssertionError("exception formatting must use str")
class Tensor:
    def __init__(self, arr):
        if os.environ.get("STUB_TENSOR_FAIL"):
            raise TensorProbeError("tensor %s bytes")
        self._a = arr
    def shape(self): return [1, 4]
    def as_numpy(self): return self._a
class Config:
    def __init__(self, path): raise RuntimeError("stub: %s is not a model" % path)
class Model:
    def __init__(self, path): raise RuntimeError("stub: no weights")
class Tokenizer: pass
class GeneratorParams: pass
class Generator: pass
def is_cuda_available(): return False
def is_webgpu_available(): return False
def is_qnn_available(): return False
for _n in os.environ.get("STUB_GENAI_DROP", "").split(","):
    if _n:
        globals().pop(_n, None)
if os.environ.get("STUB_TINY"):
    import json as _json
    _skew = int(os.environ.get("STUB_TINY_SKEW", "0"))
    class Model:
        def __init__(self, path): self.path = path
    class Tokenizer:
        def __init__(self, model): pass
        def encode(self, text): return list(text.encode())
        def decode(self, ids): return bytes(i for i in ids if i < 256).decode()
        def apply_chat_template(self, messages, add_generation_prompt=False):
            return "".join(m["content"] for m in _json.loads(messages))
    class GeneratorParams:
        def __init__(self, model): self.max_length = 0
        def set_search_options(self, **options): self.max_length = options["max_length"]
    class Generator:
        def __init__(self, model, params): self.ids, self.max_length = [], params.max_length
        def append_tokens(self, ids): self.ids += list(ids)
        def is_done(self): return len(self.ids) >= self.max_length
        def generate_next_token(self): self.ids.append(min(self.ids[-1] + 1 + _skew, 256))
        def get_next_tokens(self): return [self.ids[-1]]
PY
# Minimal numpy, or tier 3 reports UNPROVEN on a host without numpy and proves nothing.
cat > "${STUB}/numpy/__init__.py" <<'PY'
float32 = "float32"
class _Arr:
    def __init__(self, d): self._d = d
    def tolist(self): return self._d
def array(data, dtype=None):
    return _Arr([[float(x) for x in row] for row in data])
PY

# Installed but unimportable is a FAIL; see docs/linux-cross-failures.md#genai-bind-skip-reported-green-while-the-native-binding-is-broken
BROKEN="${_WORK}/broken"
mkdir -p "${BROKEN}/onnxruntime_genai" "${BROKEN}/onnxruntime_genai-0.15.2.dist-info"
printf 'raise ImportError("libonnxruntime-genai.so: undefined symbol: Oga_stub")\n' \
  > "${BROKEN}/onnxruntime_genai/__init__.py"
printf 'Metadata-Version: 2.1\nName: onnxruntime-genai\nVersion: 0.15.2\n' \
  > "${BROKEN}/onnxruntime_genai-0.15.2.dist-info/METADATA"
# The nvidia shape: $1's package, installed under the flavour name $3 only, into the new site $2.
_flavoured_site() {
  mkdir -p "$2/onnxruntime_genai_$3-0.15.2.dist-info"; cp -R "$1/onnxruntime_genai" "$2/"
  printf 'Metadata-Version: 2.1\nName: onnxruntime-genai-%s\nVersion: 0.15.2\n' "${3//_/-}" \
    > "$2/onnxruntime_genai_$3-0.15.2.dist-info/METADATA"
}
BROKEN_FLAVOUR="${_WORK}/broken-flavour"; _flavoured_site "${BROKEN}" "${BROKEN_FLAVOUR}" trt_rtx
STUB_FLAVOUR="${_WORK}/stub-flavour"; _flavoured_site "${STUB}" "${STUB_FLAVOUR}" cuda
cp -R "${STUB}/numpy" "${STUB_FLAVOUR}/"

# Piped into `python -` as in the image; -S keeps host site-packages out.
_run() {  # $1 = PYTHONPATH, rest = VAR=VAL ...
  local pp="$1"; shift
  _OUT="$(env -u GENAI_MODEL_DIR -u GENAI_EXPECT_VERSION -u GENAI_EXPECT_ARCH \
            PYTHONPATH="${pp}" PYTHONDONTWRITEBYTECODE=1 "$@" \
            python3 -S - < "${PROG}" 2>&1)"
  _RC=$?
  return 0
}

_run_stub_binding() {
  _run "${STUB}" GENAI_EXPECT_VERSION=0.15.2 GENAI_EXPECT_ARCH=amd64 \
    STUB_GENAI_EXT="${STUB}/onnxruntime_genai/ext_x86_64.so" "$@"
}

_prepare_config_fixture() {
  local destination="$1" init="$2"
  mkdir -p "${destination}"
  cp -R "${STUB}/onnxruntime_genai" "${STUB}/numpy" "${destination}/"
  printf '\nclass Config:\n%s\n' "${init}" >> "${destination}/onnxruntime_genai/__init__.py"
}

_assert_config_failure() {
  local destination="$1" init="$2" expected="$3" no_green_sentinel="${4:-0}"
  _prepare_config_fixture "${destination}" "${init}"
  _run "${destination}" GENAI_EXPECT_VERSION=0.15.2 GENAI_EXPECT_ARCH=amd64 \
    STUB_GENAI_EXT="${STUB}/onnxruntime_genai/ext_x86_64.so"
  t_assert_eq "1" "${_RC}"
  t_assert_contains "${_OUT}" "${expected}"
  if [ "${no_green_sentinel}" = 1 ]; then
    t_assert_ok test -z "$(printf '%s' "${_OUT}" | grep -c 'GENAI-BIND OK:' | grep -v '^0$')"
  fi
}

# ── B. the three hand-verified verdicts ─────────────────────────────────────
t_case "module absent -> GENAI-BIND SKIP, rc=3"
_run "${EMPTY}" GENAI_EXPECT_VERSION=0.15.2 GENAI_EXPECT_ARCH=amd64
t_assert_eq "3" "${_RC}"
t_assert_contains "${_OUT}" "GENAI-BIND SKIP: onnxruntime_genai is not installed"

t_case "distribution INSTALLED but unimportable -> GENAI-BIND FAIL, rc=1 (never a SKIP)"
_run "${BROKEN}" GENAI_EXPECT_VERSION=0.15.2 GENAI_EXPECT_ARCH=amd64
t_assert_eq "1" "${_RC}"
t_assert_contains "${_OUT}" "GENAI-BIND FAIL: onnxruntime_genai 0.15.2 is INSTALLED but not importable"
t_assert_ok test -z "$(printf '%s' "${_OUT}" | grep -c 'GENAI-BIND SKIP' | grep -v '^0$')"

t_case "a flavoured GenAI (nvidia's -trt-rtx) that will not import is a FAIL too, never a SKIP"
_run "${BROKEN_FLAVOUR}" GENAI_EXPECT_VERSION=0.15.2 GENAI_EXPECT_ARCH=amd64
t_assert_eq "1" "${_RC}" "the lock's plain onnxruntime-genai is purged on nvidia; the flavour is the GenAI"
t_assert_contains "${_OUT}" "GENAI-BIND FAIL: onnxruntime_genai 0.15.2 is INSTALLED but not importable"

t_case "tier 1 reads a flavoured GenAI's version when the module carries no __version__"
_run "${STUB_FLAVOUR}" GENAI_EXPECT_VERSION=0.15.2 GENAI_EXPECT_ARCH=amd64 STUB_GENAI_VERSION= \
     STUB_GENAI_EXT="${STUB}/onnxruntime_genai/ext_x86_64.so"
t_assert_contains "${_OUT}" "__version__ 0.15.2 matches the build pin" "the version comes from onnxruntime-genai-cuda's metadata"

t_case "a correct binding -> GENAI-BIND OK, rc=0, with all four tiers reported"
_run_stub_binding
t_assert_eq "0" "${_RC}"
t_assert_contains "${_OUT}" "GENAI-BIND OK: onnxruntime_genai 0.15.2"
t_assert_contains "${_OUT}" "PROVEN   __version__ 0.15.2 matches the build pin"
t_assert_contains "${_OUT}" "is X86-64 ELF (e_machine=62)"
t_assert_contains "${_OUT}" "og.Tensor round-tripped a float32 buffer"
t_assert_contains "${_OUT}" "og.Config() rejected a non-model path from native code"
t_assert_contains "${_OUT}" "GENAI-GEN SKIP: no GENAI_MODEL_DIR set"

# ── C. each tier can actually fail ──────────────────────────────────────────
t_case "tier 1: version != the versions.env pin -> FAIL rc=1"
_run_stub_binding GENAI_EXPECT_VERSION=0.14.0
t_assert_eq "1" "${_RC}"
t_assert_contains "${_OUT}" "version 0.15.2 != versions.env pin 0.14.0"

t_case "tier 1: no GENAI_EXPECT_VERSION is UNPROVEN, not a pass claim"
_run "${STUB}" GENAI_EXPECT_ARCH=amd64 \
     STUB_GENAI_EXT="${STUB}/onnxruntime_genai/ext_x86_64.so"
t_assert_eq "0" "${_RC}"
t_assert_contains "${_OUT}" "UNPROVEN version (no GENAI_EXPECT_VERSION passed in)"

t_case "tier 2: a host-arch .so in a riscv64 image -> FAIL rc=1"
_run_stub_binding GENAI_EXPECT_ARCH=riscv64
t_assert_eq "1" "${_RC}"
t_assert_contains "${_OUT}" "has ELF machine 62, expected 243 (RISC-V) for riscv64"

t_case "tier 2: the right .so for riscv64 passes"
_run_stub_binding GENAI_EXPECT_ARCH=riscv64 STUB_GENAI_EXT="${STUB}/onnxruntime_genai/ext_riscv64.so"
t_assert_eq "0" "${_RC}"
t_assert_contains "${_OUT}" "is RISC-V ELF (e_machine=243)"

t_case "tier 2: an unreadable extension is a sentinelled FAIL, not an escaping OSError"
_run_stub_binding STUB_GENAI_EXT="${STUB}/onnxruntime_genai"
t_assert_eq "1" "${_RC}"
t_assert_contains "${_OUT}" "cannot read the loaded extension"
t_assert_contains "${_OUT}" "GENAI-BIND FAIL:"
t_assert_ok test -z "$(printf '%s' "${_OUT}" | grep -c 'Traceback' | grep -v '^0$')"

t_case "tier 2: a non-ELF extension -> FAIL rc=1"
printf 'not an elf at all, just text padding\n' > "${_WORK}/notelf.so"
_run_stub_binding STUB_GENAI_EXT="${_WORK}/notelf.so"
t_assert_eq "1" "${_RC}"
t_assert_contains "${_OUT}" "is not an ELF object"

t_case "tier 3: a pybind module missing a documented name -> FAIL rc=1"
_run_stub_binding STUB_GENAI_DROP=Generator
t_assert_eq "1" "${_RC}"
t_assert_contains "${_OUT}" "og.Generator missing"

t_case "tier 3: rejected and unexpected Config errors both fail without a green sentinel"
# Dropping Config's ctor arg is exactly the ABI/signature mismatch shape.
_assert_config_failure "${_WORK}/bindbad" '    def __init__(self): pass' \
  "og.Config() failed at the BINDING layer"
_assert_config_failure "${_WORK}/unexpected" \
  '    def __init__(self, path): raise AssertionError("unexpected config failure")' \
  "AssertionError: unexpected config failure" 1

t_case "tier 4: GENAI_MODEL_DIR pointing at a non-directory -> FAIL rc=1"
t_needs "a POSIX python3 (Windows' python sees drive-letter paths)" t_posix_python
_run_stub_binding GENAI_MODEL_DIR=/nonexistent-genai-model
t_assert_eq "1" "${_RC}"
t_assert_contains "${_OUT}" "GENAI_MODEL_DIR=/nonexistent-genai-model is not a directory"

# The actual wrapper is reused here, with only the host interpreter substituted.
_SRI="${TESTS_DIR}/../06-packaging/check-ort-runtime.sh"
eval "$(t_fn_src "${_SRI%/*}/smoke-common.sh" smoke_python_probe_command)"
_WRAP="$(smoke_python_probe_command SMOKE_GENAI_PY GENAI-BIND)"
_HOST_WRAP="${_WRAP//\/opt\/venv\/bin\/python/python3 -S}"
t_case "the program survives the SMOKE_GENAI_PY env-var round trip with the same verdict"
_INJ_OUT="$(env -u GENAI_MODEL_DIR PYTHONPATH="${STUB}" PYTHONDONTWRITEBYTECODE=1 \
  GENAI_EXPECT_VERSION=0.15.2 GENAI_EXPECT_ARCH=amd64 \
  STUB_GENAI_EXT="${STUB}/onnxruntime_genai/ext_x86_64.so" \
  SMOKE_GENAI_PY="$(_emit smoke_genai_py)" bash -lc "${_HOST_WRAP}" 2>&1)"
_INJ_RC=$?
t_assert_eq "0" "${_INJ_RC}"
t_assert_contains "${_INJ_OUT}" "GENAI-BIND OK: onnxruntime_genai 0.15.2"

t_case "an empty SMOKE_GENAI_PY is the ABSENT sentinel with rc=4, never a silent pass"
_INJ_OUT="$(SMOKE_GENAI_PY="" bash -lc "${_HOST_WRAP}" 2>&1)"
_INJ_RC=$?
t_assert_eq "4" "${_INJ_RC}"
t_assert_contains "${_INJ_OUT}" "GENAI-BIND ABSENT:"

t_case "the shared wrapper guards the payload before starting Python"
t_assert_contains "${_WRAP}" "GENAI-BIND ABSENT:" "wrapper lost its ABSENT sentinel"
t_assert_contains "${_WRAP}" "exit 4" "wrapper no longer exits 4 on an empty payload"
t_assert_contains "$(t_fn_src "${_SRI}" check_genai_binding)" '_rt_run_python_probe SMOKE_GENAI_PY GENAI-BIND'

t_case "native and generation exceptions keep exact diagnostics and accumulate independently"
mkdir -p "${_WORK}/model"
_run_stub_binding STUB_TENSOR_FAIL=1 GENAI_MODEL_DIR="${_WORK}/model"
t_assert_eq 1 "${_RC}"
t_assert_contains "${_OUT}" "  DEFECT   og.Tensor round-trip raised TensorProbeError: tensor %s bytes"
t_assert_contains "${_OUT}" "  DEFECT   generate() raised RuntimeError: stub: no weights"
t_assert_contains "${_OUT}" "GENAI-BIND FAIL: 2 defect(s)"

t_case "generation failure alone remains fatal without altering the native successes"
_run_stub_binding GENAI_MODEL_DIR="${_WORK}/model"
t_assert_eq 1 "${_RC}"
t_assert_contains "${_OUT}" "og.Tensor round-tripped a float32 buffer"
t_assert_contains "${_OUT}" "  DEFECT   generate() raised RuntimeError: stub: no weights"
t_assert_contains "${_OUT}" "GENAI-BIND FAIL: 1 defect(s)"

TINY_PY="${TESTS_DIR}/../lib/tiny-genai-model.py"
t_case "tier 4: the tiny model decoding token for token is PROVEN, and generation is not skipped"
_run_stub_binding STUB_TINY=1 GENAI_TINY_MODEL_PY="$(cat "${TINY_PY}")"
t_assert_eq 0 "${_RC}"
t_assert_contains "${_OUT}" "PROVEN   generate() decoded the tiny test model token for token: 'abc' -> 'defg'"
t_assert_ok test -z "$(printf '%s' "${_OUT}" | grep -c 'GENAI-GEN SKIP' | grep -v '^0$')"

t_case "tier 4: a binding that decodes the tiny model wrongly fails with the token mismatch"
_run_stub_binding STUB_TINY=1 STUB_TINY_SKEW=1 GENAI_TINY_MODEL_PY="$(cat "${TINY_PY}")"
t_assert_eq 1 "${_RC}"
t_assert_contains "${_OUT}" "DEFECT   tiny model: greedy decoding gave [101, 103, 105, 107], expected [100, 101, 102, 103]"
t_assert_contains "${_OUT}" "GENAI-BIND FAIL:"

t_case "tier 4: a binding that cannot load the tiny model is a DEFECT, not a skip"
_run_stub_binding GENAI_TINY_MODEL_PY="$(cat "${TINY_PY}")"
t_assert_eq 1 "${_RC}"
t_assert_contains "${_OUT}" "DEFECT   tiny-model generate() raised RuntimeError: stub: no weights"

t_case "the runtime check hands the generator to tier 4"
_CHECK_SRC="$(t_fn_src "${_SRI}" check_genai_binding)"
t_assert_contains "${_CHECK_SRC}" '-e "GENAI_TINY_MODEL_PY=${tiny_src}"'
t_assert_contains "${_CHECK_SRC}" '../lib/tiny-genai-model.py'

t_summary
