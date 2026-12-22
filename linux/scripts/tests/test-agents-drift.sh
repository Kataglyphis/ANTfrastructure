#!/usr/bin/env bash
# verify_agents_drift.py over fixture consumers, and its two callers; arguments select case groups. See docs/code-quality-tooling.md#agents-drift-agents-drift
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
HUB_ROOT="$(cd "${SCRIPTS}/../.." && pwd)"
GATE="${SCRIPTS}/verify_agents_drift.py"
PY="${PREFLIGHT_PYTHON:-python3}"
_work="$(mktemp -d)"
trap 'rm -rf "${_work}"' EXIT

# The roadmap's real rows close as work ships, so the cases read a fixed page instead.
_hub="${_work}/fixed-hub"
mkdir -p "${_hub}/docs" "${_hub}/shared/templates"
cp "${HUB_ROOT}/shared/templates/AGENTS.md.template" "${_hub}/shared/templates/"
cat > "${_hub}/docs/language-ai.md" <<'MD'
| ID | Work | Repo |
| LAI-O1 | Done 2026-10-30. | OxidANT |
| LAI-O4 | ObservANT work. | OxidANT |
| 2 NLP | LAI-O5, LAI-P3 | work |
| LAI-A4 | Another letter. | AccelerANTgine |
MD
_gate() { "${PY}" "${GATE}" --hub "${_hub}" "$@"; }

_clean="${_work}/template/OxidANT"
mkdir -p "${_clean}/.github/workflows" "${_clean}/guide" "${_clean}/pkg" "${_clean}/crates/alpha/src" "${_clean}/Src/mod" "${_clean}/packages/dartish"
cat > "${_clean}/AGENTS.md" <<'MD'
# AGENTS.md

## 1. What this project is

pkg, crates/alpha, Src/mod and packages/dartish.

```
## 5. not a heading: fenced.yml
```

MD
sed -n 's/^## [1-6]\. .*/&/p' "${HUB_ROOT}/shared/templates/AGENTS.md.template" | sed 1d | while IFS= read -r heading; do
  printf '%s\n\n' "${heading}" >> "${_clean}/AGENTS.md"
  case "${heading}" in
    '## 5.'*) printf 'ci.yml alpha pkg-run other-bin native-tool\n\n' >> "${_clean}/AGENTS.md" ;;
  esac
done
printf 'name: ci\n' > "${_clean}/.github/workflows/ci.yml"
printf 'x = 1\n' > "${_clean}/pkg/__init__.py"
printf '[project]\nname = "p"\nversion = "0"\n[project.scripts]\npkg-run = "pkg:main"\n' > "${_clean}/pyproject.toml"
printf '[package]\nname = "alpha"\nversion = "0.0.0"\n[[bin]]\nname = "other-bin"\npath = "src/o.rs"\n' > "${_clean}/crates/alpha/Cargo.toml"
printf 'fn main() {}\n' > "${_clean}/crates/alpha/src/main.rs"
printf 'project(native)\nset(TOOL tool)\nadd_executable(${PROJECT_NAME}-${TOOL} a.c)\ninstall(TARGETS ${PROJECT_NAME}-${TOOL} RUNTIME DESTINATION bin)\nadd_executable(internal b.c)\n' > "${_clean}/CMakeLists.txt"
printf 'void f(void);\n' > "${_clean}/Src/mod/a.h"
printf 'name: dartish\n' > "${_clean}/packages/dartish/pubspec.yaml"
printf '# page\n' > "${_clean}/guide/page.md"
printf '[docs]\nbuild_list = "docs.list"\nsource = "guide"\n' > "${_clean}/quality-report.toml"
printf 'guide/page.md|page|Page\n' > "${_clean}/docs.list"
printf -- '- LAI-O4 open\n- LAI-O5 open\n' > "${_clean}/BACKLOG.md"
git -C "${_clean}" init -q
git -C "${_clean}" remote add origin https://example.invalid/Kataglyphis/OxidANT.git
git -C "${_clean}" -c core.autocrlf=false add -A

long="$(printf 'r%.0s' {1..41})"
# _copy: a fresh mutable copy of the clean consumer; the index comes with it, so a new file needs `git add`.
_copy() { local d; d="$(mktemp -d "${_work}/copy.XXXXXX")"; cp -a "${_clean}/." "${d}/"; printf '%s' "${d}"; }
_grade() { _gate --root "$1"; }
_add() { git -C "$1" add -A; }
# _red <dir> <check> <text>: the gate must exit 1 and print that check and text.
_red() {
  local out rc=0
  out="$(_grade "$1" 2>&1)" || rc=$?
  t_assert_eq 1 "${rc}" "$2 must fail"
  t_assert_contains "${out}" "$2: $3"
}

