#!/usr/bin/env bash
# preflight.sh — fast no-build checks before a cross rebuild; PREFLIGHT_ONLY/PREFLIGHT_SKIP take slug lists.
set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "${REPO_ROOT}" || exit 1

KNOWN_SLUGS=(crlf-guard crlf-blobs shellcheck stdout-returns copy-coverage addon-closure context-paths critical-fixes patch-integrity code-dupes artifact-parity \
             arg-consistency version-snapshot mirror-consistency runtime-paths env-knobs \
             dockerfile-lint workflow-lint python-lint python-types secret-scan android-parity script-tests acl-pin stage-graph \
             pkg-names \
             advert-keys \
             masked-decls \
             trailing-conditional \
             run-and-lists \
             knob-order \
             pester-lane \
             apt-update-retry \
             no-cache-guard \
             comment-size \
             code-size \
             code-complexity \
             dead-functions \
             large-files \
             readme-length \
             consumer-lanes \
             agents-drift \
             shellcheck-warnings \
             mutations \
             gate-registry \
             shared-config \
             cmake-format \
             cmake-presets \
             test-deps \
             doc-links doc-dupes doc-moves doc-prose patch-register sbom)
# Before the hooks and Python checks: the proof-receipt verifier reads the list on a bare runner.
if [ "${1:-}" = --list-gates ]; then printf '%s\n' "${KNOWN_SLUGS[@]}"; exit 0; fi

GREEN='\033[0;32m'; RED='\033[0;31m'; YELLOW='\033[0;33m'; BOLD='\033[1m'; NC='\033[0m'
FAILED=()
RAN_CHECKS=0
RAN_SLUGS=()

. linux/scripts/lib/git-hooks-check.sh
_HOOKS_FIX="$(git_hooks_fix "${REPO_ROOT}" "${REPO_ROOT}")"
if [ -n "${_HOOKS_FIX}" ]; then
  printf "${RED}✗${NC} no git hooks in %s, so its commits and pushes run no gate; install them: %s\n" "${REPO_ROOT}" "${_HOOKS_FIX}" >&2
  exit 1
fi

. linux/scripts/01-core/pinned-python.sh
if [ -z "${PREFLIGHT_PYTHON:-}" ]; then
  PREFLIGHT_PYTHON="$(resolve_pinned_python linux/scripts/01-core/versions.env || true)"
fi
export PREFLIGHT_PYTHON
if [ -z "${PREFLIGHT_PYTHON:-}" ]; then
  printf "${RED}✗${NC} no working Python found for the Python-based checks.\n" >&2
  printf "   Need Python %s, the versions.env pin\n" "$(pinned_python_major_minor linux/scripts/01-core/versions.env)" >&2
  printf "   Set PREFLIGHT_PYTHON to a real interpreter, e.g.\n" >&2
  printf "     PREFLIGHT_PYTHON=\"uv run --no-project python\"\n" >&2
  exit 1
fi
# Windows consoles' cp1252 codec cannot print the checks' ✓/✗.
export PYTHONUTF8=1

: "${PREFLIGHT_ONLY:=}"
: "${PREFLIGHT_SKIP:=}"


_in_csv() {  # _in_csv needle csv
  local needle="$1" csv="$2" item
  local -a _items=()
  IFS=',' read -ra _items <<< "${csv}"
  for item in "${_items[@]}"; do [ "${item}" = "${needle}" ] && return 0; done
  return 1
}

for _sel in ${PREFLIGHT_ONLY} ${PREFLIGHT_SKIP}; do
  IFS=',' read -ra _slugs <<< "${_sel}"
  for _slug in "${_slugs[@]}"; do
    _known=1
    for _k in "${KNOWN_SLUGS[@]}"; do [ "${_k}" = "${_slug}" ] && _known=0; done
    if [ "${_known}" -ne 0 ]; then
      printf "${RED}Unknown preflight slug: %s${NC} (known: %s)\n" "${_slug}" "${KNOWN_SLUGS[*]}" >&2
      exit 2
    fi
  done
done

check_selected() {  # check_selected slug -> 0 if this check should run
  local slug="$1"
  if [ -n "${PREFLIGHT_ONLY}" ]; then _in_csv "${slug}" "${PREFLIGHT_ONLY}" && return 0 || return 1; fi
  if [ -n "${PREFLIGHT_SKIP}" ]; then _in_csv "${slug}" "${PREFLIGHT_SKIP}" && return 1 || return 0; fi
  return 0
}

