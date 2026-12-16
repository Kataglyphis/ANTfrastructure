#!/usr/bin/env bash
# Fixture trees for the workflow-convention suites; the gate keys every verdict on a declared origin repository.
_WC_FIXTURE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# wc_tree <repo> <ci.yml body>: a git root whose origin is that Kataglyphis repository.
wc_tree() {
  local d
  d="$(t_mktemp -d)" || return 1
  mkdir -p "${d}/.github/workflows"
  git -C "${d}" init -q
  git -C "${d}" remote add origin "https://github.com/Kataglyphis/$1.git"
  printf '%s\n' "$2" > "${d}/.github/workflows/ci.yml"
  printf '%s' "${d}"
}

# wc_findings <check> <root>: that check's findings, one `<line>\t<detail>\t<why>` a line.
wc_findings() {
  PYTHONPATH="${_WC_FIXTURE_DIR}/.." "${PREFLIGHT_PYTHON:-python3}" - "$1" "$2" <<'PY'
import sys
from pathlib import Path

import verify_workflow_conventions as v

root = Path(sys.argv[2])
for _rel, check, detail, num, why in v.collect(root, v.yaml_files(root)):
    if check == sys.argv[1]:
        print(f"{num}\t{detail}\t{why}")
PY
}
