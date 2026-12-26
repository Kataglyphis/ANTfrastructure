#!/usr/bin/env bash
# readme_badge_table.py over fixture repos, and its half of the readme-badges gate; -k <section> picks cases. See docs/code-quality-tooling.md#readme-badge-table-readme_badge_tablepy
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
TABLE="${SCRIPTS}/readme_badge_table.py"
GATE="${SCRIPTS}/verify_readme_badges.py"
PY="${PREFLIGHT_PYTHON:-python3}"
_work="$(t_mktemp -d)"
# CI sets it, and the generator falls back to it; a fixture names its repository itself.
unset GITHUB_REPOSITORY
START='<!-- readme-badges:start -->'
END='<!-- readme-badges:end -->'

# _repo: a git root with no workflow, an empty allow file and a README whose markers hold nothing.
_repo() {
  local d; d="$(mktemp -d "${_work}/repo.XXXXXX")"
  mkdir -p "${d}/.github/workflows"
  printf '# Fixture\n\n%s\n%s\n\nBody.\n' "${START}" "${END}" > "${d}/README.md"
  : > "${d}/readme-badges.allow"
  git -C "${d}" init -q
  printf '%s' "${d}"
}

# _wf <repo> <file> <name> [on-text]: a workflow with that name (none when empty), on push unless told otherwise.
_wf() {
  local name=""
  [ -z "$3" ] || name="name: $3"$'\n'
  printf '%s%s\njobs: {}\n' "${name}" "${4:-$'on:\n  push:'}" > "$1/.github/workflows/$2"
}

# _json <repo> <text>: the repository's override file.
_json() { printf '%s\n' "$2" > "$1/.github/readme-badges.json"; }

_gen() { "${PY}" "${TABLE}" --repo o/r --branch develop --root "$@"; }

# _row <repo> <group>: that group's badge cell, or nothing.
_row() { _gen "$1" | sed -n "s|^<tr><td align=\"right\"><b>$2</b></td><td>\(.*\)</td></tr>$|\1|p"; }

# _lacks <text> <needle>: rc 0 when the needle is not in the text.
_lacks() { case "$1" in *"$2"*) return 1 ;; esac; }

# _order <text> <needle>...: rc 0 when each needle first appears after the one before it.
_order() {
  local text="$1" rest needle; shift
  rest="${text}"
  for needle in "$@"; do
    case "${rest}" in *"${needle}"*) rest="${rest#*"${needle}"}" ;; *) return 1 ;; esac
  done
}

_section_group() {
  local d
  t_case "each workflow lands in the group its name says"
  d="$(_repo)"
  _wf "${d}" linux-x64.yml "Linux x64 · build + test"
  _wf "${d}" release.yml "Release · tag" $'on:\n  push:\n    branches: [main]'
  _wf "${d}" lint.yml "Lint gates"
  _wf "${d}" audit.yml "Security audit"
  _wf "${d}" chores.yml "Housekeeping"
  t_assert_contains "$(_row "${d}" Build)" "/linux-x64.yml"
  t_assert_contains "$(_row "${d}" Release)" "/release.yml"
  t_assert_contains "$(_row "${d}" Quality)" "/lint.yml"
  t_assert_contains "$(_row "${d}" Security)" "/audit.yml"
  t_assert_contains "$(_row "${d}" Tools)" "/chores.yml"
  t_assert_contains "$(_gen "${d}")" '<table align="center">'

  t_case "the name wins over the file name, which decides only when the name says nothing"
  d="$(_repo)"
  _wf "${d}" lint.yml "Linux x64 · build"
  _wf "${d}" renovate.yml ""
  t_assert_contains "$(_row "${d}" Build)" "/lint.yml"
  t_assert_eq "" "$(_row "${d}" Quality)" "no Quality row when its only candidate builds"
  t_assert_contains "$(_row "${d}" Security)" "/renovate.yml"

  t_case "a workflow_call-only workflow has no badge, an empty group no row, an exempt workflow neither"
  d="$(_repo)"
  _wf "${d}" ci.yml "Linux x64 · build + test"
  _wf "${d}" reusable.yml "Reusable" 'on: workflow_call'
  _wf "${d}" manual.yml "Manual chore"
  printf 'manual.yml\n' > "${d}/readme-badges.allow"
  t_assert_eq 3 "$(_gen "${d}" | grep -c '<b>')" "Build, Release and Community, no Tools row"
  t_assert_contains "$(_gen "${d}")" "<b>Community</b>" "Community is a row of its own"
  t_assert_rc 0 _lacks "$(_gen "${d}")" reusable.yml
  t_assert_rc 0 _lacks "$(_gen "${d}")" manual.yml
  rm "${d}/readme-badges.allow"
  t_assert_contains "$(_row "${d}" Tools)" "/manual.yml" "without its allow row the workflow is badged"

  t_case "the latest release stands first in Release, also without a release workflow"
  d="$(_repo)"
  t_assert_contains "$(_row "${d}" Release)" '<a href="https://github.com/o/r/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/o/r?label=Latest%20release&amp;style=flat-square"></a>'
  _wf "${d}" release.yml "Release"
  t_assert_rc 0 _order "$(_row "${d}" Release)" 'alt="Latest release"' 'alt="Release"'

  t_case "a name says Release only at its head; a file name says it anywhere"
  d="$(_repo)"
  _wf "${d}" fuzz.yml "Fuzz · before a release"
  _wf "${d}" build-release.yml ""
  _wf "${d}" on-request.yml ""
  _wf "${d}" release-notes.yml "Release notes"
  t_assert_rc 0 _lacks "$(_row "${d}" Release)" "/fuzz.yml"
  t_assert_contains "$(_row "${d}" Tools)" "/fuzz.yml" "a release mentioned past the head is no release"
  t_assert_contains "$(_row "${d}" Release)" "/build-release.yml"
  t_assert_contains "$(_row "${d}" Release)" "/on-request.yml"
  t_assert_contains "$(_row "${d}" Release)" "/release-notes.yml"
}

