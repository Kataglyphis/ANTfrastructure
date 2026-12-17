#!/usr/bin/env bash
# verify_no_cache_guard.py over fixture checkouts and the hub's own call sites, and append_fresh_run_args. See docs/build-cache-tiers.md#the-no-cache-flag-empties-cache-mounts
set -u
FLAG="--no-cache"
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/Dockerfile* linux/llm-stack/Dockerfile linux/webserver/Dockerfile windows/Dockerfile* windows/scripts/diagnostics/*Dockerfile*
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
HUB="$(cd "${SCRIPTS}/../.." && pwd)"
_work="$(t_mktemp -d)"
HOT=$'FROM base\nARG FRESH_RUN_ID\nRUN --mount=type=cache,target=/c true\n'
COLD=$'FROM base\nRUN true\n'

# _repo <rel> <text> [<rel> <text>...]: a checkout tracking those files, plus Dockerfile.hot and Dockerfile.cold.
_repo() {
  local d; d="$(mktemp -d "${_work}/repo.XXXXXX")"
  printf '%s' "${HOT}" > "${d}/Dockerfile.hot"
  printf '%s' "${COLD}" > "${d}/Dockerfile.cold"
  while [ "$#" -ge 2 ]; do
    mkdir -p "${d}/$(dirname "$1")"
    printf '%s\n' "$2" > "${d}/$1"
    shift 2
  done
  git -C "${d}" init -q && git -C "${d}" add -A
  printf '%s' "${d}"
}

_guard() { "${PREFLIGHT_PYTHON:-python3}" "${SCRIPTS}/verify_no_cache_guard.py" --root "$@"; }
_rc() { t_rc _guard "$1"; }
_out() { t_out _guard "$1"; }
_absent() { t_assert_eq 0 "$(printf '%s' "$1" | grep -c -e "$2" || true)" "$3"; }

_section_sites() {
  local d
  t_case "the flag over a Dockerfile without a cache mount passes"
  t_assert_eq 0 "$(_rc "$(_repo build.sh "nerdctl build ${FLAG} -f Dockerfile.cold .")")" "a cold Dockerfile"

  t_case "a cache-mount Dockerfile under the flag fails, with its line, its file and the fix"
  d="$(_repo build.sh "nerdctl build ${FLAG} -f Dockerfile.hot .")"
  t_assert_eq 1 "$(_rc "${d}")" "a hot Dockerfile"
  t_assert_contains "$(_out "${d}")" "build.sh:1: the no-cache flag over Dockerfile.hot, which has 1 cache mount(s)"
  t_assert_contains "$(_out "${d}")" "Fix: re-run with a per-run build arg instead: append_fresh_run_args"

  t_case "a conditional flag over a Dockerfile the gate cannot name fails"
  d="$(_repo build.sh "nerdctl build \${NO_CACHE:+${FLAG}} -f \"\${dockerfile}\" .")"
  t_assert_eq 1 "$(_rc "${d}")" "a variable with no literal"
  t_assert_contains "$(_out "${d}")" "build.sh:1: the no-cache flag over a Dockerfile this gate cannot name"

  t_case "a variable assigned one literal, or a default, names its Dockerfile"
  d="$(_repo build.sh "df=Dockerfile.hot"$'\n'"nerdctl build ${FLAG} -f \"\${df}\" .")"
  t_assert_contains "$(_out "${d}")" "over Dockerfile.hot, which has 1 cache mount(s)"
  d="$(_repo build.sh "nerdctl build ${FLAG} -f \"\${DF:-Dockerfile.cold}\" .")"
  t_assert_eq 0 "$(_rc "${d}")" "the default is what ships"

  t_case "a continued command and an array literal are one statement"
  d="$(_repo build.sh "nerdctl build \\"$'\n'"  ${FLAG} \\"$'\n'"  -f Dockerfile.hot .")"
  t_assert_contains "$(_out "${d}")" "build.sh:2: the no-cache flag over Dockerfile.hot"
  d="$(_repo build.sh "cmd=("$'\n'"  nerdctl build"$'\n'"  ${FLAG}"$'\n'"  -f Dockerfile.hot"$'\n'")")"
  t_assert_contains "$(_out "${d}")" "build.sh:3: the no-cache flag over Dockerfile.hot"

  t_case "Python, a workflow and a Makefile are scanned"
  t_assert_eq 1 "$(_rc "$(_repo b.py "run(['nerdctl', 'build', '${FLAG}', '-f', 'Dockerfile.hot', '.'])")")" "python"
  t_assert_eq 1 "$(_rc "$(_repo .github/workflows/w.yml "      - run: docker build ${FLAG} -f Dockerfile.hot .")")" "yaml"
  t_assert_eq 1 "$(_rc "$(_repo Makefile $'\t'"docker build ${FLAG} -f Dockerfile.hot .")")" "make"
}

_section_ignored() {
  local d
  t_case "comments, a package tool's flag, assertions and tests are not builds"
  d="$(_repo a.sh "# nerdctl build ${FLAG} -f Dockerfile.hot" b.sh "uv pip install ${FLAG} x  # -f Dockerfile.hot" \
    c.py "assert '${FLAG}' not in command" tests/d.sh "nerdctl build ${FLAG} -f Dockerfile.hot .")"
  t_assert_eq 0 "$(_rc "${d}")" "nothing here builds with the flag"
  _absent "$(_out "${d}")" "FAIL" "no finding"

  t_case "a PowerShell help block is a comment, the lines after it are code"
  d="$(_repo a.ps1 "<#"$'\n'".NOTES"$'\n'"  never ${FLAG}"$'\n'"#>"$'\n'"& \$bk build --opt 'filename=Dockerfile.hot' '${FLAG}'")"
  t_assert_contains "$(_out "${d}")" "a.ps1:5: the no-cache flag over Dockerfile.hot"
  _absent "$(_out "${d}")" "a.ps1:3" "the help block is skipped"

  t_case "a PowerShell array names its Dockerfile through a Join-Path assignment"
  d="$(_repo diag/a.ps1 "\$dockerfile = Join-Path \$PSScriptRoot 'Dockerfile.probe'"$'\n'"& docker @('build', '${FLAG}', '-f', \$dockerfile, '.')" \
    diag/Dockerfile.probe "FROM base")"
  t_assert_eq 0 "$(_rc "${d}")" "a probe Dockerfile beside the script, without a cache mount"
}

_section_guard() {
  local d
  t_case "a helper that reads the Dockerfile for a cache mount may pass the flag"
  d="$(_repo h.sh $'fresh() {\n  if ! grep -q -e "--mount=type=cache" "$1"; then\n    out+=('"${FLAG}"$')\n  fi\n}')"
  t_assert_eq 0 "$(_rc "${d}")" "the helper decides per Dockerfile"
  t_case "the same helper without the check fails, and a comment is no check"
  d="$(_repo h.sh $'fresh() {\n  # --mount=type=cache\n  out+=('"${FLAG}"$')\n}')"
  t_assert_eq 1 "$(_rc "${d}")" "a comment naming the mount is not a check"
}

_section_dockerfiles() {
  local d
  t_case "a cache mount needs the ARG before the stage's first RUN"
  t_assert_eq 1 "$(_rc "$(_repo Dockerfile.x $'FROM base\nRUN --mount=type=cache,target=/c true')")" "no ARG"
  d="$(_repo Dockerfile.x $'FROM base AS a\nRUN --mount=type=cache,target=/c true\nARG FRESH_RUN_ID')"
  t_assert_contains "$(_out "${d}")" "Dockerfile.x:1: stage a RUNs without ARG FRESH_RUN_ID before its first RUN"

  t_case "the ARG may have no default"
  d="$(_repo Dockerfile.x $'FROM base\nARG FRESH_RUN_ID=1\nRUN --mount=type=cache,target=/c true')"
  t_assert_contains "$(_out "${d}")" "ARG FRESH_RUN_ID at line 2 has a default"

  t_case "a stage inherits the ARG from the stage it is FROM, also through a global ARG's default"
  d="$(_repo Dockerfile.x $'ARG PARENT=root\nFROM base AS root\nARG FRESH_RUN_ID\nFROM root AS child\nRUN --mount=type=cache,target=/c true\nFROM ${PARENT} AS other\nRUN true')"
  t_assert_eq 0 "$(_rc "${d}")" "both children inherit"
  d="$(_repo Dockerfile.x $'FROM base AS root\nARG FRESH_RUN_ID\nFROM other AS child\nRUN --mount=type=cache,target=/c true')"
  t_assert_contains "$(_out "${d}")" "stage child RUNs without ARG FRESH_RUN_ID"

  t_case "a checkout without a Dockerfile is refused, not passed"
  d="$(mktemp -d "${_work}/empty.XXXXXX")"
  printf 'x\n' > "${d}/a.sh"
  git -C "${d}" init -q && git -C "${d}" add -A
  t_assert_eq 2 "$(_rc "${d}")" "nothing to grade"
}

# The hub's call sites and Dockerfiles, copied into a checkout: the mutation mirror has no .git.
_section_hub() {
  local d f
  t_case "the hub's build call sites and Dockerfiles pass"
  d="$(mktemp -d "${_work}/hub.XXXXXX")"
  for f in linux/scripts/01-core/build-helpers.sh linux/scripts/01-core/cross-stage-build.sh \
           linux/scripts/01-core/runtime-build-fns.sh linux/scripts/lib-runtime-wheels.sh windows/Build-Buildkit.ps1 \
           windows/scripts/diagnostics/Test-CudaCache.ps1; do
    install -D -m 0644 "${HUB}/${f}" "${d}/${f}"
  done
  while IFS= read -r f; do
    install -D -m 0644 "${f}" "${d}/${f#"${HUB}"/}"
  done < <(find "${HUB}/linux" "${HUB}/windows" -name 'Dockerfile*' -type f ! -name '*.ps1' ! -path '*/tests/*')
  git -C "${d}" init -q && git -C "${d}" add -A
  t_assert_eq 0 "$(_rc "${d}")" "$(_out "${d}" | grep -e FAIL | head -3)"
}

_section_helper() {
  local out
  eval "$(sed -n -e '/^append_fresh_run_args() {/,/^}/p' -e '/^append_fresh_run_args_when() {/,/^}/p' \
    "${SCRIPTS}/01-core/build-helpers.sh")"
  local d; d="$(_repo Dockerfile.bare $'FROM base\nRUN --mount=type=cache,target=/c true')"
  t_case "append_fresh_run_args: the flag only without a cache mount"
  local -a args=()
  append_fresh_run_args args "${d}/Dockerfile.cold"
  t_assert_eq "${FLAG}" "${args[*]}" "a cold Dockerfile keeps the flag"
  args=()
  append_fresh_run_args args "${d}/Dockerfile.hot"
  t_assert_contains "${args[*]}" "--build-arg FRESH_RUN_ID=" "a hot one re-runs on the ARG"
  _absent "${args[*]}" "${FLAG}" "and never takes the flag"
  local first="${args[*]}"
  args=()
  append_fresh_run_args args "${d}/Dockerfile.hot"
  t_assert_eq "${first}" "${args[*]}" "one id for the whole run, so a retry hits its own cache"

  t_case "append_fresh_run_args: a cache mount without the ARG, or no file, fails loudly"
  args=()
  out="$(append_fresh_run_args args "${d}/Dockerfile.bare" 2>&1)"
  t_assert_eq 1 "$?" "a bare cache mount"
  t_assert_contains "${out}" "has cache mounts but no ARG FRESH_RUN_ID"
  t_assert_eq 1 "$(t_rc append_fresh_run_args args "${d}/missing")" "an unreadable Dockerfile"

  t_case "append_fresh_run_args_when: nothing while the switch is unset"
  args=()
  append_fresh_run_args_when "" args "${d}/Dockerfile.hot"
  t_assert_eq 0 "${#args[@]}" "an unset switch adds nothing"
  append_fresh_run_args_when 1 args "${d}/Dockerfile.hot"
  t_assert_contains "${args[*]}" "--build-arg FRESH_RUN_ID=" "a set one runs fresh"
}

t_sections _section_sites _section_ignored _section_guard _section_dockerfiles _section_hub _section_helper -- "$@"
t_summary
