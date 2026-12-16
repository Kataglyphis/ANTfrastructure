#!/usr/bin/env bash
# default.json's packageRules applied in order to sample submodule digests; not covered: Renovate's own matcher, which the evaluator mirrors only for these keys.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
PRESET="${TESTS_DIR}/../../../default.json"

# _rule <depName> <packageName> <key>: the key's value once every matching rule has merged, as Renovate merges them.
_rule() {
  python3 -I - "${PRESET}" "$1" "$2" "$3" <<'PY'
import fnmatch, json, re, sys
preset, dep, pkg, key = sys.argv[1:]
def name_hit(patterns, value):
    pos = [p for p in patterns if not p.startswith("!")]
    neg = [p[1:] for p in patterns if p.startswith("!")]
    def one(p):
        if p.startswith("/"):
            body, flags = p[1:].rsplit("/", 1)
            return re.search(body, value, re.I if "i" in flags else 0) is not None
        return fnmatch.fnmatchcase(value, p.replace("**", "*"))
    return (not pos or any(one(p) for p in pos)) and not any(one(p) for p in neg)
upgrade = {"manager": "git-submodules", "updateType": "digest", "depName": dep, "packageName": pkg}
config = {k: v for k, v in json.load(open(preset)).items() if k != "packageRules"}
for rule in json.load(open(preset))["packageRules"]:
    if "matchManagers" in rule and upgrade["manager"] not in rule["matchManagers"]: continue
    if "matchUpdateTypes" in rule and upgrade["updateType"] not in rule["matchUpdateTypes"]: continue
    if "matchDepNames" in rule and not name_hit(rule["matchDepNames"], dep): continue
    if "matchPackageNames" in rule and not name_hit(rule["matchPackageNames"], pkg): continue
    if any(k.startswith("match") and k not in ("matchManagers", "matchUpdateTypes", "matchDepNames", "matchPackageNames") for k in rule): continue
    config.update({k: v for k, v in rule.items() if not k.startswith("match") and k != "description"})
print(json.dumps(config.get(key)))
PY
}
HUB=https://github.com/Kataglyphis/ANTfrastructure.git

t_case "every third_party digest but the hub pin shares one group, so a repository gets one pull request"
t_assert_eq '"submodule digests"' "$(_rule third_party/imgui https://github.com/ocornut/imgui.git groupName)"
t_assert_eq '"submodule digests"' "$(_rule third_party/DocumANTation https://github.com/Kataglyphis/DocumANTation.git groupName)"
t_assert_eq '["before 6am"]' "$(_rule third_party/imgui https://github.com/ocornut/imgui.git schedule)" "one pull request a day, not one every three days"
t_assert_eq '["submodules"]' "$(_rule third_party/imgui https://github.com/ocornut/imgui.git addLabels)"

t_case "the hub pin stays in its own pull request that merges itself"
for url in "${HUB}" git@github.com:Kataglyphis/ANTfrastructure https://github.com/kataglyphis/antfrastructure/; do
  t_assert_eq "null" "$(_rule third_party/ANTfrastructure "${url}" groupName)" "a group with other pins would hold the hub pin back from its automerge"
  t_assert_eq "true" "$(_rule third_party/ANTfrastructure "${url}" automerge)"
done

t_case "a submodule outside third_party is left as it was"
t_assert_eq "null" "$(_rule external/foo https://github.com/x/foo.git groupName)"

t_case "every repository still clones its submodules"
t_assert_eq "true" "$(python3 -I -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["cloneSubmodules"]))' "${PRESET}")"

t_summary
