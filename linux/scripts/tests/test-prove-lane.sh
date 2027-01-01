#!/usr/bin/env bash
# prove-lane.sh with a container starter that runs the job on this host: when it runs, what it signs and what it refuses; not covered: a real container or GitHub.
set -u
# test-deps: linux/scripts/lane_replay.py linux/scripts/lane-prelude.sh linux/scripts/proof_receipt.py
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
source "${TESTS_DIR}/git-fixture-env.sh"
t_skip_unless "ssh-keygen (openssh-client)" command -v ssh-keygen
# The fixture's lane names an x64 runner.
t_skip_unless "an x86_64 machine" test "$(uname -m)" = x86_64
export GIT_CONFIG_GLOBAL=/dev/null
source "${TESTS_DIR}/proof-receipt-fixture.sh"
DIGEST="sha256:$(printf '12%.0s' {1..32})"

mkdir -p "${W}/hub/01-core"
cp "${SCRIPTS}/prove-lane.sh" "${SCRIPTS}/lane_replay.py" "${SCRIPTS}/lane-prelude.sh" "${SCRIPTS}/proof_receipt.py" "${W}/hub/"
cp "${SCRIPTS}/01-core/python-probe.sh" "${W}/hub/01-core/"
cat > "${W}/hub/01-core/parallelism.sh" <<'EOF'
detect_available_cores() { echo "${T_THREADS:-32}"; }
_mem_available_mb() { echo "${T_MEMORY:-65536}"; }
_load_average() { echo "${T_LOAD:-1}"; }
EOF
# The job's command runs in a copy of the checkout with a /tmp of its own; the real starter names the image in this form.
cat > "${W}/hub/run-in-ci-image.sh" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" | head -n 1 >> "${W}/started"
printf 'run-in-ci-image.sh: image example/ci:latest, local copy created today, digest %s\n' "\${T_DIGEST:-${DIGEST}}" >&2
copy="\$(mktemp -d "${W}/copy.XXXXXX")" && git clone -q "\$1" "\${copy}" 2>/dev/null && cd "\${copy}" || exit 9
export TMPDIR="\${copy}.tmp"; mkdir "\${TMPDIR}"
while [ "\$1" != -- ]; do shift; done
shift
"\$@"
EOF

# _app <dir> [command]: an app whose lane has two jobs, on a branch that holds develop, with a bare origin.
_app() {
  local d="$1"
  mkdir -p "${d}/.github/workflows"
  git init -q -b develop "${d}"
  cat > "${d}/.github/workflows/linux-x64.yml" <<'EOF'
on: {pull_request: {branches: [develop]}}
jobs:
  green-tree:
    uses: Kataglyphis/ANTfrastructure/.github/workflows/green-tree-gate.yml@develop
  build:
    needs: green-tree
    if: ${{ needs.green-tree.outputs.run != 'false' }}
    uses: ./.github/workflows/lane.yml
EOF
  cat > "${d}/.github/workflows/lane.yml" <<'EOF'
on: {workflow_call: {}}
jobs:
  test:
    runs-on: ubuntu-26.04
    strategy: {matrix: {part: [one, two]}}
    steps:
      - uses: Kataglyphis/ANTfrastructure/.github/actions/run-in-linux-container@develop
        with: {script: "bash check.sh ${{ matrix.part }}"}
EOF
  printf '%s\n' "${2:-true}" > "${d}/check.sh"
  _publish "${d}"
  git -C "${d}" switch -q -c topic
  printf 'x\n' > "${d}/change"; t_git_commit "${d}"
}
# _prove <dir> [args]: one run as the owner starts it; what it started is in ${W}/started.
_prove() {
  local d="$1"; shift
  : > "${W}/started"
  out="$(cd "${d}" && env XDG_CACHE_HOME="${W}/cache" KATAGLYPHIS_PROOF_KEY="${KEY:-${W}/key}" bash "${W}/hub/prove-lane.sh" "$@" 2>&1)"
  rc=$?
}
_receipts() { git -C "$1" for-each-ref --format='%(refname)' refs/proofs/ | wc -l | tr -d ' '; }
_started() { wc -l < "${W}/started" | tr -d ' '; }