_section_label() {
  local d out
  t_case "a build-and-test suffix goes, the platform stays"
  d="$(_repo)"
  _wf "${d}" linux-x64.yml "Linux x64 · build + test"
  _wf "${d}" windows-arm64-cross.yml "Windows arm64 · cross build + test"
  t_assert_contains "$(_row "${d}" Build)" 'alt="Linux x64" src="https://img.shields.io/github/actions/workflow/status/o/r/linux-x64.yml?branch=develop&amp;label=Linux%20x64&amp;style=flat-square"'
  t_assert_contains "$(_row "${d}" Build)" 'alt="Windows arm64"'

  t_case "a platform head goes when the rest says more; another head stays; no name takes the file name"
  d="$(_repo)"
  _wf "${d}" mutation.yml "Linux x64 · mutation gates"
  _wf "${d}" on-request.yml "On request · [ci <lane>] in a commit message"
  _wf "${d}" disk-retry.yml ""
  t_assert_contains "$(_row "${d}" Quality)" 'alt="Mutation gates"'
  t_assert_contains "$(_row "${d}" Release)" 'alt="On request"'
  t_assert_contains "$(_row "${d}" Tools)" 'alt="Disk retry"'

  t_case "in Build a platform head is the label; elsewhere the rest is"
  d="$(_repo)"
  _json "${d}" '{"workflows": {"lane.yml": {"group": "Build"}, "ci.yml": {"group": "Tools"}}}'
  _wf "${d}" wheels.yml "Windows arm64 · test + wheels"
  _wf "${d}" lane.yml "Linux x64 · lint + tests"
  _wf "${d}" ci.yml "Linux x64 · build + test"
  out="$(_gen "${d}")"
  t_assert_contains "${out}" 'alt="Windows arm64" src="https://img.shields.io/github/actions/workflow/status/o/r/wheels.yml'
  t_assert_contains "${out}" 'alt="Linux x64" src="https://img.shields.io/github/actions/workflow/status/o/r/lane.yml'
  t_assert_rc 0 _lacks "${out}" 'alt="Test + wheels"'
  t_assert_contains "${out}" 'alt="Linux x64" src="https://img.shields.io/github/actions/workflow/status/o/r/ci.yml'
  echo '{}' > "${d}/.github/readme-badges.json"
  t_assert_contains "$(_gen "${d}")" 'alt="Lint + tests"'

  t_case "a workflow pushed only on main reports main; one with pull requests too, the default branch"
  d="$(_repo)"
  _wf "${d}" release.yml "Release" $'on:\n  push:\n    branches: ["main"]\n  workflow_dispatch:'
  t_assert_contains "$(_row "${d}" Release)" "release.yml?branch=main&amp;"
  _wf "${d}" release.yml "Release" $'on:\n  push:\n    branches: [main]\n  pull_request:'
  t_assert_contains "$(_row "${d}" Release)" "release.yml?branch=develop&amp;"
}

