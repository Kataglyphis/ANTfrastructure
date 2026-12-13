#!/usr/bin/env bash
# Keeps a compiler-cache launcher out of CPython's sysconfig, which downstream builds read: docs/build-cache-tiers.md#the-cpython-sysconfig-names-no-launcher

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

# One rule for both verifiers: a cache named as a command word fails the build.
python_sysconfig_names_cache() {
  if grep -E -q -e "(^|[[:space:]\"'=])([^[:space:]\"'=]*/)?s?ccache([[:space:]\"']|\$)" "$1"; then
    printf 'ERROR: %s names a compiler cache launcher\n' "$1" >&2
    return 1
  fi
}

# Fails loudly when a shipped sysconfig names a cache as a command word, or the tree has too few files to check.
python_verify_sysconfig_clean() {
  local libdir="$1" f n=0 rc=0
  while IFS= read -r f; do
    n=$((n + 1))
    python_sysconfig_names_cache "${f}" || rc=1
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
