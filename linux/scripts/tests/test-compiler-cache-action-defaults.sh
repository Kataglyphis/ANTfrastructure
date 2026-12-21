#!/usr/bin/env bash
# compiler-cache-restore and container-ci-riscv64.yml default to sccache alone, with the same defaults, and no setup-uv step spends the quota they share. Not a runner, a cache save or a consumer's own inputs.
set -u
# test-deps: .github/actions/*.yml .github/workflows/*.yml
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
_PY="${PREFLIGHT_PYTHON:-python3}"
ROOT="$(cd "${TESTS_DIR}/../../.." && pwd)"
# _defaults <yaml> <path to the inputs map>: prints "<input>=<default>" for mounts and env, one per line.
_defaults() {
  "${_PY}" - "$1" "$2" <<'PY'
import sys

import yaml

with open(sys.argv[1], encoding="utf-8") as fh:
    doc = yaml.safe_load(fh)
node = doc
for key in sys.argv[2].split("/"):
    node = node[True if key == "on" and True in node else key]
for name in sorted(node):
    if name.endswith(("mounts", "env")):
        print(f"{name.removeprefix('cache-')}={node[name].get('default', '')}")
PY
}

ACTION="${ROOT}/.github/actions/compiler-cache-restore/action.yml"
WORKFLOW="${ROOT}/.github/workflows/container-ci-riscv64.yml"
action="$(_defaults "${ACTION}" inputs)"
workflow="$(_defaults "${WORKFLOW}" on/workflow_call/inputs)"

t_case "the restore action mounts and caps sccache alone by default"
t_assert_eq "env=SCCACHE_CACHE_SIZE=2G
mounts=sccache:/var/cache/sccache" "${action}" "compiler-cache-restore's defaults"

t_case "the riscv64 lane passes the action's defaults unchanged"
t_assert_eq "${action}" "${workflow}" "container-ci-riscv64.yml's cache-mounts and cache-env defaults"

# _uv_caches <dir>...: one line per setup-uv step whose cache is not off, then whether any step was read.
_uv_caches() {
  "${_PY}" - "$@" <<'PY'
import pathlib
import sys

import yaml

count = 0
for root in sys.argv[1:]:
    for path in sorted(pathlib.Path(root).rglob("*.yml")):
        doc = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
        jobs = [*(doc.get("jobs") or {}).values(), doc.get("runs") or {}]
        for step in (step for job in jobs for step in job.get("steps") or []):
            if str(step.get("uses", "")).startswith("astral-sh/setup-uv@"):
                count += 1
                if str((step.get("with") or {}).get("enable-cache", "auto")).lower() != "false":
                    print(f"{path.name}: {step.get('name', 'setup-uv')} keeps a cache")
print(f"read {'some' if count else 'none'}")
PY
}

t_case "no setup-uv step stores a cache: its copies filled the quota and saved no time"
t_assert_eq "read some" "$(_uv_caches "${ROOT}/.github/workflows" "${ROOT}/.github/actions")" "every setup-uv step sets enable-cache: 'false'"

t_summary
