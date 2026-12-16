#!/usr/bin/env bash
# Exit codes too, so advisory and hard sections cannot swap. See docs/gate-history.md#version-arg-consistency-arg-consistency
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-scope: tree
CORE="${TESTS_DIR}/../01-core"
GATE_SOURCE="${1:-${CORE}/verify-arg-consistency.sh}"

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# _tree: the gate, what it sources, and inputs enough to clear its own vacuity floor.
_tree() {
  local d; d="$(mktemp -d "${_work}/tree.XXXXXX")"
  mkdir -p "${d}/linux/scripts/01-core" "${d}/linux/scripts/02-toolchain" \
           "${d}/linux/scripts/tests" "${d}/linux/scripts/03-media/build"
  install -m 0755 "${GATE_SOURCE}" "${d}/linux/scripts/01-core/verify-arg-consistency.sh"
  install -m 0644 "${CORE}/verify_pin_fallbacks.py" "${d}/linux/scripts/01-core/"
  install -m 0644 "${CORE}/version-forwarding.sh" "${CORE}/build-helpers.sh" "${CORE}/elf-strip.sh" "${CORE}/image-ref-args.sh" \
    "${d}/linux/scripts/01-core/"
  printf 'GCC_VERSION=16.2.0\nLLVM_RELEASE=22.1.8\nFOO_VERSION=1.2.3\n# noforward\nHOST_ONLY=7\n' \
    > "${d}/linux/scripts/01-core/versions.env"
  printf 'llvm_release_version() { case "$1" in 22) echo 22.1.8 ;; esac; }\n' \
    > "${d}/linux/scripts/01-core/common.sh"
  printf 'gcc_default() {\n  case "$1" in\n      16) default_full_version="16.2.0" ;;\n  esac\n}\n' \
    > "${d}/linux/scripts/02-toolchain/gcc.sh"
  _gcc_sites "${d}" 12 16.2.0
  printf 'ARG GCC_VERSION=16.2.0\nARG FOO_VERSION=1.2.3\n' > "${d}/linux/Dockerfile.base"
  printf 'ARG GCC_VERSION=16.2.0\n' > "${d}/linux/Dockerfile.media"
  printf '%s' "${d}"
}

# _gcc_sites <tree> <count> <literal>: assembled from parts, as a literal under linux/ would be scanned as real.
_gcc_sites() {
  local d="$1" n="$2" lit="$3" i
  : > "${d}/linux/scripts/01-core/toolchain-paths.sh"
  for ((i = 0; i < n; i++)); do
    printf 'P%d="/opt/gcc-${%s:-%s}/bin"\n' "${i}" GCC_VERSION "${lit}" \
      >> "${d}/linux/scripts/01-core/toolchain-paths.sh"
  done
}

_gate() { bash "$1/linux/scripts/01-core/verify-arg-consistency.sh"; }

_assert_gate_verdict() {
  local tree="$1" expected_status="$2" message
  shift 2
  _out="$(t_out _gate "${tree}")"
  t_assert_eq "${expected_status}" "$(t_rc _gate "${tree}")"
  for message in "$@"; do
    t_assert_contains "${_out}" "${message}"
  done
}

t_case "a consistent tree passes every section"
fix="$(_tree)"
_out="$(t_out _gate "${fix}")"
t_assert_eq "0" "$(t_rc _gate "${fix}")" "the gate must be able to be green, or the reds below prove nothing"
t_assert_contains "${_out}" "All ARG defaults match versions.env"
t_assert_contains "${_out}" "DONE: version ARG consistency check"

t_case "an ARG default that drifts from versions.env is FATAL"
fix="$(_tree)"
printf 'ARG FOO_VERSION=9.9.9\n' > "${fix}/linux/Dockerfile.media"
_out="$(t_out _gate "${fix}")"
t_assert_eq "1" "$(t_rc _gate "${fix}")" "a stale ARG default wins silently on a plain docker build"
t_assert_contains "${_out}" "DRIFT: linux/Dockerfile.media ARG FOO_VERSION=9.9.9"
# The generator stays unnamed: the gate registry credits any suite that mentions a gate's script.
t_assert_contains "${_out}" "Run: python3 docs/scripts/sync" "the message has to name the fix"

t_case "an ARG whose name carries a digit is checked too"
fix="$(_tree)"
printf 'PY_PYBIND11_VERSION=3.1.0\n' >> "${fix}/linux/scripts/01-core/versions.env"
printf 'ARG PY_PYBIND11_VERSION=9.9.9\n' > "${fix}/linux/Dockerfile.media"
_assert_gate_verdict "${fix}" 1 "DRIFT: linux/Dockerfile.media ARG PY_PYBIND11_VERSION=9.9.9"

