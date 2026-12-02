#!/usr/bin/env bash
# The shipped interpreters' runtime checks: venv bytecode, the bundle builder's relocated CPython and the guide renderer's parser.

# Sourced by smoke-runtime-image.sh; sets no shell options.
_PYRT_HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
_PYRT_DARTDOC_LIB="${_PYRT_HERE}/../lib"

# The smoke's one entry here, so a further interpreter check does not grow the frozen smoke-runtime-image.sh.
check_python_runtime() {
  check_venv_bytecode "$1" "$2"
  check_relocatable_python "$1" "$2"
  check_dartdoc_guide_parser "$1" "$2"
}

# uid 1001 cannot write __pycache__ into root-owned /opt/venv, so an uncompiled venv re-parses every start.
check_venv_bytecode() {
  local image_tag="$1"
  local target_arch="$2"
    echo "--- AP2: venv byte-compiled (.pyc present) ---"
    if _rt_run \
      bash -lc 'find /opt/venv/lib -name "*.pyc" -print -quit 2>/dev/null | grep -q .'; then
      echo "  OK: /opt/venv ships .pyc (AP2 intact)"
    else
      fail "AP2 REGRESSED: no .pyc anywhere under /opt/venv/lib — venv not byte-compiled (VENV_COMPILE gate broken?)"
    fi
    echo ""
}

# python-app-bundle.sh stages this interpreter; a moved copy must run there. docs/python-app-bundles.md#the-relocated-image-cpython
check_relocatable_python() {
  # shellcheck disable=SC2034  # _rt_run reads image_tag by dynamic scope
  local image_tag="$1"
  local target_arch="$2"
  local tool out
  echo "--- Functional: the image's CPython runs from a moved copy (RELOCATABLE-PY) ---"
  tool="$(cat "${_PYRT_HERE}/python-relocate.py" 2>/dev/null)" || tool=""
  if [ -z "${tool}" ]; then
    fail "RELOCATABLE-PY: ${_PYRT_HERE}/python-relocate.py is missing, so the bundle runtime goes unproved"
    echo ""
    return 0
  fi
  out="$(_rt_run -e "PY_RELOCATE=${tool}" bash -c 'd="$(mktemp -d)" && printf "%s" "${PY_RELOCATE}" > "${d}/relocate.py" &&
    /usr/local/bin/python3 -I "${d}/relocate.py" stage --python /usr/local/bin/python3 --dest "${d}/tree" &&
    /usr/local/bin/python3 -I "${d}/relocate.py" check --tree "${d}/tree" && echo RELOCATE_DONE' 2>&1)" || true
  printf '%s\n' "${out}" | sed 's/^/  /'
  # Pattern matches, not grep -q: under pipefail an early grep exit fails the printf feeding it.
  if [[ $'\n'"${out}"$'\n' == *$'\nRELOCATE_DONE\n'* && $'\n'"${out}" != *$'\nFAIL: '* ]]; then
    pass "RELOCATABLE-PY: a moved copy of /usr/local's CPython runs on ${target_arch}"
  else
    fail "RELOCATABLE-PY: the image's CPython does not stage or run once moved on ${target_arch}; python-app-bundle.sh would fail"
  fi
  echo ""
}

# Inside the image dartdoc-build.sh fails rather than download, so /opt/venv must hold the pin it reads. docs/shared-script-libraries.md#the-parser-in-the-image
check_dartdoc_guide_parser() {
  local image_tag="$1" target_arch="$2" pin out=""
  echo "--- Functional: /opt/venv carries the dartdoc guide renderer's parser (DARTDOC-PARSER) ---"
  pin="$(bash -c 'source "$1" && _dartdoc_build_parser_pin "$2"' _ \
    "${_PYRT_DARTDOC_LIB}/dartdoc-build.sh" "${_PYRT_DARTDOC_LIB}/dartdoc-guides.requirements.txt" 2>/dev/null)" || pin=""
  if [ -n "${pin}" ]; then
    out="$(_rt_run /opt/venv/bin/python3 -I -c 'import markdown_it; print("markdown_it", markdown_it.__version__)' 2>&1)" || true
    printf '%s\n' "${out}" | sed 's/^/  /'
  fi
  if [ -z "${pin}" ]; then
    fail "DARTDOC-PARSER: no markdown-it-py pin read from ${_PYRT_DARTDOC_LIB}/dartdoc-guides.requirements.txt, so the image goes unchecked"
  elif [[ $'\n'"${out}"$'\n' == *$'\n'"markdown_it ${pin}"$'\n'* ]]; then
    pass "DARTDOC-PARSER: /opt/venv/bin/python3 imports markdown-it-py ${pin} on ${target_arch}"
  else
    fail "DARTDOC-PARSER: /opt/venv/bin/python3 in ${image_tag} does not import markdown-it-py ${pin} on ${target_arch}; a docs build in the image fails before rendering a guide"
  fi
  echo ""
}
