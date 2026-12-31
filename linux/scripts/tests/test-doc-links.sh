#!/usr/bin/env bash
# Fixture pointers use ${D} so the real gate does not scan them; see docs/code-quality-tooling.md#code-to-docs-pointers-doc-links
set -u
# test-scope: tree
source "$(dirname "${BASH_SOURCE[0]}")/doc-gate-fixture.sh"
GATE="${REPO_ROOT}/docs/scripts/verify_doc_links.py"

# _fixture <code> [subject]: one indexed page and a source file keep pointer verdicts independent of the real tree.
_fixture() {
  local d; d="$(mktemp -d)"
  mkdir -p "${d}/docs" "${d}/tools/gate" "${d}/linux/scripts"
  # The gate imports gate_scope.py at module level; without it a fixture gets a traceback, not a verdict.
  cp "${GATE}" "${REPO_ROOT}/docs/scripts/consumer_doc_links.py" "${REPO_ROOT}/docs/scripts/changelog_entries.py" "${REPO_ROOT}/linux/scripts/quality_allow.py"      "${REPO_ROOT}/linux/scripts/gate_scope.py" "${d}/tools/gate/"
  printf '# Guide\n\n<a id="stable"></a>\n## Real Heading\n\ntext\n' > "${d}/docs/guide.md"
  printf '# Index\n\n- [guide](guide.md)\n' > "${d}/docs/INDEX.md"
  [ "${2:-subject.sh}" = subject.sh ] || printf ":\n" > "${d}/linux/scripts/subject.sh"
  printf '%s\n' "$1" > "${d}/linux/scripts/${2:-subject.sh}"
  printf '%s' "${d}"
}
# _freeze <tree> <row>... — plant doc-header-pointers.allow beside the copied gate.
_freeze() { gate_tree_freeze "$1/tools/gate/doc-header-pointers.allow" "${@:2}"; }
_run() { gate_tree_out "${PY}" "$1" tools/gate/verify_doc_links.py; }
_rc()  { t_rc _run "$1"; }

t_case "valid code pointers (page, heading slug, stable id) pass"
fix="$(_fixture "# see ${D}guide.md and ${D}guide.md#real-heading and ${D}guide.md#stable")"
_freeze "${fix}" "$(printf 'linux/scripts/subject.sh\t%sguide.md' "${D}")"
t_assert_eq "0" "$(_rc "${fix}")"
t_assert_contains "$(_run "${fix}")" "3 code pointers"
rm -rf "${fix}"

t_case "a code pointer to a missing page fails and is located"
fix="$(_fixture "# see ${D}gone.md")"
out="$(_run "${fix}")"
t_assert_eq "1" "$(_rc "${fix}")"
t_assert_contains "${out}" "[pointer] linux/scripts/subject.sh:1 -> ${D}gone.md  (no such page)"
rm -rf "${fix}"

t_case "a code pointer to a missing heading fails -- exact match, no prose tolerance"
fix="$(_fixture "# see ${D}guide.md#real")"
t_assert_eq "1" "$(_rc "${fix}")"
t_assert_contains "$(_run "${fix}")" "${D}guide.md#real  (no such heading)"
rm -rf "${fix}"

t_case "a ../-relative pointer resolves from the file's own directory"
fix="$(_fixture "# see ../../${D}guide.md#stable")"
t_assert_eq "0" "$(_rc "${fix}")"
rm -rf "${fix}"

t_case "windows/ is its own lane: its pointers are not scanned"
fix="$(_fixture ':')"
mkdir -p "${fix}/windows"; printf '# %sgone.md\n' "${D}" > "${fix}/windows/x.ps1"
t_assert_eq "0" "$(_rc "${fix}")"
rm -rf "${fix}"

t_case "a .patch under linux/ is upstream content, not scanned"
fix="$(_fixture ':')"
printf '+# %sgone.md\n' "${D}" > "${fix}/linux/scripts/x.patch"
t_assert_eq "0" "$(_rc "${fix}")"
rm -rf "${fix}"

