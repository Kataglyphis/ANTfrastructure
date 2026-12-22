#!/usr/bin/env bash
# The build job's opt-in input artifact, read from the YAML; NOT covered: a windows-2025 run, or what the build script makes of it.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/workflow-lane-fixture.sh
source "${TESTS_DIR}/workflow-lane-fixture.sh"
workflow_lane_fixture_init .github/workflows/container-ci-windows.yml build build "${PREFLIGHT_PYTHON:-python3}" || exit 1

_input_contract() {
  workflow_require_queries \
    '[V.value(V.value(inputs,n),k) for n in ("input-artifact","input-artifact-dir") for k in ("type","default","required")] == ["string","","false"] * 2' \
    'any(V.value(s,"name") == "Fetch the input artifact" and V.value(s,"if") == "${{ inputs.input-artifact != '"''"' }}" and str(V.value(s,"uses")).startswith("actions/download-artifact@") and str(V.value(s,"continue-on-error")).lower() == "true" for s in steps)' \
    '(lambda s: [V.value(V.value(s,"with"),k) for k in ("name","path")] == ["${{ inputs.input-artifact }}", "${{ steps.prep.outputs.workspace }}/${{ inputs.input-artifact-dir }}"])(next(s for s in steps if V.value(s,"name") == "Fetch the input artifact"))' \
    '(lambda n: n.index("Prepare the Windows container host") < n.index("Fetch the input artifact") < n.index("Build in the container"))([V.value(s,"name") for s in steps])' \
    '"\n      actions: " not in raw.split("\n  build:\n", 1)[1].split("\n    steps:\n", 1)[0]'
}

_mutated_input_contract() { LANE="$1" _input_contract; }

t_case "an opted-in build fetches its same-run artifact into the workspace before the container builds"
t_assert_ok _input_contract

mkdir -p "${ROOT}/logs/code-quality"
work="$(t_mktemp -d "${ROOT}/logs/code-quality/input-artifact-workflow.XXXXXX")" || exit 1

t_case "a missing artifact that fails the lane, or a fetch after the build, breaks the contract"
sed '/- name: Fetch the input artifact/,/uses:/{/continue-on-error: true/d}' "${LANE}" > "${work}/fails.yml"
t_assert_fails _mutated_input_contract "${work}/fails.yml"
python3 - "${LANE}" "${work}/late.yml" <<'PY'
import pathlib
import sys

text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8")
start = text.index("      # Same run, so no actions: read")
end = text.index("      # Before the build, so the packages")
step = text[start:end]
text = text[:start] + text[end:]
anchor = "      # Default-branch pushes and scheduled runs only"
text = text.replace(anchor, step + anchor, 1)
pathlib.Path(sys.argv[2]).write_text(text, encoding="utf-8")
PY
t_assert_fails _mutated_input_contract "${work}/late.yml"

t_summary
