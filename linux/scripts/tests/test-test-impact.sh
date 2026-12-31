#!/usr/bin/env bash
# test_impact.py's selection, its run-everything fallbacks, the declaration gate and run-tests.sh's range and tier; not covered: a dependency no file names, which only the nightly full run finds.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
unset RUN_TESTS_RANGE RUN_TESTS_TIER RUN_TESTS_BUDGET RUN_TESTS_SHARD
t_private_tmpdir
SEL="${TESTS_DIR}/../test_impact.py"
declare out err rc W

# _suite <name> <body>: a passing fixture suite; the body is its dependency lines.
_suite() {
  printf '#!/usr/bin/env bash\nsource "$(dirname "$0")/test-harness.sh"\n%s\necho "ran %s"\n' "$2" "$1" > "${W}/linux/scripts/tests/$1"
}
# A fixture hub: ten suites, so one helper two of them source stays under the shared-file share.
_fixture() {
  W="$(t_mktemp -d)"
  mkdir -p "${W}/linux/scripts/tests" "${W}/linux/scripts/lib" "${W}/linux/scripts/01-core" "${W}/guide"
  cp "${SEL}" "${W}/linux/scripts/test_impact.py"
  cp "${TESTS_DIR}/run-tests.sh" "${W}/linux/scripts/tests/run-tests.sh"
  cp "${TESTS_DIR}/../lib-ordered-jobs.sh" "${W}/linux/scripts/lib-ordered-jobs.sh"
  printf 't_noop() { :; }\n' > "${W}/linux/scripts/tests/test-harness.sh"
  printf 'alpha() { :; }\n' > "${W}/linux/scripts/alpha.sh"
  printf 'print(1)\n' > "${W}/linux/scripts/beta.py"
  printf 'shared() { :; }\n' > "${W}/linux/scripts/shared.sh"
  printf 'lib() { :; }\n' > "${W}/linux/scripts/lib/thing.sh"
  printf 'X_VERSION=1\n' > "${W}/linux/scripts/01-core/versions.env"
  printf '# Page\n' > "${W}/guide/page.md"
  printf 'notes\n' > "${W}/CHANGELOG.md"
  printf 'data\n' > "${W}/orphan.dat"
  _suite test-a.sh 'source "$(dirname "$0")/../alpha.sh"'
  _suite test-b.sh 'source "$(dirname "$0")/../alpha.sh"'
  _suite test-c.sh 'python3 "$(dirname "$0")/../beta.py"'
  _suite test-d.sh '# test-deps: guide/*.md'
  _suite test-e.sh "$(printf '# test-scope: tree\ngit ls''-files >/dev/null')"
  _suite test-f.sh "$(printf '# test-tier: integration\nt_noop')"
  local s
  for s in g h i j; do _suite "test-${s}.sh" 'source "$(dirname "$0")/../shared.sh"'; done
  git -C "${W}" init -q
  t_git_commit "${W}"
  git -C "${W}" tag base
}
# _change <path>...: commit an edit to each path on top of base.
_change() {
  local p
  for p in "$@"; do mkdir -p "$(dirname "${W}/${p}")"; printf '\n# edited\n' >> "${W}/${p}"; done
  t_git_commit "${W}"
}
# _run [VAR=VAL...]: the fixture's run-tests.sh with these knobs; its output in out, its status in rc. _ran: the suites it ran.
_run() { out="$(cd "${W}" && env RUN_TESTS_JOBS=2 "$@" bash linux/scripts/tests/run-tests.sh 2>&1)"; rc=$?; }
_ran() { printf '%s\n' "${out}" | sed -n 's/^== \(.*\) ==$/\1/p' | tr '\n' ' ' | sed 's/ $//'; }
# _select [args]: selection over base...HEAD; the suites in out, the reason in err.
_select() {
  out="$(cd "${W}" && python3 -I linux/scripts/test_impact.py select --range base...HEAD "$@" 2>"${W}.err")"
  rc=$?
  err="$(cat "${W}.err")"
}
_check() {
  t_git_commit "${W}"
  out="$(cd "${W}" && python3 -I linux/scripts/test_impact.py check 2>&1)"
  rc=$?
}

