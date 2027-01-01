<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Changelog entries: one file per change

Two branches that both write at the top of `CHANGELOG.md` conflict, although their changes have nothing to do with each
other. Each conflict costs a merge and a whole new round of checks. So a change gets a file of its own, and nobody edits
`CHANGELOG.md` by hand.

## Write an entry

Add a file to `changelog.d/` in the same commit as the change. Its name is the date and a few words:

```markdown
<!-- changelog.d/2026-12-31-docs-check-without-image.md -->
# 2026-12-31 — A pull request checks its docs without the image

- What changed, in a sentence or two, with a link to [the page that owns it](../docs/docs-sites.md).
```

- The first line is the heading, with one `#`. Joining gives it the level that this `CHANGELOG.md` uses.
- In the hub the heading starts with the date. An app may also use a group such as `# Added`: all its lists come together
  under one heading.
- A link starts with `../`, as the file lies one folder down.
- A repository that ignores `*.d` (compiler dependency files) lists `!/changelog.d/` after it, or git never sees the folder.

The doc-links gate checks the name, the heading and the links. Look at the whole changelog with your entry in it:

```bash
python3 docs/scripts/changelog_entries.py show        # in an app: third_party/ANTfrastructure/docs/scripts/…
```

The docs site shows the waiting entries too.

## Join them

`join` moves every entry into `CHANGELOG.md`, newest first, and deletes the files. Do it on `develop` when you prepare a
release or an archive, not in every pull request:

```bash
python3 docs/scripts/changelog_entries.py join                    # the hub, before it archives old sections
python3 third_party/ANTfrastructure/docs/scripts/changelog_entries.py join --version 1.2.0   # an app's release
```

With `--version` the `Unreleased` section becomes that version's, with a new empty one above it. A faulty entry stops the
join before anything is written.

A release checks this: `publish-github-release.sh` refuses to run while an entry still waits, because it would be missing
from the notes.

## Tests

`test-changelog-entries.sh` holds where an entry lands in each layout and what is refused, `test-publish-github-release.sh`
that a waiting entry stops a release.
