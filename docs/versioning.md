# Versions and the release badge

One rule for every repository of the family. How a release runs:
[Branches, CI rounds and releases](branch-and-release-strategy.md#the-release).

| What | Rule | Example |
| --- | --- | --- |
| Version | [Semantic versioning](https://semver.org): three numbers | `1.7.1` |
| Where it stands | One file: `pubspec.yaml`, `Cargo.toml`, `CMakeLists.txt` or `VERSION.txt`; everything else reads it | `VERSION.txt` |
| Tag | `v<version>` | `v1.7.1` |
| Release title | `<repository> <version>` | `BeschleunigerBallett 1.7.1` |
| Notes | The version's section in `CHANGELOG.md`, `## [<version>] - <date>`, below `## [Unreleased]` | `## [1.7.1] - <date>` |
| Trigger | A push to `main`, once every lane is green; never a tag by hand | `release.yml` |

**Which number rises:** the first for a change that breaks a caller, a download or a saved setting; the
second for a new feature; the third for a fix. In `0.x` the second number also stands for breaking changes.
A `pubspec.yaml` may carry a build number (`2.2.1+5`); the tag leaves it out.

## A repository without packages

It releases the tag and its notes: both calls of `release-publish.yml` stay, and the publish call sets
`source-only: true`. Without that input an empty release fails, so a lane that lost its packages is noticed.

## Exceptions

- **ModelANT and AssetANT** release each model and each asset on its own, as `<name>-v<n>`. Other
  repositories download by these tags, so a published tag never changes; new content takes the next `<n>`.
- **This hub's `sccache-v…` releases** are a tool's builds. They are published with `--latest=false`, so
  they never stand in for the hub's own version.

## The badge

Every README shows its newest release first in the Release row. `readme_badge_table.py` writes it
([README badge table](readme-and-docs-gates.md#readme-badge-table-readme_badge_tablepy)), so nobody types
a version into a README. It shows the release GitHub calls *latest*.
