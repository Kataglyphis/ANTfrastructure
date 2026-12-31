# Parallel branch merges

A new changelog entry is [a file of its own](changelog-entries.md), so two branches do not meet there. A branch from
before that still adds a `CHANGELOG.md` section below the archive note. Two branches may also append mutants to the end of one fragment in `docs/scripts/mutations.d/`. Git sees
two conflicts that are not real ones. This page covers the merge driver that resolves them.
No page commits a derived number, so no total conflicts
([doc numbers](code-quality-tooling.md#doc-numbers-are-derived)).

## Setup

`make hooks` registers the driver in the clone's git config, beside `core.hooksPath`:

```bash
make hooks
# or, for one clone only:
bash linux/host-config/merge-append-only.sh --install
```

`.gitattributes` assigns `merge=append-only` to the changelog and every fragment. Git ignores the attribute in a
clone that never ran the installer, so that clone gets the normal conflict.

## What the driver does

`docs/scripts/merge_append_only.py` runs for each of those files in a merge, rebase or
cherry-pick:

1. It runs `git merge-file`. A clean result is kept as it is.
2. On a conflict, it looks for a pure line insertion that both sides make after the same base
   line, as `git diff` reports it. It merges everything else as git would, with that spot held
   by a placeholder line. If that merge is clean, the placeholder becomes our lines, then theirs.
   So an edit elsewhere in the file, such as a re-pointed mutant, still merges.
3. For a fragment, the result must also parse with `strict_json`. Every entry must be our
   or their version of its id, and every id of either side must appear once.
4. Anything else leaves git's own conflict in the file, and the driver exits 1.

The driver never re-serializes the JSON. The merged text is the three inputs' own bytes.

`merge=union` is not an option for the JSON. It keeps both sides' lines but drops the `},` that
joins two entries, and a text merge that joined two objects once hid four mutants.

## What it does not cover

- A merge on GitHub runs no local driver. The pull request shows the conflict, and a local merge
  of `develop` into the branch resolves it.
- An edit next to the inserted lines, or the same line edited on both sides, gets the normal
  conflict. So does an id that one side renames.
- `test-merge-append-only.sh` proves the driver on throwaway repositories, not on this one.
