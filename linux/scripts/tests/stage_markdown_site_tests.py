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

```bash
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
            'lab/README.md': '# Lab\n',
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
            {'name': 'Hub', 'url': 'https://hub.example/', 'repo': 'Owner/Hub', 'pages': 'docs/'},
            {'name': 'Other', 'url': 'https://other.example/', 'repo': 'Owner/Other', 'pages': None},
        ]
        self.family.write_text(json.dumps({'sites': sites}), encoding='utf-8')
        self.pages = S.stage(self.root, self.dest, REPO, 'develop', self.family)
        self.index = (self.dest / 'index.md').read_text(encoding='utf-8')

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_readme_first_docs_next_the_tail_last_and_no_vendored_pages(self) -> None:
        self.assertEqual(self.pages, ['README.md', GUIDE, 'lab/README.md', 'CHANGELOG.md', 'AGENTS.md'])
        self.assertIn(':hidden:\n:maxdepth: 1\n\ndocs/guide\nlab/README\nCHANGELOG\nAGENTS\n```', self.index)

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
        self.assertTrue(self.index.startswith('# Thing\n\n<p class="hero-section">A calm tagline.</p>\n\nSee '))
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
        self.assertEqual(S.site_page(root, '.github/a.md'), '')
        self.assertEqual(S.site_page({'pages': f'{DOCS}/source/'}, f'{DOCS}/source/a.md'), 'a.html')
        self.assertEqual(S.site_page({'pages': 'docs/'}, 'docs/img.png'), '')

    def test_the_api_reference_joins_the_sidebar_before_the_tail(self) -> None:
        S.stage(self.root, self.dest, REPO, 'develop', self.family, api=True)
        index = (self.dest / 'index.md').read_text(encoding='utf-8')
        self.assertIn('docs/guide\nlab/README\nAPI reference <api/index>\nCHANGELOG\nAGENTS\n```', index)
        self.assertTrue((self.dest / 'api/index.md').is_file())

    def test_a_page_under_api_is_refused_with_the_api_reference(self) -> None:
        (self.root / 'api').mkdir()
        (self.root / 'api/notes.md').write_text('# Notes\n', encoding='utf-8')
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


if __name__ == '__main__':
    unittest.main()