_section_select() {
  t_case "a changed helper selects the suites that source it, and the tree-scope suite"
  _fixture; _change linux/scripts/alpha.sh; _select
  t_assert_eq 0 "${rc}" "select exits 0"
  t_assert_eq "test-a.sh test-b.sh test-e.sh" "$(printf '%s\n' "${out}" | grep '^test-.*[.]sh$' | sort | tr '\n' ' ' | sed 's/ $//')" \
    "alpha's two users and the tree-scope suite"
  t_assert_contains "${err}" "selected by 1 changed path(s)"

  t_case "a changed python helper selects its runner, not the shell users"
  _fixture; _change linux/scripts/beta.py; _select --tier unit
  t_assert_eq "test-c.sh test-e.sh" "$(printf '%s\n' "${out}" | grep '^test-.*[.]sh$' | sort | tr '\n' ' ' | sed 's/ $//')" "beta's runner and test-e"

  t_case "a changed suite selects itself"
  _fixture; _change linux/scripts/tests/test-g.sh; _select --tier unit
  t_assert_contains "${out}" "test-g.sh"
  t_assert_eq 1 "$(t_rc grep -qx 'test-h.sh' <<<"${out}")" "test-h shares a helper, not the changed file"

  t_case "a test-deps glob selects its suite"
  _fixture; _change guide/page.md; _select --tier unit
  t_assert_eq "test-d.sh test-e.sh" "$(printf '%s\n' "${out}" | grep '^test-.*[.]sh$' | sort | tr '\n' ' ' | sed 's/ $//')" "the docs glob's suite"

  t_case "a source chain longer than the name depth is followed to its end"
  _fixture
  printf 'source "$(dirname "$0")/c2.sh"\n' > "${W}/linux/scripts/c1.sh"
  printf 'source "$(dirname "$0")/c3.sh"\n' > "${W}/linux/scripts/c2.sh"
  printf 'source "$(dirname "$0")/c4.sh"\n' > "${W}/linux/scripts/c3.sh"
  printf 'source "$(dirname "$0")/c5.sh"\n' > "${W}/linux/scripts/c4.sh"
  printf 'c5() { :; }\n' > "${W}/linux/scripts/c5.sh"
  _suite test-c.sh 'source "$(dirname "$0")/../c1.sh"'
  t_git_commit "${W}"; git -C "${W}" tag -f base >/dev/null
  _change linux/scripts/c5.sh; _select --tier unit
  t_assert_eq "test-c.sh test-e.sh" "$(printf '%s\n' "${out}" | grep '^test-.*[.]sh$' | sort | tr '\n' ' ' | sed 's/ $//')" "c5 is five links from test-c"

  t_case "a file named only in a comment line is no input"
  _fixture
  _suite test-c.sh "$(printf '# See ../beta.py for history\ntrue')"
  _suite test-j.sh 'python3 "$(dirname "$0")/../beta.py"'
  t_git_commit "${W}"; git -C "${W}" tag -f base >/dev/null
  _change linux/scripts/beta.py; _select --tier unit
  t_assert_eq "test-e.sh test-j.sh" "$(printf '%s\n' "${out}" | grep '^test-.*[.]sh$' | sort | tr '\n' ' ' | sed 's/ $//')" \
    "test-j runs beta.py; test-c only mentions it in a comment"

  t_case "release notes alone run only the tree-scope suite"
  _fixture; _change CHANGELOG.md; _select --tier unit
  t_assert_eq "test-e.sh" "$(printf '%s\n' "${out}" | grep '^test-.*[.]sh$' | tr '\n' ' ' | sed 's/ $//')" "CHANGELOG.md reaches no suite and is no unknown"
}

_section_fallback() {
  local p
  for p in linux/scripts/tests/test-harness.sh linux/scripts/tests/run-tests.sh linux/scripts/lib/thing.sh \
    linux/scripts/01-core/versions.env linux/scripts/test_impact.py linux/scripts/lib-ordered-jobs.sh; do
    t_case "a core file runs every suite: ${p}"
    _fixture; _change "${p}"; _select --tier all
    t_assert_eq 10 "$(printf '%s\n' "${out}" | grep -c '^test-.*[.]sh$')" "all ten suites"
    t_assert_contains "${err}" "ALL: core file changed: ${p}"
  done

  t_case "a file most suites reach is core without a list entry"
  _fixture; _change linux/scripts/shared.sh; _select --tier all
  t_assert_eq 10 "$(printf '%s\n' "${out}" | grep -c '^test-.*[.]sh$')" "four of ten suites is over the shared share"
  t_assert_contains "${err}" "ALL: core file changed: linux/scripts/shared.sh"

  t_case "a path no suite reaches runs every suite"
  _fixture; _change orphan.dat; _select --tier all
  t_assert_eq 10 "$(printf '%s\n' "${out}" | grep -c '^test-.*[.]sh$')" "every suite"
  t_assert_contains "${err}" "ALL: no suite reaches orphan.dat"

  t_case "an empty diff runs every suite"
  _fixture; _select --tier all
  t_assert_eq 10 "$(printf '%s\n' "${out}" | grep -c '^test-.*[.]sh$')" "every suite"
  t_assert_contains "${err}" "ALL: no changed paths"

  t_case "a range git cannot diff fails open to every suite, rc 0"
  _fixture
  out="$(cd "${W}" && python3 -I linux/scripts/test_impact.py select --range no-such-ref...HEAD 2>"${W}.err")"; rc=$?
  err="$(cat "${W}.err")"
  t_assert_eq 0 "${rc}" "still a selection"
  t_assert_eq 10 "$(printf '%s\n' "${out}" | grep -c '^test-.*[.]sh$')" "every suite"
  t_assert_contains "${err}" "ALL: the selector failed"
}

