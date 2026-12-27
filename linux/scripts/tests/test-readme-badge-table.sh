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

# _status <file> <query> <label>: the badge a core workflow gets.
_status() {
  printf '<a href="https://github.com/o/r/actions/workflows/%s"><img alt="%s" src="https://img.shields.io/github/actions/workflow/status/o/r/%s?%slabel=%s&amp;style=flat-square"></a>' \
    "$1" "$3" "$1" "$2" "${3// /%20}"
}

_section_set() {
  local d out
  t_case "every repository shows the same badges in the same order, whatever its workflows are called"
  d="$(_repo)"
  _wf "${d}" renovate-entrypoint.yml "Chore"
  _wf "${d}" python-static.yml "Ruff and ty"
  _wf "${d}" lint-gates.yml "Quality gates"
  _wf "${d}" security-audit.yml "Audit"
  _wf "${d}" release.yml "Ship it"
  _wf "${d}" nightly.yml "All of it"
  _wf "${d}" linux-x64.yml "Lanes"
  out="$(_gen "${d}")"
  t_assert_contains "${out}" '<table align="center">'
  t_assert_rc 0 _order "${out}" '<b>Build</b>' 'alt="Build"' 'alt="Nightly"' 'alt="All workflows"' '<b>Platforms</b>' 'alt="Linux x64"' \
    '<b>Release</b>' 'alt="Latest release"' 'alt="Release"' '<b>Quality</b>' 'alt="Lint gates"' 'alt="Python static"' \
    '<b>Security</b>' 'alt="Security audit"' 'alt="Renovate"' '<b>Community</b>'
  t_assert_eq "${out}" "$(_gen "${d}")" "a second run writes the same block"

  t_case "a workflow outside the set has no badge of its own; one badge leads to all of them"
  _wf "${d}" speed-probe.yml "Speed probe"
  t_assert_eq "${out}" "$(_gen "${d}")"
  t_assert_contains "$(_row "${d}" Build)" '<a href="https://github.com/o/r/actions"><img alt="All workflows" src="https://img.shields.io/badge/All%20workflows-lightgrey?style=flat-square"></a>'

  t_case "the first file that runs by itself carries the badge; a group without a badge has no row"
  d="$(_repo)"
  _wf "${d}" linux-x64.yml "Lanes" 'on: workflow_dispatch'
  _wf "${d}" check.yml "Check"
  t_assert_contains "$(_row "${d}" Build)" "$(_status check.yml 'branch=develop&amp;event=push&amp;' Build)"
  t_assert_rc 0 _lacks "$(_gen "${d}")" "status/o/r/linux-x64.yml"
  t_assert_rc 0 _lacks "$(_gen "${d}")" "<b>Quality</b>"
  _wf "${d}" linux-x64.yml "Lanes"
  t_assert_contains "$(_row "${d}" Build)" "/status/o/r/linux-x64.yml"
  t_assert_rc 0 _lacks "$(_gen "${d}")" "/status/o/r/check.yml"

  t_case "the latest release stands first in Release, also without a release workflow"
  d="$(_repo)"
  t_assert_contains "$(_row "${d}" Release)" '<a href="https://github.com/o/r/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/o/r?label=Latest%20release&amp;style=flat-square"></a>'
}

_section_runs() {
  local d form
  t_case "a pushed workflow counts its push runs, not those of a pull request from develop to main"
  d="$(_repo)"
  for form in $'on:\n  push:' $'on:\n  push:\n    branches: [main, develop]\n  pull_request:' $'on:\n  push:\n    branches: develop' 'on: push' 'on: [push, workflow_dispatch]' \
    $'on:\n  push:\n    branches: [develop]\n  schedule:\n    - cron: "1 1 * * *"'; do
    _wf "${d}" lint-gates.yml "Lint" "${form}"
    t_assert_eq "$(_status lint-gates.yml 'branch=develop&amp;event=push&amp;' 'Lint gates')" "$(_row "${d}" Quality)"
  done

  t_case "a scheduled one reports the default branch, also when main starts it too"
  for form in $'on:\n  schedule:\n    - cron: "1 1 * * *"' $'on:\n  push:\n    branches: [main]\n  schedule:\n    - cron: "1 1 * * *"'; do
    _wf "${d}" lint-gates.yml "Lint" "${form}"
    t_assert_eq "$(_status lint-gates.yml 'branch=develop&amp;' 'Lint gates')" "$(_row "${d}" Quality)"
  done

  t_case "one pushed only on main reports main, one pushed only as a tag no branch"
  _wf "${d}" lint-gates.yml "Lint" $'on:\n  push:\n    branches: ["main"]\n  workflow_dispatch:'
  t_assert_eq "$(_status lint-gates.yml 'branch=main&amp;event=push&amp;' 'Lint gates')" "$(_row "${d}" Quality)"
  _wf "${d}" lint-gates.yml "Lint" $'on:\n  push:\n    tags: ["*-v*"]'
  t_assert_eq "$(_status lint-gates.yml 'event=push&amp;' 'Lint gates')" "$(_row "${d}" Quality)"

  t_case "one that nothing starts by itself has no status to show"
  for form in 'on: workflow_dispatch' $'on:\n  workflow_call:\n  pull_request:' $'on:\n  push:\n    branches: ["renovate/**"]' $'on: &a\n  push:'; do
    _wf "${d}" lint-gates.yml "Lint" "${form}"
    t_assert_eq "" "$(_row "${d}" Quality)"
  done
}

