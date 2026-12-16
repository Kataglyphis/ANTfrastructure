#!/usr/bin/env bash
# bump_versions.py --approve: a report-tier key written in the same call, and each owner-decided lock lifted for the key it names only. See docs/dependency-pins-and-lockfiles.md#owner-decided-pins
set -u
# test-deps: windows/scripts/host/scoop-pins.json
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1
# shellcheck source=linux/scripts/tests/bump-versions-scenarios.sh
source "${TESTS_DIR}/bump-versions-scenarios.sh" || exit 1

t_case "CUDA_ARCHITECTURES is an owner-decided lock, and the list the owner kept is unchanged (2026-12-08)"
_out="$(_bv_offline <<'PY'
import bump_approve
print("lock", "CUDA_ARCHITECTURES" in bump_approve.OWNER_DECIDED)
PY
)"
t_assert_contains "${_out}" "lock True"
t_assert_ok grep -qx 'CUDA_ARCHITECTURES="75;86;87;89;120"' "${TESTS_DIR}/../01-core/versions.env"

t_case "an approval lifts each owner-decided lock, and only for the key it names (offline)"
_out="$(_bv_offline <<'PY'
import bump_approve
asked = []
bv._nuget_pkg_latest = lambda pkg, same_major_as="": asked.append((pkg, same_major_as)) or "8.0.0"
bv.http_json = lambda url: ([{"version": "v26.1.0"}, {"version": "v24.9.0"}] if "nodejs" in url
                            else {"most_recent_feature_release": 27} if "available_releases" in url else [])
bv._same_major_node = lambda cur: "24.9.0"
pats = []
bv.gh_latest = lambda repo, pattern=None: pats.append(pattern) or "v3.15.1"
for approved in ((), ("WIX_VERSION", "NODE_VERSION", "PYTHON_VERSION", "TEMURIN_JDK_WINDOWS_VERSION")):
    bump_approve.APPROVED.clear(); bump_approve.APPROVED.update(approved)
    print(len(approved), "wix", bv.spec_wix("7.0.0")[0], "ui", bv.spec_wix_ui("7.0.0")[0])
    print(len(approved), "node", bv.spec_node("24.1.0")[0], "renovate-node", bv.spec_renovate_node("24.1.0")[0])
    bv.spec_python("3.14.2")
    try:
        bv.spec_temurin_jdk_windows("25.0.1+8")
    except RuntimeError as e:
        print(len(approved), "temurin", e)
print("asked", asked)
print("pats", " ".join(pats))
PY
)"
t_assert_contains "${_out}" "asked [('wix', '7.0.0'), ('WixToolset.UI.wixext', '7.0.0'), ('wix', ''), ('WixToolset.UI.wixext', '7.0.0')]" \
  "WIX_VERSION's approval drops its major lock; the UI extension, not approved, keeps it"
t_assert_contains "${_out}" "0 node 24.9.0 renovate-node 24.9.0" "unapproved, Node stays in its major"
t_assert_contains "${_out}" "4 node 26.1.0 renovate-node 24.9.0" "approved, NODE_VERSION takes the newest Node; Renovate's own Node keeps its lock"
t_assert_contains "${_out}" 'pats ^v3\.14\.\d+$ ^v\d+\.\d+\.\d+$' "an approved PYTHON_VERSION takes any minor"
t_assert_contains "${_out}" "0 temurin https://api.adoptium.net/v3/assets/latest/25/hotspot" "unapproved, the JDK stays in its major"
t_assert_contains "${_out}" "4 temurin https://api.adoptium.net/v3/assets/latest/27/hotspot" "approved, the newest feature release's major"

t_case "--approve KEY writes one report-tier key under --write, with its SHA; --check only names it; a stray key is rc 2"
_fx="$(_fixture approve <<'ENV'
REPORTED_VERSION=1.0.0
REPORTED_SHA256=old-sha
ENV
)"
_out="$(_bv report "${_fx}" --check --approve REPORTED_VERSION)"
t_assert_contains "${_out}" "BUMP (approved)" "the approval shows in the report"
t_assert_contains "$(cat "${_fx}")" "REPORTED_VERSION=1.0.0" "but a report run writes nothing"
_out="$(_bv report "${_fx}" --write --approve REPORTED_VERSION)"
t_assert_eq "0" "$(_rc_of "${_out}")" "the approved write is clean: ${_out}"
t_assert_contains "$(cat "${_fx}")" "REPORTED_VERSION=5.0.0" "the approved report key is written by --write"
t_assert_contains "$(cat "${_fx}")" "REPORTED_SHA256=rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr" "with its paired SHA"
_fx="$(_fixture unapproved <<'ENV'
REPORTED_VERSION=1.0.0
ENV
)"
_bv report "${_fx}" --write >/dev/null
t_assert_contains "$(cat "${_fx}")" "REPORTED_VERSION=1.0.0" "without the approval --write leaves a report key alone"
_out="$(_bv report "${_fx}" --write --approve NOPE_VERSION)"
t_assert_eq "2" "$(_rc_of "${_out}")" "a key neither owner-decided nor report-tier is refused"
t_assert_contains "${_out}" "neither owner-decided nor report-tier: NOPE_VERSION"
t_assert_contains "$(_bv report "${_fx}" --check)" "--approve WIX_VERSION: a new WiX major" "the report names every owner-decided lock and how to lift it"

t_summary
