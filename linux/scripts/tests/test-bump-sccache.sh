#!/usr/bin/env bash
# bump_tools.py's spec_sccache: the newest stable release, and the digests and Windows pin that move with it. See docs/dependency-updates.md#version-bumping-as-agentsmd-carried-it
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1

t_case "spec_sccache: newest stable v-tag wins; the four installed digests and SCCACHE_WINDOWS_VERSION move with it; a check hashes nothing (offline)"
_out="$(_bv_tags_offline '["v0.19.0", "v0.20.0", "v0.20.1", "v0.21.0-rc1", "v0.21.0.1"]' <<'PY'
hashed = []
bv.gh_asset_digest = lambda repo, tag, asset: hashed.append((repo, tag, asset)) or "d" * 64
bv.WRITE_MODE = False
print("report", bv.spec_sccache("0.19.0-965c019-pr2809"), hashed)
bv.WRITE_MODE = True
print("bump", bv.spec_sccache("0.19.0-965c019-pr2809"))
print("hashed", len(hashed), sorted({t for _, t, _ in hashed}), sorted(a for _, _, a in hashed))
print("riscv64 digest", bv.spec_sccache("0.19.0-965c019-pr2809")[1]["SCCACHE_LINUX_RISCV64_SHA256"] == "d" * 64)
hashed.clear()
print("same", bv.spec_sccache("0.20.1"), hashed)
PY
)"
t_assert_contains "${_out}" "report ('0.20.1', {}) []" "a check reports the newest stable tag and computes nothing"
t_assert_contains "${_out}" "'SCCACHE_WINDOWS_VERSION': '0.20.1'" "the Windows pin moves with the Linux one"
t_assert_contains "${_out}" "riscv64 digest True" "riscv64 is one of the four digests written"
t_assert_contains "${_out}" "hashed 4 ['v0.20.1'] ['sccache-v0.20.1-aarch64-unknown-linux-musl.tar.gz', 'sccache-v0.20.1-riscv64gc-unknown-linux-musl.tar.gz', 'sccache-v0.20.1-x86_64-pc-windows-msvc.zip', 'sccache-v0.20.1-x86_64-unknown-linux-musl.tar.gz']" "exactly the four installed assets of v0.20.1 are looked up"
t_assert_contains "${_out}" "same ('0.20.1', {}) []" "an up-to-date pin computes nothing"

t_summary
