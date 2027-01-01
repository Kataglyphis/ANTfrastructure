<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# One job for the small checks

Each small reusable lane takes a runner of its own for a check of a few seconds, and an account runs only 20 jobs
at once. A `lint-gates.yml` caller can run them in its one job instead:

```yaml
jobs:
  lint:
    uses: Kataglyphis/ANTfrastructure/.github/workflows/lint-gates.yml@develop
    with:
      submodules: 'true'
      python-static: strict          # or report-only
      security-audit: true
      renovate-entrypoint: true
      powershell-path: scripts
      submodule-pins: true
```

- Each input is off by default. Every check runs after a red one too, so one run names all findings.
- They use the hub the caller pins, so move the submodule to a hub with these inputs first.
- `powershell-strict` and `powershell-analyzer-strict` are on; set them to `false` for a report only.
- Delete the callers the inputs replace. Keep `security-audit.yml` with its `schedule` and
  `workflow_dispatch` alone: the weekly report lists every finding, not only new ones.
- [`consumer-lanes`](shell-and-container-gates.md#consumer-lanes-consumer-lanes) and the Renovate check count these inputs as the lanes they run.
- Delete the README badges of the removed callers with `readme_badge_table.py --write`.

The PowerShell checks run on Linux here. A Pester suite that needs Windows keeps its own job.
