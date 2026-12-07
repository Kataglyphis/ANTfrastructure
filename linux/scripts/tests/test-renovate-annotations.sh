#!/usr/bin/env bash
# An annotation the regex misses is silently invisible, so the shipped files are checked; see docs/dependency-updates.md#the-source-of-truth-has-to-be-visible-too
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/test-workspace-fixture.sh
source "${TESTS_DIR}/test-workspace-fixture.sh"
declare HUB
t_fixture_workspace_init '' HUB || exit 1
PY="${PREFLIGHT_PYTHON:-python3}"

# versions.env holds the image pins, tool-pins.env the host-tool pins (CON59); Renovate must read both.
ENV_FILE="${HUB}/linux/scripts/01-core/versions.env"
TOOL_FILE="${HUB}/linux/scripts/01-core/tool-pins.env"
CFG_FILE="${HUB}/.github/renovate.json"

# _probe <count|rows|unreadable>: Python reads the JavaScript regex out of the JSON, since a re-typed copy tests the copy.
_probe() {
  "${PY}" - "${CFG_FILE}" "$1" "${ENV_FILE}" "${TOOL_FILE}" <<'PY'
import json
import re
import sys

with open(sys.argv[1], encoding="utf-8") as source:
    cfg = json.load(source)
body_parts = []
for path in sys.argv[3:]:
    with open(path, encoding="utf-8") as source:
        body_parts.append(source.read())
body = "\n".join(body_parts)
pats = [m for cm in cfg.get("customManagers", []) for m in cm["matchStrings"]]
# Python spells a named group (?P<x>...); JavaScript (?<x>...). The rest of the
# syntax these patterns use is common to both, so the translation is this one
# substitution and nothing else is rewritten.
# Renovate's own grammars, narrowed to the shapes these files use: an unknown scheme fails rather than passes.
SHAPES = {"semver": r"v?\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?",
          "loose": r"v?\d+(?:\.\d+)*(?:[-.+]?[0-9A-Za-z.-]+)?",
          "pep440": r"\d+(?:\.\d+)*(?:(?:a|b|rc)\d+)?(?:\.post\d+)?(?:\.dev\d+)?",
          "ubuntu": r"\d\d\.\d\d(?:\.\d+)?"}


def readable(groups):
    """Whether Renovate can parse the value with the scheme the annotation names (semver when none)."""
    scheme, value = groups.get("versioning") or "semver", groups["currentValue"]
    if scheme.startswith("regex:"):
        return re.fullmatch(scheme[6:].replace("(?<", "(?P<"), value) is not None
    return scheme in SHAPES and re.fullmatch(SHAPES[scheme], value) is not None


found, unreadable = [], []
for pat in pats:
    for m in re.finditer(pat.replace("(?<", "(?P<"), body):
        found.append(f"{m.group('depName')}={m.group('currentValue')}")
        groups = m.groupdict()
        if not groups.get("currentDigest") and not readable(groups):
            unreadable.append(
                f"{groups['depName']}={groups['currentValue']} "
                f"(versioning {groups.get('versioning') or 'semver'})"
            )
written = len(re.findall(r"^# renovate: ", body, re.MULTILINE))
if sys.argv[2] == "count":
    print(f"{written} {len(found)}")
elif sys.argv[2] == "unreadable":
    print("\n".join(unreadable))
else:
    print("\n".join(found))
PY
}

COUNTS="$(_probe count)"
ROWS="$(_probe rows)"

t_case "every annotation written in versions.env and tool-pins.env is matched by the regex"
t_assert_eq "${COUNTS% *}" "${COUNTS#* }" \
  "annotations written vs annotations the customManager regex matches"
t_assert_fails test "${COUNTS% *}" = "0"

t_case "the SOURCE OF TRUTH keys whose consumers Renovate already sees are visible"
# Consumers repeat these keys in files Renovate's own managers read, so the key itself must be visible too.
for _want in ruff onnxruntime onnxruntime-genai \
             pytorch/pytorch pytorch/vision; do
  t_assert_contains "${ROWS}" "${_want}=" "${_want} must be visible to Renovate"
done

t_case "the 2026-09-11 datasource families are visible too"
for _want in node python flutter Kitware/CMake ARM-software/armnn \
             microsoft/vcpkg FFmpeg/FFmpeg cuda vulkan nuget.exe wix \
             nvidia-cudnn-cu13 tensorrt ROCm/TheRock \
             protocolbuffers/protobuf ubuntu; do
  t_assert_contains "${ROWS}" "${_want}=" "${_want} must be visible to Renovate"
done

t_case "a versioning= annotation has the versioningTemplate that reads it"
# The engine ignores the captured group without the template, so the two come together.
if grep -q "versioning=" "${ENV_FILE}"; then
  t_assert_contains "$(cat "${CFG_FILE}")" versioningTemplate \
    "the captured versioning group is IGNORED without versioningTemplate"
fi

t_case "and the value the regex reads is the value the key carries"
t_assert_contains "${ROWS}" "ruff=$(sed -n 's/^RUFF_VERSION=//p' "${TOOL_FILE}")" \
  "a regex that matches but reads the wrong value is worse than no match"

t_case "every custom manager reads both pin files"
# A file outside managerFilePatterns is invisible to Renovate however well it is annotated.
for _f in "${ENV_FILE}" "${TOOL_FILE}"; do
  t_assert_eq "ok" "$("${PY}" - "${CFG_FILE}" "${_f#"${HUB}/"}" <<'PY'
import json
import re
import sys

with open(sys.argv[1], encoding="utf-8") as source:
    cfg = json.load(source)
pats = [p.strip("/") for cm in cfg.get("customManagers", []) for p in cm["managerFilePatterns"]]
print("ok" if pats and all(re.search(p, sys.argv[2]) for p in pats) else "missed by " + " ".join(pats))
PY
)" "${_f##*/} must match every customManagers managerFilePatterns entry"
done

t_case "every annotated value is valid under the versioning Renovate reads it with"
# An invalid value is skipped, never reported as behind: ROCM_VERSION=10.0 under semver hid TheRock 10.1.
UNREADABLE="$(_probe unreadable)"
t_assert_eq "" "${UNREADABLE}" "values Renovate would skip as invalid; add versioning= to their annotation"

t_case "a quality tool pinned twice is approval-gated in both files, so an apply never moves one copy"
# ty moved alone in quality/pyproject.toml while TY_VERSION waited for approval, and python-static refused the pair.
SPLIT="$(python3 - "${CFG_FILE}" "${TOOL_FILE}" "${HUB}/quality/pyproject.toml" <<'PY'
import json
import re
import sys
import tomllib
from pathlib import Path

cfg = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
pin_text = Path(sys.argv[2]).read_text(encoding="utf-8")
pins = {m.group(1).lower().replace("_", "-") for m in re.finditer(r"^([A-Z0-9_]+)_VERSION=", pin_text, re.MULTILINE)}
project = tomllib.loads(Path(sys.argv[3]).read_text(encoding="utf-8"))["project"]
deps = {re.split(r"[=<>!~\[ ]", d, maxsplit=1)[0].lower() for d in project["dependencies"]}


def gated(name: str) -> bool:
    return any(r.get("dependencyDashboardApproval") and "quality/pyproject.toml" in r.get("matchFileNames", [])
               and name in r.get("matchDepNames", [name]) for r in cfg.get("packageRules", []))


print(" ".join(sorted(n for n in pins & deps if not gated(n))))
PY
)"
t_assert_eq "" "${SPLIT}" "quality deps twinned in tool-pins.env without an approval rule on the pyproject copy"

t_summary
