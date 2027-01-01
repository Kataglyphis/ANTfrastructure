#!/usr/bin/env bash
# The renderer's python3: the image installs the pinned parser, the smoke asserts it, and CI never downloads it. See docs/shared-script-libraries.md#the-renderers-python
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/scripts/06-packaging/*.py linux/scripts/06-packaging/*.sh
LIB="$(cd "${TESTS_DIR}/../lib" && pwd)"
REAL_PY="$(command -v "${PREFLIGHT_PYTHON:-python3}")"
t_source_functions "${LIB}/dartdoc-build.sh" _dartdoc_build_parser_pin || exit 1
t_needs uv command -v uv
# The real export of the real lock: the pin every probe below compares against.
PIN="$(bash -c 'source "$1/dartdoc-build.sh" && _dartdoc_build_locked_pin' _ "${LIB}")"
LOCK="$(cd "${LIB}/../../../quality/dartdoc" && pwd)/uv.lock"
_WORK="$(mktemp -d)"
trap 'rm -rf "${_WORK}"' EXIT

# _prepare <parser version|absent> <image dir> [VAR=value...]: prints the chosen interpreter, "venv" when the host venv ran, and the exit code.
_prepare() {
  local parser="$1" image="$2" dir
  shift 2
  dir="$(mktemp -d "${_WORK}/py.XXXXXX")"
  mkdir -p "${dir}/stub/markdown_it" "${dir}/bin"
  if [ "${parser}" = absent ]; then
    printf 'raise ImportError("no parser")\n' > "${dir}/stub/markdown_it/__init__.py"
  else
    printf '__version__ = "%s"\n' "${parser}" > "${dir}/stub/markdown_it/__init__.py"
  fi
  # A stub package ahead of site-packages: the image's own python3 carries the real parser.
  printf '#!/usr/bin/env bash\nPYTHONPATH="%s" exec "%s" "$@"\n' "${dir}/stub" "${REAL_PY}" > "${dir}/bin/python3"
  chmod +x "${dir}/bin/python3"
  # Into a file, not a pipe: err() must exit this shell, and the variable must survive.
  env -u CI -u DARTDOC_BUILD_PYTHON PATH="${dir}/bin:${PATH}" "$@" bash -c '
    source "$1/dartdoc-build.sh"
    _DARTDOC_BUILD_IMAGE_VENV="$2"
    _dartdoc_build_host_venv() { echo venv; DARTDOC_BUILD_PYTHON=/venv/bin/python; }
    dartdoc_build_prepare_python_env > "$3" 2>&1
    grep -x venv "$3"
    echo "python=${DARTDOC_BUILD_PYTHON:-}"' _ "${LIB}" "${image}" "${dir}/log" 2>/dev/null
  echo "rc=$?"
}
NO_IMAGE="${_WORK}/no-image"
IMAGE="${_WORK}"

t_case "the pin is read from quality/dartdoc's uv.lock, the one copy"
t_assert_eq 1 "$(printf '%s\n' "${PIN}" | grep -cE '^[0-9]+\.[0-9]+')" "the export of quality/dartdoc must pin markdown-it-py==X.Y"
t_assert_eq "${PIN}" "$(sed -n '/^name = "markdown-it-py"$/{n;s/^version = "\(.*\)"$/\1/p;}' "${LOCK}")" "the pin is the lock's markdown-it-py"

t_case "the real lock export carries markdown-it-py and mdurl"
_export="${_WORK}/dartdoc-requirements.txt"
t_assert_rc 0 bash "${LIB}/../01-core/uv-lock-export.sh" "${LIB}/../../../quality/dartdoc" "${_export}"
_mdurl="$(sed -n '/^name = "mdurl"$/{n;s/^version = "\(.*\)"$/\1/p;}' "${LOCK}")"
t_assert_contains "$(cat "${_export}")" "markdown-it-py==${PIN}" "the export carries the renderer pin"
t_assert_contains "$(cat "${_export}")" "mdurl==${_mdurl}" "the export also carries the parser's mdurl dependency"

t_case "a python3 that imports the pinned parser is used, inside or outside the image"
out="$(_prepare "${PIN}" "${IMAGE}" CI=true)"
t_assert_contains "${out}" "python=${_WORK}/py." "the image's python3 carries the parser"
t_assert_contains "${out}" "rc=0"
t_assert_eq 0 "$(printf '%s\n' "${out}" | grep -cx venv)" "nothing is downloaded when python3 has it"
t_assert_contains "$(_prepare "${PIN}" "${NO_IMAGE}")" "python=${_WORK}/py."

t_case "an image from before the last pin is used as long as the major version is the same"
out="$(_prepare "${PIN%%.*}.0.1" "${IMAGE}" CI=true)"
t_assert_contains "${out}" "python=${_WORK}/py."
t_assert_contains "${out}" "rc=0"
t_assert_eq 0 "$(printf '%s\n' "${out}" | grep -cx venv)"
t_assert_contains "$(_prepare "$((${PIN%%.*} + 1)).0.0" "${IMAGE}" CI=true)" "rc=1" "another major version is refused"

t_case "a workstation without the image takes only the pinned version"
t_assert_eq 1 "$(_prepare "${PIN%%.*}.0.1" "${NO_IMAGE}" | grep -cx venv)"

t_case "CI never downloads the parser: it fails and names the gap"
out="$(_prepare absent "${NO_IMAGE}" CI=true)"
t_assert_contains "${out}" "rc=1"
t_assert_eq 0 "$(printf '%s\n' "${out}" | grep -cx venv)"
t_assert_contains "$(_prepare 0.0.1 "${NO_IMAGE}" CI=true)" "rc=1" "another major version is not the pinned one"

t_case "inside the image (its /opt/venv) a missing parser fails too, CI or not"
out="$(_prepare absent "${IMAGE}")"
t_assert_contains "${out}" "rc=1"
t_assert_eq 0 "$(printf '%s\n' "${out}" | grep -cx venv)"

t_case "a workstation without the image builds the venv"
out="$(_prepare absent "${NO_IMAGE}")"
t_assert_contains "${out}" "rc=0"
t_assert_eq 1 "$(printf '%s\n' "${out}" | grep -cx venv)"
t_assert_contains "${out}" "python=/venv/bin/python"

t_case "the caller's interpreter wins over every probe"
out="$(_prepare absent "${IMAGE}" CI=true DARTDOC_BUILD_PYTHON=/given/python)"
t_assert_contains "${out}" "python=/given/python"
t_assert_contains "${out}" "rc=0"

t_case "a requirements file without the pin fails before any probe"
printf 'something-else==1.0\n' > "${_WORK}/req.txt"
t_assert_contains "$(_prepare "${PIN}" "${NO_IMAGE}" DARTDOC_BUILD_REQUIREMENTS="${_WORK}/req.txt")" "rc=1"

t_case "a lock that does not export fails before any probe, even with the parser at hand"
mkdir -p "${_WORK}/bad-uv"
printf '#!/usr/bin/env bash\n[ "$1" = --version ] && { echo "uv 0.0.0"; exit 0; }\nexit 3\n' > "${_WORK}/bad-uv/uv"
chmod +x "${_WORK}/bad-uv/uv"
t_assert_contains "$(_prepare "${PIN}" "${NO_IMAGE}" PATH="${_WORK}/bad-uv:${PATH}")" "rc=1"

mkdir -p "${_WORK}/host/linux/scripts/lib" "${_WORK}/host/linux/scripts/01-core"
export DARTDOC_TEST_RC=0
cat > "${_WORK}/host/linux/scripts/01-core/python_uv.sh" <<'STUB'
uv_ensure_installed() { return 0; }
uv_venv_create() { mkdir -p "$1/bin"; printf '#!/usr/bin/env bash\nexit 0\n' > "$1/bin/python"; chmod +x "$1/bin/python"; }
uv_pip_install_requirements() { printf 'requirements:%s\n' "$2" > "$DARTDOC_TEST_LOG"; return "${DARTDOC_TEST_RC:-0}"; }
uv_pip_install_locked_project() { printf 'project:%s\n' "$2" > "$DARTDOC_TEST_LOG"; return "${DARTDOC_TEST_RC:-0}"; }
STUB
_host_prepare() {
  env DARTDOC_TEST_LOG="${_WORK}/host.log" DARTDOC_BUILD_VENV_DIR="${_WORK}/venv space" "$@" bash -c '
    source "$1/dartdoc-build.sh"
    _DARTDOC_BUILD_LIB_DIR="$2"
    warn() { :; }
    _dartdoc_build_host_venv "${DARTDOC_BUILD_REQUIREMENTS:-}" || exit $?
    printf "python=%s\n" "$DARTDOC_BUILD_PYTHON"' _ "${LIB}" "${_WORK}/host/linux/scripts/lib"
}

t_case "the default host installation uses the shared locked project"
t_assert_rc 0 _host_prepare
t_assert_contains "$(cat "${_WORK}/host.log")" "project:${_WORK}/host/linux/scripts/lib/../../../quality/dartdoc"

t_case "the caller's requirements override keeps its original installation path"
t_assert_rc 0 _host_prepare DARTDOC_BUILD_REQUIREMENTS="${_WORK}/req.txt"
t_assert_contains "$(cat "${_WORK}/host.log")" "requirements:${_WORK}/req.txt"

t_case "failed installation cannot report a usable host environment"
t_assert_rc 1 _host_prepare DARTDOC_TEST_RC=42
t_assert_rc 1 _host_prepare DARTDOC_TEST_RC=42 DARTDOC_BUILD_REQUIREMENTS="${_WORK}/req.txt"

STV="${TESTS_DIR}/../06-packaging/setup-torch-venv.sh"
ASSEMBLE="${TESTS_DIR}/../03-media/runtime/assemble-torch-app.sh"
_STV_FNS="$(t_fn_src "${STV}" cross_skip && t_fn_src "${STV}" install_dartdoc_guide_parser \
  && t_fn_src "${STV}" dartdoc_guide_parser_requirers_met \
  && t_fn_src "${ASSEMBLE}" install_fallback_project_extras)" || exit 1
# _image_install [VAR=value...]: one recording harness for both venv install paths; UV_CHECK_* feeds pip check.
_image_install() {
  local install_fn=install_dartdoc_guide_parser
  if [ "${1:-}" = --fallback ]; then
    install_fn=install_fallback_project_extras
    shift
  fi
  rm -f "${_WORK}/uv.log" "${_WORK}/req.last"
  env UV_LOG="${_WORK}/uv.log" UV_RC=0 EXPORT_RC=0 UV_CHECK_RC=0 UV_CHECK_OUT="Checked 3 packages in 1ms" REQ_LAST="${_WORK}/req.last" "$@" bash -c '
    set -euo pipefail
    eval "$1"
    VENV=/opt/venv
    uv_lock_export() {
      printf "export %s\n" "$1" >> "${UV_LOG}"
      printf "%s" "$2" > "${REQ_LAST}"
      printf "markdown-it-py==1.0 \\\n    --hash=sha256:00\nmdurl==0.1.2 \\\n    --hash=sha256:00\n" > "$2"
      return "${EXPORT_RC}"
    }
    uv() {
      printf "%s\n" "$*" >> "${UV_LOG}"
      [ "$2" = check ] || return "${UV_RC}"
      printf "%s\n" "${UV_CHECK_OUT}"
      return "${UV_CHECK_RC}"
    }
    "${2}"' _ "${_STV_FNS}" "${install_fn}"
}

t_case "the image installs the parser from an export of the copied lock, by hash"
t_assert_rc 0 _image_install BUILD_MODE=native
_req="$(cat "${_WORK}/req.last" 2>/dev/null)"
t_assert_eq "export /opt/scripts/packaging/dartdoc"$'\n'"pip install --python /opt/venv/bin/python --require-hashes -r ${_req}"$'\n'"pip check --python /opt/venv/bin/python" \
  "$(cat "${_WORK}/uv.log" 2>/dev/null)" "the lock is exported, every file it names is checked against its hash, then the venv's requirers"
t_assert_eq gone "$([ -n "${_req}" ] && [ ! -e "${_req}" ] && echo gone || echo "left:${_req}")" "the export is removed after the install"
t_assert_fails _image_install BUILD_MODE=native UV_RC=7
t_assert_fails _image_install BUILD_MODE=native EXPORT_RC=1
t_assert_eq "export /opt/scripts/packaging/dartdoc" "$(cat "${_WORK}/uv.log" 2>/dev/null)" "a failed export installs nothing"
t_assert_rc 0 _image_install BUILD_MODE=cross
t_assert_eq absent "$([ -e "${_WORK}/uv.log" ] && echo present || echo absent)" "a pure cross artifact has no venv to install into"

t_case "the riscv64 docs fallback resolves with the dartdoc lock as constraints"
t_assert_rc 0 _image_install --fallback BUILD_MODE=native APP_DIR=/opt/OrchestrANT
_log="$(cat "${_WORK}/uv.log")"
_req="$(cat "${_WORK}/req.last")"
t_assert_eq "export /opt/scripts/packaging/dartdoc" "$(printf '%s\n' "${_log}" | head -n 1)" \
  "the renderer lock is exported before resolution"
t_assert_contains "${_log}" "pip install --constraints ${_req} /opt/OrchestrANT[docs]" \
  "the docs resolver receives the renderer pin as a constraint"
t_assert_contains "${_log}" "pip install optuna" "the existing optuna fallback stays in place"
t_assert_eq gone "$([ -n "${_req}" ] && [ ! -e "${_req}" ] && echo gone || echo left)" \
  "the temporary constraints are removed after success"
t_assert_contains "$(cat "${ASSEMBLE}")" "source_required_symbol uv_lock_export" \
  "the child process loads the exporter instead of inheriting it from the parent"

t_case "a failed constraint export installs nothing and honors the extras override"
t_assert_fails _image_install --fallback BUILD_MODE=native APP_DIR=/opt/OrchestrANT EXPORT_RC=7
t_assert_eq "export /opt/scripts/packaging/dartdoc" "$(cat "${_WORK}/uv.log")" \
  "a failed export cannot fall back to an unconstrained resolution"
t_assert_rc 0 _image_install --fallback BUILD_MODE=native APP_DIR=/opt/OrchestrANT EXPORT_RC=7 APP_EXTRAS_REQUIRED=0
t_assert_eq "export /opt/scripts/packaging/dartdoc" "$(cat "${_WORK}/uv.log")" \
  "the override still refuses an unconstrained resolution"

t_case "the docs retry and required-override behavior stays unchanged"
t_assert_fails _image_install --fallback BUILD_MODE=native APP_DIR=/opt/OrchestrANT UV_RC=1
t_assert_eq 3 "$(grep -c 'pip install .*\[docs\]' "${_WORK}/uv.log")" "three docs attempts"
_req="$(cat "${_WORK}/req.last")"
t_assert_eq gone "$([ -n "${_req}" ] && [ ! -e "${_req}" ] && echo gone || echo left)" \
  "the temporary constraints are removed after the final failure"
t_assert_rc 0 _image_install --fallback BUILD_MODE=native APP_DIR=/opt/OrchestrANT UV_RC=1 APP_EXTRAS_REQUIRED=0

t_case "the install fails when the pin breaks a package that requires markdown-it-py or mdurl"
t_assert_fails _image_install BUILD_MODE=native UV_CHECK_RC=1 \
  UV_CHECK_OUT='The package `myst-parser` requires `markdown-it-py~=4.2`, but `5.0.0` is installed'
t_assert_fails _image_install BUILD_MODE=native UV_CHECK_RC=1 \
  UV_CHECK_OUT='The package `some-renderer` requires `mdurl~=0.2`, but `0.1.2` is installed'
t_assert_rc 0 _image_install BUILD_MODE=native UV_CHECK_RC=1 \
  UV_CHECK_OUT="The package \`torch\` requires \`nvidia-nccl-cu13\`, but it's not installed"
t_assert_fails _image_install BUILD_MODE=native UV_CHECK_RC=2 UV_CHECK_OUT='error: Failed to inspect Python interpreter'

t_case "uv's own report on a venv whose markdown-it-py a requirer rejects fails the check"
t_needs uv command -v uv
t_needs "a venv with bin/python, which Windows does not make" test ! -d /c/Windows
_RV="${_WORK}/requirers-venv" _RV_SITE=""
if UV_CACHE_DIR="${_WORK}/uv-cache" UV_PYTHON_DOWNLOADS=never uv venv --offline -q --python "${REAL_PY}" "${_RV}" >/dev/null 2>&1; then
  _RV_SITE="$("${_RV}/bin/python" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])' 2>/dev/null)"
fi
t_assert_eq yes "$([ -d "${_RV_SITE}" ] && echo yes || echo no)" "uv builds the fixture venv offline"
# _dist <dist-info stem> <name> <version> [Requires-Dist...]: the installed metadata uv pip check reads, WHEEL included.
_dist() {
  mkdir -p "${_RV_SITE}/$1.dist-info"
  printf '%s\n' "Metadata-Version: 2.1" "Name: $2" "Version: $3" "${@:4}" > "${_RV_SITE}/$1.dist-info/METADATA"
  printf '%s\n' "Wheel-Version: 1.0" "Root-Is-Purelib: true" "Tag: py3-none-any" > "${_RV_SITE}/$1.dist-info/WHEEL"
}
_real_check() {
  env UV_CACHE_DIR="${_WORK}/uv-cache" VENV="${_RV}" bash -c 'set -euo pipefail; eval "$1"; dartdoc_guide_parser_requirers_met' _ "${_STV_FNS}"
}
if [ -d "${_RV_SITE}" ]; then
  _dist markdown_it_py-9.9.9 markdown-it-py 9.9.9 "Requires-Dist: mdurl~=0.1"
  _dist mdurl-0.1.2 mdurl 0.1.2
  _dist unrelated-1.0 unrelated 1.0 "Requires-Dist: never-installed"
  t_assert_rc 0 _real_check
  _dist myst_parser-5.1.0 myst-parser 5.1.0 "Requires-Dist: markdown-it-py~=4.2"
  t_assert_fails _real_check
fi

t_case "the install runs after the app's extras and before the venv is byte-compiled"
_MAIN="$(t_fn_src "${STV}" main)" || exit 1
t_assert_eq "setup_torch_app install_dartdoc_guide_parser bytecompile_venv" \
  "$(printf '%s\n' "${_MAIN}" | grep -oE '^  (setup_torch_app|install_dartdoc_guide_parser|bytecompile_venv)$' | xargs)" \
  "an earlier install loses to the extras' markdown-it-py; a later one ships without .pyc"

t_case "Dockerfile.torch copies the lock and the export helper to those paths before the venv RUN"
DF="${TESTS_DIR}/../../Dockerfile.torch"
_run="$(grep -nE 'bash /opt/scripts/packaging/setup-torch-venv\.sh$' "${DF}" | cut -d: -f1)"
for _line in 'COPY quality/dartdoc/pyproject.toml quality/dartdoc/uv.lock /opt/scripts/packaging/dartdoc/' \
  'COPY --chmod=755 linux/scripts/01-core/uv-lock-export.sh /opt/scripts/core/uv-lock-export.sh'; do
  _copy="$(grep -nxF "${_line}" "${DF}" | cut -d: -f1)"
  t_assert_eq before "$([ -n "${_copy}" ] && [ -n "${_run}" ] && [ "${_copy}" -lt "${_run}" ] && echo before || echo "copy=${_copy:-none} run=${_run:-none}")" "${_line}"
done
t_assert_contains "$(cat "${STV}")" "/opt/scripts/core/uv-lock-export.sh" "setup-torch-venv.sh sources the helper from the path the Dockerfile copies it to"

t_case "the runtime smoke holds /opt/venv to the pin the renderer reads"
_SB="$(t_rt_sandbox)"
trap 'rm -rf "${_WORK}" "${_SB}"' EXIT
t_assert_contains "$(t_fn_src "${TESTS_DIR}/../06-packaging/smoke-runtime-image.sh" main)" 'check_python_runtime "${image_tag}" "${target_arch}"'
t_assert_contains "$(t_fn_src "${TESTS_DIR}/../06-packaging/check-python-runtime.sh" check_python_runtime)" 'check_dartdoc_guide_parser "$1" "$2"'
t_assert_eq "${LIB}" "$(bash -c 'source "$1" >/dev/null 2>&1; cd "${_PYRT_DARTDOC_LIB}" && pwd' _ "${TESTS_DIR}/../06-packaging/check-python-runtime.sh")" \
  "the smoke reads the hub's own lock"
_smoke() { t_rt_recorded "${_SB}" "$1" "_PYRT_DARTDOC_LIB=$(printf '%q' "${2:-${LIB}}")" check_dartdoc_guide_parser img amd64; }
t_assert_contains "$(_smoke $'entrypoint banner\nmarkdown_it '"${PIN}")" "FAILURES=0"
t_assert_contains "$(_smoke 'markdown_it 0.0.1')" "FAILURES=1" "another version is not the pinned one"
t_assert_contains "$(_smoke "markdown_it ${PIN}.post1")" "FAILURES=1" "a version that only starts with the pin"
t_assert_contains "$(_smoke "ModuleNotFoundError: No module named 'markdown_it'")" "FAILURES=1"
_out="$(_smoke "markdown_it ${PIN}" "${_WORK}/no-lib")"
t_assert_contains "${_out}" "FAILURES=1" "without a pin the image goes unchecked, which is no pass"
t_assert_contains "${_out}" "no markdown-it-py pin read from quality/dartdoc's uv.lock beside ${_WORK}/no-lib"

t_summary