_section_tier() {
  t_case "the unit tier leaves the integration suite to the nightly job and says so"
  _fixture; _change linux/scripts/tests/test-f.sh; _select --tier unit
  t_assert_eq 1 "$(t_rc grep -qx 'test-f.sh' <<<"${out}")" "test-f is integration"
  t_assert_contains "${err}" "left to the nightly integration job: test-f.sh"

  t_case "the integration tier lists only integration suites"
  _fixture; _change linux/scripts/lib/thing.sh; _select --tier integration
  t_assert_eq "test-f.sh" "$(printf '%s\n' "${out}" | grep '^test-.*[.]sh$' | tr '\n' ' ' | sed 's/ $//')" "only test-f"
}

_section_check() {
  t_case "the declarations of the fixture hold"
  _fixture; _check
  t_assert_eq 0 "${rc}" "check passes: ${out}"

  t_case "a suite that walks the tree with no declaration fails the check"
  _fixture; _suite test-k.sh 'git ls''-files >/dev/null'; _check
  t_assert_eq 1 "${rc}" "rc 1"
  t_assert_contains "${out}" "test-k.sh: walks the tree"

  t_case "a walker of its own fixtures declares so, and a walk named in a comment is none"
  _fixture; _suite test-k.sh "$(printf '# test-scope: fixtures\ngit ls''-files >/dev/null')"; _suite test-l.sh '# uses git ls''-files'; _check
  t_assert_eq 0 "${rc}" "check passes: ${out}"
  _change guide/page.md; _select base..HEAD
  printf "%s\n" "${out}" > "${W}.sel"; t_assert_no_grep "${W}.sel" "^test-k[.]sh$"

  t_case "a test-deps glob that matches nothing fails the check"
  _fixture; _suite test-k.sh '# test-deps: no/such/*.md'; _check
  t_assert_eq 1 "${rc}" "rc 1"
  t_assert_contains "${out}" "test-k.sh: test-deps glob 'no/such/*.md' matches no tracked file"

  t_case "an unknown tier or scope value fails the check"
  _fixture; _suite test-k.sh "$(printf '# test-tier: slow\n# test-scope: everything')"; _check
  t_assert_eq 1 "${rc}" "rc 1"
  t_assert_contains "${out}" "test-tier 'slow'"
  t_assert_contains "${out}" "test-scope 'everything'"

  t_case "a suite that needs a real browser or engine must be integration"
  _fixture; _suite test-k.sh 't_skip_unless_chrome'; _suite test-l.sh 'e="$(command -v nerd''ctl)"'; _check
  t_assert_eq 1 "${rc}" "rc 1"
  t_assert_contains "${out}" "test-k.sh: needs a real browser or container engine"
  t_assert_contains "${out}" "test-l.sh: needs a real browser or container engine"
}

