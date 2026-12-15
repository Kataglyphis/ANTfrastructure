<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The structure of a docs site

Every family docs site has one layout, and its pages are written once, in the repository. A
repository without Sphinx sources of its own sets `builder: markdown` in its
[docs workflow](docs-sites.md#the-reusable-workflow) and needs no docs code.
`linux/scripts/stage_markdown_site.py` writes the start page and the sidebar from the README.

## What a reader sees

1. The family menu on top, the repository's logo and the search at the left.
2. The start page: name, tagline, introduction, then one card per guide, then the README's other
   sections.
3. The sidebar in three groups: **Guides**, **Reference** (the API, when there is one) and
   **Project** (changelog, open work, rules for agents).

## Change it in the README

| To change | Edit |
|---|---|
| The title and the line under it | The `<h1>` and the tagline in the README's centred header |
| A card's text | The topic in the README's `## Documentation` table |
| A card's title, and the guide's name in the sidebar | The first heading of the page; with an anchor in the link, that section's heading |
| The order of the cards and the guides | The order of the table's rows |

A row that links to another site becomes a list entry under the cards. The generated badge table,
the header's logo and links to the site itself stay on GitHub.

## Which pages are on the site

- The README, every page under `docs/`, and every Markdown page one of them links to.
- `CHANGELOG.md`, `BACKLOG.md` and `AGENTS.md`.
- Never `third_party/` or `.github/`. A Markdown file nobody links to, such as a licence text, stays off.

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
