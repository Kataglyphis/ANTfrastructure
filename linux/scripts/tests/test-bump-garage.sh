#!/usr/bin/env bash
# bump_tools.py's spec_garage: the newest stable Forgejo release, and the digest hashed only when a write moves it. Does not cover the live API or the live download.
set -u
# test-deps: windows/scripts/host/scoop-pins.json
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1

_d64="$(printf 'd%.0s' {1..64})"
t_case "spec_garage: the newest stable release wins over a prerelease and a draft with a stable-looking tag; the digest is hashed only when a write moves the version (offline)"
_out="$(_bv_offline <<'PY'
hashed = []
bv.http_json = lambda url: [
    {"tag_name": "v2.8.0", "prerelease": False, "draft": True},
    {"tag_name": "v2.7.0", "prerelease": True, "draft": False},
    {"tag_name": "v3.0.0-beta1", "prerelease": True, "draft": False},
    {"tag_name": "v2.6.0", "prerelease": False, "draft": False},
    {"tag_name": "v2.5.0", "prerelease": False, "draft": False},
]
bv.sha256_of_url = lambda url: hashed.append(url) or "d" * 64
bv.WRITE_MODE = False
print("report", bv.spec_garage("2.5.0"), hashed)
bv.WRITE_MODE = True
print("bump", bv.spec_garage("2.5.0"), hashed)
hashed.clear()
print("same", bv.spec_garage("2.6.0"), hashed)
PY
)"
t_assert_contains "${_out}" "report ('2.6.0', {}) []" "a check names the newest stable release and hashes nothing"
t_assert_contains "${_out}" "bump ('2.6.0', {'GARAGE_LINUX_X86_64_SHA256': '${_d64}'}) ['https://garagehq.deuxfleurs.fr/_releases/v2.6.0/x86_64-unknown-linux-musl/garage']" "a write moves the digest with the version, from the release's own binary"
t_assert_contains "${_out}" "same ('2.6.0', {}) []" "an up-to-date pin computes nothing"

t_summary
