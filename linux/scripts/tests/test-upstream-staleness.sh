#!/usr/bin/env bash
# upstream_staleness.py against a fake gh; see docs/patch-register.md#the-nightly-staleness-job
set -u
source "$(dirname "${BASH_SOURCE[0]}")/doc-gate-fixture.sh"
SCRIPT="${REPO_ROOT}/docs/scripts/upstream_staleness.py"

# _api <tree> <endpoint as a_b_c> <json>: what the fake gh answers for that endpoint.
_api() { printf '%s' "$3" > "$1/gh/api/$2"; }
# _issues <tree> <json>: the hub's open issues, as gh issue list prints them.
_issues() { printf '%s' "$2" > "$1/gh/issues"; }
# _calls <tree> <pattern>: how many fake gh calls match.
_calls() { grep -c -e "$2" "$1/gh/calls"; }
# _closed6 <tree>: the open issue o/r#6 closed upstream.
_closed6() { _api "$1" repos_o_r_issues_6 '{"state": "closed"}'; }

# _fixture: a register with a merged PR, an open issue, a draft PR and a GitLab MR, plus a fake gh that serves them.
_fixture() {
  local d; d="$(mktemp -d)"
  mkdir -p "${d}/${D}patches" "${d}"/gh/api "${d}"/bin
  cat > "${d}/${D}patches/a.json" <<'EOF'
[{"id": "1", "status": {"state": "filed", "refs": [{"ref": "o/r#5", "upstream": "merged"}, {"ref": "o/r#6", "upstream": "open"}]}},
 {"id": "2", "status": {"state": "filed", "refs": [{"ref": "o/r#7", "upstream": "draft"}, {"ref": "gitlab:g/p!3", "upstream": "open"}]}},
 {"id": "3", "status": {"state": "not-filed", "refs": []}}]
EOF
  _api "${d}" repos_o_r_issues_5 '{"state": "closed", "pull_request": {}}'
  _api "${d}" repos_o_r_pulls_5 '{"state": "closed", "merged_at": "x"}'
  _api "${d}" repos_o_r_issues_6 '{"state": "open"}'
  _api "${d}" repos_o_r_issues_7 '{"state": "open", "pull_request": {}}'
  _api "${d}" repos_o_r_pulls_7 '{"state": "open", "draft": true, "merged_at": null}'
  _issues "${d}" '[]'
  cat > "${d}/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "${FAKE_GH}/calls"
if [ "$1" = api ]; then
  f="${FAKE_GH}/api/$(printf '%s' "$2" | tr '/' '_')"
  if [ -f "${f}.fail" ]; then status=500; reason='Server Error'
  elif [ ! -f "${f}" ]; then status=404; reason='Not Found'
  else cat "${f}"; exit 0; fi
  printf 'gh: %s (HTTP %s)\n' "${reason}" "${status}" >&2
  exit 1
fi
case "$1 $2" in
  "issue list") cat "${FAKE_GH}/issues" ;;
  "issue create") echo "https://github.com/hub/repo/issues/42" ;;
esac
EOF
  chmod +x "${d}/bin/gh"
  printf '%s' "${d}"
}
_run() { FAKE_GH="$1/gh" PATH="$1/bin:${PATH}" "${PY}" "${SCRIPT}" --root "$1" --repo hub/repo "${@:2}" 2>&1; }
_rc() { FAKE_GH="$1/gh" PATH="$1/bin:${PATH}" "${PY}" "${SCRIPT}" --root "$1" --repo hub/repo "${@:2}" >/dev/null 2>&1; echo $?; }

t_case "matching states: nothing drifted, no issue is opened, and GitLab refs are listed as unchecked"
fx="$(_fixture)"
out="$(_run "${fx}")"
t_assert_contains "${out}" "0 drifted, 0 failed lookups, 1 refs outside GitHub"
t_assert_contains "${out}" "no issue needed"
t_assert_eq "0" "$(_calls "${fx}" '^issue create')"
t_assert_eq "0" "$(_calls "${fx}" 'g/p')"
rm -rf "${fx}"