t_case "a Markdown link to a missing file fails"
fix="$(_fixture ':')"
printf '# Guide\n\n[x](missing.md)\n' > "${fix}/docs/guide.md"
t_assert_contains "$(_run "${fix}")" "[link]    ${D}guide.md -> missing.md  (no such file)"
rm -rf "${fix}"

t_case "a Markdown deep link to a renamed heading fails"
fix="$(_fixture ':')"
printf '# Guide\n\n## Real Heading\n\n[x](guide.md#old-heading)\n' > "${fix}/docs/guide.md"
t_assert_contains "$(_run "${fix}")" "[anchor]  ${D}guide.md -> guide.md#old-heading  (no such heading)"
rm -rf "${fix}"

t_case "BACKLOG.md is on the site, so its deep link to a moved heading fails here, not only in the site build"
fix="$(_fixture ':')"
printf '# Backlog\n\n[x](%sguide.md#moved-away) [y](%sguide.md#real-heading)\n' "${D}" "${D}" > "${fix}/BACKLOG.md"
out="$(_run "${fix}")"
t_assert_contains "${out}" "[anchor]  BACKLOG.md -> ${D}guide.md#moved-away  (no such heading)"
t_assert_eq "1" "$(_rc "${fix}")"
rm -rf "${fix}"

t_case "a page INDEX.md does not list fails"
fix="$(_fixture ':')"
printf '# Orphan\n' > "${fix}/docs/orphan.md"
out="$(_run "${fix}")"
t_assert_contains "${out}" "${D}orphan.md is linked from no row in docs/INDEX.md"
rm -rf "${fix}"

t_case "a bare (S 1a) pointing at no section on the page fails"
# SECTION_REF only covers the cross-file form, so a bare local ref needs its own check.
fix="$(_fixture ':')"
printf '# Guide\n\n## 1b. Real\n\ntext (\xc2\xa7 1a) more\n' > "${fix}/docs/guide.md"
SGN="$(printf '\302\247')"
t_assert_contains "$(_run "${fix}")" "${D}guide.md ${SGN} 1a  (no such section on this page)"
rm -rf "${fix}"

t_case "a bare section reference that resolves passes"
fix="$(_fixture ':')"
printf '# Guide\n\n## 1b. Real\n\ntext (\xc2\xa7 1b) more\n' > "${fix}/docs/guide.md"
t_assert_eq "0" "$(_rc "${fix}")"
rm -rf "${fix}"

t_case "a licence clause on a page with no numbered sections is not a section ref"
# Pages with no numbered sections are skipped, so a licence clause is never guessed at.
fix="$(_fixture ':')"
printf '# Guide\n\n## Real Heading\n\nApache-2.0 \xc2\xa74(b) requires notice.\n' > "${fix}/docs/guide.md"
t_assert_eq "0" "$(_rc "${fix}")"
rm -rf "${fix}"

t_case "a cross-file reference is not read as a local one"
fix="$(_fixture ':')"
printf '# Guide\n\n## 1b. Real\n\nSee CHANGELOG.md \xc2\xa7 2026-09-01 for it.\n' > "${fix}/docs/guide.md"
t_assert_eq "0" "$(_rc "${fix}")"
rm -rf "${fix}"

# _mention <sentence> [agents heading]: the fixture with a numbered AGENTS.md and that sentence on the guide page.
_mention() {
  local d; d="$(_fixture ':')"
  printf '# Rules\n\n## %s\n\ntext\n' "${2:-5. Build, run, test}" > "${d}/AGENTS.md"
  printf '# Guide\n\n## Real Heading\n\n%s\n' "$1" > "${d}/docs/guide.md"
  printf '%s' "${d}"
}

t_case "a section number with prose after it is a mention of that section, not a heading name"
fix="$(_mention "$(printf '`AGENTS.md` \xc2\xa7 5 re-records the golden from five or more runs.')")"
t_assert_eq "0" "$(_rc "${fix}")" "$(_run "${fix}")"
t_assert_contains "$(_run "${fix}")" "1 ${SGN}-refs" "the mention is still checked, not skipped"
rm -rf "${fix}"