_group_basic() {
t_case "a consumer that names everything is green, and its JSON says 0"
t_assert_eq 0 "$(t_rc _grade "${_clean}")" "the clean fixture"
_gate --root "${_clean}" --json "${_work}/ok.json" >/dev/null
t_assert_eq 0 "$("${PY}" -c 'import json,sys; print(json.load(open(sys.argv[1]))["totals"]["findings"])' "${_work}/ok.json")" "totals.findings on a clean tree"
}

_group_section5() {
t_case "a workflow section 5 does not name fails, even when a fence or section 1 does"
d="$(_copy)"; printf 'name: new\n' > "${d}/.github/workflows/new.yml"; _add "${d}"
_red "${d}" section5-workflow "section 5 does not name workflow new.yml"
sed -i 's/^pkg, crates/new.yml pkg, crates/' "${d}/AGENTS.md"
_red "${d}" section5-workflow "section 5 does not name workflow new.yml"
d="$(_copy)"; printf 'name: x\n' > "${d}/.github/workflows/fenced.yml"; _add "${d}"
_red "${d}" section5-workflow "section 5 does not name workflow fenced.yml"
d="$(_copy)"; printf 'name: x\n' > "${d}/.github/workflows/ci2.yml"; _add "${d}"
sed -i 's/^ci.yml alpha/xci2.yml ci.yml alpha/' "${d}/AGENTS.md"
_red "${d}" section5-workflow "section 5 does not name workflow ci2.yml"
t_case "each kind of console script must be named in section 5"
for name in pkg-run other-bin alpha native-tool; do
  d="$(_copy)"; sed -i "s/^ci.yml alpha pkg-run other-bin native-tool$/$(printf 'ci.yml alpha pkg-run other-bin native-tool' | sed "s/\b${name}\b//")/" "${d}/AGENTS.md"
  _red "${d}" section5-script "section 5 does not name console script ${name}"
done
d="$(_copy)"; sed -i 's#^path = "src/o.rs"#path = "src/main.rs"#' "${d}/crates/alpha/Cargo.toml"
sed -i 's/^ci.yml alpha pkg-run/ci.yml pkg-run/' "${d}/AGENTS.md"
t_assert_eq 0 "$(t_rc _grade "${d}")" "a [[bin]] that claims src/main.rs leaves no binary named after the package"
d="$(_copy)"; printf 'add_executable(never_installed c.c)\n' >> "${d}/CMakeLists.txt"; _add "${d}"
t_assert_eq 0 "$(t_rc _grade "${d}")" "an executable that is not installed is no console script"
}

_group_section1() {
t_case "each kind of top-level unit must be named in section 1, not only elsewhere"
for pair in "pkg:pkg" "crates/alpha:crates/alpha" "Src/mod:Src/mod" "packages/dartish:packages/dartish"; do
  d="$(_copy)"; sed -i "s#^pkg, crates/alpha, Src/mod and packages/dartish.\$#$(printf 'pkg, crates/alpha, Src/mod and packages/dartish.' | sed "s#${pair%%:*}#gone#")#" "${d}/AGENTS.md"
  printf 'pkg crates/alpha Src/mod packages/dartish\n' >> "${d}/AGENTS.md"
  _red "${d}" section1-unit "section 1 does not name ${pair##*:}"
done
d="$(_copy)"; sed -i 's#^pkg, crates/alpha, #pkg, alpha, #' "${d}/AGENTS.md"
t_assert_eq 0 "$(t_rc _grade "${d}")" "a crate's package name is as good as its path"
}

_group_headings() {
t_case "a missing or reordered template heading fails"
d="$(_copy)"; sed -i '/^## 3\. /d' "${d}/AGENTS.md"
_red "${d}" headings "the headings must be, in order"
d="$(_copy)"; sed -i -e 's/^## 2\. /## TWO /' -e 's/^## 4\. \(.*\)$/## 4. \1 changed/' "${d}/AGENTS.md"
_red "${d}" headings "the headings must be, in order"
d="$(_copy)"; h6="$(sed -n '/^## 6\. /p' "${d}/AGENTS.md")"; sed -i '/^## 6\. /d' "${d}/AGENTS.md"
sed -i "s/^## 1\. /${h6}\n\n&/" "${d}/AGENTS.md"
_red "${d}" headings "the headings must be, in order"
}