t_case "a green lane signs one receipt for the tree, the workflow file and the image, and --push sends it"
A="${W}/app"; _app "${A}"
_prove "${A}" --push
t_assert_eq "0 2 1" "${rc} $(_started) $(_receipts "${A}")" "${out}"
ref="$(git -C "${A}" for-each-ref --format='%(refname)' refs/proofs/)"
t_assert_contains "${ref}" "refs/proofs/$(git -C "${A}" rev-parse 'HEAD^{tree}')/"
body="$(git -C "${A}" show "${ref}:receipt.json")"
t_assert_contains "${body}" '"lane:linux-x64.yml"'
t_assert_contains "${body}" "\"image_digest\": \"${DIGEST}\""
t_assert_eq 1 "$(_receipts "${A}.origin")"
t_assert_contains "$(cat "${W}/started")" "--fresh-copy"

t_case "one red job: no receipt, and its log's end is shown"
R="${W}/red"; _app "${R}" 'echo "part $1 speaks"; [ "$1" = one ]'
_prove "${R}" --push
t_assert_eq "1 0" "${rc} $(_receipts "${R}")"
t_assert_contains "${out}" "build-test-one: green"
t_assert_contains "${out}" "build-test-two: RED (exit 1)"
t_assert_contains "${out}" "part two speaks"

t_case "a busy machine starts nothing and says so; --force runs"
T_LOAD=20 _prove "${A}"
t_assert_eq "75 0" "${rc} $(_started)"
t_assert_contains "${out}" "this machine is busy (load 20 on 32 threads"
T_MEMORY=8000 _prove "${A}"
t_assert_eq "75 0" "${rc} $(_started)"
T_LOAD=20 _prove "${A}" --force
t_assert_eq "0 2" "${rc} $(_started)" "${out}"

t_case "the jobs at a time follow threads and memory"
_prove "${A}"; t_assert_contains "${out}" "2 job(s) of linux-x64.yml, 4 at a time"
T_MEMORY=34000 _prove "${A}"; t_assert_contains "${out}" ", 2 at a time"
T_THREADS=4 _prove "${A}"; t_assert_contains "${out}" ", 1 at a time"

t_case "what no receipt could match is refused before anything runs"
KEY="${W}/absent" _prove "${A}"
t_assert_eq "1 0" "${rc} $(_started)"
t_assert_contains "${out}" "no signing key at"
G="${W}/workflow"; _app "${G}"
printf '# edit\n' >> "${G}/.github/workflows/lane.yml"; t_git_commit "${G}"
_prove "${G}"
t_assert_eq "1 0" "${rc} $(_started)"
t_assert_contains "${out}" "which only a runner can prove"
B="${W}/behind"; _app "${B}"
moved="$(git -C "${B}" -c user.email=t@t -c user.name=t commit-tree 'develop^{tree}' -p develop -m moved)"
git -C "${B}" push -q origin "${moved}:refs/heads/develop"
_prove "${B}"
t_assert_eq "1 0" "${rc} $(_started)"
t_assert_contains "${out}" "HEAD does not contain origin/develop"
D="${W}/dirty"; _app "${D}"
printf 'loose\n' > "${D}/untracked"
_prove "${D}"
t_assert_eq "1 0" "${rc} $(_started)"
t_assert_contains "${out}" "the work tree differs from HEAD"

t_case "runs that name no digest sign nothing"
N="${W}/nodigest"; _app "${N}"
T_DIGEST=none _prove "${N}"
t_assert_eq "1 0" "${rc} $(_receipts "${N}")"
t_assert_contains "${out}" "name no single image digest"

t_case "--plan prints the commands and runs nothing"
_prove "${A}" --plan
t_assert_eq "0 0" "${rc} $(_started)"
t_assert_contains "${out}" "set -- bash check.sh one"

t_summary
