#!/usr/bin/env bash
# default.json's packageRules applied in order to sample submodule digests; not covered: Renovate's own matcher, which the evaluator mirrors only for these keys.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
PRESET="${TESTS_DIR}/../../../default.json"

# _rule <depName> <packageName> <key>: the key's value once every matching rule has merged, as Renovate merges them.
_rule() {
  python3 -I - "${PRESET}" "$1" "$2" "$3" <<'PY'
import fnmatch
import json
import pathlib
import re
import sys

preset, dep, pkg, key = sys.argv[1:]
KNOWN = ("matchManagers", "matchUpdateTypes", "matchDepNames", "matchPackageNames")


def one(pattern, value):
    if pattern.startswith("/"):
        body, flags = pattern[1:].rsplit("/", 1)
        return re.search(body, value, re.IGNORECASE if "i" in flags else 0) is not None
    return fnmatch.fnmatchcase(value, pattern.replace("**", "*"))


def name_hit(patterns, value):
    pos = [p for p in patterns if not p.startswith("!")]
    neg = [p[1:] for p in patterns if p.startswith("!")]
    return (not pos or any(one(p, value) for p in pos)) and not any(one(p, value) for p in neg)


def matches(rule, upgrade):
    if any(k.startswith("match") and k not in KNOWN for k in rule):
        return False
    checks = (("matchManagers", "manager"), ("matchUpdateTypes", "updateType"))
    if any(k in rule and upgrade[f] not in rule[k] for k, f in checks):
        return False
    names = (("matchDepNames", "depName"), ("matchPackageNames", "packageName"))
    return all(k not in rule or name_hit(rule[k], upgrade[f]) for k, f in names)


upgrade = {"manager": "git-submodules", "updateType": "digest", "depName": dep, "packageName": pkg}
data = json.loads(pathlib.Path(preset).read_text())
config = {k: v for k, v in data.items() if k != "packageRules"}
for rule in data["packageRules"]:
    if matches(rule, upgrade):
        config.update({k: v for k, v in rule.items() if not k.startswith("match") and k != "description"})
print(json.dumps(config.get(key)))
PY
}
HUB=https://github.com/Kataglyphis/ANTfrastructure.git

t_case "every third_party digest but the hub pin shares one group, so a repository gets one pull request"
t_assert_eq '"submodule digests"' "$(_rule third_party/imgui https://github.com/ocornut/imgui.git groupName)"
t_assert_eq '"submodule digests"' "$(_rule third_party/DocumANTation https://github.com/Kataglyphis/DocumANTation.git groupName)"
t_assert_eq '["after 1am and before 5am"]' "$(_rule third_party/imgui https://github.com/ocornut/imgui.git schedule)" "one pull request a day, not one every three days"
t_assert_eq '["submodules"]' "$(_rule third_party/imgui https://github.com/ocornut/imgui.git addLabels)"

t_case "the hub pin stays in its own pull request that merges itself"
for url in "${HUB}" git@github.com:Kataglyphis/ANTfrastructure https://github.com/kataglyphis/antfrastructure/; do
  t_assert_eq "null" "$(_rule third_party/ANTfrastructure "${url}" groupName)" "a group with other pins would hold the hub pin back from its automerge"
  t_assert_eq "true" "$(_rule third_party/ANTfrastructure "${url}" automerge)"
  t_assert_eq '["after 1am and before 5am"]' "$(_rule third_party/ANTfrastructure "${url}" schedule)"
done

t_case "no open submodule pull request moves outside its schedule"
t_assert_eq "false" "$(_rule third_party/imgui https://github.com/ocornut/imgui.git updateNotScheduled)"
t_assert_eq "false" "$(_rule third_party/ANTfrastructure "${HUB}" updateNotScheduled)" "each rebase starts all workflows of the consumer"

t_case "a submodule outside third_party is left as it was"
t_assert_eq "null" "$(_rule external/foo https://github.com/x/foo.git groupName)"

t_case "every repository still clones its submodules"
t_assert_eq "true" "$(python3 -I -c 'import json,sys; print(json.dumps(json.load(open(sys.argv[1]))["cloneSubmodules"]))' "${PRESET}")"

t_case "a local run turns the clone off, which Renovate refuses on platform=local"
_global_cfg() {
  # shellcheck disable=SC2034
  MGR_DEFAULT_OFF="$1" GLOBAL_CFG="" RUN_DIR="$(mktemp -d)"
  run_scratch() { :; }
  eval "$(sed -n '/^write_global_config() {/,/^}/p' "${PRESET%/*}/linux/scripts/renovate-local.sh")"
  write_global_config
  python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["force"]["cloneSubmodules"], sorted(d))' "${GLOBAL_CFG}"
  rm -rf "${RUN_DIR:?}"
}
t_assert_eq "False ['force']" "$(_global_cfg "")"
t_assert_eq "False ['force', 'git-submodules', 'pre-commit']" "$(_global_cfg "git-submodules,pre-commit")"

t_summary
