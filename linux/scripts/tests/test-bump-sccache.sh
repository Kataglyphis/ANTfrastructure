#!/usr/bin/env bash
# bump_tools.py's spec_sccache: mozilla's newest stable release for Windows and its zip digest; the Linux hub pins are not touched. See docs/dependency-updates.md#version-bumping-as-agentsmd-carried-it
set -u
# test-deps: windows/scripts/host/scoop-pins.json
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1

t_case "spec_sccache: newest stable v-tag wins; only the Windows zip digest moves with it; a check hashes nothing (offline)"
_out="$(_bv_tags_offline '["v0.19.0", "v0.20.0", "v0.20.1", "v0.21.0-rc1", "v0.21.0.1"]' <<'PY'
hashed = []
bv.gh_asset_digest = lambda repo, tag, asset: hashed.append((repo, tag, asset)) or "d" * 64
bv.WRITE_MODE = False
print("report", bv.spec_sccache("0.19.0"), hashed)
bv.WRITE_MODE = True
print("bump", sorted(bv.spec_sccache("0.19.0")[1]))
print("hashed", hashed)
hashed.clear()
print("same", bv.spec_sccache("0.20.1"), hashed)
PY
)"
t_assert_contains "${_out}" "report ('0.20.1', {}) []" "a check reports the newest stable tag and computes nothing"
t_assert_contains "${_out}" "bump ['SCCACHE_WINDOWS_ZIP_SHA256']" "a bump moves the Windows zip digest and no Linux pin"
t_assert_contains "${_out}" "hashed [('mozilla/sccache', 'v0.20.1', 'sccache-v0.20.1-x86_64-pc-windows-msvc.zip')]" "exactly the Windows zip of v0.20.1 is looked up"
t_assert_contains "${_out}" "same ('0.20.1', {}) []" "an up-to-date pin computes nothing"

t_case "the bump table keys spec_sccache on the Windows pin, and the Linux hub pins are manual"
_keys="$(_bv_tags_offline '[]' <<'PY'
print("keyed", [k for k, f, *_ in bv.SAFE + bv.REPORT if getattr(f, "__name__", "") == "spec_sccache"])
print("manual", all(k in bv.MANUAL for k in ("SCCACHE_LINUX_VERSION", "SCCACHE_LINUX_DOWNLOAD_BASE", "SCCACHE_LINUX_X86_64_SHA256", "SCCACHE_LINUX_AARCH64_SHA256", "SCCACHE_LINUX_RISCV64_SHA256")))
PY
)"
t_assert_contains "${_keys}" "keyed ['SCCACHE_WINDOWS_VERSION']" "Renovate's mozilla release moves Windows only"
t_assert_contains "${_keys}" "manual True" "the Linux hub pins move by hand"

t_summary
