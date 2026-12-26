#!/usr/bin/env bash
# Offline fixtures grade static references; runtime-built paths still need consumer checks; arguments select sections (-k declared).
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
GATE="${SCRIPTS}/verify_consumer_inventory.py"
PY="${PREFLIGHT_PYTHON:-python3}"
D='docs/'

_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# A hub-shaped tree: one entry point per verdict the report can reach.
_hub() {
  local d
  d="$(mktemp -d "${_work}/hub.XXXXXX")"
  mkdir -p "${d}/linux/scripts"
  printf '#!/usr/bin/env bash\ntrue\n' > "${d}/linux/scripts/called-by-consumer.sh"
  printf '#!/usr/bin/env bash\ntrue\n' > "${d}/linux/scripts/hub-internal.sh"
  printf '#!/usr/bin/env bash\ntrue\n' > "${d}/linux/scripts/only-mentioned.sh"
  # It names its own path: a file naming itself is not a caller.
  printf '#!/usr/bin/env bash\necho linux/scripts/nobody-names-it.sh\n' \
    > "${d}/linux/scripts/nobody-names-it.sh"
  printf '%s\n' '-e ./third_party/DocumANTation/theme' > "${d}/requirements.txt"
  # One real module, or every Windows* name dangles and the module case passes for the wrong reason.
  mkdir -p "${d}/windows/scripts/modules"
  printf '%s\n' 'function Get-Thing { }' > "${d}/windows/scripts/modules/WindowsBuild.Common.psm1"
  # The hub's own use of one entry point, from a file that is not itself one.
  printf 'all:\n\tbash linux/scripts/hub-internal.sh\n' > "${d}/Makefile"
  git -C "${d}" init -q
  t_git_commit "${d}"
  printf '%s' "${d}"
}

# _consumer <plain|dangling|commented|backslash|escape|fixture|module> -- a consumer checkout, one reference kind per shape.
_consumer() {
  local d shape="$1"
  d="$(mktemp -d "${_work}/consumer.XXXXXX")"
  mkdir -p "${d}/scripts"
  {
    printf '#!/usr/bin/env bash\n'
    printf 'bash third_party/ANTfrastructure/linux/scripts/called-by-consumer.sh\n'
    case "${shape}" in
      dangling)  printf 'bash third_party/ANTfrastructure/linux/scripts/gone.sh\n' ;;
      commented) printf '# third_party/ANTfrastructure/linux/scripts/gone.sh was removed upstream\n' ;;
      escape)    printf '%s\n' "printf '  third_party/ANTfrastructure/linux/scripts/called-by-consumer.sh\\n'" ;;
    esac
  } > "${d}/scripts/build.sh"
  case "${shape}" in
    backslash)
      printf '%s\n' '& "third_party\ANTfrastructure\linux\scripts\gone.ps1"' > "${d}/scripts/Build-Windows.ps1" ;;
    fixture)
      mkdir -p "${d}/scripts/windows/tests"
      printf '%s\n' \
        "Should Match ([regex]::Escape('third_party\\ANTfrastructure\\windows\\scripts\\modules\\NoSuchModule.psm1'))" \
        > "${d}/scripts/windows/tests/Resolve-BuildModule.Tests.ps1" ;;
    module)
      { printf '%s\n' "Import-BuildModule @('WindowsBuild.Common', 'WindowsGone.Common')"
        printf '%s\n' "Resolve-BuildModule -Name 'WindowsAlsoGone.Common'"
        printf '%s\n' "Import-Module (Join-Path \$modulesDir 'WindowsThirdGone.Common.psm1')"
        printf '%s\n' "Import-BuildModule @('WindowsOwn.Common', 'WindowsFixtureOnly.Common')"
      } > "${d}/scripts/Build-Windows.ps1"
      mkdir -p "${d}/scripts/modules" "${d}/scripts/tests"
      printf 'function Get-Own { }\n' > "${d}/scripts/modules/WindowsOwn.Common.psm1"
      printf 'function Get-Fake { }\n' > "${d}/scripts/tests/WindowsFixtureOnly.Common.psm1" ;;
  esac
  printf 'We use third_party/ANTfrastructure/linux/scripts/only-mentioned.sh one day.\n' \
    > "${d}/README.md"
  git -C "${d}" init -q
  t_git_commit "${d}"
  printf '%s' "${d}"
}