t_case "an ARG derived from another ARG is skipped, not reported as drift"
fix="$(_tree)"
printf 'ARG GCC_VERSION=16.2.0\nARG FOO_VERSION=${GCC_VERSION}\n' > "${fix}/linux/Dockerfile.media"
t_assert_eq "0" "$(t_rc _gate "${fix}")" "there is no literal to compare, and flagging it would be a permanent false red"

t_case "a default-LESS ARG naming a versions.env variable is FATAL"
# A plain `docker build` would get an empty value.
fix="$(_tree)"
printf 'ARG GCC_VERSION=16.2.0\nARG FOO_VERSION\n' > "${fix}/linux/Dockerfile.media"
_out="$(t_out _gate "${fix}")"
t_assert_eq "1" "$(t_rc _gate "${fix}")"
t_assert_contains "${_out}" "declares ARG FOO_VERSION with no default anywhere in the file"

t_case "a stage-level re-declaration is covered by the file's own global default"
fix="$(_tree)"
printf 'ARG FOO_VERSION=1.2.3\nFROM base AS x\nARG FOO_VERSION\nARG GCC_VERSION=16.2.0\n' \
  > "${fix}/linux/Dockerfile.media"
t_assert_eq "0" "$(t_rc _gate "${fix}")" "the pre-FROM default is what the re-declaration inherits"

t_case "the noforward section WARNs and does not fail"
# Advisory: # noforward is an orchestrator hint.
fix="$(_tree)"
printf 'ARG GCC_VERSION=16.2.0\nARG HOST_ONLY=7\n' > "${fix}/linux/Dockerfile.media"
t_assert_contains "$(t_out _gate "${fix}")" "ARG 'HOST_ONLY' consumes a versions.env value that is not forwarded"
t_assert_eq "0" "$(t_rc _gate "${fix}")" "the noforward scan must stay out of the exit code"

# _plant <tree> <file> <printf format> <args...>: assembled by printf, as a literal fallback here is a real knob to env-knobs.
_plant() {
  local d="$1" f="$2" fmt="$3"
  shift 3
  mkdir -p "$(dirname "${d}/${f}")"
  # shellcheck disable=SC2059
  printf "${fmt}" "$@" > "${d}/${f}"
}

t_case "a literal fallback on a pin key is FATAL, even one that matches versions.env"
for _form in 'V="${%s:-1.2.3}"\n' 'V="${%s:-0.0.1}"\n' ': "${%s:=1.2.3}"\n'; do
  fix="$(_tree)"
  _plant "${fix}" linux/scripts/01-core/standalone.sh "${_form}" FOO_VERSION
  _assert_gate_verdict "${fix}" 1 "literal fallback on pin FOO_VERSION" "linux/scripts/01-core/standalone.sh:1"
done

t_case "a pin fallback nested inside another expansion is FATAL"
fix="$(_tree)"
_plant "${fix}" linux/scripts/03-media/build/nested.sh 'R="${%s:=${%s:-1.2.3}}"\n' IREE_REF FOO_VERSION
_assert_gate_verdict "${fix}" 1 "literal fallback on pin FOO_VERSION"

t_case "a Python environ default on a pin key is FATAL in linux/scripts and docs/scripts"
for _py in 'os.environ.get("%s", "1.2.3")\n' "os.getenv('%s', '1.2.3')\n"; do
  for _top in linux/scripts/06-packaging docs/scripts; do
    fix="$(_tree)"
    _plant "${fix}" "${_top}/probe.py" "import os\n${_py}" FOO_VERSION
    _assert_gate_verdict "${fix}" 1 "${_top}/probe.py:2" "literal fallback on pin FOO_VERSION"
  done
done

t_case "a required read, an empty fallback and a tests/ quote pass"
fix="$(_tree)"
_plant "${fix}" linux/scripts/01-core/ok.sh 'A="${%s:?ok.sh: unset}"\nB="${%s:-}"\n' FOO_VERSION FOO_VERSION
_plant "${fix}" linux/scripts/01-core/ok.py 'import os\nos.environ.get("%s", "")\n' FOO_VERSION
_plant "${fix}" linux/scripts/tests/test-quote.sh 'V="${%s:-1.2.3}"\n' FOO_VERSION
t_assert_eq "0" "$(t_rc _gate "${fix}")" "nothing here is a second pin source"

