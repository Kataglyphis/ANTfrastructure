#!/usr/bin/env bash
# Keeps a compiler-cache launcher and libpython out of CPython's sysconfig, which downstream builds read. This gate does not read python-X.Y.pc or pythonX.Y-config. docs/build-cache-tiers.md#the-cpython-sysconfig-names-no-launcher

# The sysconfig text files: the module, its JSON twin and the config Makefile.
python_sysconfig_text_files() {
  find "$1" -maxdepth 2 -type f \( -name '_sysconfigdata_*.py' -o -name '_sysconfig_vars_*.json' -o -path '*/config-*/Makefile' \)
}

# Strips a launcher that prefixes a compiler in a value, bare or as a path: "sccache gcc" becomes "gcc".
python_scrub_sysconfig_cache() {
  local f
  while IFS= read -r f; do
    sed -E -i -e "s#(^|[[:space:]\"'=])([^[:space:]\"'=]*/)?s?ccache[[:space:]]+#\1#g" "${f}"
  done < <(python_sysconfig_text_files "$1")
  find "$1" -path '*/__pycache__/_sysconfig*' -name '*.pyc' -type f -delete
}

# A cache named as a command word fails the build.
python_sysconfig_names_cache() {
  if grep -E -q -e "(^|[[:space:]\"'=])([^[:space:]\"'=]*/)?s?ccache([[:space:]\"']|\$)" "$1"; then
    printf 'ERROR: %s names a compiler cache launcher\n' "$1" >&2
    return 1
  fi
}

# A LIBPYTHON that is not empty links libpython into every extension: docs/linux-cross-failures.md#could-not-run-sizeof-test-binary
python_sysconfig_links_libpython() {
  local hit
  hit="$(grep -E -o -m 1 -e "(^|[\"'])LIBPYTHON(=|[\"']: [\"'])[[:space:]]*[^[:space:]\"']+" "$1")" || return 0
  printf 'ERROR: %s links libpython into everything built against it: %s\n' "$1" "${hit}" >&2
  return 1
}

# Every rule for one file, in one place, so the native and the cross verifier cannot drift apart.
python_sysconfig_file_clean() {
  local rc=0
  python_sysconfig_names_cache "$1" || rc=1
  python_sysconfig_links_libpython "$1" || rc=1
  return "${rc}"
}

# Fails loudly when a shipped sysconfig names a cache as a command word or links libpython, or the tree has too few files to check.
python_verify_sysconfig_clean() {
  local libdir="$1" f n=0 rc=0
  while IFS= read -r f; do
    n=$((n + 1))
    python_sysconfig_file_clean "${f}" || rc=1
  done < <(python_sysconfig_text_files "${libdir}")
  while IFS= read -r f; do
    if grep -a -q -e 'ccache ' "${f}"; then
      printf 'ERROR: %s (bytecode) names a compiler cache launcher\n' "${f}" >&2
      rc=1
    fi
  done < <(find "${libdir}" -path '*/__pycache__/_sysconfig*' -name '*.pyc' -type f)
  if [ "${n}" -lt 3 ]; then
    printf 'ERROR: %s sysconfig text file(s) under %s, expected at least 3\n' "${n}" "${libdir}" >&2
    rc=1
  fi
  return "${rc}"
}