_section_hub_labels() {
  local d out file name label rows=""
  t_case "a workflow the hub prescribes has its label without a row"
  d="$(_repo)"
  while IFS='|' read -r file name label; do
    _wf "${d}" "${file}" "${name}"
    t_assert_contains "$(_gen "${d}" < /dev/null)" "alt=\"${label}\" src=\"https://img.shields.io/github/actions/workflow/status/o/r/${file}?"
    rows="${rows:+${rows}, }\"${file}\": {\"label\": \"${label}\"}"
  done <<'WORKFLOWS'
code-quality-report.yml|Linux x64 · code quality measurements|Code quality
powershell-quality.yml|Windows x64 · PowerShell quality|PowerShell
python-refactor.yml|Python · refactor preview|Refactor preview
python-static.yml|Linux x64 · Python static analysis|Python static
renovate-entrypoint.yml|Renovate entrypoint|Renovate
retry-disk-refusal.yml|CI · retry a runner disk refusal|Disk retry
WORKFLOWS

  t_case "an equal row changes nothing, and another label in a row still wins"
  out="$(_gen "${d}")"
  _json "${d}" "{\"workflows\": {${rows}}}"
  t_assert_eq "${out}" "$(_gen "${d}")" "a repository keeps its table while its rows are still there"
  _json "${d}" '{"workflows": {"python-static.yml": {"label": "Ruff and ty"}}}'
  t_assert_contains "$(_row "${d}" Quality)" 'alt="Ruff and ty"'
}

# A refused override exits 2; the message $3 is checked when the case names one.
_refused() {
  _json "$1" "$2"
  t_assert_rc 2 _gen "$1"
  if [ -n "${3:-}" ]; then t_assert_contains "$(_gen "$1" 2>&1)" "$3"; fi
}

_section_override() {
  local d
  t_case "the override file sets a workflow's label, group and branch"
  d="$(_repo)"
  _wf "${d}" ci.yml "Linux x64 · build + test"
  _json "${d}" '{"workflows": {"ci.yml": {"label": "CI", "group": "Tools", "branch": "next"}}}'
  t_assert_contains "$(_row "${d}" Tools)" 'alt="CI" src="https://img.shields.io/github/actions/workflow/status/o/r/ci.yml?branch=next&amp;label=CI&amp;'
  t_assert_eq "" "$(_row "${d}" Build)" "the group override moves it out of Build"

  t_case "community false drops the Community row; the default keeps it"
  _json "${d}" '{"community": false}'
  t_assert_eq "" "$(_row "${d}" Community)"
  _json "${d}" '{}'
  t_assert_contains "$(_row "${d}" Community)" 'href="https://github.com/o/r"><img alt="Top language" src="https://img.shields.io/github/languages/top/o/r?style=flat-square"'

  t_case "an override for no badged workflow, an unknown key or group is refused"
  _refused "${d}" '{"workflows": {"gone.yml": {"label": "x"}}}' "workflows.gone.yml names no badged workflow"
  _refused "${d}" '{"workflows": {"ci.yml": {"colour": "red"}}}'
  _refused "${d}" '{"workflows": {"ci.yml": {"group": "Community"}}}'
  _refused "${d}" '{"badges": []}'
  _json "${d}" '{"workflows": {"ci.yml": {"group": "Release"}}}'
  t_assert_rc 0 _gen "${d}"
}

_section_extra() {
  local d
  t_case "an extra badge of a dynamic workflow names its path and no branch"
  d="$(_repo)"
  _json "${d}" '{"extra": [{"path": "github-code-scanning/codeql", "label": "CodeQL"}]}'
  t_assert_contains "$(_row "${d}" Security)" '<a href="https://github.com/o/r/actions/workflows/github-code-scanning/codeql"><img alt="CodeQL" src="https://img.shields.io/github/actions/workflow/status/o/r/github-code-scanning/codeql?label=CodeQL&amp;style=flat-square"></a>'

  t_case "an extra takes a group and a branch; one without a label is refused"
  _json "${d}" '{"extra": [{"path": "a/b", "label": "Pages", "group": "Tools", "branch": "gh"}]}'
  t_assert_contains "$(_row "${d}" Tools)" 'a/b?branch=gh&amp;label=Pages'
  _refused "${d}" '{"extra": [{"path": "a/b"}]}' "extra[0] needs a path and a label"
}