t_case "a setting key's literal must equal versions.env, except the log sentinel and the shrinking switch allowlist"
fix="$(_tree)"
printf 'HOST_DIR=/opt/x\nFFMPEG_ENABLE_X265=1\n' >> "${fix}/linux/scripts/01-core/versions.env"
_plant "${fix}" linux/scripts/01-core/setting.sh 'A="${%s:-/opt/x}"\nB="${%s:-unset}"\nC="${%s:-0}"\n' \
  HOST_DIR HOST_DIR FFMPEG_ENABLE_X265
t_assert_eq "0" "$(t_rc _gate "${fix}")" "a matching setting, the sentinel and an allowed switch are not drift"
_plant "${fix}" linux/scripts/01-core/setting.sh 'A="${%s:-<unset>}"\n' HOST_DIR
_assert_gate_verdict "${fix}" 1 "fallback <unset> for HOST_DIR differs from versions.env /opt/x"

# _stage <tree> <stage lines before the RUN>: a RUN whose bind-mounted script needs FOO_VERSION.
_stage() {
  local d="$1"
  _plant "${d}" linux/scripts/03-media/build/need.sh ': "${%s:?need.sh: unset}"\n' FOO_VERSION
  printf 'ARG GCC_VERSION=16.2.0\nFROM scratch AS top\n%b\nFROM %s AS leaf\n%b\nRUN --mount=type=bind,source=linux/scripts/03-media/build/need.sh,target=/opt/scripts/need.sh%s \\\n    bash /opt/scripts/need.sh\n' \
    "$2" "${4:-scratch}" "$3" "${5:-}" > "${d}/linux/Dockerfile.media"
}

t_case "a RUN whose script requires a pin the stage never receives is FATAL"
fix="$(_tree)"
_stage "${fix}" '' ''
_assert_gate_verdict "${fix}" 1 "needs FOO_VERSION, but the stage declares no ARG/ENV FOO_VERSION" "Graded 1 :? pin read(s)"
_stage "${fix}" 'ARG FOO_VERSION=1.2.3' '' top
_assert_gate_verdict "${fix}" 1 "needs FOO_VERSION"

t_case "a stage ARG, an inherited ENV, a versions.env mount or a COPY of 01-core reaches the pin"
for _way in arg env mount copy; do
  fix="$(_tree)"
  case "${_way}" in
    arg)   _stage "${fix}" '' 'ARG FOO_VERSION=1.2.3' ;;
    env)   _stage "${fix}" 'ENV FOO_VERSION=1.2.3' '' top ;;
    mount) _stage "${fix}" '' '' scratch ' --mount=type=bind,source=linux/scripts/01-core/versions.env,target=/v.env' ;;
    copy)  _stage "${fix}" 'COPY linux/scripts/01-core/ /opt/scripts/core/' '' top ;;
  esac
  t_assert_eq "0" "$(t_rc _gate "${fix}")" "the ${_way} route delivers the pin"
done

t_case "the gcc.sh case mapping is pinned to versions.env"
fix="$(_tree)"
sed -i 's/16.2.0/16.1.0/' "${fix}/linux/scripts/02-toolchain/gcc.sh"
_out="$(t_out _gate "${fix}")"
t_assert_eq "1" "$(t_rc _gate "${fix}")" "a case arm that overrides the real version drifts where no ARG check can see it"
t_assert_contains "${_out}" "gcc.sh case default for major 16 does not map to 16.2.0"

t_case "the common.sh llvm mapping is pinned too"
fix="$(_tree)"
printf 'llvm_release_version() { case "$1" in 22) echo 22.0.0 ;; esac; }\n' \
  > "${fix}/linux/scripts/01-core/common.sh"
t_assert_eq "1" "$(t_rc _gate "${fix}")"
t_assert_contains "$(t_out _gate "${fix}")" "common.sh llvm_release_version mapping does not contain 22.1.8"

t_case "an inline GCC fallback that drifts is FATAL, not advisory"
# These all name one /opt/gcc-<ver> toolchain, so no divergence is legitimate.
fix="$(_tree)"
_gcc_sites "${fix}" 12 16.1.0
_out="$(t_out _gate "${fix}")"
t_assert_eq "1" "$(t_rc _gate "${fix}")"
t_assert_contains "${_out}" "expected GCC_VERSION default 16.2.0"

t_case "a scan that stops matching the tree FAILS instead of reporting a clean pass"
# The anti-vacuity floor: literals rewritten past the pattern must not print OK.
fix="$(_tree)"
_gcc_sites "${fix}" 3 16.2.0
_out="$(t_out _gate "${fix}")"
t_assert_eq "1" "$(t_rc _gate "${fix}")" "zero findings from a broken pattern must never read as zero problems"
t_assert_contains "${_out}" "scanned only 3 site(s)"
t_assert_contains "${_out}" "fix the pattern rather than trusting this pass"

