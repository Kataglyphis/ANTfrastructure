#!/usr/bin/env python3
"""docs-family-menu.py <site> <repository url>: the docs theme's family menu on a site's dartdoc and rustdoc pages. See docs/docs-family-menu.md#how-an-api-page-gets-it"""

from __future__ import annotations

import importlib
import json
import re
import shutil
import sys
from pathlib import Path

HUB = Path(__file__).resolve().parents[3]
THEME = HUB / "third_party/DocumANTation/sphinx-kataglyphis-theme"
OUT = "kataglyphis-family"
# The menu's script replaces this with each page's way back to the site root.
ROOT = "%ROOT%"
DARK = 'html[data-theme="dark"]'
# dartdoc marks the body, rustdoc the html element; its ayu theme is dark too.
DARK_ANYWHERE = ':is(html[data-theme="dark"], html[data-theme="ayu"], body.dark-theme)'
GENERATORS = {
    "rustdoc": re.compile(r'<body class="rustdoc[ "]'),
    "dartdoc": re.compile(r"static-assets/docs\.dart\.js"),
}
BODY = re.compile(r"<body[^>]*>")

# Both generators size their layout to the window, so it starts below the bar instead of under it.
LAYOUT = """
.kg-family { box-sizing: border-box; height: 2.75rem; padding: 0; text-align: left; }
.kg-family *, .kg-family *::before { box-sizing: border-box; }
.kg-family__list li { margin: 0; padding: 0; list-style: none; }
.kg-family img { margin: 0; max-width: none; }
.kg-family details.kg-family__switch, .kg-family details.kg-family__switch summary { margin: 0; }
.kg-family .kg-family__home:hover, .kg-family .kg-family__site:hover { text-decoration: none; }
body.kg-dartdoc > .kg-family { flex: none; }
body.kg-rustdoc { padding-top: 2.75rem; }
body.kg-rustdoc > .kg-family { position: fixed; inset: 0 0 auto; }
html:has(body.kg-rustdoc) { scroll-padding-top: 3.25rem; }
body.kg-rustdoc > nav.sidebar { top: 2.75rem; height: calc(100vh - 2.75rem); }
body.kg-rustdoc > rustdoc-topbar { top: 2.75rem; }
@media (max-width: 700px) {
  html:has(body.kg-rustdoc) { scroll-padding-top: 6rem; }
  body.kg-rustdoc > nav.sidebar { top: calc(2.75rem + 45px); height: calc(100vh - 2.75rem - 45px); }
}
@media print { .kg-family { display: none; } body.kg-rustdoc { padding-top: 0; } }
"""


def between(text: str, start: str, end: str) -> str:
    """The text from one marker up to the next; a theme without them fails the build."""
    _, found, rest = text.partition(start)
    body, closed, _ = rest.partition(end)
    if not found or not closed:
        raise SystemExit(f"docs-family-menu: the theme's custom.css has no '{start}' ... '{end}'")
    return start + body


def fonts(package: Path, out: Path) -> str:
    """The theme's @font-face rules, their files copied to <out>; nothing when the theme ships no font."""
    sheet = package / "_static/css/fonts.css"
    if not sheet.is_file():
        return ""
    for font in (package / "_static/fonts").iterdir():
        shutil.copyfile(font, out / font.name)
    return sheet.read_text(encoding="utf-8").replace("../fonts/", "")


def stylesheet(package: Path) -> str:
    """The theme's own tokens and menu rules, for every generator's dark mode, plus LAYOUT."""
    css = (package / "_static/css/custom.css").read_text(encoding="utf-8")
    tokens = between(css, ":root {", "/* generated:brand-tokens:end */")
    rules = between(css, "/* -- The family menu", "/* -- The family line in the footer")
    return tokens + rules.replace(DARK, DARK_ANYWHERE) + LAYOUT


def menu_html(package: Path, repository_url: str, out: Path) -> str:
    """The theme's template with every path relative to ROOT; its logos go to <out>."""
    # Here, not above: a Sphinx site needs neither, and not every host that builds one has Jinja.
    import jinja2

    sys.path.insert(0, str(package.parent))
    family = importlib.import_module("sphinx_kataglyphis.family")

    data = family.menu(repository_url, "")
    for item in (data, *data["sites"]):
        shutil.copyfile(package / f"_static/{family.LOGO_DIR}/{item['logo']}.svg", out / f"{item['logo']}.svg")
        item["logo_src"] = f"{ROOT}{OUT}/{item['logo']}.svg"
    for site in data["sites"]:
        site["href"] = f"{ROOT}index.html" if site["current"] else site["url"]
    env = jinja2.Environment(loader=jinja2.FileSystemLoader(family.TEMPLATES_DIR), autoescape=True)
    return env.get_template("kataglyphis-family-bar.html").render(kataglyphis_family=data)


def script(package: Path, html: str) -> str:
    """Runs where its tag stands, before the page paints, so the bar never shifts the layout."""
    behaviour = (package / "_static/js/kataglyphis-family.js").read_text(encoding="utf-8")
    return (
        "(() => {\n  const tag = document.currentScript;\n"
        "  document.body.classList.add('kg-' + tag.dataset.generator);\n"
        f"  tag.insertAdjacentHTML('afterend', {json.dumps(html)}.replaceAll('{ROOT}', tag.dataset.root));\n"
        f"}})();\n{behaviour}"
    )


def add_to_page(page: Path, site: Path) -> bool:
    """The stylesheet and the script's tag into one generated page; any other page stays as it is."""
    text = page.read_text(encoding="utf-8")
    generator = next((name for name, mark in GENERATORS.items() if mark.search(text)), None)
    body = BODY.search(text)
    if generator is None or body is None or "</head>" not in text or f"{OUT}/menu.js" in text:
        return False
    root = "../" * len(page.relative_to(site).parent.parts)
    tag = f'<script src="{root}{OUT}/menu.js" data-root="{root}" data-generator="{generator}"></script>'
    text = text[: body.end()] + tag + text[body.end() :]
    link = f'<link rel="stylesheet" href="{root}{OUT}/menu.css">'
    page.write_text(text.replace("</head>", link + "</head>", 1), encoding="utf-8")
    return True


def main(site: Path, repository_url: str) -> None:
    package = THEME / "sphinx_kataglyphis"
    changed = sum([add_to_page(page, site) for page in sorted(site.rglob("*.html"))])
    if changed and not (package / "family.json").is_file():
        raise SystemExit(f"docs-family-menu: no family.json in {package}: check out the DocumANTation submodule")
    if changed:
        out = site / OUT
        out.mkdir(exist_ok=True)
        (out / "menu.js").write_text(script(package, menu_html(package, repository_url, out)), encoding="utf-8")
        (out / "menu.css").write_text(fonts(package, out) + stylesheet(package), encoding="utf-8")
    print(f"docs-family-menu: {changed} page(s) of {site}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit(__doc__)
    main(Path(sys.argv[1]), sys.argv[2])