# An endpoint badge reads a JSON file the repository publishes, so its image is shields' endpoint, not a workflow's.
_section_endpoints() {
  local d url
  url='https://raw.githubusercontent.com/o/r/gh-pages/badges/web.json'
  t_case "an endpoint badge names its json and its link, in the group it is given"
  d="$(_repo)"
  _json "${d}" '{"endpoints": [{"url": "'"${url}"'", "label": "Web", "group": "Release", "link": "https://github.com/o/r/actions/workflows/on-request.yml"}]}'
  t_assert_contains "$(_row "${d}" Release)" '<a href="https://github.com/o/r/actions/workflows/on-request.yml"><img alt="Web" src="https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fo%2Fr%2Fgh-pages%2Fbadges%2Fweb.json&amp;style=flat-square">'
  t_assert_eq "" "$(_row "${d}" Tools)" "no other row"

  t_case "an endpoint without an https url or a label is refused"
  _refused "${d}" '{"endpoints": [{"url": "http://insecure/x.json", "label": "Web"}]}' "endpoints[0] needs an https url and a label"
  _json "${d}" '{"endpoints": [{"url": "'"${url}"'"}]}'
  t_assert_rc 2 _gen "${d}"
}

_section_order() {
  local d out
  t_case "a group keeps the rule table's order, then the file name, run after run"
  d="$(_repo)"
  _wf "${d}" windows-x64.yml "Windows x64 · build + test"
  _wf "${d}" linux-arm64.yml "Linux arm64 · build + test"
  _wf "${d}" linux-x64.yml "Linux x64 · build + test"
  _wf "${d}" b.yml "Chore b"
  _wf "${d}" a.yml "Chore a"
  _json "${d}" "$(t_records_json extra path label dependency-graph/auto-submission 'Dependency graph' github-code-scanning/codeql CodeQL)"
  _wf "${d}" renovate.yml "Renovate entrypoint"
  _wf "${d}" audit.yml "Security audit"
  out="$(_gen "${d}")"
  t_assert_rc 0 _order "${out}" linux-x64.yml linux-arm64.yml windows-x64.yml
  t_assert_rc 0 _order "${out}" /a.yml /b.yml
  t_assert_rc 0 _order "${out}" audit.yml codeql dependency-graph renovate.yml
  t_assert_rc 0 _order "${out}" '<b>Build</b>' '<b>Security</b>' '<b>Tools</b>' '<b>Community</b>'
  t_assert_rc 1 _order "${out}" windows-x64.yml linux-x64.yml
  t_assert_eq "${out}" "$(_gen "${d}")" "a second run writes the same block"

  t_case "a group override ranks by the first rule its label or name matches, of any group"
  d="$(_repo)"
  _wf "${d}" arm.yml "Linux arm64 · build + test"
  _wf "${d}" win.yml "Windows x64 · build + test"
  _wf "${d}" zz.yml "Linux x64 · lint + tests"
  _wf "${d}" a.yml "Chore a"
  _wf "${d}" z-lint.yml "Lint gates"
  _json "${d}" '{"workflows": {"zz.yml": {"group": "Build"}, "z-lint.yml": {"group": "Tools"}}}'
  out="$(_gen "${d}")"
  t_assert_rc 0 _order "${out}" zz.yml arm.yml win.yml
  t_assert_rc 0 _order "${out}" z-lint.yml /a.yml
  _json "${d}" '{"workflows": {"zz.yml": {"group": "Build", "label": "Nightly"}, "z-lint.yml": {"group": "Tools"}}}'
  # the label matches no rule, so the name ranks it
  t_assert_rc 0 _order "$(_gen "${d}")" zz.yml arm.yml
  # matching nothing, it goes last
  _wf "${d}" zz.yml "Nightly"
  t_assert_rc 0 _order "$(_gen "${d}")" win.yml zz.yml
  # the label ranks before the name
  _json "${d}" '{"workflows": {"zz.yml": {"group": "Build", "label": "Linux x64"}, "z-lint.yml": {"group": "Tools"}}}'
  t_assert_rc 0 _order "$(_gen "${d}")" zz.yml arm.yml win.yml
}

