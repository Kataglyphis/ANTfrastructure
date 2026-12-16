#!/usr/bin/env bash
# Composes issue bodies from small and oversized reports offline; GitHub's own limit is never probed.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
TOOL="$(cd "${TESTS_DIR}/.." && pwd)/issue_body.py"
PY="${PREFLIGHT_PYTHON:-python3}"

W="$(mktemp -d)"
trap 'rm -rf "${W}"' EXIT
RUN='https://example.invalid/actions/runs/1'

_compose() { "${PY}" -I "${TOOL}" --intro 'Intro line.' --report "$1" --run-url "${RUN}" --out "${W}/body.md" "${@:2}"; }
_units() { "${PY}" -I -c 'import sys; print(len(open(sys.argv[1], encoding="utf-8").read().encode("utf-16-le")) // 2)' "$1"; }

t_case 'a short report goes in whole, under the intro and the run link'
printf 'FAIL: one\nline two\n' > "${W}/short.md"
t_assert_ok _compose "${W}/short.md"
t_assert_grep "${W}/body.md" '^Intro line\.$'
t_assert_grep "${W}/body.md" "^Run: ${RUN}\$"
t_assert_grep "${W}/body.md" '^line two$'
t_assert_no_grep "${W}/body.md" 'The report is cut here'

t_case 'a report past the limit is cut at a line, says so and names the run'
X="$(printf 'x%.0s' $(seq 60))"
for i in $(seq -w 0 2999); do printf '| row 00%s | %s |\n' "${i}" "${X}"; done > "${W}/big.md"
t_assert_ok _compose "${W}/big.md"
t_assert_eq 1 "$([ "$(_units "${W}/body.md")" -le 60000 ] && echo 1 || echo 0)" 'the body fits the default limit'
t_assert_grep "${W}/body.md" "The report is cut here: it has [0-9]+ characters"
t_assert_grep "${W}/body.md" "artifact: ${RUN}_\$"
t_assert_grep "${W}/body.md" '^\| row 000000 \|'
t_assert_no_grep "${W}/body.md" '^\| row 002999 \|'
t_assert_no_grep "${W}/body.md" '^\| row [0-9]+ \| x{0,59}$'

t_case 'the checker FAIL lines lead the body and survive a cut report'
printf '== consumer inventory ==\nWARN: noise\nFAIL: OxidANT links hub-page-b, which consumer-doc-links.txt does not record\nCONSUMER INVENTORY FAILED (1 dangling references, 0 CI quality calls)\n' > "${W}/stderr.txt"
t_assert_ok _compose "${W}/big.md" --findings "${W}/stderr.txt"
t_assert_grep "${W}/body.md" '^FAIL: OxidANT links hub-page-b'
t_assert_grep "${W}/body.md" '^CONSUMER INVENTORY FAILED'
t_assert_no_grep "${W}/body.md" '^WARN: noise'
t_assert_eq 1 "$([ "$(_units "${W}/body.md")" -le 60000 ] && echo 1 || echo 0)" 'the findings count against the limit'

t_case 'wide characters count as GitHub counts them, in UTF-16 units'
"${PY}" -I -c 'import sys; open(sys.argv[1], "w", encoding="utf-8").write("\U0001F41C ant\n" * 4000)' "${W}/wide.md"
t_assert_ok _compose "${W}/wide.md" --limit 20000
t_assert_eq 1 "$([ "$(_units "${W}/body.md")" -le 20000 ] && echo 1 || echo 0)" 'astral characters do not overrun the limit'

t_case 'a missing report is said so instead of failing the reporter'
t_assert_ok _compose "${W}/absent.md"
t_assert_grep "${W}/body.md" 'No report was produced'

t_case 'a limit above GitHub refusal or too small for the frame is refused'
t_assert_rc 2 _compose "${W}/short.md" --limit 70000
t_assert_rc 1 _compose "${W}/big.md" --limit 50

t_summary