# A systemd unit or cron job drops ~/.local/bin, which failed every uv-backed gate separately; refuse once, naming the cause.
for _slug in cmake-format python-lint python-types script-tests; do
  check_selected "${_slug}" || continue
  command -v uv >/dev/null 2>&1 && break
  printf "${RED}✗${NC} uv is not on PATH, and the %s gate needs it.\n   PATH=%s\n" "${_slug}" "${PATH}" >&2
  printf "   From a user unit, start it with linux/scripts/run-user-unit.sh, which keeps the caller's PATH.\n" >&2
  exit 1
done
unset _slug

# Empty unless the work tree equals HEAD: only then can a pass be bound to a tree. See docs/proof-receipts.md#make-a-receipt
_PF_PROOF_TREE="$(${PREFLIGHT_PYTHON} linux/scripts/proof_receipt.py tree 2>/dev/null || true)"

# shellcheck source=linux/scripts/lib-ordered-jobs.sh
source linux/scripts/lib-ordered-jobs.sh
# An interrupted preflight takes its running gates down with it (lib-ordered-jobs.sh's oj_reap).
trap 'oj_reap' EXIT
# PREFLIGHT_JOBS: slugs at once, default one per CPU; 1 runs each slug as it is reached, as before.
PREFLIGHT_JOBS="$(oj_count PREFLIGHT_JOBS)" || exit 2
# Alone, outside the batch: cmake-format builds a venv in the tree the walkers read, and the mutation gate copies the tree.
PREFLIGHT_FIRST="cmake-format"
PREFLIGHT_LAST="mutations"
PF_SLUGS=()
PF_NAMES=()

# <i> <rc> <log>: one slug's report, exactly as the serial path prints it; ordered-jobs calls it in registration order.
_pf_report() {
  printf "\n${BOLD}== %s ==${NC}\n" "${PF_NAMES[$1]}"
  cat "$3"
  if [ "$2" = 0 ]; then
    printf "${GREEN}✓ %s${NC}\n" "${PF_NAMES[$1]}"
  else
    printf "${RED}✗ %s${NC}\n" "${PF_NAMES[$1]}"
    FAILED+=("${PF_NAMES[$1]}")
  fi
}

_pf_run_recorded() {
  local i first="" last=""
  [ "${#PF_SLUGS[@]}" -gt 0 ] || return 0
  for i in "${!PF_SLUGS[@]}"; do
    if _in_csv "${PF_SLUGS[$i]}" "${PREFLIGHT_FIRST}"; then first+=" ${i}"; fi
    if _in_csv "${PF_SLUGS[$i]}" "${PREFLIGHT_LAST}"; then last+=" ${i}"; fi
  done
  # Side by side, no gate may write bytecode into the tree another gate is walking.
  export PYTHONDONTWRITEBYTECODE=1
  oj_run "${PREFLIGHT_JOBS}" _pf_report "${first}" "${last}"
}

run_check() {
  local slug="$1" name="$2"; shift 2
  check_selected "${slug}" || return 0
  RAN_CHECKS=$((RAN_CHECKS + 1))
  RAN_SLUGS+=("${slug}")
  if [ "${PREFLIGHT_JOBS}" -gt 1 ]; then
    PF_SLUGS+=("${slug}"); PF_NAMES+=("${name}"); oj_add "$@"
    return 0
  fi
  printf "\n${BOLD}== %s ==${NC}\n" "${name}"
  if "$@"; then
    printf "${GREEN}✓ %s${NC}\n" "${name}"
  else
    printf "${RED}✗ %s${NC}\n" "${name}"
    FAILED+=("${name}")
  fi
}

# 0. Only git's w/ column counts: buildkit snapshots the worktree. See docs/gate-reports.md#crlf-guard-the-worked-example
check_crlf_guard() {
  bash linux/scripts/verify-shell-eol.sh . --shebang-attrs
}
run_check crlf-guard "working-tree CRLF guard"    check_crlf_guard
# 0b. Committed blobs, not the worktree, so CI grades it too. See docs/line-endings.md#the-crlf-blobs-gate
run_check crlf-blobs "committed-blob CRLF guard" ${PREFLIGHT_PYTHON} linux/scripts/verify_blob_eol.py