_group_duplicates() {
t_case "a line over 40 characters repeated verbatim fails; exactly 40 does not"
d="$(_copy)"; printf '%s\n\n%s\n' "${long}" "${long}" >> "${d}/AGENTS.md"
_red "${d}" duplicate-line "repeats line"
d="$(_copy)"; short="$(printf 'r%.0s' {1..40})"; printf '%s\n\n%s\n' "${short}" "${short}" >> "${d}/AGENTS.md"
t_assert_eq 0 "$(t_rc _grade "${d}")" "40 characters is not longer than 40"
}

# _page <text>: a fresh consumer whose guide page gains <text> as a last line, staged for the gate.
_page() { local d; d="$(_copy)"; printf '%s\n' "$1" >> "${d}/guide/page.md"; _add "${d}"; printf '%s' "${d}"; }
_group_docs() {
t_case "a docs page the build list leaves out fails; toctree stems and includes are understood"
d="$(_copy)"; printf '# new\n' > "${d}/guide/new.md"; _add "${d}"
_red "${d}" docs-page "the docs build list leaves out guide/new.md"
printf 'newer|new|New\n' >> "${d}/docs.list"
_red "${d}" docs-page "the docs build list leaves out guide/new.md"
d="$(_copy)"; mkdir -p "${d}/guide/_inc"; printf '# inc\n' > "${d}/guide/_inc/x.md"; _add "${d}"
t_assert_eq 0 "$(t_rc _grade "${d}")" "an include directory holds no pages"
d="$(_copy)"; printf '[docs]\nbuild_list = "index.rst"\nsource = "guide"\n' > "${d}/quality-report.toml"
printf '.. toctree::\n\n   page\n   Sub page <sub/two>\n' > "${d}/index.rst"; mkdir "${d}/guide/sub"; printf 'x\n' > "${d}/guide/sub/two.rst"; _add "${d}"
t_assert_eq 0 "$(t_rc _grade "${d}")" "a bare toctree stem and a titled entry both list a page"
sed -i 's/^   page$/   pages/' "${d}/index.rst"
_red "${d}" docs-page "the docs build list leaves out guide/page.md"
printf '[Page](https://docs.example/page.html#part) [Two](https://docs.example/sub/two.html)\n' > "${d}/index.rst"
t_assert_eq 0 "$(t_rc _grade "${d}")" "a README lists a page by its address on the docs site"
sed -i 's/two\.html/two_more.html/' "${d}/index.rst"
_red "${d}" docs-page "the docs build list leaves out guide/sub/two.rst"
t_case "a nested toctree entry still lists its page where the path separator is a backslash"
t_assert_eq True "$(PYTHONPATH="${SCRIPTS}" "${PY}" -c 'import ntpath, os, verify_agents_drift as v; os.path = ntpath; print(v._listed("guide/sub/two.rst", "guide", "   sub/two\n"))')" "tracked paths keep their forward slashes on Windows"
t_case "a backtick path a docs page names must exist; directory, generated and extensionless paths are not checked"
_red "$(_page 'Run `guide/gone.sh` first.')" docs-to-tree "\`guide/gone.sh\` names a path that is not in the tree"
t_assert_eq 0 "$(t_rc _grade "$(_page 'Build `third_party/x/gone.c`, read `guide/` and `README`.')")" "exempt, directory and extensionless paths pass"
t_case "a broken declaration is unusable, never a pass"
d="$(_copy)"; rm "${d}/quality-report.toml"; _add "${d}"
t_assert_eq 2 "$(t_rc _grade "${d}")" "no quality-report.toml"
t_assert_contains "$(_grade "${d}" 2>&1)" "no quality-report.toml: it declares the docs build list this gate reads" "a missing declaration names itself"
d="$(_copy)"; printf '[docs]\nbuild_list = "gone.txt"\nsource = "guide"\n' > "${d}/quality-report.toml"
t_assert_eq 2 "$(t_rc _grade "${d}")" "a declared build list that does not exist"
d="$(_copy)"; printf '[project\n' > "${d}/pyproject.toml"
t_assert_eq 2 "$(t_rc _grade "${d}")" "a malformed manifest"
}

