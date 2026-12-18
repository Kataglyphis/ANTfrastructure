#!/usr/bin/env bash
# The patch-register gate on a fixture tree; see docs/patch-register.md#the-gate-patch-register
set -u
source "$(dirname "${BASH_SOURCE[0]}")/doc-gate-fixture.sh"
GATE="${REPO_ROOT}/docs/scripts/patch_register.py"
# The fixture's two records: each names one patch file and one inline anchor, a symbol and a line range.
FIRST_PATHS='["linux/scripts/patches/foo/001-a.patch", "linux/scripts/build-foo.sh::patch_foo_inline"]'
ONLY_A='["linux/scripts/patches/foo/001-a.patch"]' ONLY_B='["shared/upstream/bar/patches/0001-b.patch"]'
SECOND_PATHS='["shared/upstream/bar/patches/0001-b.patch", "linux/scripts/build-foo.sh:2-3"]'

# _record <id> <group> <paths json> [field=json ...]: one record, overrides last.
_record() {
  DOCS="${D}" "${PY}" -I - "$@" <<'EOF'
import json, os, sys
rid, group, paths, *over = sys.argv[1:]
rec = {"id": rid, "group": group, "lane": "linux", "repo": "o/foo", "change": "foo fix", "paths": json.loads(paths),
       "class": "required", "importance": "foo fails to build", "status": {"state": "not-filed", "refs": []},
       "retired_by": "FOO_VERSION 2.0 or later", "next": "draft PR", "evidence": [os.environ["DOCS"] + "page.md#1-foo"]}
for item in over:
    key, _, value = item.partition("=")
    if value == "DROP":
        rec.pop(key)
    else:
        rec[key] = json.loads(value)
print(json.dumps(rec))
EOF
}

# _fixture: patch trees with one change each, a script with an inline edit, a page holding the block, and records for all.
_fixture() {
  local d; d="$(mktemp -d)"
  mkdir -p "${d}/linux/scripts/01-core" "${d}/linux/scripts/patches/foo" "${d}/windows/scripts/patches" \
           "${d}/shared/upstream/bar/patches" "${d}/linux/scripts/03-media/build/onnxruntime/build/patches" "${d}/${D}patches"
  printf 'FOO_VERSION=1.0\n' > "${d}/linux/scripts/01-core/versions.env"
  printf -- '--- a/x\n+++ b/x\n' > "${d}/linux/scripts/patches/foo/001-a.patch"
  printf '#!/usr/bin/env bash\n' > "${d}/linux/scripts/patches/generate-patches.sh"
  printf '# catalogue\n' > "${d}/windows/scripts/patches/README.md"
  printf -- '--- a/y\n+++ b/y\n' > "${d}/shared/upstream/bar/patches/0001-b.patch"
  printf 'a\nb\npatch_foo_inline() {\n}\n' > "${d}/linux/scripts/build-foo.sh"
  printf '# Page\n\n## Register\n\n<!-- generated:patch-register.g1:start -->\n<!-- generated:patch-register.g1:end -->\n\n## 1. Foo\n\ntext\n' \
    > "${d}/${D}page.md"
  _records "${d}" "$(_record 1 g1 "${FIRST_PATHS}")" "$(_record 2 g1 "${SECOND_PATHS}" 'lane="shared"')"
  "${PY}" "${GATE}" --root "${d}" --write >/dev/null 2>&1
  printf '%s' "${d}"
}
# _change <tree> <path>...: new files under the patch trees, each a change the register must name.
_change() { local d="$1" f; shift; for f in "$@"; do printf 'x\n' > "${d}/${f}"; done; }

# _records <tree> <record json>...: the tree's only register file.
_records() {
  local d="$1"; shift
  local IFS=,
  printf '[%s]\n' "$*" > "${d}/${D}patches/a.json"
}
_gate() { "${PY}" "${GATE}" --root "$1" 2>&1; }
_gate_rc() { "${PY}" "${GATE}" --root "$1" >/dev/null 2>&1; echo $?; }

t_case "a covered tree passes, and --write rendered each record's row into its block"
fx="$(_fixture)"
t_assert_eq "0" "$(_gate_rc "${fx}")"
t_assert_contains "$(_gate "${fx}")" "2 records, 2 patch files covered"
t_assert_contains "$(cat "${fx}/${D}page.md")" "| [1](#1-foo) | o/foo | foo fix | \`linux/scripts/patches/foo/001-a.patch\`"
t_assert_contains "$(cat "${fx}/${D}page.md")" "| FOO_VERSION 2.0 or later | draft PR |"
rm -rf "${fx}"

