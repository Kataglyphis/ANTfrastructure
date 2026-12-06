# Consumer templates

Copy-and-edit starting points that are not language-specific. (The Windows
PowerShell bootstrap lives in [`../windows/templates/`](../windows/templates/README.md),
the bash bootstrap in [`../linux/templates/`](../linux/templates/README.md);
the agentic-loop config and runners in [`../agentic-loop/templates/`](../agentic-loop/templates/README.md).)

Copy `AGENTS.md.template` to `<your-repo>/AGENTS.md`, then fill in sections 1,
3, 4, 5 and 6. Leave section 2 as links.

Copy `README.md.template` to `<your-repo>/README.md` and replace `PROJECT`. The
README stays an overview that links into `docs/`; what it holds and what leaves
it is [`repository-family.md` § The README rule](../../docs/repository-family.md#the-readme-rule).
Its logo is `images/logo.svg`: add the repository to DocumANTation's `scripts/make_repo_logos.py`,
copy what it draws, and render `images/logo.png` (256 px) from it for the packages.
Fill its badge block with `readme_badge_table.py --root . --write`
([§ README badge table](../../docs/code-quality-tooling.md#readme-badge-table-readme_badge_tablepy)).

Copy `BACKLOG.md.template` to `<your-repo>/BACKLOG.md` and replace `PROJECT`. Keep the file when
nothing is open. "No open work." tells the loop's planner the queue is drained.

Copy `quality-report.toml.template` to `<your-repo>/quality-report.toml` and name the docs build
list. Then set `agents-drift: true` in the `lint-gates.yml` call. Pass `--agents-drift` in the local
lint wrapper too. The gate holds `AGENTS.md` to this template's six headings. It also checks that
section 5 names every workflow and section 1 every package
([§ Agents drift](../../docs/code-quality-tooling.md#agents-drift-agents-drift)).

## What the layout is for

One rule decides where any piece of knowledge goes:

> **Would this still be true in a different project?**
> Yes → ANTfrastructure owns it; link to it. No → write it out in your repo.

The template's sections encode that split:

- **§1 what this project is** — yours
- **§2 what ANTfrastructure owns** — *links only*, no procedures
- **§3 critical invariant: submodule pins** — the one rule every consumer shares, plus your own version couplings
- **§4 project-specific pitfalls** — yours, written out in full
- **§5 build/run/test** — yours
- **§6 docs owned here** — yours

Section 2 being links-only is the load-bearing part. A procedure retyped into a
consumer starts drifting immediately: on 2026-08-11 the Dev Drive filter command
existed in three places and **all three were wrong the same way**, while the
owning document had it right and even warned about that exact mistake. See
[`../../docs/INDEX.md`](../../docs/INDEX.md).

## The one thing not to automate

Do not add a lint that fails a consumer doc for mentioning `wcifs`,
`--isolation process` or similar. A keyword cannot distinguish *restating* an
upstream procedure from *applying* it. OmniAccelerANT's
AddressSanitizer notes discuss image-level runtimes legitimately, because which
ASan runtime a Flutter/COM application survives is a property of that
application. Reviewing this needs a person reading the paragraph.