_group_backlog() {
t_case "a finished row fails at its line; one step ticked inside an open row does not"
d="$(_copy)"; printf -- '- [ ] open\n  - [x] its first step\n- `- [x]` completed\n' >> "${d}/BACKLOG.md"
t_assert_eq 0 "$(t_rc _grade "${d}")" "an open row with a ticked step, and the protocol's own mention"
printf -- '- [x] **R-3: done row**\n  its body\n' >> "${d}/BACKLOG.md"
_red "${d}" backlog-done "delete the finished row"
t_assert_contains "$(_grade "${d}" 2>&1)" "BACKLOG.md:6" "the row's line"
sed -i 's/^- \[x\]/- [X]/' "${d}/BACKLOG.md"
_red "${d}" backlog-done "delete the finished row"
t_case "an open LAI ID of this repo's letter must be in BACKLOG.md; Done, foreign letters and prose mentions are not"
d="$(_copy)"; printf -- '- LAI-O4\n' > "${d}/BACKLOG.md"
_red "${d}" backlog-lai "open LAI-O5"
d="$(_copy)"; rm "${d}/BACKLOG.md"; _add "${d}"
_red "${d}" backlog-lai "open LAI-O4"
d="$(_copy)"; printf -- '- LAI-O5\n- LAI-O4\n- LAI-P3\n' > "${d}/BACKLOG.md"
t_assert_eq 0 "$(t_rc _grade "${d}")" "done rows such as LAI-O1 need no line, nor the other letters"
d="$(_copy)"; git -C "${d}" remote set-url origin https://example.invalid/x/OrchestrANT.git
_red "${d}" backlog-lai "open LAI-P3"
d="$(_copy)"; git -C "${d}" remote set-url origin https://example.invalid/x/Other; rm "${d}/BACKLOG.md"; _add "${d}"
t_assert_eq 0 "$(t_rc _grade "${d}")" "a repository without a letter owes no LAI line"
t_assert_eq "A1 B2 C3" "$(PYTHONPATH="${SCRIPTS}" "${PY}" - <<'PYEOF'
from verify_agents_drift import open_lai_ids

page = """prose LAI-Z9 stays closed
| LAI-D4 | Done 2026-10-30. | hub |
| LAI-A1 | work naming LAI-Y7 | repo |
| 2 NLP | LAI-B2, LAI-C3 | work |
"""
print(" ".join(i.removeprefix("LAI-") for i in open_lai_ids(page)))
PYEOF
)" "only an ID cell of a row without Done is open"
}

_group_json() {
t_case "the JSON counts findings per check, and carries the rows quality-report reads"
d="$(_copy)"; printf 'name: new\n' > "${d}/.github/workflows/new.yml"; _add "${d}"; printf -- '- LAI-O4\n' > "${d}/BACKLOG.md"
_gate --root "${d}" --json "${_work}/bad.json" >/dev/null
t_assert_eq "2 1 AGENTS.md" "$("${PY}" -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["totals"]["findings"], d["totals"]["checks"]["backlog-lai"], d["items"][0]["path"])' "${_work}/bad.json")" "totals and items"
}

_group_hub() {
t_case "over the hub only the duplicate-line check runs, and the hub's AGENTS.md has none"
t_assert_eq 0 "$(t_rc "${PY}" "${GATE}")" "the hub reports 0 findings; its AGENTS.md has no numbered sections"
d="${_work}/hub"; mkdir -p "${d}/linux/scripts" "${d}/shared/templates" "${d}/docs"
cp "${GATE}" "${SCRIPTS}/gate_scope.py" "${SCRIPTS}/parity_manifest.py" "${d}/linux/scripts/"
cp "${HUB_ROOT}/shared/templates/AGENTS.md.template" "${d}/shared/templates/"; cp "${HUB_ROOT}/docs/language-ai.md" "${d}/docs/"
printf '# rulebook\n' > "${d}/AGENTS.md"; git -C "${d}" init -q; git -C "${d}" add -A
t_assert_eq 0 "$(t_rc "${PY}" "${d}/linux/scripts/verify_agents_drift.py" --root "${d}")" "a hub without numbered headings passes"
printf '%s\n%s\n' "${long}" "${long}" >> "${d}/AGENTS.md"
t_assert_eq 1 "$(t_rc "${PY}" "${d}/linux/scripts/verify_agents_drift.py" --root "${d}")" "a hub with a repeated line fails"
}