_section_check() {
  local d
  t_case "--write fills the markers and keeps the rest; --check then passes"
  d="$(_repo)"
  _wf "${d}" ci.yml "Linux x64 · build + test"
  t_assert_rc 1 _gen "${d}" --check
  t_assert_rc 0 _gen "${d}" --write
  t_assert_rc 0 _gen "${d}" --check
  t_assert_eq "# Fixture" "$(head -n 1 "${d}/README.md")"
  t_assert_eq "Body." "$(tail -n 1 "${d}/README.md")"
  t_assert_eq "${START}" "$(sed -n 3p "${d}/README.md")"
  t_assert_eq '<table align="center">' "$(sed -n 4p "${d}/README.md")"

  t_case "a hand edit or a new workflow is drift, named"
  sed -i 's/label=Linux%20x64/label=Hand/' "${d}/README.md"
  t_assert_rc 1 _gen "${d}" --check
  t_assert_contains "$(_gen "${d}" --check 2>&1)" "README.md's badge block is stale"
  _gen "${d}" --write >/dev/null
  _wf "${d}" lint.yml "Lint gates"
  t_assert_rc 1 _gen "${d}" --check

  t_case "the branch and repository come from origin when not given"
  d="$(_repo)"
  _wf "${d}" ci.yml "CI"
  git -C "${d}" remote add origin git@github.com:Owner/Name.git
  git -C "${d}" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
  t_assert_contains "$("${PY}" "${TABLE}" --root "${d}")" "status/Owner/Name/ci.yml?branch=trunk&amp;"
  git -C "${d}" remote remove origin
  t_assert_rc 2 "${PY}" "${TABLE}" --root "${d}"
  t_assert_contains "$("${PY}" "${TABLE}" --root "${d}" 2>&1)" "no GitHub repository"
}

_section_markers() {
  local d
  t_case "--write and --check without the markers exit 2 and say where they go"
  d="$(_repo)"
  _wf "${d}" ci.yml "CI"
  printf '# Fixture\n' > "${d}/README.md"
  t_assert_rc 2 _gen "${d}" --write
  t_assert_rc 2 _gen "${d}" --check
  t_assert_contains "$(_gen "${d}" --write 2>&1)" "needs one ${START} line"
  t_assert_rc 0 _gen "${d}"

  t_case "an end marker above the start, or a second start, is refused"
  printf '%s\n%s\n' "${END}" "${START}" > "${d}/README.md"
  t_assert_rc 2 _gen "${d}" --write
  printf '%s\n%s\n%s\n' "${START}" "${START}" "${END}" > "${d}/README.md"
  t_assert_rc 2 _gen "${d}" --write
  printf '%s\n%s\n' "${START}" "${END}" > "${d}/README.md"
  t_assert_rc 0 _gen "${d}" --write
}

_section_gate() {
  local d
  t_case "readme-badges grades a marked block against the generator"
  d="$(_repo)"
  _json "${d}" '{"repo": "o/r", "branch": "develop"}'
  _wf "${d}" lint.yml "Lint gates"
  t_assert_rc 1 "${PY}" "${GATE}" --root "${d}"
  t_assert_contains "$("${PY}" "${GATE}" --root "${d}" 2>&1)" "badge block differs from what readme_badge_table.py writes"
  _gen "${d}" --write >/dev/null
  t_assert_rc 0 "${PY}" "${GATE}" --root "${d}"

  t_case "a block the generator cannot write fails the gate, named"
  _json "${d}" '{"repo": "o/r", "colour": 1}'
  t_assert_rc 1 "${PY}" "${GATE}" --root "${d}"
  t_assert_contains "$("${PY}" "${GATE}" --root "${d}" 2>&1)" "cannot be generated"

  t_case "without markers, or without the allow file, the block is not graded"
  _json "${d}" '{"repo": "o/r", "branch": "develop"}'
  sed -i 's/label=Lint%20gates/label=Hand/' "${d}/README.md"
  rm "${d}/readme-badges.allow"
  t_assert_rc 0 "${PY}" "${GATE}" --root "${d}"
  : > "${d}/readme-badges.allow"
  t_assert_rc 1 "${PY}" "${GATE}" --root "${d}"
  sed -i "/readme-badges:/d" "${d}/README.md"
  t_assert_rc 0 "${PY}" "${GATE}" --root "${d}"
}

t_sections _section_group _section_label _section_hub_labels _section_override _section_extra _section_endpoints _section_order _section_check \
  _section_markers _section_gate -- "$@"
t_summary
