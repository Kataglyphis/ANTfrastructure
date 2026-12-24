#!/usr/bin/env bash
# clone-into-short-path's own script on a local origin: the ref's .gitattributes rule every file, also under autocrlf.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
_PY="${PREFLIGHT_PYTHON:-python3}"
work="$(t_mktemp -d)"
export GIT_CONFIG_GLOBAL="${work}/gitconfig" GITHUB_OUTPUT="${work}/output"
git config --global user.name t
git config --global user.email t@example.invalid

${_PY} - "${TESTS_DIR}/../../../.github/actions/clone-into-short-path/action.yml" > "${work}/clone.sh" <<'PY'
import sys

import yaml

with open(sys.argv[1], encoding="utf-8") as fh:
    print("\n".join(step["run"] for step in yaml.safe_load(fh)["runs"]["steps"] if "run" in step))
PY

git init -q -b develop "${work}/origin/o/r.git"
printf 'one\ntwo\n' > "${work}/origin/o/r.git/a.slang"
git -C "${work}/origin/o/r.git" add a.slang
git -C "${work}/origin/o/r.git" commit -q -m base
git -C "${work}/origin/o/r.git" checkout -q -b attributes
echo '*.slang text eol=lf' > "${work}/origin/o/r.git/.gitattributes"
git -C "${work}/origin/o/r.git" add .gitattributes
git -C "${work}/origin/o/r.git" commit -q -m attributes
ref="$(git -C "${work}/origin/o/r.git" rev-parse HEAD)"
git -C "${work}/origin/o/r.git" checkout -q develop
git config --global core.autocrlf true
git config --global "url.${work}/origin/.insteadOf" "https://x-access-token:t@github.com/"

t_case "a ref that changes only .gitattributes gets its line ends in every file"
t_assert_eq 0 "$(GH_TOKEN=t REPO=o/r TARGET="${work}/ws" REF="${ref}" WANT_SUBMODULES=false EXCLUDE_SUBMODULES='' \
  t_rc bash -eo pipefail "${work}/clone.sh")"
t_assert_eq "${ref}" "$(git -C "${work}/ws" rev-parse HEAD)"
t_assert_eq "one two " "$(tr '\n' ' ' < "${work}/ws/a.slang")"

t_summary
