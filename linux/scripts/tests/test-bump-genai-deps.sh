#!/usr/bin/env bash
# bump_tools.py: the two commits that follow GenAI's own deps.txt; not covered: the real file at Microsoft.
set -u
# test-deps: docs/scripts/*.py windows/scripts/host/scoop-pins.json
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1

t_case "GenAI's extensions and llguidance are the commits its deps.txt names at the pinned GenAI commit (offline, mutation)"
t_needs "a POSIX Python that can read the fixture paths" t_posix_python
_out="$(_bv_offline <<'PY'
bv.read_env = lambda: {"ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT": "c" * 40}
urls = []
deps = "#Name;Url;SHA1\nonnxruntime_extensions;https://example/ext.git;" + "1" * 40 + "\nllguidance;https://example/llg.git;" + "2" * 40 + "\n"
def get_text(url):
    urls.append(url)
    return deps
bv.http_text = get_text
print("ext", bv.spec_genai_extensions_commit("a" * 40)[0][:4], "llg", bv.spec_genai_llguidance_commit("a" * 40)[0][:4])
print("urls", sorted(set(urls)))
deps = "llguidance;https://example/llg.git;2222222\n"
for spec in (bv.spec_genai_extensions_commit, bv.spec_genai_llguidance_commit):
    try:
        print("took", spec("a" * 40))
    except RuntimeError as e:
        print("raised", e)
PY
)"
t_assert_contains "${_out}" "ext 1111 llg 2222" "each row's own commit"
t_assert_contains "${_out}" "urls ['https://raw.githubusercontent.com/microsoft/onnxruntime-genai/$(printf 'c%.0s' {1..40})/cmake/deps.txt']" "read at the commit that is built, so a held GenAI holds them too"
t_assert_contains "${_out}" "raised GenAI's cmake/deps.txt has 0 onnxruntime_extensions row(s)" "a missing row refuses"
t_assert_contains "${_out}" "raised GenAI's cmake/deps.txt has 1 llguidance row(s), not one name;url;commit row" "an abbreviated commit refuses"

t_summary