# _inventory <file> <classes-json> [self-flag-for-the-hub]
_inventory() {
  local out="$1" classes="$2" self="${3:-true}"
  cat > "${out}" <<JSON
{
  "hub": { "owner": "Kataglyphis", "repo": "ANTfrastructure",
           "submodule_path": "third_party/ANTfrastructure" },
  "consumers": [
    { "name": "hub-self", "clone_url": "unused", "ref": "main", "self": ${self} },
    { "name": "consumer-a", "clone_url": "unused", "ref": "main", "self": false }
  ],
  "entry_point_classes": ${classes}
}
JSON
}

# _class <kind> <glob> [extra json members]: one entry-point class matched by path.
_class() { printf '{ "kind": "%s", "glob": "%s", "needle": "path"%s }' "$1" "$2" "${3:+, $3}"; }
_CLASSES="[ $(_class linux-script 'linux/scripts/*.sh') ]"
_ROOT_CLASS="[ $(_class root-file requirements.txt '"match": "root-file"') ]"
_CLASSES_EMPTY="[ $(_class linux-script 'linux/scripts/*.sh'), $(_class nothing-here 'no/such/dir/*.sh') ]"

REPORT=""
OUT=""; rc=0
# _run <hub> <consumer> <inventory> [extra args...]
_run() {
  local hub="$1" consumer="$2" inv="$3"
  shift 3
  REPORT="$(mktemp "${_work}/report.XXXXXX")"
  OUT="$("${PY}" "${GATE}" --inventory "${inv}" --hub-root "${hub}" --offline \
    --local "hub-self=${hub}" --local "consumer-a=${consumer}" \
    --report "${REPORT}" "$@" 2>&1)"
  rc=$?
}

# _clean <shape> <needle> <why> -- a consumer the gate must find nothing in.
_clean() {
  local shape="$1" needle="$2" why="$3" c
  c="$(_consumer "${shape}")"
  _run "${_h}" "${c}" "${_inv}"
  t_assert_eq "0" "${rc}" "${why}; output was: ${OUT}"
  t_assert_eq "" "$(printf '%s' "${OUT}" | grep -F "${needle}" || true)" \
    "the gate reported ${needle}, which is not a broken call"
  rm -rf "${c}"
}

# One report section: the verdict is the heading an entry point appears under.
_section() { sed -n "/^## $1 --/,/^## .* --/p" "${REPORT}"; }

if ! command -v "${PY}" >/dev/null 2>&1 || ! "${PY}" -c pass >/dev/null 2>&1; then
  t_case "python is unavailable"
  t_assert_eq "no-python" "no-python" "PREFLIGHT_PYTHON unset and python3 is a stub"
  t_summary
  exit 0
fi

_h="$(_hub)"
_c="$(_consumer plain)"
_inv="${_work}/inventory.json"
_inventory "${_inv}" "${_CLASSES}"

_REAL_INVENTORY="${SCRIPTS}/../../.github/consumers.json"
_REAL_CLASSES='import json, sys
classes = json.load(open(sys.argv[1], encoding="utf-8"))["entry_point_classes"]
'