_section_platforms() {
  local d row
  t_case "a platform lane is named and linked, without a status that only a manual run would set"
  d="$(_repo)"
  _wf "${d}" windows-arm64-cross.yml "Cross" 'on: [workflow_call, workflow_dispatch]'
  _wf "${d}" linux-arm64.yml "Arm" 'on: [workflow_call, workflow_dispatch]'
  _wf "${d}" linux-x64.yml "Linux"
  row="$(_row "${d}" Platforms)"
  t_assert_rc 0 _order "${row}" 'alt="Linux x64"' 'alt="Linux arm64"' 'alt="Windows arm64"'
  t_assert_contains "${row}" '<a href="https://github.com/o/r/actions/workflows/windows-arm64-cross.yml"><img alt="Windows arm64" src="https://img.shields.io/badge/Windows%20arm64-blue?style=flat-square"></a>'
  t_assert_rc 0 _lacks "${row}" "/status/"
  t_assert_rc 0 _lacks "${row}" "Android"
}

# A refused override exits 2; the message $3 is checked when the case names one.
_refused() {
  _json "$1" "$2"
  t_assert_rc 2 _gen "$1"
  if [ -n "${3:-}" ]; then t_assert_contains "$(_gen "$1" 2>&1)" "$3"; fi
}

_section_override() {
  local d
  t_case "community false drops the Community row; the default keeps it"
  d="$(_repo)"
  _json "${d}" '{"community": false}'
  t_assert_eq "" "$(_row "${d}" Community)"
  _json "${d}" '{}'
  t_assert_contains "$(_row "${d}" Community)" 'href="https://github.com/o/r"><img alt="Top language" src="https://img.shields.io/github/languages/top/o/r?style=flat-square"'

  t_case "no repository renames, moves or adds a badge"
  _refused "${d}" '{"workflows": {"ci.yml": {"label": "CI"}}}' "an object of ['branch', 'community', 'endpoints', 'repo'] only"
  _refused "${d}" '{"extra": [{"path": "a/b", "label": "Pages"}]}'
}

# An endpoint badge reads a JSON file the repository publishes, so its image is shields' endpoint, not a workflow's.
_section_endpoints() {
  local d url
  url='https://raw.githubusercontent.com/o/r/gh-pages/badges/web.json'
  t_case "a published result takes its platform's place"
  d="$(_repo)"
  _wf "${d}" web.yml "Web" 'on: workflow_dispatch'
  _json "${d}" '{"endpoints": [{"url": "'"${url}"'", "label": "Web", "link": "https://github.com/o/r/actions/workflows/on-request.yml"}]}'
  t_assert_eq '<a href="https://github.com/o/r/actions/workflows/on-request.yml"><img alt="Web" src="https://img.shields.io/endpoint?url=https%3A%2F%2Fraw.githubusercontent.com%2Fo%2Fr%2Fgh-pages%2Fbadges%2Fweb.json&amp;style=flat-square"></a>' \
    "$(_row "${d}" Platforms)"

  t_case "an endpoint without an https url, for no platform or with an unknown key is refused"
  _refused "${d}" '{"endpoints": [{"url": "http://insecure/x.json", "label": "Web"}]}' "endpoints[0] needs an https url"
  _refused "${d}" '{"endpoints": [{"url": "'"${url}"'", "label": "Moon"}]}' "endpoints[0] needs a platform's label, not 'Moon'"
  _refused "${d}" '{"endpoints": [{"url": "'"${url}"'", "label": "Web", "group": "Build"}]}' "endpoints[0] takes ['label', 'link', 'url'] only"
}

_section_check() {
  local d
  t_case "--write fills the markers and keeps the rest; --check then passes"
  d="$(_repo)"
  _wf "${d}" linux-x64.yml "Linux x64 · build + test"
  t_assert_rc 1 _gen "${d}" --check
  t_assert_rc 0 _gen "${d}" --write
  t_assert_rc 0 _gen "${d}" --check
  t_assert_eq "# Fixture" "$(head -n 1 "${d}/README.md")"
  t_assert_eq "Body." "$(tail -n 1 "${d}/README.md")"
  t_assert_eq "${START}" "$(sed -n 3p "${d}/README.md")"
  t_assert_eq '<table align="center">' "$(sed -n 4p "${d}/README.md")"

  t_case "a hand edit or a new core workflow is drift, named"
  sed -i 's/label=Build/label=Hand/' "${d}/README.md"
  t_assert_rc 1 _gen "${d}" --check
  t_assert_contains "$(_gen "${d}" --check 2>&1)" "README.md's badge block is stale"
  _gen "${d}" --write >/dev/null
  _wf "${d}" lint-gates.yml "Lint gates"
  t_assert_rc 1 _gen "${d}" --check

  t_case "the branch and repository come from origin when not given"
  d="$(_repo)"
  _wf "${d}" check.yml "CI"
  git -C "${d}" remote add origin git@github.com:Owner/Name.git
  git -C "${d}" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/trunk
  t_assert_contains "$("${PY}" "${TABLE}" --root "${d}")" "status/Owner/Name/check.yml?branch=trunk&amp;"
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
  _wf "${d}" lint-gates.yml "Lint gates"
  _wf "${d}" chore.yml "Outside the set"
  t_assert_rc 1 "${PY}" "${GATE}" --root "${d}"
  t_assert_contains "$("${PY}" "${GATE}" --root "${d}" 2>&1)" "badge block differs from what readme_badge_table.py writes"
  _gen "${d}" --write >/dev/null
  t_assert_rc 0 "${PY}" "${GATE}" --root "${d}"
  t_assert_contains "$("${PY}" "${GATE}" --root "${d}")" "README.md badges the family set"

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
  rm "${d}/.github/workflows/chore.yml"
  t_assert_rc 0 "${PY}" "${GATE}" --root "${d}"
}

t_sections _section_set _section_runs _section_platforms _section_override _section_endpoints _section_check \
  _section_markers _section_gate -- "$@"
t_summary
