#!/usr/bin/env bash
# Not covered: heredoc and exec-form RUNs, RUNs without set -e, and `$( )` bodies, which the gate does not judge.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# test-deps: linux/Dockerfile*
t_private_tmpdir
PY="${PREFLIGHT_PYTHON:-python3}"
REPO="$(cd "${TESTS_DIR}/../../.." && pwd)"

_gate() { "${PY}" "$1/linux/scripts/verify_run_and_lists.py"; }
# _fixture <RUN body>: a throwaway tree whose one Dockerfile holds that RUN.
_fixture() {
  local d; d="$(t_gate_tree verify_run_and_lists.py verify_dockerfile_context_paths.py)"
  printf 'FROM scratch\nRUN %s\n' "$1" > "${d}/linux/Dockerfile.base"
  printf '%s' "${d}"
}
# _expect <rc> <RUN body> <needle> <why>: verdict and report line, since a red for the wrong member proves nothing.
_expect() {
  local fix; fix="$(_fixture "$2")"
  t_assert_eq "$1" "$(t_rc _gate "${fix}")" "$4"
  t_assert_contains "$(t_out _gate "${fix}")" "$3" "$4"
}
# _run_body <Dockerfile> <step label>: the shell text of the RUN after that LABEL, continuations folded.
_run_body() {
  "${PY}" - "$1" "$2" <<'PY'
import sys
from pathlib import Path

sys.path.insert(0, str(Path(sys.argv[1]).parents[1] / "linux" / "scripts"))
from verify_dockerfile_context_paths import logical_lines
from verify_run_and_lists import run_body

lines = logical_lines(Path(sys.argv[1]).read_text(encoding="utf-8"))
hit = next(i for i, (_n, text) in enumerate(lines) if text.strip() == f"LABEL kataglyphis.step={sys.argv[2]}")
print(run_body(lines[hit + 1][1]))
PY
}
# _stub <root> <path under /opt/scripts> <rc>: a fake build script that exits rc.
_stub() { mkdir -p "$(dirname "$1/$2")"; printf '#!/usr/bin/env bash\nexit %s\n' "$3" > "$1/$2"; }

t_case "a set -e RUN of plain statements passes"
_expect 0 'set -euo pipefail; bash a.sh; bash b.sh' "every \`set -e\` RUN fails" \
  "the gate must be able to be green, or every red below proves nothing"

t_case "the armnn shape FAILS: a case arm's && chain followed by the sccache drain"
_expect 1 'set -euo pipefail; case "${A}" in arm64) bash acl.sh && bash armnn.sh && bash verify.sh ;; *) mkdir -p /opt/armnn ;; esac; bash drain.sh' \
  "\`bash armnn.sh\` is swallowed" \
  "a failed configure ran the drain, which exited 0 and shipped no /opt/armnn"

t_case "an && chain that is the RUN's last command passes"
_expect 0 'set -euo pipefail; mkdir -p /x; bash a.sh && bash b.sh' "every \`set -e\` RUN fails" \
  "the last list's status is the RUN's, so nothing is lost"

t_case "apt-get update && install; more FAILS"
_expect 1 'set -euo pipefail; apt-get update -qq && apt-get install -y x; bash build.sh' \
  "\`apt-get update -qq\` is swallowed" "a failed update skipped the install and the build went on without it"

t_case "a test, a later || and a pure assignment are the intent"
_expect 0 'set -eu; [ -d /x ] && rm -r /x; bash a.sh && bash b.sh || true; pred x && URL=y; bash c.sh' \
  "every \`set -e\` RUN fails" "each false arm here is deliberate"

t_case "a command before && VAR=x is not lenient when more follows the assignment"
_expect 1 'set -eu; bash build.sh && URL=y && bash push.sh; bash c.sh' "\`bash build.sh\` is swallowed" \
  "only a list whose sole action is assignments chooses a value"