# _pages: the clean consumer whose section 1 and section 5 lists live on [agents] pages the sections link.
_pages() {
  local d; d="$(_copy)"
  printf '\n[agents]\nunits = "guide/units.md"\nworkflows = "guide/ci.md"\n' >> "${d}/quality-report.toml"
  printf '# Units\n\npkg, crates/alpha, Src/mod and packages/dartish.\n' > "${d}/guide/units.md"
  printf '# CI\n\nci.yml alpha pkg-run other-bin native-tool\n' > "${d}/guide/ci.md"
  printf 'guide/units.md|units|Units\nguide/ci.md|ci|CI\n' >> "${d}/docs.list"
  sed -i 's#^pkg, crates/alpha, Src/mod and packages/dartish\.$#The units: [the units page](guide/units.md).#' "${d}/AGENTS.md"
  sed -i 's|^ci\.yml alpha pkg-run other-bin native-tool$|Each workflow and command: [CI](./guide/ci.md#workflows).|' "${d}/AGENTS.md"
  _add "${d}"
  printf '%s' "${d}"
}

# _pages_case <expected> <file> <sed>...: the _pages fixture with each sed run on its file, then graded.
_pages_case() {
  local d want=$1; d="$(_pages)"; shift
  while [ "$#" -ge 2 ]; do sed -i "$2" "${d}/$1"; shift 2; done
  case "${want}" in
    stop:*) t_assert_eq 2 "$(t_rc _grade "${d}")" "${want#stop:}"
            t_assert_contains "$(_grade "${d}" 2>&1)" "${want#stop:}" ;;
    *) _red "${d}" "${want%%=*}" "${want#*=}" ;;
  esac
}

_group_pages() {
t_case "[agents] pages carry the section 1 and section 5 lists, and each section links its page"
t_assert_eq 0 "$(t_rc _grade "$(_pages)")" "the pages name everything, and the sections link them"
t_case "a name the page leaves out fails, even when the section names it"
_pages_case "section1-unit=guide/units.md does not name Src/mod" guide/units.md 's#Src/mod and ##' \
  AGENTS.md 's#^The units: .*#& Src/mod#'
_pages_case "section5-script=guide/ci.md does not name console script other-bin" guide/ci.md 's# other-bin##' \
  AGENTS.md 's#^Each workflow and command: .*#& other-bin#'
d="$(_pages)"; printf 'name: new\n' > "${d}/.github/workflows/new.yml"; _add "${d}"
_red "${d}" section5-workflow "guide/ci.md does not name workflow new.yml"
t_case "a section that does not link its page fails; naming the path is no link"
_pages_case "section1-link=section 1 does not link guide/units.md, the page [agents] units names" \
  AGENTS.md 's#^The units: .*#The units: `guide/units.md`.#'
_pages_case "section5-link=section 5 does not link guide/ci.md, the page [agents] workflows names" \
  AGENTS.md 's#^Each workflow and command: .*#See guide/ci.md.#'
t_case "an unknown [agents] key or a page that is not there stops the gate"
_pages_case "stop:[agents] takes units and workflows, not crates" quality-report.toml '$a crates = "guide/units.md"'
_pages_case "stop:[agents] units names a page that does not exist: guide/gone.md" \
  quality-report.toml 's#^units = .*#units = "guide/gone.md"#'
}

PARITY="${SCRIPTS}/parity_manifest.py"
# _parity: the clean consumer with a two-target manifest whose page is its rendering.
_parity() {
  local d; d="$(_copy)"
  printf '\n[parity]\nmanifest = "parity.toml"\nmatrix = "guide/matrix.md"\n' >> "${d}/quality-report.toml"
  printf 'guide/matrix.md|matrix|Matrix\n' >> "${d}/docs.list"
  printf -- '- [ ] **R-1: open row**\n' >> "${d}/BACKLOG.md"
  printf 'void check_frame(void);\n' > "${d}/Src/mod/frame_test.c"
  cat > "${d}/parity.toml" <<'TOML'
schema_version = 1

[[target]]
id = "lin"
name = "Linux"
accelerator = "CPU"

[[target]]
id = "web"
name = "Web"
accelerator = "WASM"

[[feature]]
id = "C1"
title = "Source"

[[feature]]
id = "C2"
title = "Events"

[cells.lin]
C1 = { test = "Src/mod/frame_test.c::check_frame" }
C2 = { na = "the board's alone", approved = "owner 2026-11-30" }

[cells.web]
C1 = { test = "Src/mod/frame_test.c", gap = "R-1" }
C2 = { gap = ["R-1"] }
TOML
  printf '# Matrix\n\n<!-- parity-matrix:begin -->\n<!-- parity-matrix:end -->\n\nAfter.\n' > "${d}/guide/matrix.md"
  _add "${d}"
  "${PY}" "${PARITY}" --root "${d}" --write >/dev/null
  printf '%s' "${d}"
}