t_case "a patch file with no record fails, naming the file; the two tool files need none"
fx="$(_fixture)"
_change "${fx}" linux/scripts/patches/foo/002-new.patch
t_assert_eq "1" "$(_gate_rc "${fx}")"
t_assert_contains "$(_gate "${fx}")" "linux/scripts/patches/foo/002-new.patch: a local change with no record"
t_assert_eq "0" "$(_gate "${fx}" | grep -c -e 'generate-patches.sh' -e 'patches/README.md')"
rm -rf "${fx}"

t_case "every patch tree is covered: Windows, shared and the AMD GPU EP's build patches"
fx="$(_fixture)"
_change "${fx}" windows/scripts/patches/w.patch shared/upstream/bar/patches/0002-c.patch \
  linux/scripts/03-media/build/onnxruntime/build/patches/001-ep.patch
out="$(_gate "${fx}")"
t_assert_contains "${out}" "windows/scripts/patches/w.patch: a local change with no record"
t_assert_contains "${out}" "shared/upstream/bar/patches/0002-c.patch: a local change with no record"
t_assert_contains "${out}" "onnxruntime/build/patches/001-ep.patch: a local change with no record"
rm -rf "${fx}"

t_case "a record naming a missing file fails"
fx="$(_fixture)"
rm "${fx}/linux/scripts/build-foo.sh"
t_assert_contains "$(_gate "${fx}")" "1: path 'linux/scripts/build-foo.sh::patch_foo_inline' does not exist"
rm -rf "${fx}"

t_case "a line range past the file's end fails; a range inside it passes"
fx="$(_fixture)"
_records "${fx}" "$(_record 1 g1 '["linux/scripts/patches/foo/001-a.patch", "linux/scripts/build-foo.sh:4-9"]')" \
                 "$(_record 2 g1 '["shared/upstream/bar/patches/0001-b.patch", "linux/scripts/build-foo.sh:5"]')"
out="$(_gate "${fx}")"
t_assert_contains "${out}" "1: path 'linux/scripts/build-foo.sh:4-9' names lines past the file's 5"
t_assert_eq "0" "$(printf '%s\n' "${out}" | grep -c -e "2: path")"
rm -rf "${fx}"

t_case "an inline anchor whose symbol left the script fails"
fx="$(_fixture)"
printf 'a\nb\n' > "${fx}/linux/scripts/build-foo.sh"
t_assert_contains "$(_gate "${fx}")" "'patch_foo_inline' no longer occurs in linux/scripts/build-foo.sh"
rm -rf "${fx}"

t_case "an empty or missing required field fails, and so does an unknown one"
fx="$(_fixture)"
_records "${fx}" "$(_record 1 g1 "${ONLY_A}" 'importance=" "' 'next=DROP' 'extra="x"')" \
                 "$(_record 2 g1 "${ONLY_B}" 'evidence=[]')"
out="$(_gate "${fx}")"
t_assert_contains "${out}" "1: field 'importance' is missing or empty"
t_assert_contains "${out}" "1: field 'next' is missing or empty"
t_assert_contains "${out}" "1: unknown field 'extra'"
t_assert_contains "${out}" "2: field 'evidence' is missing or empty"
rm -rf "${fx}"

t_case "a lane, class or state outside the vocabulary fails"
fx="$(_fixture)"
_records "${fx}" "$(_record 1 g1 "${ONLY_A}" 'lane="mac"' 'class="nice"')" \
                 "$(_record 2 g1 "${ONLY_B}" 'status={"state": "unclear", "refs": []}')"
out="$(_gate "${fx}")"
t_assert_contains "${out}" "1: lane 'mac' is not one of"
t_assert_contains "${out}" "1: class 'nice' is not one of"
t_assert_contains "${out}" "2: status.state 'unclear' is not one of"
rm -rf "${fx}"

t_case "a filed record names its ref; a ref has a known shape and upstream state"
fx="$(_fixture)"
_records "${fx}" "$(_record 1 g1 "${ONLY_A}" 'status={"state": "filed", "refs": []}')" \
                 "$(_record 2 g1 "${ONLY_B}" \
                    'status={"state": "filed", "refs": [{"ref": "foo#1", "upstream": "open"}, {"ref": "o/r#2", "upstream": "gone"}]}')"
