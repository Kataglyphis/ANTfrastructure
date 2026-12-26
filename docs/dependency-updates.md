<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Dependency updates — Renovate, run locally

**The rule, owner directive 2026-12-02:** dependency upgrades across every repo in the family
come from two places. **The Renovate GitHub App** opens pull requests whenever it runs, and merges
none of them. The preset sets `every 3 days`, so the App opens its PRs on those days. **Renovate run as a local CLI**, through `linux/scripts/renovate-local.sh`, reports
as a read-only run and applies by hand only what the owner chooses. It runs every 3 days on the Snapdragon; see
[renovate-scheduled-report.md](renovate-scheduled-report.md). A pin the App has already proposed is merged through its PR, never re-applied locally, or the
two collide. Dependabot stays off.

**The one exception, a red security advisory** (owner, 2026-10-20): when `cargo audit`, `cargo deny` or
another advisory gate fails on a published advisory (RUSTSEC-…), fix it at once with the narrowest
lockfile update (`cargo update -p <crate> --precise <fixed>`), naming the advisory and the moved versions
in the commit and CHANGELOG. An advisory with no fixed release goes into the ignore file with its reason
and a backlog row. First case: OxidANT 1ffbbcd, RUSTSEC-2026-0381/0382.

**Dependabot is off family-wide** (owner, 2026-10-20): no repository carries
`.github/dependabot.yml`, and its security-update PRs are disabled
(`gh api -X DELETE repos/Kataglyphis/<repo>/automated-security-fixes`). Dependabot alerts stay
where they are on: they open no branches.

```bash
# what is behind, in this repo, according to THIS repo's renovate.json
third_party/ANTfrastructure/linux/scripts/renovate-local.sh .

# show every write it would make, including initialization, without cloning
third_party/ANTfrastructure/linux/scripts/renovate-local.sh --apply --dry-run .

# ...and make them: missing direct submodules are initialized and their
# gitlinks move to their remote default branch tip;
# every other ecosystem rewrites a manifest value and refreshes its lock
third_party/ANTfrastructure/linux/scripts/renovate-local.sh --apply .
```