t_case "the scanned-site count is reported even when the gate passes"
fix="$(_tree)"
t_assert_contains "$(t_out _gate "${fix}")" "Scanned 12 inline GCC version default(s)"

t_case "a hand-forward of an auto-forwarded variable is FATAL"
# XC7: append_version_build_args already forwards it; a second channel diverges.
fix="$(_tree)"
printf 'nerdctl build --build-arg FOO_VERSION="${FOO_VERSION}" .\n' \
  > "${fix}/linux/scripts/01-core/build-it.sh"
_out="$(t_out _gate "${fix}")"
t_assert_eq "1" "$(t_rc _gate "${fix}")"
t_assert_contains "${_out}" "hand-forward duplicates auto-forwarding"

t_case "tests/ is excluded from the hand-forward scan"
# A suite quotes the pattern as assertion text.
fix="$(_tree)"
printf 'assert "--build-arg FOO_VERSION=x"\n' > "${fix}/linux/scripts/tests/test-thing.sh"
t_assert_eq "0" "$(t_rc _gate "${fix}")"

t_case "unknown and empty pins are excluded from literal and presence checks"
fix="$(_tree)"
printf 'EMPTY_PIN=\n' >> "${fix}/linux/scripts/01-core/versions.env"
printf 'ARG UNKNOWN_PIN=anything\nARG EMPTY_PIN=anything\nARG UNKNOWN_PIN\nARG EMPTY_PIN\n' >> "${fix}/linux/Dockerfile.media"
t_assert_eq 0 "$(t_rc _gate "${fix}")"

t_case "quoted defaults retain their literal value"
fix="$(_tree)"
printf 'ARG FOO_VERSION="1.2.3"\n' > "${fix}/linux/Dockerfile.media"
t_assert_eq 0 "$(t_rc _gate "${fix}")"

t_case "every literal drift is counted across files and repeated declarations"
fix="$(_tree)"
printf 'ARG FOO_VERSION=wrong-toolchain\n' > "${fix}/linux/Dockerfile.toolchain"
printf 'ARG FOO_VERSION=wrong-media\nARG FOO_VERSION="wrong-again"\n' > "${fix}/linux/Dockerfile.media"
_assert_gate_verdict "${fix}" 1 \
  'ERROR: 3 ARG default(s) differ from versions.env' \
  'DRIFT: linux/Dockerfile.toolchain ARG FOO_VERSION=wrong-toolchain' \
  'DRIFT: linux/Dockerfile.media ARG FOO_VERSION=wrong-again'
t_assert_fails grep -q '=== ARG safety-net' <<< "${_out}"

t_case "repeated defaultless declarations count once per file and cannot inherit another file's default"
fix="$(_tree)"
printf 'ARG FOO_VERSION\nARG FOO_VERSION\n' > "${fix}/linux/Dockerfile.media"
_assert_gate_verdict "${fix}" 1 'ERROR: 1 versions.env-named ARG(s) lack a safety-net default'

t_case "forwarding warnings count all declarations while derived defaults remain exempt"
fix="$(_tree)"
printf 'ARG HOST_ONLY=7\n' >> "${fix}/linux/Dockerfile.base"
printf 'ARG HOST_ONLY=7\nARG HOST_ONLY=7\nARG HOST_ONLY=${GCC_VERSION}\n' > "${fix}/linux/Dockerfile.media"
_assert_gate_verdict "${fix}" 0 'WARNING: 3 ARG(s) may not be auto-forwarded to builds'

t_case "Android guarded pins retain both named and positional consumer exemptions"
fix="$(_tree)"
printf 'ONNXRUNTIME_VERSION=1\nLITERT_VERSION=2\nIREE_VERSION=3\n' >> "${fix}/linux/scripts/01-core/versions.env"
printf 'ARG ONNXRUNTIME_VERSION\nARG LITERT_VERSION\nARG IREE_VERSION\n' > "${fix}/linux/Dockerfile.android"
printf ': "${ONNXRUNTIME_VERSION:?required}"\n: "${1:?LITERT_VERSION required}"\n' > "${fix}/linux/scripts/03-media/build/guarded.sh"
_assert_gate_verdict "${fix}" 1 'ERROR: 1 versions.env-named ARG(s) lack a safety-net default'
t_assert_contains "${_out}" 'declares ARG IREE_VERSION with no default'
printf ': "${IREE_VERSION:?required}"\n' >> "${fix}/linux/scripts/03-media/build/guarded.sh"
t_assert_eq 0 "$(t_rc _gate "${fix}")"

t_case "the REAL tree is consistent today"
t_assert_eq "0" "$(t_rc bash "${CORE}/verify-arg-consistency.sh")"

t_summary