_section_grading() {
  t_case "a tree whose answer is known in advance grades every entry point right"
  _run "${_h}" "${_c}" "${_inv}"
  t_assert_eq "0" "${rc}" "the fixture has no dangling reference; output was: ${OUT}"

  t_assert_contains "$(_section 'Reached by a consumer')" "linux/scripts/called-by-consumer.sh" \
    "a qualified call from an external repo is what 'load-bearing outside this repo' means"
  t_assert_contains "$(_section 'Reached by a consumer')" 'consumer-a (`scripts/build.sh:2`)' \
    "the verdict must carry the evidence; a status with no witness cannot be checked"

  t_assert_contains "$(_section 'Hub-internal only')" "linux/scripts/hub-internal.sh" \
    "reached only from the hub is NOT a consumer -- that distinction is the whole report"
  t_assert_eq "" "$(_section 'Reached by a consumer' | grep -F 'hub-internal.sh' || true)"

  t_assert_contains "$(_section 'Mentioned, never reached')" "linux/scripts/only-mentioned.sh" \
    "a name in a README keeps nothing alive; prose must not read as a call"

  t_assert_contains "$(_section 'Named by nobody')" "linux/scripts/nobody-names-it.sh" \
    "the only hit on it is its own file naming itself, which is not a caller"
}

_section_namesake() {
  t_case "a consumer file named like the hub entry point it calls is a caller"
  _twin_c="$(_consumer plain)"
  printf '#!/usr/bin/env bash\ntrue\n' > "${_h}/linux/scripts/same-name.sh"
  mkdir -p "${_twin_c}/linux/scripts"
  printf '#!/usr/bin/env bash\nbash third_party/ANTfrastructure/linux/scripts/same-name.sh\n' > "${_twin_c}/linux/scripts/same-name.sh"
  t_git_commit "${_h}"
  t_git_commit "${_twin_c}"
  _run "${_h}" "${_twin_c}" "${_inv}"
  t_assert_contains "$(_section 'Reached by a consumer')" 'consumer-a (`linux/scripts/same-name.sh:2`)' \
    "a consumer workflow or wrapper shares its hub callee's path; skipping it graded live callers as hub-internal"
  t_assert_contains "$(_section 'Named by nobody')" "linux/scripts/nobody-names-it.sh" \
    "the hub's own file naming itself is still no caller"
  rm -rf "${_twin_c}"
  git -C "${_h}" rm -q linux/scripts/same-name.sh || return 1
  t_git_commit "${_h}"
}

_section_root() {
  t_case "a root file ignores suffixes and other projects' requirement paths"
  _root_c="$(_consumer plain)"
  printf '%s\n' \
    'uv pip install -r linux/scripts/tool.requirements.txt' \
    'uv pip install -r /tmp/requirements.txt' \
    'uv pip install -r scripts/requirements.txt' \
    'uv pip install -r requirements.txt.bak' >> "${_root_c}/scripts/build.sh"
  printf '%s\n' 'local requirement' > "${_root_c}/scripts/requirements.txt"
  t_git_commit "${_root_c}"
  _inventory "${_work}/root-class.json" "${_ROOT_CLASS}"
  _run "${_h}" "${_root_c}" "${_work}/root-class.json"
  t_assert_eq 0 "${rc}" "a false requirement caller must not fail inventory"
  t_assert_contains "$(_section 'Named by nobody')" '`requirements.txt`' \
    "another file ending in requirements.txt is not the hub root file"

  t_case "the hub's rooted reference is internal; a qualified consumer reference is external"
  printf '%s\n' 'uv pip install -r ${REPO_ROOT}/require'"ments.txt" >> "${_h}/Makefile"
  t_git_commit "${_h}"
  _run "${_h}" "${_root_c}" "${_work}/root-class.json"
  t_assert_contains "$(_section 'Hub-internal only')" '`requirements.txt`' \
    "the hub's own root requirement is not an external call"
  printf '%s\n' 'uv pip install -r third_party/ANTfrastructure/require'"ments.txt" \
    'uv pip install -r third_party\\ANTfrastructure\\require'"ments.txt" >> "${_root_c}/scripts/build.sh"
  t_git_commit "${_root_c}"
  _run "${_h}" "${_root_c}" "${_work}/root-class.json"
  t_assert_contains "$(_section 'Reached by a consumer')" '`requirements.txt`' \
    "qualified slash and backslash references reach the hub root file"
  t_assert_contains "$(_section 'Reached by a consumer')" 'consumer-a (`scripts/build.sh:7`' \
    "the report preserves the executable caller's location"
  rm -rf "${_root_c}"
}