# 1. Shell lint gate (shellcheck -S error across all scripts).
run_check shellcheck "shellcheck gate"            bash linux/scripts/lint-shell.sh

# 2. log() on fd 1 glues log lines onto a $(f) value; every /opt/scripts path is COPY'd into its image.
run_check stdout-returns "stdout-as-return-value" ${PREFLIGHT_PYTHON} linux/scripts/verify_stdout_returns.py
run_check copy-coverage "script COPY coverage"    ${PREFLIGHT_PYTHON} linux/scripts/verify_script_copy_coverage.py
run_check addon-closure "add-on script closure"   ${PREFLIGHT_PYTHON} linux/scripts/verify_addon_script_closure.py
# 2b. Every COPY/mount source still exists in its build context.
run_check context-paths "Dockerfile context paths" ${PREFLIGHT_PYTHON} linux/scripts/verify_dockerfile_context_paths.py

# 3. Critical-fix source integrity (incl. fix6: native-GCC system paths, bugs D/E).
run_check critical-fixes "critical fixes"         bash linux/scripts/verify-critical-fixes.sh

# 3b. Patch files are well-formed unified diffs AND still referenced (no orphans).
run_check patch-integrity "patch integrity"       bash linux/scripts/verify-patch-integrity.sh

# 3b2. Token-normalised, so a renamed clone still matches.
run_check code-dupes "code duplication"           ${PREFLIGHT_PYTHON} docs/scripts/verify_code_dupes.py

# 3c. Dockerfile.package artifact COPY paths stay canonical.
run_check artifact-parity "artifact copy parity"  bash linux/scripts/verify-artifact-copy-parity.sh

# 4. Dockerfile ARG names/values agree with versions.env + forwarding.
run_check arg-consistency "ARG consistency"       bash linux/scripts/01-core/verify-arg-consistency.sh

# 5. A missing script fails, never skips: absence means a broken tree or rename.
if [ -f docs/scripts/sync_versions.py ]; then
  run_check version-snapshot "version snapshot"   ${PREFLIGHT_PYTHON} docs/scripts/sync_versions.py --check
else
  run_check version-snapshot "version snapshot"   bash -c 'echo "docs/scripts/sync_versions.py MISSING (moved/renamed? update preflight.sh)" >&2; exit 1'
fi

# Docs cross-references + index coverage.
if [ -f docs/scripts/verify_doc_links.py ]; then
  run_check doc-links "docs cross-references"     ${PREFLIGHT_PYTHON} docs/scripts/verify_doc_links.py
else
  run_check doc-links "docs cross-references"     bash -c 'echo "docs/scripts/verify_doc_links.py MISSING (moved/renamed? update preflight.sh)" >&2; exit 1'
fi

# Docs duplication; a stale doc-dupes.allow entry fails too.
if [ -f docs/scripts/verify_doc_dupes.py ]; then
  run_check doc-dupes "docs duplication"          ${PREFLIGHT_PYTHON} docs/scripts/verify_doc_dupes.py
else
  run_check doc-dupes "docs duplication"          bash -c 'echo "docs/scripts/verify_doc_dupes.py MISSING (moved/renamed? update preflight.sh)" >&2; exit 1'
fi

# Consumer repos link hub pages by path and see a move only at their next pin bump. See docs/writing-docs.md#moving-or-deleting-a-page
run_check doc-moves "moved doc pages" ${PREFLIGHT_PYTHON} docs/scripts/verify_doc_moves.py

# Prose rates only fall: each page against its file in docs/scripts/doc-prose/. See docs/code-quality-tooling.md#doc-prose-doc-prose
run_check doc-prose "docs prose ratchet" ${PREFLIGHT_PYTHON} linux/scripts/verify_doc_prose.py

# Every local upstream change has a complete record and the register tables match them. See docs/patch-register.md#the-gate-patch-register
run_check patch-register "local patch register" ${PREFLIGHT_PYTHON} docs/scripts/patch_register.py --check

# The curated SBOM covers the source-built (copyleft) components syft cannot read.
if [ -f docs/scripts/generate_sbom.py ]; then
  run_check sbom "curated SBOM"                   ${PREFLIGHT_PYTHON} docs/scripts/generate_sbom.py --check
else
  run_check sbom "curated SBOM"                   bash -c 'echo "docs/scripts/generate_sbom.py MISSING (moved/renamed? update preflight.sh)" >&2; exit 1'
