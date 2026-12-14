#!/usr/bin/env bash
# A locked pyproject that takes a package by path from a submodule needs Renovate to clone submodules, or lock maintenance fails.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
ROOT="${TESTS_DIR%/linux/scripts/tests}"

# _submodule_paths <root>: one submodule path per line.
_submodule_paths() {
  if [ ! -f "$1/.gitmodules" ]; then return 0; fi
  git config -f "$1/.gitmodules" --get-regexp path | awk '{print $2}'
}

# _path_sources_in_submodules <root>: "<pyproject> -> <path>" for each path source that lands inside a submodule.
_path_sources_in_submodules() {
  local root="$1" py dir src sub
  while IFS= read -r py; do
    [ -f "${root}/${py}.lock" ] || [ -f "${root}/$(dirname "${py}")/uv.lock" ] || continue
    dir="$(dirname "${py}")"
    while IFS= read -r src; do
      src="$(realpath -m --relative-to="${root}" "${root}/${dir}/${src}")"
      while IFS= read -r sub; do
        case "${src}/" in "${sub}/"*) printf '%s -> %s\n' "${py}" "${src}" ;; esac
      done < <(_submodule_paths "${root}")
    done < <(sed -n 's/.*path *= *"\([^"]*\)".*/\1/p' "${root}/${py}")
  done < <(cd "${root}" && find . -name pyproject.toml -not -path './third_party/*' -not -path '*/.venv/*' -not -path '*/node_modules/*' | sed 's|^\./||' | LC_ALL=C sort)
}

# _clones <config>: yes when the Renovate config clones submodules.
_clones() { python3 -I -c 'import json,sys; print("yes" if json.load(open(sys.argv[1])).get("cloneSubmodules") is True else "no")' "$1"; }

t_case "the hub's docs lock reads a submodule, so the hub's Renovate config clones submodules (mutation)"
_hits="$(_path_sources_in_submodules "${ROOT}")"
t_assert_contains "${_hits}" "docs/pyproject.toml -> third_party/DocumANTation/" "the case this rule exists for is still detected"
t_assert_eq "yes" "$(_clones "${ROOT}/.github/renovate.json")"

t_case "the detector: a path inside a submodule counts, a path beside it does not"
_w="$(t_mktemp -d)"
printf '[submodule "sub"]\n\tpath = third_party/sub\n\turl = x\n' > "${_w}/.gitmodules"
mkdir -p "${_w}/a" "${_w}/b"
printf 'x = { path = "../third_party/sub/pkg" }\n' > "${_w}/a/pyproject.toml"; : > "${_w}/a/uv.lock"
printf 'y = { path = "../third_party/subway/pkg" }\n' > "${_w}/b/pyproject.toml"; : > "${_w}/b/uv.lock"
t_assert_eq "a/pyproject.toml -> third_party/sub/pkg" "$(_path_sources_in_submodules "${_w}")"

t_case "the shared preset leaves consumers' submodules alone"
t_assert_eq "no" "$(_clones "${ROOT}/default.json")" "a consumer would clone its large submodules for nothing"

t_summary
