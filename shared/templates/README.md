# Consumer templates

Copy-and-edit starting points that are not language-specific. Language bootstraps are elsewhere:
[PowerShell](../windows/templates/README.md), [Bash](../linux/templates/README.md) and the
[agentic loop](../agentic-loop/templates/README.md).

| Template | Copy to | Then |
| --- | --- | --- |
| `AGENTS.md.template` | `<repo>/AGENTS.md` | Fill in sections 1 and 3 to 6; leave section 2 as links. At most 1500 words. |
| `README.md.template` | `<repo>/README.md` | Replace `PROJECT`, and fill the badge block with `readme_badge_table.py --root . --write`. |
| `BACKLOG.md.template` | `<repo>/BACKLOG.md` | Replace `PROJECT`. Keep the file when nothing is open: "No open work." tells the loop's planner the queue is drained. |
| `quality-report.toml.template` | `<repo>/quality-report.toml` | Set the [lint gates' flags](../../docs/shared-script-libraries.md#the-lint-gates-table), name the docs build list, and optionally the `[agents]` pages. |

## The README

A README is an overview that links into `docs/`
([the README rule](../../docs/repository-family.md#the-readme-rule)). Its logo is `images/logo.svg`.
Add the repository to DocumANTation's `scripts/make_repo_logos.py` and copy what it draws. Render
`images/logo.png` (256 px) from it for the packages.

## The AGENTS.md

Each line passes one test: would it still be true in another project? If yes, the hub owns it, and
the file links it. If no, the file states it.

| Section | Holds |
| --- | --- |
| 1. What this project is | The project in two or three sentences, the directory map, every unit |
| 2. What ANTfrastructure owns | Links only, no procedures |
| 3. Submodule pins | The pin rule every consumer shares, plus this repo's couplings |
| 4. Pitfalls | This repo's own rules, one line each, linking their page |
| 5. Build, run, test | The "Common tasks" table, every workflow and console script |
| 6. Docs owned here | The repo's pages |

The family rules sit once, in the hub's
[`AGENTS.md` § Rules for every family repository](../../AGENTS.md#rules-for-every-family-repository).
The template links them in one line.

Turn the gate on with `agents-drift = true` in the `[lint-gates]` table. The template of
`quality-report.toml` does. The gate holds the file to the six headings. It checks that sections 1
and 5, or the pages `[agents]` names, list every unit, workflow and console script
([§ Agents drift](../../docs/readme-and-docs-gates.md#agents-drift-agents-drift)).

Do not add a lint that fails a consumer page for a term such as `wcifs` or `--isolation process`.
A keyword cannot tell restating a hub procedure from applying it. A person reviews the split.
