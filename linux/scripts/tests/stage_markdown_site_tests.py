#!/usr/bin/env python3
"""stage_markdown_site.py: which pages it stages, how it rewrites links and the README's start page."""

import importlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / 'linux/scripts'))
S = importlib.import_module('stage_markdown_site')
REPO = 'Owner/Thing'
# Built, so the hub's docs cross-reference gate does not read the fixture's pages as hub pages.
DOCS = 'docs'
GUIDE, GONE = f'{DOCS}/guide.md', f'{DOCS}/gone.md'
README = f'''<div align="center">
  <img src="images/logo.svg" width="200" />

  <h1>Thing</h1>

  <h4>A <em>calm</em> tagline.</h4>
</div>

<!-- readme-badges:start -->
<table><tr><td><img alt="Badge" src="https://img.example/b.svg"></td></tr></table>
<!-- readme-badges:end -->

See [the guide]({GUIDE}#usage), [the license](LICENSE), [scripts](scripts/),
[on GitHub](https://github.com/Owner/Thing/blob/develop/{GUIDE}#usage) and [nowhere]({GONE}).

Family: [hub page](third_party/Hub/docs/hub-guide.md#part), [hub readme](third_party/Hub/README.md),
[hub dir](third_party/Hub/scripts/), [other](third_party/Other/docs/x.md),
[foreign](third_party/Foreign/README.md).

[**Docs site**](https://thing.example/) · [Releases](https://github.com/Owner/Thing/releases)

## Highlights

<img alt="A lab" src="lab/photo.webp">

## Documentation

| Topic | Read |
| --- | --- |
| The lab | [lab](lab/README.md) |
| What to type | [guide](https://github.com/Owner/Thing/blob/develop/{GUIDE}#usage) |
| Rules | [AGENTS.md](AGENTS.md) |
| This site | [site](https://thing.example/) |
| The hub | [hub page](third_party/Hub/docs/hub-guide.md) |

## Quick start

```bash
# a comment, no title
cat [not a link](LICENSE)
```
'''


class StageTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name) / 'repo'
        files = {
            'README.md': README,
            GUIDE: '# Guide\n\nBack to the [README](../README.md); the [lab](../lab/README.md).\n\n## Usage\n',
            f'{DOCS}/a-first-by-name.md': '# A first\n\n![plot](../lab/plot.png)\n',
            'lab/README.md': '# Lab\n\n[notes](notes.md)\n',
            'lab/notes.md': '# Notes\n',
            'lab/photo.webp': 'photo\n',
            'lab/plot.png': 'plot\n',
            'licenses/unlinked.md': '# A licence text\n',
            'CHANGELOG.md': '# Changelog\n',
            'AGENTS.md': '# Agents\n',
            'LICENSE': 'MIT\n',
            'scripts/run.sh': 'true\n',
            'images/logo.svg': '<svg/>\n',
            'third_party/Hub/README.md': '# Hub\n',
            '.github/PULL_REQUEST_TEMPLATE.md': '# PR\n',
            '.gitmodules': ''.join(
                f'[submodule "{n}"]\n\tpath = third_party/{n}\n\turl = https://github.com/{o}/{n}.git\n'
                for o, n in (('Owner', 'Hub'), ('Owner', 'Other'), ('someone', 'Foreign'))
            ),
        }
        for name, text in files.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding='utf-8')
        subprocess.run(['git', 'init', '-q', str(self.root)], check=True)
        subprocess.run(['git', '-C', str(self.root), 'add', '-A'], check=True)
        self.dest = Path(self.tmp.name) / 'site'
        # A family of two sites: Hub publishes docs/, Other publishes nothing from Markdown.
        self.family = Path(self.tmp.name) / 'family.json'
        sites = [
            {'name': 'Thing', 'url': 'https://thing.example/', 'repo': REPO, 'pages': ''},
            {'name': 'Hub', 'url': 'https://hub.example/', 'repo': 'Owner/Hub', 'pages': 'docs/'},
            {'name': 'Other', 'url': 'https://other.example/', 'repo': 'Owner/Other', 'pages': None},
        ]
        self.family.write_text(json.dumps({'sites': sites}), encoding='utf-8')
        self.pages = S.stage(self.root, self.dest, REPO, 'develop', self.family)
        self.index = (self.dest / 'index.md').read_text(encoding='utf-8')

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_guides_in_the_readmes_order_the_tail_last_and_no_unlinked_or_vendored_page(self) -> None:
        first = f'{DOCS}/a-first-by-name.md'
        self.assertEqual(
            self.pages,
            ['README.md', GUIDE, 'lab/README.md', first, 'lab/notes.md', 'CHANGELOG.md', 'AGENTS.md'],
        )
        guides = ':caption: Guides\n:maxdepth: 1\n\ndocs/guide\nlab/README\ndocs/a-first-by-name\nlab/notes\n```'
        self.assertIn(guides, self.index)
        project = ':caption: Project\n:maxdepth: 1\n\nChangelog <CHANGELOG>\nRules for agents <AGENTS>\n```'
        self.assertIn(project, self.index)
        self.assertNotIn(':caption: Reference', self.index)

    def test_the_documentation_table_becomes_cards_before_the_other_sections(self) -> None:
        lab = '{grid-item-card} Lab\n:link: lab/README.html\n:link-type: url\n:link-alt: Lab\n\nThe lab\n'
        self.assertIn(lab, self.index)
        usage = '{grid-item-card} Usage\n:link: docs/guide.html#usage\n:link-type: url\n:link-alt: Usage\n\nWhat to type'
        self.assertIn(usage, self.index)
        self.assertIn('- The hub: [hub page](https://hub.example/hub-guide.html)', self.index)
        for gone in ('| Topic |', '- Rules', 'This site'):
            self.assertNotIn(gone, self.index)
        at = [self.index.index(h) for h in ('## Documentation', '## Highlights', '## Quick start')]
        self.assertEqual(at, sorted(at))

    def test_the_start_page_does_not_link_itself(self) -> None:
        self.assertNotIn('thing.example', self.index)
        self.assertIn('\n[Releases](', self.index)

    def test_a_topic_that_repeats_the_title_is_not_shown_twice(self) -> None:
        page = S.StartPage(self.root, S.Linker(REPO, 'develop', self.pages, self.pages), api=True)
        cards = page.cards('## Documentation\n\n| lab | [x](lab/README.md) |\n')
        self.assertIn('Lab\n:link: lab/README.html\n:link-type: url\n:link-alt: Lab\n```', cards)
        self.assertIn('{grid-item-card} API reference\n:link: api/index.html', cards)
        self.assertEqual(S.without_title('Scenes: how they load', 'Scenes'), 'How they load')
        self.assertEqual(S.without_title('Scenes and lights', 'Scenes'), 'Scenes and lights')

    def test_a_link_in_a_topic_stays_on_the_site(self) -> None:
        linker = S.Linker(REPO, 'develop', [*self.pages, 'LICENSE'], self.pages, base='lab/')
        row = '| See [notes](lab/notes.md#part) and [terms](LICENSE) | [x](lab/README.md) |\n'
        cards = S.StartPage(self.root, linker, api=False).cards('## Documentation\n\n' + row)
        terms = 'https://github.com/Owner/Thing/blob/develop/LICENSE'
        self.assertIn(f'See [notes](notes.md#part) and [terms]({terms})', cards)

    def test_shown_images_are_published_wherever_they_lie(self) -> None:
        self.assertTrue((self.dest / 'lab/plot.png').is_file())
        self.assertTrue((self.dest / S.EXTRA / 'lab/photo.webp').is_file())
        self.assertIn(f'html_extra_path=["{S.EXTRA}"]', (self.dest / 'conf.py').read_text(encoding='utf-8'))

    def test_links_stay_on_the_site_or_go_to_github(self) -> None:
        self.assertIn(f'[the guide]({GUIDE}#usage)', self.index)
        self.assertIn('[the license](https://github.com/Owner/Thing/blob/develop/LICENSE)', self.index)
        self.assertIn('[scripts](https://github.com/Owner/Thing/tree/develop/scripts)', self.index)
        self.assertIn(f'[on GitHub]({GUIDE}#usage)', self.index)

    def test_a_link_to_nothing_is_left_for_sphinx_to_report(self) -> None:
        self.assertIn(f'[nowhere]({GONE})', self.index)

    def test_code_fences_are_not_rewritten(self) -> None:
        self.assertIn('cat [not a link](LICENSE)', self.index)

    def test_a_link_to_the_readme_reaches_the_start_page(self) -> None:
        guide = (self.dest / GUIDE).read_text(encoding='utf-8')
        self.assertIn('[README](../index.md)', guide)
        self.assertIn('[lab](../lab/README.md)', guide)

    def test_the_start_page_is_the_title_and_the_tagline_without_logo_or_badges(self) -> None:
        hero = '```{rst-class} hero-section\nA calm tagline.\n```\n\n'
        self.assertTrue(self.index.startswith(f'# Thing\n\n{hero}See '))
        for gone in ('<h1>', '<img src="images/logo.svg"', 'readme-badges', 'img.example'):
            self.assertNotIn(gone, self.index)

    def test_a_readme_without_a_header_keeps_its_text(self) -> None:
        self.assertEqual(S.titled('<h1>T</h1>\n\nBody\n', 'x'), '# T\n\nBody\n')
        self.assertEqual(S.titled('Body\n', 'x'), '# x\n\nBody\n')

    def test_a_family_page_lands_on_its_site_else_on_github(self) -> None:
        self.assertIn('[hub page](https://hub.example/hub-guide.html#part)', self.index)
        self.assertIn('[hub readme](https://github.com/Owner/Hub/blob/develop/README.md)', self.index)
        self.assertIn('[hub dir](https://github.com/Owner/Hub/tree/develop/scripts)', self.index)
        self.assertIn('[other](https://github.com/Owner/Other/blob/develop/docs/x.md)', self.index)
        self.assertIn('[foreign](third_party/Foreign/README.md)', self.index)

    def test_without_family_json_a_family_page_goes_to_github(self) -> None:
        S.stage(self.root, self.dest, REPO, 'develop', Path(self.tmp.name) / 'none.json')
        index = (self.dest / 'index.md').read_text(encoding='utf-8')
        self.assertIn('[hub page](https://github.com/Owner/Hub/blob/develop/docs/hub-guide.md#part)', index)

    def test_where_a_site_publishes_a_page(self) -> None:
        root = {'pages': ''}
        self.assertEqual(S.site_page(root, 'README.md'), 'index.html')
        self.assertEqual(S.site_page(root, f'{DOCS}/a.md'), f'{DOCS}/a.html')
        self.assertEqual(S.site_page(root, 'lab/a.md'), '')
        self.assertEqual(S.site_page(root, '.github/a.md'), '')
        self.assertEqual(S.site_page({'pages': f'{DOCS}/source/'}, f'{DOCS}/source/a.md'), 'a.html')
        self.assertEqual(S.site_page({'pages': 'docs/'}, 'docs/img.png'), '')

    def test_the_api_reference_joins_the_sidebar_before_the_tail(self) -> None:
        S.stage(self.root, self.dest, REPO, 'develop', self.family, api=True)
        index = (self.dest / 'index.md').read_text(encoding='utf-8')
        entry = ':caption: Reference\n:maxdepth: 1\n\nAPI reference <api/index>\n```'
        self.assertLess(index.index(entry), index.index(':caption: Project'))
        self.assertTrue((self.dest / 'api/index.md').is_file())

    def test_a_page_under_api_is_refused_with_the_api_reference(self) -> None:
        (self.root / 'api').mkdir()
        (self.root / 'api/notes.md').write_text('# Notes\n', encoding='utf-8')
        (self.root / GUIDE).write_text('# Guide\n\n[notes](../api/notes.md)\n', encoding='utf-8')
        subprocess.run(['git', '-C', str(self.root), 'add', 'api/notes.md'], check=True)
        with self.assertRaises(SystemExit):
            S.stage(self.root, self.dest, REPO, 'develop', self.family, api=True)

    def test_a_markdown_title_is_kept(self) -> None:
        self.assertEqual(S.titled('# Own\n\n<h1>Other</h1>\n', 'x'), '# Own\n\n<h1>Other</h1>\n')

    def test_the_conf_names_the_repository_and_its_logo(self) -> None:
        conf = (self.dest / 'conf.py').read_text(encoding='utf-8')
        self.assertIn('repository_url="https://github.com/Owner/Thing"', conf)
        self.assertIn('project_name="Thing"', conf)
        self.assertIn('html_logo = "images/logo.svg"', conf)
        self.assertTrue((self.dest / 'images/logo.svg').is_file())