_section_declared() {
  t_case "the real inventory declares each shared file class with conservative filename matching"
t_assert_ok "${PY}" -c "${_REAL_CLASSES}"'
actual = {(c["kind"], c["glob"], c.get("alias")) for c in classes}
expected = {("linux-shared-library", "linux/scripts/lib/*.sh", "filename"),
            ("shared-python", "shared/python/*.py", None)}
sys.exit(not expected <= actual)' "${_REAL_INVENTORY}"

  t_case "every class of the real inventory matches a file of this hub, as the nightly run requires"
  _EMPTY="$("${PY}" -c "${_REAL_CLASSES}"'
from pathlib import Path
root = Path(sys.argv[2])
print(" ".join(c["kind"] for c in classes if not any(p.is_file() for p in root.glob(c["glob"]))))' \
    "${_REAL_INVENTORY}" "${SCRIPTS}/../..")"
  t_assert_eq "" "${_EMPTY}" "a class whose last file was deleted turns the consumer inventory red"
}

_section_shared() {
  t_case "shared library and requirements paths and dynamic basenames stay visible"
  mkdir -p "${_h}/linux/scripts/lib" "${_c}/scripts/local"
  printf 'source "${HERE}/internal.requirements.txt"\n' > "${_h}/linux/scripts/lib/shared-library.sh"
  printf 'unused\n' > "${_h}/linux/scripts/lib/internal.requirements.txt"
  printf 'unused\n' > "${_h}/linux/scripts/lib/unreferenced.requirements.txt"
  printf 'unused\n' > "${_h}/linux/scripts/lib/dynamic.requirements.txt"
  printf 'local\n' > "${_c}/scripts/local/dynamic.requirements.txt"
  printf '%s\n' 'source third_party/ANTfrastructure/linux/scripts/lib/shared-library.sh' \
    'cat "${SOME_DIR}/dynamic.requirements.txt"' \
    'cat "${SOME_DIR}/unreferenced.requirements.txt.bak"' >> "${_c}/scripts/build.sh"
  t_git_commit "${_h}"
  t_git_commit "${_c}"
  _LIB_CLASSES="$("${PY}" -c "${_REAL_CLASSES}"'
print(json.dumps([c for c in classes if c["kind"] == "linux-shared-library"]))' \
    "${_REAL_INVENTORY}")"
  _LIB_CLASSES="${_LIB_CLASSES%]}, $(_class lib-requirements 'linux/scripts/lib/*.requirements.txt' '"alias": "filename"') ]"
  _inventory "${_work}/lib-classes.json" "${_LIB_CLASSES}"
  _run "${_h}" "${_c}" "${_work}/lib-classes.json"
  t_assert_eq 0 "${rc}" "the shared library fixture must scan successfully"
  t_assert_contains "$(_section 'Reached by a consumer')" 'linux/scripts/lib/shared-library.sh' "a qualified library path is reached"
  t_assert_contains "$(_section 'Mentioned, never reached')" 'linux/scripts/lib/dynamic.requirements.txt' "an ambiguous basename is retained even when the consumer owns another file of that name"
  t_assert_contains "$(_section 'Hub-internal only')" 'linux/scripts/lib/internal.requirements.txt' "a sibling basename is a hub-internal use"
  t_assert_contains "$(_section 'Named by nobody')" 'linux/scripts/lib/unreferenced.requirements.txt' "a longer suffix must not impersonate the basename"
}

