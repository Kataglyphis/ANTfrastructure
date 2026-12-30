<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The native license catalogue

`shared/licenses/native-components.json` answers for the native libraries that the family's packages ship: name,
license, project, copyright and license texts. Each answer names the upstream file it was read from. A repository's
own list keeps only which of its files belong to which component.

## Take a component

Write the component's `id` and your files, and leave the rest out. The tree reader
([Third-party notices](third-party-notices.md#the-tree-reader)) fills in name, license, version, addresses and texts:

```json
{"id": "zlib", "binaries": ["zlib1.dll", "libz.so.*"]}
```

A row may still give four things of its own:

- `version` or `version_var`, where the package knows its version better than the catalogue.
- `texts`, where the package carries the texts of the exact build, as ONNX Runtime's wheel does. They replace all of the
  catalogue's. Add `{"root": "catalogue", "path": "onnxruntime/LICENSE"}` for each text that the package lacks.
- `notice`, which is added to the catalogue's.
- `shipped_sources`, where today's images hold an older version than the recipe:
  `{"v1.31.1": {"linux": "https://…/v1.31.1"}}`. It answers for exactly that version, so it does nothing after the next image.

Every reader holds a row to the same rule and refuses the rest instead of guessing:

- an `id` that the catalogue lacks, in a row without a name of its own;
- a name, a license or an address of its own beside an `id` that the catalogue has;
- a `platforms` value that is no list of names, or a platform for which nobody has read the license files;
- a text whose bytes differ from its recorded hash, or a catalogue in which a value is missing.

A library that the catalogue lacks keeps a full row in the repository, with `id`, `name` and `spdx`. Move it here once
a second repository ships it. The tree reader does not touch the catalogue for an inventory that has only full rows.

**A library that is linked into another one** has no file of its own, so nobody would think of a row for it. FFmpeg's
libraries contain dav1d, libvpl, x264 and x265, GStreamer's vpx plugin contains libvpx, and the Python that uv installs
on Linux contains OpenSSL, SQLite and eleven more. The component's `holds` says so, and a package that ships such a file
gets the license and the texts of what is in it without a row. Write a row for the linked library only to give its
version or a notice. A text that the package already holds for it stays, because the image's source offer brings the
text of the exact build.

**A Python app** names its inventory in a `catalogue` row of `app.json`
([the app's file](python-app-bundles.md#the-consumers-side-packagingappjson)). Each row then needs `platforms`.
**Another reader** imports `Catalogue` from `linux/scripts/06-packaging/third_party_notices_catalogue.py`: `component()`
gives the answers, `notice()` the parts and the notice, `texts()` the files of a platform and `read()` a checked text.
Outside Python, this copies the texts of an inventory, JSON or TOML, into `<dest>/<id>/`:

```bash
python3 -I third_party/ANTfrastructure/linux/scripts/06-packaging/third_party_notices_catalogue.py \
  packaging/third-party-native.toml build/licenses --platform linux
```

## Check a repository

A repository whose rows come from the catalogue runs this check in its own suite. No answer and no text then comes
back as a copy:

```bash
python3 -I third_party/ANTfrastructure/linux/scripts/verify_native_licenses.py \
  packaging/third-party/components.json --texts packaging/third-party/texts
```

It holds every row to the readers' rule above. It also names each full row whose library the catalogue has under another
`id`, and each stored text that repeats a shared one. Leave `--texts` out when the repository stores no text.

The images' register, `docs/deps/deps.json`, takes its licenses from here too. An entry with a `component` needs no `spdx`.

## What a component says

| Key | Meaning |
|---|---|
| `id`, `name`, `spdx`, `url` | The key, the listed name, the license expression and the project's page |
| `source` | Where the project's source lies, when that is not `url` |
| `sources` | By platform, where the source of the shipped version lies, with the family's patches. Under a GNU or Mozilla license the readers refuse a component without it, and an address of another version |
| `copyright` | The holders that the texts name, without mail addresses |
| `parts` | Which part has which license, when the expression joins several, and the stored `texts` with the part's notice |
| `holds` | The components that are linked into this one's files, with the platforms and the file patterns |
| `notice` | What a package must say besides the texts, such as the license chosen where upstream offers two |
| `open` | A question that upstream's files do not settle |
| `evidence` | One entry per upstream file that was read |

An evidence entry names its `platforms`, the `version`, the file's `url` (with `member` inside an archive) and its
`sha256`. `archive_sha256` is that of the whole archive, where a pin holds it. It then lists the stored `texts` that the file stands for, or what the file `states`. A notice that stands
only in a source file is stored as those `lines` of it.

An entry describes the whole component as the family's packages ship it. A package may hold fewer parts. One without
GStreamer's rtsp plugin still gets that plugin's notice, and an arm64 build of FFmpeg is listed with the codecs that only
the x64 builds contain. The readers do not look into the files.

GStreamer's entry covers the released packages, not all plugins of the images. It does not name parts of goom, dvbsubenc,
the festival client, librfb and decklink, which no package has. Read their files before a package takes one of them.

| Platform | Which build |
|---|---|
| `linux` | Ubuntu's package in the family image, the image's own build, or the standalone Python that uv installs |
| `windows` | The Windows images' own build |
| `windows-python` | The library that CPython's Windows build brings along |
| `android` | The GStreamer SDK, the NDK or ONNX Runtime's Android build |
| `web` | The fallback fonts that a web build serves |

The texts lie in `shared/licenses/texts/<id>/`, byte for byte as upstream ships them. Where two versions have
different texts, each has a folder. `texts/standard/` holds the common licenses once. It also stands for an
upstream copy that differs only in its title, the FSF's address, the LGPL's old name, the sample names or a remark
after the terms; `sha256` is then still that of upstream's file.

A consumer may name a text by its path, for example to compare the `copyright` file of an Ubuntu library with the one in
its package. Look for the path in the family's repositories before you move or remove a text.

## How an answer is settled

1. Find the exact version that ships: `versions.env`, `tool-pins.env`, Ubuntu's package, GStreamer's wrap file or the
   SDK's manifest.
2. Read that version's license files and the headers of the files that are built. They decide, not the project's web
   page, a package index or another inventory.
3. Name each part under another license in `parts`, and join the expressions with `AND`. Store the part's own notice
   and name it in the part's `texts`. A GNU or Mozilla license needs the license's text instead.
   Leave out code that is not built and headers that only declare. If some platforms do not build a part, name in its
   description those that do. The suite asks for the notice on each platform that builds the part.
4. Look in the build scripts for libraries that are linked statically. Each needs its own entry, and a row in the
   `holds` of the component that contains it.
5. If upstream contradicts itself, take the narrower answer and describe the question in `open`.

`rg '"open"' shared/licenses/native-components.json` lists the open questions.

## When a pinned version moves

`pins` lists the version pins whose license files were read. When one of them changes in `versions.env` or
`tool-pins.env`, `linux/scripts/tests/test-native-license-catalogue.sh` fails and names it. Then:

1. For each evidence entry of that version, download the same file at the new version and compare its `sha256`.
2. If it is unchanged, update `version` and `url`. Update the address in `sources` too, and open it. Look at the page:
   status 200 can also be a sign-in page.
3. If it changed, read the difference. Store the new text, update its hash in `texts`, and correct `spdx`, `parts` and
   `copyright` where they changed.
4. For GStreamer, do the same for each library whose wrap file moved, and for the Rust crates that the plugins' new
   `Cargo.lock` names. Their entry lists the license files of the crates that the Apache License does not cover.
5. Update the value in `pins`, and run the suite again. It fails while a file from the pin's repository is still listed
   at another version.

The fallback fonts follow `fallback-fonts.lock` instead of a pin. When it moves, read the name table of one file of each
font and the font project's license. Then correct the entry here and the text that ANThology ships.

`UBUNTU_VERSION` stands for the distribution's libraries. Ubuntu's updates within one release keep a library's
license, so they need no new reading. `RUST_VERSION` is not in `pins`, because Renovate may move it by itself and
Rust's two texts have not changed with a release.