_section_budget() {
  t_case "RUN_TESTS_BUDGET runs the cheapest selected suites and names the ones left to CI"
  _fixture; _change linux/scripts/alpha.sh
  mkdir -p "${W}/docs/scripts"
  cp "${TESTS_DIR}/../../../docs/scripts/"{mutation_shards,mutation_manifest,strict_json}.py "${W}/docs/scripts/"
  printf '{"bash linux/scripts/tests/test-a.sh": {"baseline": 30, "per_entry": 1}, "X=1 bash linux/scripts/tests/test-e.sh -k x": {"baseline": 4, "per_entry": 1}, "bash linux/scripts/tests/test-b.sh": {"baseline": 5, "per_entry": 1}}\n' \
    > "${W}/docs/scripts/mutation-costs.json"
  _run RUN_TESTS_RANGE=base...HEAD RUN_TESTS_TIER=unit RUN_TESTS_BUDGET=10
  t_assert_eq 0 "${rc}" "green: ${out}"
  t_assert_eq "test-b.sh test-e.sh" "$(_ran)" "4 + 5 seconds fit, 30 more do not"
  t_assert_contains "${out}" "test-impact: over this host's push budget of 10s, left to the pull request's CI: 1 suite(s): test-a.sh"
  _run RUN_TESTS_RANGE=base...HEAD RUN_TESTS_BUDGET=1
  t_assert_eq 1 "$(printf '%s\n' "${out}" | grep -c '^== test-')" "never none, which run-tests.sh would read as every suite"
  rm "${W}/docs/scripts/mutation-costs.json"
  _run RUN_TESTS_RANGE=base...HEAD RUN_TESTS_TIER=unit RUN_TESTS_BUDGET=10
  t_assert_eq 3 "$(printf '%s\n' "${out}" | grep -c '^== test-')" "no cost table defers nothing"
  t_assert_contains "${out}" "no push budget, the cost table failed"
}

_section_runner() {
  t_case "RUN_TESTS_RANGE runs only the selection"
  _fixture; _change linux/scripts/alpha.sh
  _run RUN_TESTS_RANGE=base...HEAD RUN_TESTS_TIER=unit
  t_assert_eq 0 "${rc}" "green: ${out}"
  t_assert_eq "test-a.sh test-b.sh test-e.sh" "$(_ran)" "three suites ran"
  t_assert_contains "${out}" "suites, tier unit" "the selector's summary names the tier run-tests.sh runs"
  t_assert_eq 1 "$(t_rc grep -q 'tier all' <<<"${out}")" "a unit run never reports tier all"
  _run RUN_TESTS_RANGE=base...HEAD
  t_assert_contains "${out}" "suites, tier all" "without RUN_TESTS_TIER the summary says all"

  t_case "a unit run through run-tests.sh names the integration suites it leaves out"
  _fixture; _change linux/scripts/lib/thing.sh
  _run RUN_TESTS_RANGE=base...HEAD RUN_TESTS_TIER=unit
  t_assert_eq 0 "${rc}" "green: ${out}"
  t_assert_contains "${out}" "left to the nightly integration job: test-f.sh"

  t_case "a selector that cannot run makes run-tests.sh run every suite"
  _fixture; _change linux/scripts/alpha.sh
  printf 'raise SystemExit(3)\n' > "${W}/linux/scripts/test_impact.py"
  _run RUN_TESTS_RANGE=base...HEAD
  t_assert_eq 0 "${rc}" "green"
  t_assert_contains "${out}" "the selector failed or picked nothing; running every suite"
  t_assert_eq 10 "$(printf '%s\n' "${out}" | grep -c '^== test-')" "all ten suites ran"

  t_case "RUN_TESTS_TIER splits the suites into two disjoint halves"
  _fixture
  _run RUN_TESTS_TIER=integration
  t_assert_eq "test-f.sh" "$(_ran)" "integration: test-f only"
  _run RUN_TESTS_TIER=unit
  t_assert_eq 9 "$(printf '%s\n' "${out}" | grep -c '^== test-')" "unit: the other nine"
  t_assert_eq 1 "$(t_rc grep -qx '== test-f.sh ==' <<<"${out}")" "test-f is not unit"

  t_case "a suite never inherits the run's selection, so a suite that drives run-tests.sh is not narrowed"
  _fixture; _suite test-a.sh 'echo "knobs=${RUN_TESTS_RANGE:-}|${RUN_TESTS_TIER:-}|${RUN_TESTS_SHARD:-}"'
  _run RUN_TESTS_TIER=unit RUN_TESTS_SHARD=0/2
  t_assert_eq "knobs=||" "$(grep -e '^knobs=' <<<"${out}")" "the pre-push hook's RUN_TESTS_TIER reached test-test-impact.sh's own runner cases"

  t_case "an unknown RUN_TESTS_TIER is refused"
  _fixture
  out="$(cd "${W}" && RUN_TESTS_TIER=fast bash linux/scripts/tests/run-tests.sh 2>&1)"; rc=$?
  t_assert_eq 2 "${rc}" "rc 2"
  t_assert_contains "${out}" "RUN_TESTS_TIER is unit, integration or all, not 'fast'"
}

t_sections _section_select _section_fallback _section_tier _section_check _section_budget _section_runner -- "$@"
t_summary