_section_shapes() {
  t_case "a BACKSLASH-spelled hub path is a hub path"
  # Half the fleet writes hub paths with backslashes.
  _cb="$(_consumer backslash)"
  _run "${_h}" "${_cb}" "${_inv}"
  t_assert_eq "1" "${rc}" "a dangling backslash path must fail the run like any other"
  t_assert_contains "${OUT}" "gone.ps1" "the finding must name the path it could not resolve"
  rm -rf "${_cb}"

  t_case "a printed hub path is a path, and the escape after it is not a segment"
  # A slash-spelled reference ends at the first backslash, so a printf escape is no path segment.
  _clean escape 'called-by-consumer.sh/n' \
    "the printed path exists; only the C escape after it is new"

  t_case "a consumer's TEST tree is a fixture tree, whatever the layout calls it"
  # A test tree naming a path that must not exist is the fixture doing its job, whatever the layout.
  _clean fixture 'NoSuchModule' \
    "a fixture path in a consumer's test tree must not fail the run"

  t_case "a module reached by NAME can dangle, in all three shapes"
  # A module is asked for by name, so only a name check catches it before "module not found" at runtime.
  _cm="$(_consumer module)"
  _run "${_h}" "${_cm}" "${_inv}"
  t_assert_eq "1" "${rc}" "three missing modules must fail the run"
  for _shape in WindowsGone.Common WindowsAlsoGone.Common WindowsThirdGone.Common; do
    t_assert_contains "${OUT}" "${_shape}" "the ${_shape} reference shape is not graded"
  done
  t_assert_eq "" "$(printf '%s' "${OUT}" | grep -F 'WindowsBuild.Common' || true)" \
    "a module the hub DOES ship must not be reported; that would make the check noise"
  # A Windows* name the consumer tracks is its own; a test tree's .psm1 is not.
  t_assert_eq "" "$(printf '%s' "${OUT}" | grep -F 'WindowsOwn.Common' || true)" \
    "a module the consumer tracks itself resolves through the fallback and must not dangle"
  t_assert_contains "${OUT}" "WindowsFixtureOnly.Common" \
    "a .psm1 that exists only in a test tree must not make its name the consumer's own"
  rm -rf "${_cm}"
}

_section_dangling() {
  t_case "an executable reference to a hub path that does not exist FAILS the run"
  _run "${_h}" "$(_consumer dangling)" "${_inv}"
  t_assert_eq "1" "${rc}" "a caller pointing at nothing is the other half of this question"
  t_assert_contains "${OUT}" "names a hub path that does not exist"
  t_assert_contains "${OUT}" "linux/scripts/gone.sh"

  t_case "the same missing path in a COMMENT is prose, not a broken call"
  _run "${_h}" "$(_consumer commented)" "${_inv}"
  t_assert_eq "0" "${rc}" \
    "a comment recording that a path was removed must not fail the run; output was: ${OUT}"
}