_group_parity() {
t_case "a parity manifest whose page is its rendering is green; a consumer without [parity] owes none"
d="$(_parity)"
t_assert_eq 0 "$(t_rc _grade "${d}")" "the rendered fixture"
t_assert_eq 0 "$(t_rc "${PY}" "${PARITY}" --root "${d}")" "and the standalone check"
t_assert_contains "$(cat "${d}/guide/matrix.md")" "| C1 Source | yes | part |" "the matrix row"
t_assert_contains "$(cat "${d}/guide/matrix.md")" "After." "the text after the block stays"
t_assert_eq 0 "$(t_rc "${PY}" "${PARITY}" --root "${_clean}")" "no [parity] table"
t_case "a feature without a cell, or a cell without a test, n/a or gap, fails"
d="$(_parity)"; sed -i '/^C2 = { gap/d' "${d}/parity.toml"
_red "${d}" parity-cell "web C2 has no test, n/a or gap"
d="$(_parity)"; sed -i 's/^C2 = { gap = \["R-1"\] }/C2 = { }/' "${d}/parity.toml"
_red "${d}" parity-cell "web C2 must be a table of"
d="$(_parity)"; sed -i 's/^C2 = { gap = \["R-1"\] }/C2 = { note = "x" }/' "${d}/parity.toml"
_red "${d}" parity-cell "web C2 must be a table of"
t_case "a test must be a tracked file holding the named text"
d="$(_parity)"; sed -i 's#Src/mod/frame_test.c::check_frame#Src/mod/gone.c#' "${d}/parity.toml"
_red "${d}" parity-test "lin C1: test Src/mod/gone.c is not a tracked file"
d="$(_parity)"; sed -i 's#::check_frame#::check_other#' "${d}/parity.toml"
_red "${d}" parity-test "lin C1: test Src/mod/frame_test.c does not contain 'check_other'"
t_case "an n/a needs a dated approval and nothing else"
d="$(_parity)"; sed -i 's/approved = "owner 2026-11-30"/approved = "owner"/' "${d}/parity.toml"
_red "${d}" parity-cell "lin C2 n/a needs only"
d="$(_parity)"; sed -i 's/approved = "owner 2026-11-30"/approved = "owner 2026-11-30", test = "Src\/mod\/frame_test.c"/' "${d}/parity.toml"
_red "${d}" parity-cell "lin C2 n/a needs only"
d="$(_parity)"; sed -i 's/gap = \["R-1"\]/gap = "R-1", approved = "owner 2026-11-30"/' "${d}/parity.toml"
_red "${d}" parity-cell "web C2 approves nothing"
t_case "a gap must name a row the backlog keeps open"
d="$(_parity)"; sed -i 's/gap = \["R-1"\]/gap = ["R-2"]/' "${d}/parity.toml"; printf -- '- [x] **R-2: done row**\n' >> "${d}/BACKLOG.md"
_red "${d}" parity-gap "web C2: gap R-2 is no open row"
d="$(_parity)"; sed -i 's/gap = \["R-1"\]/gap = ["R-9"]/' "${d}/parity.toml"
_red "${d}" parity-gap "web C2: gap R-9 is no open row"
t_case "the schema: version, rows, duplicates and undeclared names"
d="$(_parity)"; sed -i 's/^schema_version = 1/schema_version = 2/' "${d}/parity.toml"
_red "${d}" parity-schema "schema_version must be 1"
d="$(_parity)"; sed -i 's/^accelerator = "WASM"//' "${d}/parity.toml"
_red "${d}" parity-schema "a [[target]] row lacks accelerator"
d="$(_parity)"; sed -i 's/^id = "web"/id = "lin"/' "${d}/parity.toml"
_red "${d}" parity-schema "[[target]] lin is declared twice"
d="$(_parity)"; printf '\n[cells.mac]\nC1 = { gap = "R-1" }\n' >> "${d}/parity.toml"
_red "${d}" parity-schema "[cells.mac] names no declared target"
d="$(_parity)"; sed -i 's/^C2 = { gap = \["R-1"\] }/&\nC9 = { gap = "R-1" }/' "${d}/parity.toml"
_red "${d}" parity-schema "[cells.web] names undeclared feature C9"
t_case "a matrix cell the manifest contradicts fails, naming the cell; --write mends it"
d="$(_parity)"; sed -i 's/^| C1 Source | yes | part |/| C1 Source | yes | yes |/' "${d}/guide/matrix.md"
_red "${d}" parity-matrix "C1 Source, Web (WASM): the page says 'yes', the manifest 'part'"
"${PY}" "${PARITY}" --root "${d}" --write >/dev/null
t_assert_eq 0 "$(t_rc _grade "${d}")" "the rewritten page"
d="$(_parity)"; sed -i 's/^C2 = { gap = \["R-1"\] }/C2 = { test = "Src\/mod\/frame_test.c" }/' "${d}/parity.toml"
_red "${d}" parity-matrix "C2 Events, Web (WASM): the page says 'no', the manifest 'yes'"
d="$(_parity)"; sed -i '/parity-matrix:begin/d' "${d}/guide/matrix.md"
_red "${d}" parity-matrix "no <!-- parity-matrix:begin -->"
t_assert_eq 2 "$(t_rc "${PY}" "${PARITY}" --root "${d}" --write)" "--write needs the block"
d="$(_parity)"; rm "${d}/guide/matrix.md"; sed -i '/^guide\/matrix.md/d' "${d}/docs.list"; _add "${d}"
_red "${d}" parity-matrix "the support matrix page does not exist"
t_case "a broken declaration is unusable, never a pass"
d="$(_parity)"; printf '[parity]\nmanifest = "parity.toml"\n' >> "${d}/quality-report.toml"
t_assert_eq 2 "$(t_rc _grade "${d}")" "a duplicated [parity] table is malformed TOML"
d="$(_parity)"; sed -i 's/^matrix = .*//' "${d}/quality-report.toml"
t_assert_eq 2 "$(t_rc _grade "${d}")" "[parity] without matrix"
d="$(_parity)"; git -C "${d}" rm -q --cached parity.toml
t_assert_eq 2 "$(t_rc _grade "${d}")" "an untracked manifest"
d="$(_parity)"; printf '[[target\n' >> "${d}/parity.toml"
t_assert_eq 2 "$(t_rc _grade "${d}")" "a malformed manifest"
}

