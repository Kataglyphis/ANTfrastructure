#!/usr/bin/env bash
# Two stages that build side by side must not share a locked cache mount. docs/build-resource-monitoring.md#steps-that-share-a-locked-cache-mount-build-in-turn
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
PY="${PREFLIGHT_PYTHON:-python3}"
DF="${TESTS_DIR}/../../Dockerfile.android"

# _shared_locks <Dockerfile> -> each locked cache id that two stages hold of which neither builds on the other.
_shared_locks() {
  "${PY}" - "$1" <<'PYEOF'
import re
import sys
from itertools import combinations
from pathlib import Path

parent, held = {}, {}
for block in re.split(r"(?m)^(?=FROM )", Path(sys.argv[1]).read_text(encoding="utf-8"))[1:]:
    base, name = re.match(r"FROM (?:--\S+ )?(\S+)(?: AS (\S+))?", block).groups()
    name = name or base
    parent[name] = base
    args = dict(re.findall(r"(?m)^ARG (\w+)=(\S+)", block))
    for mount in re.findall(r"--mount=(type=cache\S*)", block):
        option = dict(part.split("=", 1) for part in mount.split(",") if "=" in part)
        if option.get("sharing") == "locked":
            key = re.sub(r"\$\{(\w+)\}", lambda found, args=args: args.get(found[1], found[0]), option.get("id", option["target"]))
            held.setdefault(key, []).append(name)


def line(stage):
    return {stage} | (line(parent[stage]) if stage in parent else set())


for key, stages in held.items():
    for one, other in combinations(dict.fromkeys(stages), 2):
        if one not in line(other) and other not in line(one):
            print(f"{key}: {one} waits for {other}")
PYEOF
}

t_case "no Android library waits for another one's build"
t_assert_eq "" "$(_shared_locks "${DF}")" "a RUN holds a locked mount to its end, so the libraries would build in turn"

t_case "a shared lock is found, and a parent's is not one"
printf '%s\n' 'FROM x AS sdk' 'RUN --mount=type=cache,target=/a,sharing=locked,id=apt true' \
  'FROM sdk AS one' 'ARG LIB=one' 'RUN --mount=type=cache,target=/a,sharing=locked,id=apt true' \
  'RUN --mount=type=cache,target=/b,sharing=locked,id=b-${LIB} true' \
  'FROM sdk AS two' 'ARG LIB=two' 'RUN --mount=type=cache,target=/a,sharing=locked,id=apt true' \
  'RUN --mount=type=cache,target=/b,sharing=locked,id=b-${LIB} true' > "${TMPDIR}/Dockerfile"
t_assert_eq "apt: one waits for two" "$(_shared_locks "${TMPDIR}/Dockerfile")"

t_summary