t_case "such a mention fails when no section of the page carries the number"
fix="$(_mention "$(printf '`AGENTS.md` \xc2\xa7 7 re-records the golden from five or more runs.')")"
t_assert_eq "1" "$(_rc "${fix}")"
t_assert_contains "$(_run "${fix}")" \
  "[section] ${D}guide.md -> AGENTS.md ${SGN} 7 re-records the golden from five or more runs  (no such heading)"
rm -rf "${fix}"

t_case "a renamed real heading still fails, with or without a number before it"
_by_name="$(printf 'See `AGENTS.md` \xc2\xa7 Build and run.')"
fix="$(_mention "${_by_name}" "5. Build and run, then test")"
t_assert_eq "0" "$(_rc "${fix}")" "the reference must resolve before the rename, or its failure after proves nothing"
rm -rf "${fix}"
fix="$(_mention "${_by_name}" "5. Compile and run, then test")"
t_assert_eq "1" "$(_rc "${fix}")"
t_assert_contains "$(_run "${fix}")" "AGENTS.md ${SGN} Build and run  (no such heading)"
rm -rf "${fix}"
fix="$(_mention "$(printf 'See `AGENTS.md` \xc2\xa7 5 Build and run.')" "Compile and run, then test")"
t_assert_eq "1" "$(_rc "${fix}")" "the page has no numbered section left for the 5 to name"
rm -rf "${fix}"

t_case "a bare pointer in a file HEADER is a finding until it is frozen"
fix="$(_fixture "# see ${D}guide.md")"
t_assert_eq "1" "$(_rc "${fix}")"
t_assert_contains "$(_run "${fix}")" \
  "[header]  linux/scripts/subject.sh:1 -> ${D}guide.md" \
  "the house rule says a header ends in an anchor, and this one names no section"
_freeze "${fix}" "$(printf 'linux/scripts/subject.sh\t%sguide.md' "${D}")"
t_assert_eq "0" "$(_rc "${fix}")" "a frozen row is the deliberate exception"
rm -rf "${fix}"

t_case "the header rule is two-way: a row whose pointer gained an anchor is STALE"
fix="$(_fixture "# see ${D}guide.md#stable")"
_freeze "${fix}" "$(printf 'linux/scripts/subject.sh\t%sguide.md' "${D}")"
t_assert_eq "1" "$(_rc "${fix}")"
t_assert_contains "$(_run "${fix}")" "STALE doc-header-pointers.allow row" \
  "a frozen row that stopped biting is cover, so it has to go"
rm -rf "${fix}"

t_case "the header rule stops at the header, and a section reference is not bare"
fix="$(_fixture "$(printf '#\n#\n#\n#\n#\n#\n#\n#\n#\n#\n# see %sguide.md\n' "${D}")")"
t_assert_eq "0" "$(_rc "${fix}")" "line 11 is body, not header: the wider rule was declined"
printf '# see %sguide.md Â§ Real Heading\n' "${D}" > "${fix}/linux/scripts/subject.sh"
t_assert_eq "0" "$(_rc "${fix}")" "the section-sign form already says where it lands"
rm -rf "${fix}"

t_case "only .sh and .py carry a header pointer rule"
fix="$(_fixture "$(printf '# see %sguide.md\n' "${D}")" subject.mk)"
t_assert_eq "0" "$(_rc "${fix}")" "a Makefile fragment has no house header convention"
rm -rf "${fix}"

t_case "a header must not point at an OPEN backlog page, frozen or not"
fix="$(_fixture "# see ${D}refactoring-backlog.md")"
printf '# Backlog\n\n## Open item\n\ntext\n' > "${fix}/docs/refactoring-backlog.md"
printf '# Index\n\n- [guide](guide.md)\n- [backlog](refactoring-backlog.md)\n' > "${fix}/docs/INDEX.md"
_freeze "${fix}" "$(printf 'linux/scripts/subject.sh\t%srefactoring-backlog.md' "${D}")"
t_assert_eq "1" "$(_rc "${fix}")" "freezing one is what the old group (b) did, and every row rotted"
t_assert_contains "$(_run "${fix}")" "must not point at an OPEN backlog page" \
  "the entry is archived when it closes, so the fix is to re-point, never to freeze"