_section_doc_links() {
  t_case "a consumer link to a hub docs page the recorded list lacks FAILS the run"
  local c h2
  c="$(_consumer plain)"
  printf 'See [g](third_party/ANTfrastructure/docs/guide.md).\n' >> "${c}/README.md"
  t_git_commit "${c}"
  h2="$(_hub)"
  mkdir -p "${h2}/docs/scripts"
  printf '# Guide\n' > "${h2}/${D}guide.md"
  _run "${h2}" "${c}" "${_inv}"
  t_assert_eq "1" "${rc}" "an unrecorded link is a page the hub may rename without noticing"
  t_assert_contains "${OUT}" "consumer-a links ${D}guide.md, which consumer-doc-links.txt does not record"

  t_case "the same link passes once the hub records it"
  printf '%sguide.md | consumer-a\n' "${D}" > "${h2}/docs/scripts/consumer-doc-links.txt"
  _run "${h2}" "${c}" "${_inv}"
  t_assert_eq "0" "${rc}" "a recorded link is kept by the doc-links gate; output was: ${OUT}"

  t_case "--doc-links-refresh writes the list a link was missing from and passes"
  local fresh="${_work}/fresh-doc-links.txt"
  printf '' > "${h2}/docs/scripts/consumer-doc-links.txt"
  _run "${h2}" "${c}" "${_inv}" --doc-links-refresh "${fresh}"
  t_assert_eq "0" "${rc}" "a stale list becomes a pull request, not a red run; output was: ${OUT}"
  t_assert_contains "$(cat "${fresh}")" "${D}guide.md | consumer-a"
  t_assert_eq "" "$(cat "${h2}/docs/scripts/consumer-doc-links.txt")" "the hub's own list is the pull request's to change"

  t_case "a link to a page the hub already lacks FAILS the run, refresh or not, and is never recorded"
  rm -f "${fresh}"
  _run "${_h}" "${c}" "${_inv}" --doc-links-refresh "${fresh}"
  t_assert_eq "1" "${rc}" "a broken consumer link is a real defect; output was: ${OUT}"
  t_assert_contains "${OUT}" "FAIL: consumer-a links ${D}guide.md, which the hub does not have: fix it in consumer-a"
  t_assert_no_grep "${fresh}" "guide\.md"
  _run "${_h}" "${c}" "${_inv}"
  t_assert_eq "1" "${rc}" "without the refresh too; output was: ${OUT}"
  rm -rf "${c}" "${h2}"
}

_section_family() {
  t_case "a family page whose table misses a submodule FAILS the run and shows the row"
  local c h2
  c="$(_consumer plain)"
  printf '[submodule "x"]\n\tpath = x\n\turl = https://github.com/Kataglyphis/hub-self.git\n' > "${c}/.gitmodules"
  h2="$(_hub)"
  mkdir -p "${h2}/docs"
  {
    printf '| [%s](https://github.com/Kataglyphis/%s) | fixture |\n' hub-self hub-self consumer-a consumer-a
    printf '\n<!-- generated:family-uses:start -->\n<!-- generated:family-uses:end -->\n'
  } > "${h2}/${D}repository-family.md"
  _run "${h2}" "${c}" "${_inv}"
  t_assert_eq "1" "${rc}" "a consumer changed its submodules and the page still tells the old story; output was: ${OUT}"
  t_assert_contains "${OUT}" "FAIL: ${D}repository-family.md: the table of who uses whom is out of date"
  t_assert_contains "${OUT}" "| hub-self | consumer-a | none |"

  t_case "the same page passes once it holds the table"
  printf '%s\n' "| [hub-self](https://github.com/Kataglyphis/hub-self) | fixture |" \
    "| [consumer-a](https://github.com/Kataglyphis/consumer-a) | fixture |" "" \
    "<!-- generated:family-uses:start -->" "" "| Repository | Submodule of | Release files fetched by |" "| --- | --- | --- |" \
    "| hub-self | consumer-a | none |" "| consumer-a | none | none |" "" "<!-- generated:family-uses:end -->" \
    > "${h2}/${D}repository-family.md"
  _run "${h2}" "${c}" "${_inv}"
  t_assert_eq "0" "${rc}" "output was: ${OUT}"
  rm -rf "${c}" "${h2}"
}

_section_refusals() {
  t_case "an entry point class that expands to NOTHING is refused"
  _inventory "${_work}/empty-class.json" "${_CLASSES_EMPTY}"
  _run "${_h}" "${_c}" "${_work}/empty-class.json"
  t_assert_eq "1" "${rc}" "a class matching nothing silently narrows the report to less than it claims"
  t_assert_contains "${OUT}" "matches nothing"

  t_case "an inventory with no self:true consumer is refused"
  _inventory "${_work}/no-self.json" "${_CLASSES}" false
  _run "${_h}" "${_c}" "${_work}/no-self.json"
  t_assert_eq "1" "${rc}" "without the hub marked self, hub-internal use reads as an external caller"
  t_assert_contains "${OUT}" "no consumer is marked self:true"

  t_case "a consumer that cannot be obtained is a hard failure, never a skip"
  OUT="$("${PY}" "${GATE}" --inventory "${_inv}" --hub-root "${_h}" --offline \
    --local "hub-self=${_h}" 2>&1)"; rc=$?
  t_assert_eq "1" "${rc}" "skipping it would turn 'no caller found' into a lie with the same shape as the truth"
  t_assert_contains "${OUT}" "Skipping it would make the inventory lie"
}

