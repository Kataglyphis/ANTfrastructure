# Line endings: the commit gate and LF clones

Git for Windows sets `core.autocrlf=true` by default, and the reference host keeps it
globally. Such a clone writes CRLF over LF blobs on checkout. Most of the time `git add`
turns them back. When it does not, a commit stores CR bytes in a file that was LF. One
such commit rewrote every line of two large JSON files. The same clones also made the
hooks report mutants that survived only because of CR bytes, and broke a fixture's shebang.

Two things guard against it. The `crlf-blobs` gate refuses the commit. Agent clones are
LF from the start.

## The `crlf-blobs` gate

`linux/scripts/verify_blob_eol.py` grades committed blobs, not the working tree. So it
gives the same verdict in a Windows clone and on Linux CI. A text file fails when its base
blob is LF and its new blob carries a CR. One CR line among LF lines is enough.

It runs in two places:

- Preflight's `crlf-blobs` slug grades `HEAD` against its merge-base with
  `origin/develop`. On `develop` itself that is `HEAD`, so it takes `HEAD`'s first parent.
  For a merge commit that is everything the merge brought in. The nightly checkout
  fetches two commits so the parent exists.
- The pre-commit hook runs it with `--staged`. That grades the index against `HEAD`, over
  the staged files only, so it stays cheap.

No base at all is a loud failure with exit 2, not a pass. A renamed file is followed to its
old blob. Both modes compare trees, so a later commit that renormalizes the file clears the
verdict.

These pass on purpose:

- a path whose attributes say `-text` or `eol=crlf`, read from the graded tree or index;
- a blob with a NUL byte in its first 8000 bytes, which is git's own binary test;
- a file whose base blob already had CR.

What it does not cover:

- A new file has no base blob, so it is not graded.
- The working tree is `crlf-guard`'s job: see
  [`gate-reports.md`](gate-reports.md#crlf-guard-the-worked-example).
- `--staged` sees what the hook's staged list names. A commit made with `--no-verify`
  is caught later, by preflight.

The fix it prints: in a `core.autocrlf=true` clone, `git add --renormalize <file>`. In an
LF clone, strip the CR with `sed -i 's/\r$//' <file>` and add the file again. Then commit.

`linux/scripts/tests/test-blob-eol.sh` builds throwaway repos for each case above. The
`crlf-blobs.*` mutations prove that suite can fail.

## Agent clones are LF

An agent or scratch clone on Windows is made with the setting off for that clone only:

```bash
git -c core.autocrlf=false clone https://github.com/Kataglyphis/ANTfrastructure.git
git -C ANTfrastructure config core.autocrlf false
```

The `-c` flag covers the clone's own checkout and nothing after it. The second line keeps
the clone LF for every later checkout. The owner's global setting stays as it is. An
existing clone is fixed with that second line, then a fresh checkout of its files.

Two hub tools tell you when a clone is not LF. Both read the bytes as well as the config,
because WSL's git cannot see the Windows git config that wrote them.

- `dev-doctor.sh` reports it as a stale item: the clone sets `core.autocrlf=true`, or
  tracked files are LF in git and CRLF on disk.
- `run-in-ci-image.sh` warns before it mounts a clone on a Windows drive. The container
  would grade the CRLF bytes. A clone on the WSL disk is not scanned.

The check lives in `linux/scripts/lib/clone-eol.sh`. A file with `eol=crlf` asks for CRLF
on disk and does not count.