rm -rf "${fix}"

t_case "a changelog entry's links, name and heading are checked before it is joined"
fix="$(_fixture ':')"; mkdir "${fix}/changelog.d"
printf '# 2026-12-31 — New\n\n- See [the guide](../%sguide.md#real-heading).\n' "${D}" > "${fix}/changelog.d/2026-12-31-new.md"
t_assert_eq "0" "$(_rc "${fix}")"
printf '# 2026-12-31 — New\n\n- See [the guide](../%sgone.md).\n' "${D}" > "${fix}/changelog.d/2026-12-31-new.md"
t_assert_contains "$(_run "${fix}")" "[link]    changelog.d/2026-12-31-new.md -> ../${D}gone.md  (no such file)"
printf 'No heading\n' > "${fix}/changelog.d/2026-12-31-new.md"
t_assert_contains "$(_run "${fix}")" "[entry]   changelog.d/2026-12-31-new.md"
t_assert_eq "1" "$(_rc "${fix}")"
rm -rf "${fix}"

t_case "the scanned set does not depend on .git being present"
# The mutation mirror has no .git, so the fallback is driven against a real non-repository directory.
t_assert_eq "wired" "$(t_gate_probe docs/scripts/verify_doc_links.py <<'PYCHK'
cand = []
for name in g.CODE_SCAN:
    root = g.REPO_ROOT / name
    if root.is_file():
        cand.append(root); continue
    for f in sorted(root.rglob("*")):
        if f.is_file() and f.suffix not in g.CODE_SKIP_SUFFIXES and not (
                g.CODE_SKIP_PARTS & set(f.parts)):
            cand.append(f)
rel = [f.relative_to(g.REPO_ROOT) for f in cand]
# Synthetic paths keep the floor test meaningful in pruned mutation mirrors.
probe = [pathlib.Path(e) / "probe.bin" if not e.endswith((".zst", ".env", ".cjs"))
         else pathlib.Path(e) for e in g.UNTRACKED_OUTPUT]
keep = [pathlib.Path("linux/llm-stack/README.md"),
        pathlib.Path("linux/llm-stack/.env.example")]
floor_probe = g._static_ignores(probe + keep)
with_git = g._ignored_paths(rel)
floor = g._static_ignores(rel)
g.REPO_ROOT = pathlib.Path(tempfile.mkdtemp())   # not a git repository
without_git = g._ignored_paths(rel)
without_git_probe = g._ignored_paths(probe + keep)
problems = []
if len(floor_probe) != len(probe):
    problems.append("the floor skips %d of %d output paths" % (len(floor_probe), len(probe)))
if any(str(k) in floor_probe for k in keep):
    problems.append("the floor swallowed a tracked file beside an excluded one")
if with_git != floor:
    problems.append("git says %d, floor says %d" % (len(with_git), len(floor)))
if without_git != floor:
    problems.append("no-git path returned %d, not the floor" % len(without_git))
if without_git_probe != floor_probe:
    problems.append("no-git path ignored the floor on the probe list")
# A stub reaches the tracked-file arm that a git-free mutation mirror cannot.
class _Proc:
    returncode, stdout = 1, ""
_real = g.subprocess.run
g.subprocess.run = lambda *a, **k: _Proc()
try:
    tracked = g._ignored_paths(rel)
    tracked_probe = g._ignored_paths(probe + keep)
finally:
    g.subprocess.run = _real
if tracked != floor:
    problems.append("git answering NOTHING returned %d, not the floor %d"
                    % (len(tracked), len(floor)))
# The synthetic tracked-output floor must remain nonempty for its mutation to prove anything.
if tracked_probe != floor_probe:
    problems.append("git answering NOTHING ignored the floor on the probe list: "
                    "%d, not %d" % (len(tracked_probe), len(floor_probe)))