_group_lintgates() {
t_case "run-lint-gates.sh runs it only behind --agents-drift, over the consumer root"
# shellcheck source=../run-lint-gates.sh
source "${SCRIPTS}/run-lint-gates.sh"
d="$(_copy)"; printf 'name: new\n' > "${d}/.github/workflows/new.yml"; _add "${d}"
_lint_gates_parse_args "${d}"
t_assert_eq 0 "${_LINT_GATES_AGENTS_DRIFT}" "off by default"
_lint_gates_parse_args "${d}" --agents-drift
t_assert_eq 1 "${_LINT_GATES_AGENTS_DRIFT}" "the flag sets it"
t_assert_eq 1 "$(t_rc _lint_gates_agents_drift)" "the aggregator returns the gate's verdict for the consumer"
_lint_gates_parse_args "${_clean}"
t_assert_eq 0 "$(t_rc _lint_gates_agents_drift)" "and it passes a clean consumer"
t_assert_contains "$(declare -f _lint_gates_main)" 'run_gate "agents drift" _lint_gates_agents_drift' "the gate is registered"
t_assert_contains "$(declare -f _lint_gates_main)" '_LINT_GATES_AGENTS_DRIFT' "and behind its flag"
}

# No argument runs every group; a recipe names its own so its proof stays short.
_selected=" ${*:-all} "
_want() {
  case "${_selected}" in
    *" all "* | *" $1 "*) return 0 ;;
  esac
  return 1
}
if _want basic; then _group_basic; fi
if _want section5; then _group_section5; fi
if _want section1; then _group_section1; fi
if _want headings; then _group_headings; fi
if _want duplicates; then _group_duplicates; fi
if _want docs; then _group_docs; fi
if _want backlog; then _group_backlog; fi
if _want json; then _group_json; fi
if _want hub; then _group_hub; fi
if _want parity; then _group_parity; fi
if _want pages; then _group_pages; fi
if _want lintgates; then _group_lintgates; fi

t_summary