out="$(_gate "${fx}")"
t_assert_contains "${out}" "1: a filed record names its upstream issue or pull request"
t_assert_contains "${out}" "2: ref {'ref': 'foo#1'"
t_assert_contains "${out}" "2: ref o/r#2 has upstream 'gone'"
rm -rf "${fx}"

t_case "retired_by names a real pin, or says n/a with a reason"
fx="$(_fixture)"
_records "${fx}" "$(_record 1 g1 "${ONLY_A}" 'retired_by="BAR_VERSION 3"')" \
                 "$(_record 2 g1 "${ONLY_B}" 'retired_by="n/a: local policy"')"
out="$(_gate "${fx}")"
t_assert_contains "${out}" "1: retired_by names 'BAR_VERSION', which is no pin"
t_assert_eq "0" "$(printf '%s\n' "${out}" | grep -c -e "2: retired_by")"
rm -rf "${fx}"

t_case "an evidence link to a missing heading or page fails"
fx="$(_fixture)"
_records "${fx}" "$(_record 1 g1 "${ONLY_A}" "evidence=[\"${D}page.md#nope\"]")" \
                 "$(_record 2 g1 "${ONLY_B}" "evidence=[\"${D}gone.md\"]")"
out="$(_gate "${fx}")"
t_assert_contains "${out}" "1: evidence '${D}page.md#nope' names no heading or anchor"
t_assert_contains "${out}" "2: evidence '${D}gone.md' names no file"
rm -rf "${fx}"

t_case "a hand edit inside a generated table is stale; --write restores it"
fx="$(_fixture)"
sed -i 's/| foo fix |/| foo fix, edited |/' "${fx}/${D}page.md"
t_assert_eq "1" "$(_gate_rc "${fx}")"
t_assert_contains "$(_gate "${fx}")" "stale tables in ${D}page.md"
"${PY}" "${GATE}" --root "${fx}" --write >/dev/null 2>&1
t_assert_eq "0" "$(_gate_rc "${fx}")"
rm -rf "${fx}"

t_case "a changed record makes the table stale until --write"
fx="$(_fixture)"
sed -i 's/"draft PR"/"file the issue"/' "${fx}/${D}patches/a.json"
t_assert_contains "$(_gate "${fx}")" "stale tables in ${D}page.md"
rm -rf "${fx}"

t_case "a group needs exactly one block, a block needs records, and an id is used once"
fx="$(_fixture)"
_records "${fx}" "$(_record 1 g2 "${ONLY_A}")" \
                 "$(_record 1 g2 "${ONLY_B}")"
out="$(_gate "${fx}")"
t_assert_contains "${out}" "group 'g2': no generated:patch-register.g2 block"
t_assert_contains "${out}" "group 'g1': a block in ${D}page.md that no record fills"
t_assert_contains "${out}" "1: id used by two records"
printf '<!-- generated:patch-register.g1:start -->\n<!-- generated:patch-register.g1:end -->\n' > "${fx}/${D}other.md"
t_assert_contains "$(_gate "${fx}")" "group 'g1': blocks in ${D}other.md, ${D}page.md; a group renders once"
rm -rf "${fx}"

t_case "--page writes only that page's tables"
fx="$(_fixture)"
cp "${fx}/${D}page.md" "${fx}/${D}page.bak"
sed -i 's/"draft PR"/"file the issue"/' "${fx}/${D}patches/a.json"
"${PY}" "${GATE}" --root "${fx}" --write --page "${D}other.md" >/dev/null 2>&1
t_assert_eq "" "$(diff "${fx}/${D}page.md" "${fx}/${D}page.bak")"
rm -rf "${fx}"

t_case "a register file that is not a list, or has a key twice, fails before anything is graded"
fx="$(_fixture)"
printf '{"id": "1"}\n' > "${fx}/${D}patches/a.json"
t_assert_contains "$(_gate "${fx}")" "a register file is a JSON list of records"
printf '[{"id": "1", "id": "2"}]\n' > "${fx}/${D}patches/a.json"
t_assert_eq "1" "$(_gate_rc "${fx}")"
rm -rf "${fx}"

t_summary
