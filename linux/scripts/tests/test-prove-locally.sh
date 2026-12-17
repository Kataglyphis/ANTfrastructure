#!/usr/bin/env bash
# prove-locally.sh with stubbed gates: the --print-scope decision only; not covered: the real preflight or signing. See docs/proof-receipts.md#make-a-receipt
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
REPO="${TESTS_DIR%/linux/scripts/tests}"

source "${TESTS_DIR}/git-fixture-env.sh"
export GIT_CONFIG_GLOBAL=/dev/null
_r="$(t_mktemp -d)"
LOG="$(t_mktemp)"; export LOG
mkdir -p "${_r}/linux/scripts/01-core" "${_r}/docs/scripts"
cp "${REPO}/linux/scripts/prove-locally.sh" "${_r}/linux/scripts/"
printf '%s\n' 'preflight_python_require() { PREFLIGHT_PYTHON=python3; }' > "${_r}/linux/scripts/01-core/python-probe.sh"
printf '%s\n' ':' > "${_r}/linux/scripts/verify-uv-exports.sh"
printf '%s\n' ':' > "${_r}/linux/scripts/01-core/check-webdav-types.sh"
printf '%s\n' 'echo "preflight skip=${PREFLIGHT_SKIP:-}" >> "${LOG}"' > "${_r}/linux/scripts/preflight.sh"
cat > "${_r}/linux/scripts/proof_receipt.py" <<'PY'
import os, sys
if sys.argv[1] == "tree":
    print("T")
else:
    open(os.environ["LOG"], "a").write("receipt " + " ".join(sys.argv[1:]) + "\n")
PY
cat > "${_r}/docs/scripts/verify_mutations.py" <<'PY'
import os, sys
if "--print-scope" not in sys.argv:
    open(os.environ["LOG"], "a").write("mutants " + " ".join(sys.argv[1:]) + "\n")
elif os.environ["STUB_SCOPE"] == "crash":
    sys.exit(1)
else:
    print("scope=" + os.environ["STUB_SCOPE"])
    print("selection_sha256=" + "ab" * 32)
PY
git -C "${_r}" init -q -b develop
git -C "${_r}" add -A
git -C "${_r}" commit -qm fixture

# _prove <scope>: the script over the fixture with the stub reporting that scope; the log of what it ran.
_prove() {
  : > "${LOG}"
  out="$(env -u PREFLIGHT_SKIP STUB_SCOPE="$1" bash "${_r}/linux/scripts/prove-locally.sh" --base HEAD 2>&1)"
  rc=$?
}

t_case "a selected scope proves the change's mutants and records pr-mutations"
_prove selected
t_assert_eq 0 "${rc}" "${out}"
t_assert_grep "${LOG}" "preflight skip=mutations"
t_assert_grep "${LOG}" "mutants --push-range HEAD...HEAD"
t_assert_grep "${LOG}" "receipt record --start-tree T --gate pr-mutations --base HEAD --scope selected --selection-sha256 $(printf 'ab%.0s' {1..32})$"

t_case "a full scope runs the whole manifest: a pr-mutations receipt would skip the shards CI owes"
_prove full
t_assert_eq 0 "${rc}" "${out}"
t_assert_contains "${out}" "mutation scope full, so the whole manifest runs"
t_assert_grep "${LOG}" "preflight skip=$"
t_assert_no_grep "${LOG}" "gate pr-mutations"

t_case "a failed scope fails open to the whole manifest"
_prove crash
t_assert_eq 0 "${rc}" "${out}"
t_assert_contains "${out}" "mutation scope failed, so the whole manifest runs"
t_assert_no_grep "${LOG}" "gate pr-mutations"

t_summary