t_case "an if condition is not judged; its branches are"
_expect 0 'set -eu; if bash a.sh && bash b.sh; then bash c.sh; fi; bash d.sh' "every \`set -e\` RUN fails" \
  "a condition's false arm is the intent"
_expect 1 'set -eu; if [ -n "${X}" ]; then bash a.sh && bash b.sh; else bash e.sh; fi; bash d.sh' \
  "\`bash a.sh\` is swallowed" "a branch that is not last in the RUN swallows like any list"

t_case "a loop body has a later iteration after it"
_expect 1 'set -eu; for x in 1 2; do bash build.sh "${x}" && echo ok; done' "is swallowed" \
  "the first iteration's failure is lost when the second passes"

t_case "a non-final && member runs with errexit off inside"
_expect 1 'set -eu; { bash a.sh; bash b.sh; } && bash c.sh' "\`bash a.sh\` is swallowed" \
  "bash ignores set -e inside every && member but the last"

t_case "a function body and a subshell are judged"
_expect 1 'set -eu; f() { bash a.sh && bash b.sh; bash c.sh; }; f' "\`bash a.sh\` is swallowed" "a function body is a list"
_expect 1 'set -eu; ( bash a.sh && bash b.sh; bash c.sh )' "\`bash a.sh\` is swallowed" "a subshell body is a list"

t_case "command substitution, redirections and case patterns do not split lists"
_expect 0 'set -eu; X="$(a && b)"; Y=$(c && d); bash e.sh 2>&1 >&2; case "${A}" in a|b) bash f.sh ;; esac; bash g.sh' \
  "every \`set -e\` RUN fails" "a pattern's | and a substitution's && are not list operators"

t_case "a RUN without set -e is not judged"
_expect 0 'bash a.sh && bash b.sh; bash c.sh' "every \`set -e\` RUN fails" "without errexit every ; swallows; another rule's job"

t_case "an unparseable RUN FAILS instead of being skipped"
_expect 1 'set -eu; if bash a.sh; then bash b.sh' "unparseable RUN" "a skipped RUN is a gate that cannot fail"

t_case "a tree with no Linux Dockerfiles fails instead of reporting a clean sweep"
fix="$(t_gate_tree verify_run_and_lists.py verify_dockerfile_context_paths.py)"
t_assert_eq "1" "$(t_rc _gate "${fix}")" "zero subjects is a broken checkout, not a pass"

t_case "this tree's Linux Dockerfiles pass"
t_assert_eq "0" "$(t_rc _gate "${REPO}")" "every set -e RUN in the shipped Dockerfiles must fail on a failed command"

t_case "the real armnn RUN fails when the Arm NN build fails"
sandbox="$(t_mktemp -d)"
_stub "${sandbox}" 03-media/build/armnn/build-arm-compute-library.sh 0
_stub "${sandbox}" 03-media/build/armnn/build-armnn.sh 1
_stub "${sandbox}" 03-media/runtime/verify-media-artifacts.sh 0
_stub "${sandbox}" core/sccache-s3-level.sh 0
body="$(_run_body "${REPO}/linux/Dockerfile.media" armnn)"
body="${body//\/opt\/scripts/${sandbox}}"
t_assert_eq "1" "$(TARGET_ARCH=arm64 t_rc bash -c "${body}")" \
  "a failed build-armnn.sh must fail the step, not reach the drain and exit 0"
old_shape="$(printf '%s' "${body}" | sed -E 's/\.sh;[[:space:]]+bash/.sh \&\& bash/g')"
t_assert_eq "0" "$(TARGET_ARCH=arm64 t_rc bash -c "${old_shape}")" \
  "the old && shape swallows the same stubbed failure, or the red above proves nothing"
_stub "${sandbox}" 03-media/build/armnn/build-armnn.sh 0
t_assert_eq "0" "$(TARGET_ARCH=arm64 t_rc bash -c "${body}")" "the stubbed step must be able to pass"

t_summary