t_case "a ref that merged, closed or turned draft is listed with both states, and one issue is opened"
fx="$(_fixture)"
_closed6 "${fx}"
_api "${fx}" repos_o_r_pulls_7 '{"state": "open", "draft": false, "merged_at": null}'
out="$(_run "${fx}")"
t_assert_contains "${out}" "2 drifted"
t_assert_contains "${out}" "opened https://github.com/hub/repo/issues/42"
calls="$(cat "${fx}/gh/calls")"
t_assert_contains "${calls}" "| 1 | o/r#6 | open | closed |"
t_assert_contains "${calls}" "| 2 | o/r#7 | draft | open |"
t_assert_contains "${calls}" "issue create --repo hub/repo --title Patch register: upstream states drifted"
rm -rf "${fx}"

# Only the issue titled exactly is the tracking issue: #9 is edited, the loosely matching #8 never is.
TITLE='Patch register: upstream states drifted'
for listed in "9:${TITLE}|8:other" "8:${TITLE}, old"; do
  t_case "drift with open issues ${listed}: the exact title is edited, a loose match is left alone"
  fx="$(_fixture)"
  _closed6 "${fx}"
  _issues "${fx}" "$("${PY}" -I -c 'import json, sys; print(json.dumps([{"number": int(n), "title": t} for n, t in (p.split(":", 1) for p in sys.argv[1].split("|"))]))' "${listed}")"
  out="$(_run "${fx}")"
  case "${listed}" in
    9:*) t_assert_contains "${out}" "updated #9"; want_create=0; want_edit=1 ;;
    *)   t_assert_contains "${out}" "opened https://github.com/hub/repo/issues/42"; want_create=1; want_edit=0 ;;
  esac
  t_assert_eq "${want_create}" "$(_calls "${fx}" '^issue create')"
  t_assert_eq "${want_edit}" "$(_calls "${fx}" '^issue edit 9 --repo hub/repo')"
  t_assert_eq "0" "$(_calls "${fx}" '^issue edit 8')"
  rm -rf "${fx}"
done

t_case "once every ref matches again, the open tracking issue is closed"
fx="$(_fixture)"
_issues "${fx}" '[{"number": 9, "title": "Patch register: upstream states drifted"}]'
t_assert_contains "$(_run "${fx}")" "closed #9"
rm -rf "${fx}"

t_case "a ref upstream does not know is drift, reported as missing"
fx="$(_fixture)"
rm "${fx}/gh/api/repos_o_r_issues_6"
t_assert_contains "$(_run "${fx}" --dry-run)" "| 1 | o/r#6 | open | missing |"
rm -rf "${fx}"

t_case "a failed lookup is listed and fails the run, so a broken token never reads as no drift"
fx="$(_fixture)"
touch "${fx}/gh/api/repos_o_r_issues_6.fail"
out="$(_run "${fx}" --dry-run)"
t_assert_contains "${out}" "1 failed lookups"
t_assert_contains "${out}" "- 1 o/r#6: gh api repos/o/r/issues/6: gh: Server Error (HTTP 500)"
t_assert_eq "1" "$(_rc "${fx}" --dry-run)"
rm -rf "${fx}"

t_case "--dry-run writes nothing, and upstream is only read: every api call is a plain GET"
fx="$(_fixture)"
_closed6 "${fx}"
_run "${fx}" --dry-run >/dev/null
t_assert_eq "0" "$(grep -c -v -e '^api repos/o/r/' "${fx}/gh/calls")"
t_assert_eq "0" "$(grep -c -e ' -X' -e '--method' -e ' -f ' -e ' -F ' "${fx}/gh/calls")"
rm -rf "${fx}"

t_case "one ref named by two records is looked up once"
fx="$(_fixture)"
sed -i 's/"refs": \[\]/"refs": [{"ref": "o\/r#6", "upstream": "open"}]/' "${fx}/${D}patches/a.json"
_run "${fx}" --dry-run >/dev/null
t_assert_eq "1" "$(_calls "${fx}" '^api repos/o/r/issues/6$')"
rm -rf "${fx}"

t_summary
