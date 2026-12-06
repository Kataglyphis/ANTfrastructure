#!/usr/bin/env python3
"""stage_markdown_site.py: which pages it stages, how it rewrites links and where the README's title goes."""

import importlib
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

  <h4>A tagline.</h4>
</div>

See [the guide]({GUIDE}#usage), [the license](LICENSE), [scripts](scripts/),
[on GitHub](https://github.com/Owner/Thing/blob/develop/{GUIDE}#usage) and [nowhere]({GONE}).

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
        }
        for name, text in files.items():
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding='utf-8')
        subprocess.run(['git', 'init', '-q', str(self.root)], check=True)
        subprocess.run(['git', '-C', str(self.root), 'add', '-A'], check=True)
        self.dest = Path(self.tmp.name) / 'site'
        self.pages = S.stage(self.root, self.dest, REPO, 'develop')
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

    def test_the_html_title_becomes_the_page_title_and_the_header_one_block(self) -> None:
        self.assertTrue(self.index.startswith('# Thing\n\n<div align="center">\n'))
        self.assertNotIn('<h1>', self.index)
        header = self.index[: self.index.index('</div>')]
        self.assertNotIn('\n\n', header.split('\n\n', 1)[1])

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