Each live invocation first asks npm for the `renovate` package's `latest` tag,
checks the local Renovate CLI, and installs that exact release into an isolated
user cache when needed. The repository dependency scan starts only after this
check succeeds. An unavailable registry or failed installation stops the command
instead of silently using an older CLI. Report and dry-run calls keep the tracked
Renovate pin and lock unchanged; see [the bootstrap details](dependency-pins-and-lockfiles.md#pins-and-why-node-is-one-of-them).

Consumers reach it through their own thin wrapper, named `renovate-local.sh` and
placed wherever that repo already keeps its ANTfrastructure wrappers -
`scripts/linux/` in BeschleunigerBallett, OmniAccelerANT, OrchestrANT, OxidANT,
AccelerANTgine and ANThology, but the flat `scripts/` in jotrockenmitlocken.
Same shape as `run-lint-gates.sh` there.

A copied wrapper needs the hub driver before the driver can inspect submodules. If its direct
`third_party/ANTfrastructure` checkout is absent, a real `--apply` first initializes that one
recorded gitlink, without recursing into the hub's own submodules. The driver then updates all
selected direct submodules to their remote default tips. The wrapper checks the tracked gitlink,
unchanged `.gitmodules` mapping and empty, unredirected path before cloning. It saves the parent's
entire local Git config before initialization. Fatal setup or driver failures deinitialize the hub,
restore the config bytes, and remove only directories that were absent before the call; a failed
rollback leaves the backup path in the error. Driver exit 2 means applied updates with refusals,
so the initialized hub remains for review. A report or `--apply --dry-run` never bootstraps the
missing hub: initialize it explicitly or point `ANTFRASTRUCTURE_DIR` at an existing checkout to
load the driver for a read-only run. In WSL, a Windows Git checkout with `core.autocrlf=true`
uses `git.exe` for the wrapper's `.gitmodules` index check, hub initialization and rollback;
the shell still uses the Linux path to back up the parent Git config.

The hub driver resolves `GITHUB_COM_TOKEN` from the environment, `GH_TOKEN`, `gh`
or WSL's `gh.exe` before a live run. A missing token or a NOT CHECKED lookup makes
the command fail before any `--apply` write. Injected fixture reports and
`--print-bin` do not need a token. The default manager set includes
`custom.regex`, so annotated `versions.env` and CMake pins from the resolved
preset are included alongside the built-in managers. An explicit `--managers`
still means exactly the requested set.

## Submodule digests move in one daily pull request

The shared preset groups the submodule digests of a repository. Every `third_party/*` gitlink
but the hub pin joins one group. The App works on that group between 1 and 5 am UTC.
A repository gets one such pull request a day. It does not move at other hours. Each push to develop
would start all its workflows again.

The hub pin is matched by its URL and stays out of the group. It keeps its
own pull request, which merges itself on a green tier 1. A submodule outside `third_party/` keeps
one pull request each. `test-renovate-submodule-group.sh` applies the preset's rules to sample
digests.

## Four C++ dependencies stay submodules

AccelerANTgine and BeschleunigerBallett both hold FuzzTest, Google Benchmark, spdlog and nlohmann/json
as submodules. One pin in `cmake/FamilyDependencies.cmake` would serve both, as for Abseil. But these
four follow a development branch. From a CMake file Renovate reads
[release tags only](dependency-fleet-and-sources.md#the-forms-the-preset-reads), so they would move by
hand. Three parts of those builds also read the folders before CMake could fetch them. They are the
FuzzTest flags, the header units and the licence lists.

Each section below moved to a topic page. Its heading stays here as a pointer, so every link to it still resolves.

## Shared driver helpers

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#shared-driver-helpers).

## The six things AGENTS.md warned about

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#the-six-things-agentsmd-warned-about).

## Before you change the script

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#before-you-change-the-script).

## Why local, when a `renovate.json` already exists everywhere

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#why-local-when-a-renovatejson-already-exists-everywhere).

## The one thing to understand: it detects, it does not write

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#the-one-thing-to-understand-it-detects-it-does-not-write).

## How one value gets rewritten

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#how-one-value-gets-rewritten).

## The edit is audited by a real parser

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#the-edit-is-audited-by-a-real-parser).

## The mechanics of a refusal

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#the-mechanics-of-a-refusal).

## Nothing outside the checkout

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#nothing-outside-the-checkout).

## All of it, or none of it

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#all-of-it-or-none-of-it).

## Lockfiles are part of the job

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#lockfiles-are-part-of-the-job).

## Lock file maintenance

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#lock-file-maintenance).

## uv exports are made, not committed

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#uv-exports-are-made-not-committed).

## How the submodule half follows default branches

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#how-the-submodule-half-follows-default-branches).

## Which git runs the apply half

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#which-git-runs-the-apply-half).

## Version bumping, as AGENTS.md carried it

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#version-bumping-as-agentsmd-carried-it).

## The sweep rides the Renovate call

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#the-sweep-rides-the-renovate-call).

## Pins, and why Node is one of them

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#pins-and-why-node-is-one-of-them).

## A skipped pin is not up to date

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#a-skipped-pin-is-not-up-to-date).

## Scoping, and a trap worth knowing

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#scoping-and-a-trap-worth-knowing).

## Full fidelity, when the report is not enough

Moved to [Dependency pins and lockfiles](dependency-pins-and-lockfiles.md#full-fidelity-when-the-report-is-not-enough).

## Nothing else in the repo moved

Moved to [Dependency fleet and sources](dependency-fleet-and-sources.md#nothing-else-in-the-repo-moved).

## The fleet

Moved to [Dependency fleet and sources](dependency-fleet-and-sources.md#the-fleet).

## The source of truth has to be visible too

Moved to [Dependency fleet and sources](dependency-fleet-and-sources.md#the-source-of-truth-has-to-be-visible-too).

## The annotated env manifest

Moved to [Dependency fleet and sources](dependency-fleet-and-sources.md#the-annotated-env-manifest).

## CMake dependencies

Moved to [Dependency fleet and sources](dependency-fleet-and-sources.md#cmake-dependencies).

## Where the moving parts live

Moved to [Dependency fleet and sources](dependency-fleet-and-sources.md#where-the-moving-parts-live).

## Renovate driver invariants

Moved to [Dependency rewrite driver](dependency-rewrite-driver.md#renovate-driver-invariants).