fi

# KNOB_GATE=1 makes a ${VAR:-} knob without an owner a hard failure.
if [ -f linux/scripts/lint-env-knobs.sh ]; then
  run_check env-knobs "env-knob registry" env KNOB_GATE=1 bash linux/scripts/lint-env-knobs.sh
else
  run_check env-knobs "env-knob registry" bash -c 'echo "lint-env-knobs.sh MISSING (moved/renamed? update preflight.sh)" >&2; exit 1'
fi

# 6. Canonical Ubuntu mirror ARGs present across Dockerfiles.
if [ -f linux/scripts/01-core/verify-ubuntu-mirror-consistency.sh ]; then
  run_check mirror-consistency "ubuntu mirror consistency" bash linux/scripts/01-core/verify-ubuntu-mirror-consistency.sh
else
  run_check mirror-consistency "ubuntu mirror consistency" bash -c 'echo "verify-ubuntu-mirror-consistency.sh MISSING (moved/renamed? update preflight.sh)" >&2; exit 1'
fi

# 6b. A dead distro package name kills a stage hours in; offline degrades to a loud SKIP.
run_check pkg-names "distro package names" ${PREFLIGHT_PYTHON} linux/scripts/verify_package_names.py
run_check advert-keys "advertised version keys" ${PREFLIGHT_PYTHON} linux/scripts/verify_advertised_keys.py
run_check masked-decls "masked declarations" ${PREFLIGHT_PYTHON} linux/scripts/verify_masked_assignments.py
# A trailing bare test or `&&` list returns its status and kills set -e callers.
run_check trailing-conditional "trailing-conditional returns" ${PREFLIGHT_PYTHON} linux/scripts/verify_trailing_conditional.py
# A failed && member under set -e only ends its list, so a later command in the RUN decides its exit.
run_check run-and-lists "RUN && errexit" ${PREFLIGHT_PYTHON} linux/scripts/verify_run_and_lists.py
# A knob defaulted inside one function and read before it runs stops a chain hours in under set -u.
run_check knob-order "knob default order" ${PREFLIGHT_PYTHON} linux/scripts/verify_knob_order.py
# A Windows-only It in an unmarked suite lets a Linux mutation shard pass a mutant only that It kills.
run_check pester-lane "pester windows-lane marker" ${PREFLIGHT_PYTHON} linux/scripts/verify_pester_lane.py
# One bare apt-get update against a syncing mirror fails a chain hours in.
run_check apt-update-retry "apt update routing" ${PREFLIGHT_PYTHON} linux/scripts/verify_apt_update_routing.py
# BuildKit empties every cache mount a no-cache build touches. See docs/build-cache-tiers.md#the-no-cache-flag-empties-cache-mounts
run_check no-cache-guard "no-cache flag over cache mounts" ${PREFLIGHT_PYTHON} linux/scripts/verify_no_cache_guard.py
run_check comment-size "comment block size" ${PREFLIGHT_PYTHON} linux/scripts/verify_comment_size.py
run_check code-size "code size (functions + files)" ${PREFLIGHT_PYTHON} linux/scripts/verify_code_size.py
run_check code-complexity "cyclomatic complexity + nesting" ${PREFLIGHT_PYTHON} linux/scripts/verify_code_complexity.py
run_check dead-functions "dead shell functions" ${PREFLIGHT_PYTHON} linux/scripts/verify_dead_functions.py
# Data belongs in ModelANT/AssetANT: a new large file here would be in every clone's history for good.
run_check large-files "large data files" ${PREFLIGHT_PYTHON} linux/scripts/verify_large_files.py
# A README is an overview; detail belongs in docs/. See docs/repository-family.md#the-readme-rule
run_check readme-length "README length" ${PREFLIGHT_PYTHON} linux/scripts/verify_readme_length.py
# Every quality lane the tree needs; the hub's allow rows name what runs instead. See docs/code-quality-tooling.md#consumer-lanes-consumer-lanes
run_check consumer-lanes "consumer lanes" ${PREFLIGHT_PYTHON} linux/scripts/verify_consumer_lanes.py
# Over the hub this is only the duplicate-line check. See docs/code-quality-tooling.md#agents-drift-agents-drift
run_check agents-drift "AGENTS.md repeated lines" ${PREFLIGHT_PYTHON} linux/scripts/verify_agents_drift.py
run_check shellcheck-warnings "shellcheck warning ratchet" ${PREFLIGHT_PYTHON} linux/scripts/verify_shellcheck_warnings.py
# See docs/mutation-gate.md#the-mutation-gate-in-ci-sharded
: "${PREFLIGHT_MUTATION_SHARD:=}"
: "${PREFLIGHT_MUTATION_COSTS:=}"
run_check mutations "mutation gate (can the tests fail?)" ${PREFLIGHT_PYTHON} docs/scripts/verify_mutations.py \
  ${PREFLIGHT_MUTATION_SHARD:+--shard "${PREFLIGHT_MUTATION_SHARD}"} \
  ${PREFLIGHT_MUTATION_COSTS:+--shard-costs "${PREFLIGHT_MUTATION_COSTS}"}
