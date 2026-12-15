# Parallel branch merges

Two branches cut from the same `develop` both add a `CHANGELOG.md` section below the archive
note. Both append mutants to the end of `docs/scripts/mutations.json`, and both re-derive the
totals line in [`mutation-gate.md`](mutation-gate.md). Git sees three conflicts that are not real
ones. This page covers the merge driver that resolves them, and the hook that checks what it
cannot.

## Setup

`make hooks` registers the driver in the clone's git config, beside `core.hooksPath`:

```bash
make hooks
# or, for one clone only:
bash linux/host-config/merge-append-only.sh --install
```

`.gitattributes` assigns `merge=append-only` to the three files. Git ignores the attribute in a
clone that never ran the installer, so that clone gets the normal conflict.

## What the driver does

`docs/scripts/merge_append_only.py` runs for each of the three files in a merge, rebase or
cherry-pick:

1. It runs `git merge-file`. A clean result is kept as it is.
2. On a conflict, it looks for a pure line insertion that both sides make after the same base
   line, as `git diff` reports it. It merges everything else as git would, with that spot held
   by a placeholder line. If that merge is clean, the placeholder becomes our lines, then theirs.
   So an edit elsewhere in the file, such as a re-pointed mutant, still merges.
3. For `mutations.json`, the result must also parse with `strict_json`. Every entry must be our
   or their version of its id, and every id of either side must appear once.
4. For `mutation-gate.md`, the driver masks the totals line on all three sides and merges again.
   It then puts back our totals, which are stale by construction.
5. Anything else leaves git's own conflict in the file, and the driver exits 1.

The driver never re-serializes the JSON. The manifest mixes escaping styles, so a
`json.dump` round trip would rewrite thousands of lines. The merged text is the three inputs' own
bytes.

`merge=union` is not an option for the JSON. It keeps both sides' lines but drops the `},` that
joins two entries, and a text merge that joined two objects once hid four mutants.

## The totals check

A merge the driver resolves makes its commit without the pre-commit hook. So
`linux/host-config/git-hooks/pre-merge-commit` runs `test-doc-numbers.sh` whenever the merge
changes `mutations.json`. A stale total stops the merge before its commit, with `MERGE_HEAD` kept,
and prints the fix:

```bash
bash linux/scripts/tests/test-doc-numbers.sh --update
git add -A && git commit
```

The hook checks; it never rewrites. `--update` also rewrites the census and fast-slug numbers,
and that edit belongs in the merge commit where a reviewer sees it.

## What it does not cover

- A rebase or cherry-pick runs no merge-commit hook. The pre-push hook's doc-numbers step
  catches the stale totals there.
- A merge on GitHub runs no local driver. The pull request shows the conflict, and a local merge
  of `develop` into the branch resolves it.
- An edit next to the inserted lines, or the same line edited on both sides, gets the normal
  conflict. So does an id that one side renames.
- `--no-verify` skips the hook. The pre-push hook and CI still grade the totals.
- `test-merge-append-only.sh` runs a stub of `test-doc-numbers.sh` that checks only the totals line.
  The real suite has its own mutants.