BESIDE_README = f'''<div align="center">
  <h1>Thing</h1>
  <h4>A tagline.</h4>
</div>

![plot](lab/plot.png) <img src="lab/photo.webp">

## Documentation

| Topic | Read |
| --- | --- |
| Second by name | [b](https://thing.example/b.html#the-part) |
| First by name | [a](https://github.com/Owner/Thing/blob/develop/{DOCS}/source/a.md) |
| Classes | [API reference](https://thing.example/api/root.html) |
'''


class BesideTests(unittest.TestCase):
    """A site with its own Sphinx sources: only the start page and the project pages are written."""

    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name).resolve() / 'repo'
        self.source = self.root / DOCS / 'source'
        self.family = Path(self.tmp.name) / 'family.json'
        site = {'name': 'Thing', 'url': 'https://thing.example/', 'repo': REPO, 'pages': f'{DOCS}/source/'}
        self.family.write_text(json.dumps({'sites': [site]}), encoding='utf-8')
        subprocess.run(['git', 'init', '-q', str(self.root)], check=True)
        self.add(
            {
                'README.md': BESIDE_README,
                'CHANGELOG.md': f'# Changelog\n\n[a]({DOCS}/source/a.md#x) [b]({DOCS}/source/b.rst#y)\n',
                f'{DOCS}/source/a.md': '# Page A\n',
                f'{DOCS}/source/b.rst': 'Page B\n======\n\nThe part\n--------\n',
                f'{DOCS}/source/c.rst': 'The API\n=======\n',
                f'{DOCS}/source/old.md': '---\norphan: true\n---\n\n# Moved\n',
                f'{DOCS}/source/_parts/x.md': '# A part\n',
                'lab/plot.png': 'plot\n',
                'lab/photo.webp': 'photo\n',
            }
        )

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def add(self, files: dict[str, str]) -> None:
        for name, text in files.items():
            (self.root / name).parent.mkdir(parents=True, exist_ok=True)
            (self.root / name).write_text(text, encoding='utf-8')
        subprocess.run(['git', '-C', str(self.root), 'add', '-A'], check=True)

    def index(self) -> str:
        S.stage_beside(self.root, self.source, REPO, 'develop', self.family)
        return (self.source / 'index.md').read_text(encoding='utf-8')

    def test_the_sidebar_follows_the_table_and_leaves_parts_and_orphans_out(self) -> None:
        index = self.index()
        self.assertIn(':caption: Guides\n:maxdepth: 1\n\nb\na\n```', index)
        self.assertIn(':caption: Reference\n:maxdepth: 1\n\nc\nAPI reference <api/root>\n```', index)
        self.assertIn(':caption: Project\n:maxdepth: 1\n\nChangelog <CHANGELOG>\n```', index)

    def test_cards_keep_the_sites_addresses(self) -> None:
        index = self.index()
        self.assertIn('{grid-item-card} The part\n:link: b.html#the-part\n', index)
        self.assertIn('{grid-item-card} Page A\n:link: a.html\n', index)
        self.assertIn('{grid-item-card} API reference\n:link: api/root.html\n', index)

    def test_project_pages_link_into_the_source_directory(self) -> None:
        self.index()
        text = (self.source / 'CHANGELOG.md').read_text(encoding='utf-8')
        self.assertIn('[a](a.md#x) [b](b.rst)', text)

    def test_the_changelog_shows_the_entries_that_still_wait(self) -> None:
        self.add({'CHANGELOG.md': '# Changelog\n\n## Unreleased\n\n## 1.0.0\n\n- Old.\n',
                  'changelog.d/2026-12-31-new.md': f'# New\n\n- See [a](../{DOCS}/source/a.md#x).\n'})
        self.index()
        text = (self.source / 'CHANGELOG.md').read_text(encoding='utf-8')
        self.assertIn('## Unreleased\n\n### New\n\n- See [a](a.md#x).\n\n## 1.0.0\n', text)

    def test_the_readmes_images_lie_where_the_theme_publishes_them(self) -> None:
        index = self.index()
        for name in ('plot.png', 'photo.webp'):
            self.assertIn(f'{S.BESIDE_IMAGES}/lab/{name}', index)
            self.assertTrue((self.source / S.BESIDE_IMAGES / 'lab' / name).is_file())

    def test_a_tracked_index_is_kept(self) -> None:
        self.add({f'{DOCS}/source/index.rst': 'Own\n===\n'})
        self.assertEqual(S.stage_beside(self.root, self.source, REPO, 'develop', self.family), [])
        self.assertFalse((self.source / 'index.md').exists())

    def test_a_tracked_project_page_is_never_overwritten(self) -> None:
        self.add({f'{DOCS}/source/CHANGELOG.md': '# Another\n'})
        with self.assertRaises(SystemExit):
            self.index()

    def test_an_index_page_groups_the_sidebar(self) -> None:
        listed = '# Map\n\n## One\n\n| x | [c](c.rst) |\n\n## Two\n\n| x | [a](a.md) [c](c.rst) |\n'
        self.add({f'{DOCS}/source/INDEX.md': listed})
        index = self.index()
        self.assertIn(':caption: One\n:maxdepth: 1\n\nINDEX\nc\n```', index)
        self.assertIn(':caption: Two\n:maxdepth: 1\n\na\n```', index)
        self.assertIn(':caption: Archive\n:maxdepth: 1\n\nb\n```', index)


if __name__ == '__main__':
    unittest.main()