run_check gate-registry "gate proof registry" ${PREFLIGHT_PYTHON} linux/scripts/verify_gate_registry.py

# The bash twin: no hub Linux image ships pwsh. See shared/config/README.md
check_shared_config() {
  bash shared/config/sync-shared-config.sh --repo-root . --check
}
run_check shared-config "shared config owner-root sync" check_shared_config

# Subshell: the bootstrap's venv activate must not leak onto our PATH.
check_cmake_format() {
  (
    set -euo pipefail
    source linux/scripts/lib/code-quality.sh
    mkdir -p "${PWD}/logs/tools"
    CODE_QUALITY_VENV_DIR="${PWD}/logs/tools/cmake-format-linux"
    CODE_QUALITY_CMAKE_SEARCH_ROOT=.
    # The Windows patch shims' bytes are layer-cache keys; venvs can carry pip .cmake files.
    CODE_QUALITY_CMAKE_EXCLUDE_PATHS=(
      './.git/*' './third_party/*' './external/*'
      './windows/scripts/patches/*' './.venv*' './out/*' './logs/*'
    )
    code_quality_ensure_cmake_format
    local files=()
    mapfile -t files < <(code_quality_find_cmake_files)
    if [[ ${#files[@]} -eq 0 ]]; then
      echo "cmake-format gate: the CMake file walk returned nothing - a broken scope/exclude list must not pass vacuously" >&2
      exit 1
    fi
    echo "checking ${#files[@]} CMake file(s) against .cmake-format.yaml"
    code_quality_run_cmake_format --check "${files[@]}"
  )
}
run_check cmake-format "cmake-format check" check_cmake_format

# The base presets the C++ consumers include, read by the same module their integrity suite uses.
run_check cmake-presets "CMake base presets" bash linux/scripts/verify-cmake-presets.sh

# 7. Runtime PATH/LD_LIBRARY_PATH/PKG_CONFIG_PATH match runtime-paths.env.
if [ -f linux/scripts/04-runtime/verify-runtime-paths.sh ]; then
  run_check runtime-paths "runtime path consistency" bash linux/scripts/04-runtime/verify-runtime-paths.sh
else
  run_check runtime-paths "runtime path consistency" bash -c 'echo "verify-runtime-paths.sh MISSING (moved/renamed? update preflight.sh)" >&2; exit 1'
fi

# 8. Dockerfile lint (hadolint, policy in .hadolint.yaml).
run_check dockerfile-lint "dockerfile lint (hadolint)" bash linux/scripts/lint-dockerfiles.sh

# 9. Arm a ramped workflow convention here once the repo is clean of it; until then workflow-conventions.allow holds it.
run_check workflow-lint "workflow lint (actionlint)" env WORKFLOW_CONVENTIONS_GATE=permissions,job-timeout,sha-pin bash linux/scripts/lint-workflows.sh

# Python gate: hard-fails only on real-error classes; full ruleset is advisory.
run_check python-lint "python lint (ruff)" bash linux/scripts/lint-python.sh
run_check python-types "python types (ty)" bash linux/scripts/lint-python-types.sh

# Secret scan (enforcing); a false positive goes in .gitleaksignore with a justification.
run_check secret-scan "secret scan (gitleaks)" bash linux/scripts/lint-secrets.sh

# 10. The five parallel Android library stages stay identical modulo ANDROID_LIB.
run_check android-parity "android stage parity" bash linux/scripts/01-core/verify-android-stage-parity.sh

# The selector's inputs: a suite that walks the tree says what it reads. See docs/test-tiers.md#declaring-what-a-suite-reads
run_check test-deps "suite dependency declarations" ${PREFLIGHT_PYTHON} linux/scripts/test_impact.py check

# 11. Unit tests for the tag/build-arg/disk-guard logic in linux/scripts.
run_check script-tests "linux script unit tests" bash linux/scripts/tests/run-tests.sh

# The ACL commit check: its suite runs the helper as a program, so the gate owns that file.
run_check acl-pin "ACL commit pin" bash linux/scripts/tests/test-acl-commit-pin.sh

# Stage-graph self-consistency (parent refs, dockerfiles, tags, cycles).
run_check stage-graph "cross stage graph validation" bash -c '
  source linux/scripts/01-core/modules.sh 2>/dev/null || true
  source linux/scripts/01-core/build-helpers.sh
  source linux/scripts/01-core/platform.sh
  source linux/scripts/01-core/tag-naming.sh
  source linux/scripts/01-core/stage-defs.sh
  IMAGE_REPO="${IMAGE_REPO:-preflight-check}" cross_stage_validate_graph'

# See docs/gate-operations.md#the-gates-run-side-by-side.
if ! _pf_run_recorded; then
  printf "${RED}ordered-job runner failed; refusing a green summary${NC}\n" >&2
  exit 1
fi

# Warn-only: a submodule pin unreachable on its remote breaks every job that clones it.
_probe_submodule_pushed() {  # dir
  local dir="$1" recorded remote_tips tip
  [ -e "${dir}/.git" ] || return 0
  recorded="$(git -C "${dir}" rev-parse HEAD 2>/dev/null || true)"
  [ -n "${recorded}" ] || return 0
  # Offline, no remote or an auth failure all yield nothing: stay silent.
  remote_tips="$(timeout 10 git -C "${dir}" ls-remote --heads --tags origin 2>/dev/null | awk '{print $1}' || true)"
  [ -n "${remote_tips}" ] || return 0
  if grep -qxF "${recorded}" <<<"${remote_tips}"; then return 0; fi
  # Ancestry works only for remote tips whose objects are already local; a stale ref shows up as a false alarm.
  for tip in ${remote_tips}; do
    if git -C "${dir}" cat-file -e "${tip}^{commit}" 2>/dev/null \
       && git -C "${dir}" merge-base --is-ancestor "${recorded}" "${tip}" 2>/dev/null; then
      return 0
    fi
  done
  printf "${YELLOW}NOTE:${NC} submodule %s pin %.9s is not reachable on its remote (likeliest a STALE remote-tracking ref: run \`git -C %s fetch\` and re-run; otherwise an unpushed local commit or an upstream rewrite) — push it before a build/docs job that clones it.\n" \
    "${dir}" "${recorded}" "${dir}"
}
while IFS= read -r _sub_path; do
  [ -n "${_sub_path}" ] && _probe_submodule_pushed "${_sub_path}"
done < <(git config --file .gitmodules --get-regexp '\.path$' 2>/dev/null | awk '{print $2}')
unset -f _probe_submodule_pushed 2>/dev/null || true

printf "\n${BOLD}=== preflight summary ===${NC}\n"
# A PREFLIGHT_ONLY/PREFLIGHT_SKIP that selects nothing must not report green.
if [ "${RAN_CHECKS:-0}" -eq 0 ]; then
  printf "${RED}No preflight checks ran${NC} (PREFLIGHT_ONLY/PREFLIGHT_SKIP selected nothing) — refusing to report green.\n"
  exit 2
fi
if [ "${#FAILED[@]}" -eq 0 ]; then
  printf "${GREEN}All preflight checks passed.${NC} Safe to start the cross rebuild.\n"
  if [ -n "${_PF_PROOF_TREE}" ]; then
    ${PREFLIGHT_PYTHON} linux/scripts/proof_receipt.py record --start-tree "${_PF_PROOF_TREE}" \
      --mutation-shard "${PREFLIGHT_MUTATION_SHARD}" "${RAN_SLUGS[@]/#/--gate=}" || printf '%bNOTE:%b no proof receipt written\n' "${YELLOW}" "${NC}"
  fi
  exit 0
fi
printf "${RED}%d check(s) failed:${NC}\n" "${#FAILED[@]}"
printf "${YELLOW}  - %s${NC}\n" "${FAILED[@]}"
printf "Fix these before a multi-hour rebuild.\n"
exit 1
