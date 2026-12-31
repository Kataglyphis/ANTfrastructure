#!/usr/bin/env bash
# The green-tree gate's receipt of an app's lane, over throwaway repos and keys; not covered: GitHub's own API, registry or runner.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_skip_unless "ssh-keygen (openssh-client)" command -v ssh-keygen
source "${TESTS_DIR}/proof-receipt-fixture.sh"
declare out rc

DIGEST="sha256:$(printf '12%.0s' {1..32})"
_registry() { printf '{"manifests": [{"digest": "%s"}]}\n' "$1" > "${W}/registry"; }
_registry "${DIGEST}"
t_write_exec_stub "${STUB}/docker"
printf '[ "$1 $2" = "manifest inspect" ] && cat "%s"\n' "${W}/registry" >> "${STUB}/docker"

# _app_pr <dir> <path>: a pull request in an app, whose tree holds none of the hub's scripts.
_app_pr() {
  local base
  git init -q -b develop "$1"
  printf 'x\n' > "$1/code"; _publish "$1"
  base="$(git -C "$1" rev-parse HEAD)"
  mkdir -p "$(dirname "$1/$2")"; printf 'y\n' > "$1/$2"; t_git_commit "$1"
  _merge "$1" "${base}"
}
# _lane_receipt <dir>: a receipt of the tree's linux-x64.yml lane, on the remote.
_lane_receipt() {
  _record "$1" --lane linux-x64.yml --image-digest "${DIGEST}"
  git -C "$1" push -q origin 'refs/proofs/*:refs/proofs/*'
}
# _lane <dir> [VAR=value]...: the gate's call for the lane of linux-x64.yml, or of LANE.
_lane() { local d="$1"; shift; _wrap "${d}" "lane o/app/.github/workflows/${LANE:-linux-x64.yml}" "$@"; }

t_case "a lane: the owner's receipt for this tree, workflow file and image skips it"
AP="${W}/app"; _app_pr "${AP}" src/a.rs
_lane_receipt "${AP}"
t_assert_eq 0 "${rc}" "${out}"
_lane "${AP}"
t_assert_eq "0 proved=true" "${rc} $(cat "${W}/output")" "${out}"
t_assert_contains "$(cat "${W}/summary")" "the jobs of linux-x64.yml behind this gate are skipped"

t_case "a lane: a receipt of another workflow file, proves nothing"
LANE=linux-arm64.yml _lane "${AP}"
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "proves lane:linux-x64.yml, not linux-arm64.yml"

t_case "a lane: an image that the tag no longer names, or a registry that does not answer, runs it"
_registry "sha256:$(printf '34%.0s' {1..32})"
_lane "${AP}"
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "which the image tag no longer names"
_registry "${DIGEST}"
mv "${W}/registry" "${W}/registry-down"
_lane "${AP}"
mv "${W}/registry-down" "${W}/registry"
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "the registry did not name the digests"

t_case "a lane: a bot, a fork, main, a push and a workflow change run it, receipt or not"
for change in "ACTOR=renovate[bot]" "HEAD_REPO=someone/app" "BASE_REF=main" "EVENT_NAME=push"; do
  _lane "${AP}" "${change}"
  t_assert_eq "proved=false" "$(cat "${W}/output")" "${change}"
done
AG="${W}/app-gh"; _app_pr "${AG}" .github/workflows/linux-x64.yml
_lane_receipt "${AG}"
_lane "${AG}"
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "which only a runner can prove"

t_case "a lane: another tree or another signer runs it"
AS="${W}/app-stale"; _app_pr "${AS}" src/a.rs
_lane_receipt "${AS}"
abase="$(git -C "${AS}" rev-parse 'HEAD^1')"
printf 'z\n' > "${AS}/z"; t_git_commit "${AS}"; _merge "${AS}" "${abase}"
_lane "${AS}"
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "No proof receipt accepted for linux-x64.yml: no receipt for tree"
# Anyone with write access can push the old receipt under the new tree's name.
old="$(git -C "${AS}" for-each-ref --format='%(refname)' refs/proofs/)"
git -C "${AS}" push -q origin "${old}:refs/proofs/$(git -C "${AS}" rev-parse 'HEAD^{tree}')/${old##*/}"
_lane "${AS}"
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" ", this run is tree "
AF="${W}/app-forged"; _app_pr "${AF}" src/a.rs
out="$(python3 "${PR}" --root "${AF}" record --key "${W}/forger" --start-tree "$(git -C "${AF}" rev-parse 'HEAD^{tree}')" --lane linux-x64.yml --image-digest "${DIGEST}" 2>&1)"
git -C "${AF}" push -q origin 'refs/proofs/*:refs/proofs/*'
_lane "${AF}"
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "signature does not verify"

t_case "a lane's receipt needs a workflow file and a digest, and names no gate"
_record "${AP}" --lane linux-x64.yml
t_assert_eq 1 "${rc}"
_record "${AP}" --lane ../x --image-digest "${DIGEST}"
t_assert_eq 1 "${rc}"
_record "${AP}" --lane linux-x64.yml --image-digest "${DIGEST}" --gate=shellcheck
t_assert_eq 1 "${rc}"
t_assert_contains "${out}" "names no preflight gate"

t_case "an owner without a signing key on GitHub, or a lane without a workflow file, skips nothing"
: > "${W}/gh-keys"
_lane "${AP}"
t_assert_eq "proved=false" "$(cat "${W}/output")"
t_assert_contains "${out}" "has no SSH signing key on GitHub"
LANE=x _lane "${AP}"
t_assert_eq "2 " "${rc} $(cat "${W}/output")"

t_summary