# _token_bin: a fake gh reporting GH_SCOPES, and a git whose clone fails echoing its URL as git would.
_token_bin() {
  local b="${_work}/token-bin"
  mkdir -p "${b}"
  cat > "${b}/gh" <<'GH'
#!/bin/sh
echo "HTTP/2.0 200 OK"
[ "${GH_SCOPES}" = fine-grained ] || printf 'X-Oauth-Scopes: %s\n' "${GH_SCOPES}"
printf '\n{"login":"Kataglyphis"}\n'
GH
  printf '#!/bin/sh\n[ "$1" != clone ] || { echo "fatal: could not read from $7" >&2; exit 128; }\nexec %s "$@"\n' \
    "$(command -v git)" > "${b}/git"
  chmod +x "${b}/gh" "${b}/git"
  printf '%s' "${b}"
}

# _token_run <scopes> [extra args...]: an online run with GHCR_TOKEN set; consumer-a is cloned from github.com.
_token_run() {
  local scopes="$1" b
  shift
  b="$(_token_bin)"
  sed 's#"clone_url": "unused", "ref": "main", "self": false#"clone_url": "https://github.com/Kataglyphis/consumer-a.git", "ref": "main", "self": false#' \
    "${_inv}" > "${_work}/online.json"
  OUT="$(PATH="${b}:${PATH}" GHCR_TOKEN=s3cret-fixture GH_SCOPES="${scopes}" \
    "${PY}" "${GATE}" --inventory "${_work}/online.json" --hub-root "${_h}" --local "hub-self=${_h}" "$@" 2>&1)"
  rc=$?
}

_section_token() {
  t_case "a classic GHCR_TOKEN without the repo scope fails before any clone"
  _token_run 'read:packages, write:packages'
  t_assert_eq "1" "${rc}" "without repo the owned list and the clones see public repos only; output was: ${OUT}"
  t_assert_contains "${OUT}" "GHCR_TOKEN lacks the repo scope"
  t_assert_eq "" "$(printf '%s' "${OUT}" | grep -F 'cloning' || true)" "the scope check runs before the first clone"

  t_case "a failed clone names GHCR_TOKEN and its read access, and never prints the token"
  _token_run 'repo, write:packages'
  t_assert_eq "1" "${rc}" "an unclonable consumer is a finding; output was: ${OUT}"
  t_assert_contains "${OUT}" "GHCR_TOKEN needs read access to consumer-a"
  t_assert_contains "${OUT}" "x-access-token:***@github.com"
  t_assert_eq "" "$(printf '%s' "${OUT}" | grep -F 's3cret-fixture' || true)" "the findings file becomes a public issue body"

  t_case "a fine-grained GHCR_TOKEN reports no scopes, so its clone is the check"
  _token_run fine-grained
  t_assert_eq "1" "${rc}" "output was: ${OUT}"
  t_assert_contains "${OUT}" "GHCR_TOKEN needs read access to consumer-a"

  t_case "--offline never clones, so it never checks the token"
  _token_run 'read:packages' --offline --local "consumer-a=${_c}"
  t_assert_eq "0" "${rc}" "output was: ${OUT}"
}

t_sections _section_grading _section_namesake _section_root _section_declared _section_shared _section_shapes _section_dangling _section_doc_links _section_family _section_refusals _section_token -- "$@"
t_summary