print("wired" if not problems else "BROKEN: " + "; ".join(problems))
PYCHK
)"

t_case "the REAL tree is clean today"
t_assert_eq "0" "$( "${PY}" "${GATE}" >/dev/null 2>&1; echo $? )"

# The --root arm; `${D}` keeps this file's text out of the real gate's pointer scan.
t_case "--root grades the named tree, not this repo"
_root_fx="$(gate_tree_git "$(printf '# Fixture\n\nSee [gone](%snope.md).\n' "${D}")" README.md)"
t_assert_eq "1" "$(t_rc "${PY}" "${GATE}" --root "${_root_fx}")" "a dangling fixture link must fail"
t_assert_contains "$(t_out "${PY}" "${GATE}" --root "${_root_fx}")" "nope.md" "the finding names the fixture"
t_assert_contains "$(t_out "${PY}" "${GATE}" --root "${_root_fx}")" "README.md" \
  "a consumer README enters the graph only because the scope is git ls-files"
rm -rf "${_root_fx}"

# DocumANTation keeps its submodules under md2pdfLib/third_party/, where the top-level exclude cannot reach.
t_case "--root skips a gitlink below the top level instead of reading a directory"
_sub_fx="$(gate_tree_git "$(printf '# Fixture\n\nSee [guide](%sguide.md).\n' "${D}")" README.md)"
mkdir -p "${_sub_fx}/docs" "${_sub_fx}/lib/vendored"
printf '# Guide\n' > "${_sub_fx}/docs/guide.md"
git -C "${_sub_fx}" update-index --add --cacheinfo "160000,$(git -C "${_sub_fx}" rev-parse HEAD),lib/vendored"
t_git_commit "${_sub_fx}"
t_assert_eq "160000" "$(git -C "${_sub_fx}" ls-files -s lib/vendored | cut -d' ' -f1)" "the fixture must hold a real gitlink"
t_assert_eq "0" "$(t_rc "${PY}" "${GATE}" --root "${_sub_fx}")" "a nested gitlink must not crash the code-pointer scan"
rm -rf "${_sub_fx}"

# pandoc resolves a link from its --resource-path, not from the page; doc-link-roots.allow declares that root.
t_case "--root: a link that resolves only from a declared root passes, for the pages its row names"
_lr_fx="$(gate_tree_git "$(printf '# Chapter\n\n![fig](data/book/fig.png)\n')" data/book/ch.md)"
: > "${_lr_fx}/data/book/fig.png"
t_assert_contains "$(t_out "${PY}" "${GATE}" --root "${_lr_fx}")" "data/book/ch.md -> data/book/fig.png  (no such file)" \
  "read from its page the link is data/book/data/book/fig.png"
printf 'other/* | .\n' > "${_lr_fx}/doc-link-roots.allow"
t_assert_contains "$(t_out "${PY}" "${GATE}" --root "${_lr_fx}")" "data/book/ch.md -> data/book/fig.png  (no such file)" \
  "a row covers only the pages its glob names"
printf 'data/* | .\n' > "${_lr_fx}/doc-link-roots.allow"
t_assert_eq "0" "$(t_rc "${PY}" "${GATE}" --root "${_lr_fx}")" "the row at <root>/doc-link-roots.allow resolves it from the repo root"
printf 'data/* | .\ndata/* | nope\n' > "${_lr_fx}/doc-link-roots.allow"
t_assert_contains "$(t_out "${PY}" "${GATE}" --root "${_lr_fx}")" "doc-link-roots.allow:2 -> nope  (no such directory)"
printf '# Chapter\n\nNo link.\n' > "${_lr_fx}/data/book/ch.md"
printf 'data/* | .\n' > "${_lr_fx}/doc-link-roots.allow"
t_assert_contains "$(t_out "${PY}" "${GATE}" --root "${_lr_fx}")" "doc-link-roots.allow:1  (STALE: no link needs it" \
  "a row no link needs is cover for the next broken one"
rm -rf "${_lr_fx}"

t_summary
