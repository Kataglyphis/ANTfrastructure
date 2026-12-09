#!/usr/bin/env bash
# The torch smoke suites' stand-ins: a library to dlopen, a venv python over ${W}/site, dist-info and the probe loader.
STV="${TESTS_DIR}/../06-packaging/smoke-torch-venv.sh"
W="$(t_mktemp -d)"
STANDIN_SO="$(ldconfig -p 2>/dev/null | sed -n 's/.*libz\.so\.1 .*=> //p' | head -1)"
[ -f "${STANDIN_SO}" ] || { echo "SKIP: no libz to stand in for a torch library"; exit 0; }
mkdir -p "${W}/venv/bin"
printf '#!/usr/bin/env bash\nexec python3 -I -c "import sys; sys.path.insert(0, sys.argv.pop(1)); exec(compile(sys.stdin.read(), \\"-\\", \\"exec\\"))" %q "$@"\n' "${W}/site" > "${W}/venv/bin/python"
chmod +x "${W}/venv/bin/python"
export PY="${W}/venv/bin/python"

# _torch_standin <library> <python>: a fresh ${W}/site whose torch loads the library, then runs the python.
_torch_standin() {
  rm -rf "${W}/site"; mkdir -p "${W}/site/torch"
  printf 'import ctypes, types\nctypes.CDLL("%s")\n%s\n' "$1" "$2" > "${W}/site/torch/__init__.py"
}

# _dists <name=version>...: a dist-info under ${W}/site for each.
_dists() {
  local dist ver
  for dist in "$@"; do
    ver="${dist#*=}"; dist="${dist%%=*}"
    mkdir -p "${W}/site/${dist}-${ver}.dist-info"
    printf 'Metadata-Version: 2.1\nName: %s\nVersion: %s\n' "${dist}" "${ver}" > "${W}/site/${dist}-${ver}.dist-info/METADATA"
  done
}

# _stv_run <assert> <smoke-torch-venv.sh function>...: the assert over the stand-in venv, with pass and fail echoed.
_stv_run() {
  local fn src=""
  for fn in _stv_verdict "${@:2}"; do src+="$(t_fn_src "${STV}" "${fn}")"$'\n'; done
  bash -c "source $(printf %q "${TESTS_DIR}/test-harness.sh")"$'\n'"${src}"'pass() { echo "PASS $*"; }; fail() { echo "FAIL $*"; }; '"$1" 2>&1
}
