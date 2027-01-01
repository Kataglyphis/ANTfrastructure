<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The structure of a docs site

Every family docs site has one layout, and its pages are written once, in the repository.
`linux/scripts/stage_markdown_site.py` writes the start page and the sidebar from the README, for two kinds
of repository:

- **Markdown only:** set `builder: markdown` in the [docs workflow](docs-sites.md#the-reusable-workflow).
  The repository needs no docs code.
- **Sphinx sources of its own**, for a C++ or Python API:
  [keep them, without an index page](#a-site-with-its-own-sphinx-sources).

## What a reader sees

1. The family menu on top, the repository's logo and the search at the left.
2. The start page: name, tagline and the first steps, introduction, then one card per guide, then the
   README's other sections. The theme adds
   [the buttons and the picture](https://github.com/Kataglyphis/DocumANTation/blob/develop/docs/docs-theme.md#a-start-page).
3. The sidebar in three groups: **Guides**, **Reference** (the API, when there is one) and
   **Project** (changelog, open work, rules for agents).

## Change it in the README

| To change | Edit |
|---|---|
| The title and the line under it | The `<h1>` and the tagline in the README's centred header |
| Where "Get started" leads | A page named `getting-started.md`, else the README's section "Quick start" |
| The picture beside the title | A picture in the README that links to the site's live demo |
| A card's text | The topic in the README's `## Documentation` table; "Scenes: how they load" on the page "Scenes" shows "How they load" |
| A card's title, and the guide's name in the sidebar | The first heading of the page; with an anchor in the link, that section's heading |
| The order of the cards and the guides | The order of the table's rows |

A row that links to another site becomes a list entry under the cards. The generated badge table,
the header's logo and links to the site itself stay on GitHub.

## Which pages are on the site

- The README, every page under `docs/`, and every Markdown page one of them links to.
- `CHANGELOG.md`, `BACKLOG.md` and `AGENTS.md`.
- Never `third_party/` or `.github/`. A Markdown file nobody links to, such as a licence text, stays off.

## A site with its own Sphinx sources

The build writes the start page beside the pages the repository tracks, so they keep their
addresses. `lib/docs-build.sh`, `ci_build_docs.sh` and the hub's `build-docs.sh` all do it.

1. Track no `index.rst` or `index.md`. A tracked one wins, and nothing is written.
2. Keep the generated files out of Git: `index.md`, `AGENTS.md`, `BACKLOG.md`, `CHANGELOG.md` and
   `_static/start/` in the Sphinx source directory.
3. Give every page a row in the README's table, and set `build_list = "README.md"` in
   `quality-report.toml`; the agents-drift gate then names a page without one.
4. Link a page the build writes, such as a C++ reference, by its address on the site. Its row
   becomes a card and an entry under **Reference**, as does a page with "API" in its title.

A page with `orphan: true` stays out of the sidebar. A source directory with an `INDEX.md` that
lists its pages in tables gets one sidebar group per heading, and **Archive** for the rest.

Doxygen's graphs need no script either: with `DOCS_BUILD_SVG_SOURCE_DIR` set, `lib/graphviz-page.py`
writes `graphviz_files.rst`, a page of every SVG.

## Links and images

- A link to a page of the site stays on the site, also when it is written as a GitHub URL.
- A link to another tracked file or directory becomes its GitHub URL on `develop`.
- A link into a family submodule lands on that repository's docs site. DocumANTation's
  `family.json` says which pages each site publishes; a page it does not name gets the GitHub URL.
- Every tracked image a page shows is published, wherever it lies.
- A link to nothing fails the build: Sphinx runs with `-W`.

## The API reference

`api: rustdoc` or `api: dartdoc` builds the reference with the hub's driver into the site's `api/`
and adds it to the cards and the sidebar:

1. `stage_markdown_site.py` writes a stub page at `api/index.md`. It refuses a repository with its
   own pages under `api/`.
2. `docs-site.sh` runs the driver after the Sphinx build and copies its output over the stub.
   rustdoc writes no `index.html`, so `api/` sends the reader to the root package's page, or to the
   first crate.
3. The link gate covers the whole site. The [sidebar check](docs-sites.md#the-sidebar-toggle-check)
   runs over the guides and, on its own, over `api/`.

## Build it locally

Run `bash third_party/ANTfrastructure/linux/scripts/build-markdown-site.sh` at the repository root
in the CI image, then open `.docs-markdown/html/index.html`. Keep `.docs-markdown/` in `.gitignore`.
With the API reference: `DOCS_BUILDER=markdown DOCS_API=dartdoc bash
third_party/ANTfrastructure/linux/scripts/docs-site.sh build`.

## A pull request's Markdown site

A pull request with `builder: markdown` and no `api` builds on the runner itself. Python, Sphinx and
the theme come from `versions.env` and `docs/uv.lock`; the sidebars are clicked in the runner's Chrome.
Pulling the image took 471 s in one OxidANT run, the build 20 s. A pull request publishes nothing: every
published site is still built in the image.
