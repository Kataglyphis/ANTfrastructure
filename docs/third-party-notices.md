# Third-party notices

A package lists every open-source component it ships, with its license and the path of the license text inside the
package. A shipped binary that no component accounts for fails the build. The hub holds the code for this, in
`linux/scripts/06-packaging/`:

- `third_party_notices_core.py`: the parts every reader shares. It detects ELF and PE files by their first bytes,
  reads license texts (refusing a missing, empty, dangling or oversized one), matches names and package paths,
  reads `versions.env` files, and takes a Python distribution's license from its metadata.
- `third_party_notices_tree.py`: the tree reader. It stages the notices of an installed tree. AccelerANTgine's
  `cmake/ThirdPartyNotices.cmake` runs it at install time.
- `third_party_notices_catalogue.py`: gives a component's license, addresses and texts by its id, from
  [the native license catalogue](native-license-catalogue.md) that all repositories share.

## The tree reader

```bash
python3 -I third_party/ANTfrastructure/linux/scripts/06-packaging/third_party_notices_tree.py \
  --manifest packaging/third-party/components.json --root <install tree> --dest <install tree>/licenses \
  --platform windows --repo . --project MyProduct --project-license LICENSE \
  --versions-env third_party/ANTfrastructure/linux/scripts/01-core/versions.env
```

Each shipped binary is one of these:
- one of the project's own (`project_binaries`);
- with `--dpkg`, on Linux, a Debian package's, listed with its `copyright` file and the common licenses it cites;
- an inventory component's, by the first row whose `binaries` patterns match its name.

Anything else fails the run and is named. So does a component under a GNU or Mozilla license without a source address,
since the recipient must learn where its source lies. The catalogue gives the address for the version that it names, and
a row with another version is refused. A Debian package is listed with its source package on Launchpad, and a crate
with its archive on crates.io (`source_address` in the stager's `manifest.json`). On Windows a shipped binary is a
`.dll`, `.exe` or `.pyd`, and names compare case-insensitively. On Linux it is any file with the ELF magic. A symbolic
link shares its target's notice.

The run writes two files to `--dest`:
- `THIRD-PARTY-NOTICES.txt`, the list people read;
- `third-party-inventory.json`, the same list for tools.

A text that is already installed is referenced in place. Any other text is copied to `<dest>/third-party/<id>/`, and
a rerun first empties that directory. `--dest` must be inside `--root`, and the tree must hold at least one project
binary and the project's license.

| Option | Meaning |
|---|---|
| `--manifest` | The inventory, below |
| `--root`, `--dest` | The installed tree, and the notices directory inside it |
| `--platform` | `linux` or `windows` |
| `--scope` | `native` (default) or `wheel`; the `linked` rows that apply |
| `--repo`, `--text-root NAME=DIR` | The text roots an inventory text names; `install` is `--root` |
| `--catalogue` | Another license catalogue, for tests |
| `--project`, `--project-license` | The list's title, and the project's license relative to `--root` |
| `--versions-env`, `--define KEY=VALUE` | The variables a `version_var` reads |
| `--dpkg`, `--dpkg-query`, `--search`, `--doc-root`, `--common-licenses` | The Debian lookup, off without `--dpkg` |
| `--cargo-stager` and its four `--cargo-*` options | Lists each crate the Rust static library links, through `stage-cargo-licenses.py` |

## The inventory

A version-1 JSON file:

```json
{
  "version": 1,
  "project_binaries": ["MyProduct.exe", "MyProduct.dll"],
  "components": [
    {"id": "zlib", "binaries": ["zlib1.dll", "libz.so.*"]},
    {"id": "fmt", "name": "{fmt}", "version_var": "FMT_VERSION", "spdx": "MIT", "url": "https://fmt.dev",
     "linked": ["native"], "texts": [{"root": "repo", "path": "packaging/texts/fmt/LICENSE"}]}
  ]
}
```

The first row takes its answers from [the native license catalogue](native-license-catalogue.md#take-a-component).
Write a full row only for a component that the catalogue lacks. A library that is linked into a shipped file, such as a
codec in FFmpeg's DLLs, is listed with that file and needs no row.

| Key | Meaning |
|---|---|
| `id` (required) | The row's key, and the component's id in the catalogue |
| `name`, `spdx` | The listed name and its license expression; give both, or neither to take them from the catalogue |
| `version` or `version_var` | A literal version, or the variable that pins it, so the list cannot drift from the build |
| `url`, `source`, `notice` | Shown as Homepage, Source and Notice |
| `binaries` | Name patterns of the shipped files this row covers; the first matching row wins |
| `texts` | `{root, path}` for one text, or `{root, tree}` to copy a whole directory with its layout; one list, or one per platform |
| `linked` | The scopes in which the component is linked statically into the project's binaries |
| `assets`, `asset_texts` | Data files the row covers, and the texts that must sit beside each one |

A row needs at least one text or a notice. Two rows with one `id` are refused.

## Tests

`linux/scripts/tests/test-third-party-notices.sh` runs the core and the tree reader over synthetic trees, and
`test-native-license-catalogue.sh` beside it does the same for the catalogue. The `packaging.notices-*` and
`packaging.licenses-*` recipes prove that their refusals bite. Each consumer's own suite proves its real inventory
against its real install layout.
