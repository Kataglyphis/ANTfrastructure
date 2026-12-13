#!/usr/bin/env bash
# <out> [run path] [RPATH]: a shared library with that run path, as DT_RUNPATH unless the third word says RPATH.
_lib() {
  local out="$1" dtags=--enable-new-dtags
  mkdir -p "$(dirname "${out}")"
  if [ "$#" -lt 2 ]; then cc -shared -fPIC -o "${out}" "${WORK}/fixture.c"; return; fi
  [ "${3:-}" != RPATH ] || dtags=--disable-new-dtags
  cc -shared -fPIC "-Wl,${dtags}" "-Wl,-rpath,$2" -o "${out}" "${WORK}/fixture.c"
}
# <tree> <command...>: the command with the two ORT run-path roots under the tree appended.
_with_roots() {
  local tree="$1"
  shift
  "$@" "${tree}/usr/local/lib/onnxruntime-*" "${tree}/opt/venv/lib/python3*/site-packages/onnxruntime*"
}
