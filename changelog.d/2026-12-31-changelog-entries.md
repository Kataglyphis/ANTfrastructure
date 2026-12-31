# 2026-12-31 — Every change has a changelog file of its own

- A change adds a file to `changelog.d/`, so two pull requests no longer conflict in `CHANGELOG.md`
  ([changelog-entries.md](../docs/changelog-entries.md)). `changelog_entries.py join` moves the files into the changelog.
- The docs site shows the waiting entries, the doc-links gate checks them, and a release refuses to start while one waits.
