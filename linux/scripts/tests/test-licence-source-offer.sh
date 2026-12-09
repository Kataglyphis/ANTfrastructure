#!/usr/bin/env bash
# One build named twice must not read as two sources; see docs/third-party-licenses.md#corresponding-source
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
DOCS_SCRIPTS="${TESTS_DIR}/../../../docs/scripts"
PY="${PREFLIGHT_PYTHON:-python3}"

_render() {
  "${PY}" - "${DOCS_SCRIPTS}" <<'EOF'
import sys
sys.path.insert(0, sys.argv[1])
import deps_table

def entry(name, flags):
    src = {"url": "https://example.org/x.git", "ref": "v1"}
    if flags:
        src["build_flags"] = flags
    return {"name": name, "spdx": "GPL-3.0-or-later", "source": src}

sections = [{"title": t, "subsections": [{"entries": [entry("Tool", "--enable-gpl"), entry("Pkg", "")]}]}
            for t in ("Linux Images", "Windows Image")]
deps_table.load_deps_metadata = lambda: {"sections": sections}
print("\n".join(deps_table.render_source_offer_lines({})))
EOF
}

_out="$(_render)"

t_case "the first entry of a build carries its source, revision and flags"
t_assert_contains "${_out}" "- **Build configuration:** \`--enable-gpl\`"

t_case "the same build in a second image links the first entry"
t_assert_contains "${_out}" "as [Tool — Linux Images](#tool--linux-images)"
t_assert_eq "1" "$(printf '%s\n' "${_out}" | grep -c -e '--enable-gpl')" "the flags are stated once"

t_case "an entry without build flags is never folded"
t_assert_eq "3" "$(printf '%s\n' "${_out}" | grep -c -e '^- \*\*Revision:\*\* v1')" "Tool once, Pkg in both images"

t_summary
