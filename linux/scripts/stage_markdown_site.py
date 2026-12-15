#!/usr/bin/env python3
"""Stage a repository's Markdown as a Sphinx source tree in the family theme.

See docs/docs-site-structure.md#change-it-in-the-readme. The README becomes index.md, its documentation
table the start page's cards and the sidebar's order. docs/, the root's project pages and every
page those link to keep their path, and hidden toctrees group them for the sidebar.
Links keep working on the site: a link to a staged page stays relative, a link to any
other tracked file or directory becomes its GitHub URL, and a GitHub URL of a staged
page becomes relative. A link into a family submodule lands on that repository's docs
site when DocumANTation's family.json says the site publishes the page, else on GitHub.
A link to nothing is left alone, so Sphinx's -W reports it.
"""

from __future__ import annotations

import argparse
import json
import posixpath
import re
import shutil
import subprocess
import sys
from pathlib import Path

# Not pages: the hub's checkout, other submodules' mirrors, CI and editor config.
SKIP_PREFIXES = ("third_party/", ".github/", ".vscode/", "antfrastructure-tools/")
# The sidebar's last group, in this order, under names a reader knows.
TAIL = {"CHANGELOG.md": "Changelog", "BACKLOG.md": "Open work", "AGENTS.md": "Rules for agents"}
IMAGE_SUFFIXES = (".avif", ".gif", ".jpeg", ".jpg", ".png", ".svg", ".webp")
INLINE_LINK = re.compile(r"(\]\()(<[^>]+>|[^)\s]+)((?:\s+\"[^\"]*\")?\))")
REFERENCE_LINK = re.compile(r"^(\s{0,3}\[[^\]]+\]:\s*)(\S+)(.*)$")
HTML_H1 = re.compile(r"<h1>(.*?)</h1>", re.DOTALL)
MD_H1 = re.compile(r"^# \S")
HTML_IMAGE = re.compile(r'(<img\b[^>]*?\bsrc=")([^"]+)(")')
HEADING = re.compile(r"^#{1,6}\s+(.+?)\s*#*\s*$")
LINK = re.compile(r"\[((?:[^\[\]]|\[[^\]]*\])*)\]\((<[^>]+>|[^)\s]+)[^)]*\)")
DOCS_SECTION = re.compile(r"^## Documentation\n.*?(?=^## |\Z)", re.DOTALL | re.MULTILINE)
HEADER = re.compile(r"\s*<div[^>]*>.*?</div>", re.DOTALL)
TAGLINE = re.compile(r"<(h[2-6]|p)\b[^>]*>(.*?)</\1>", re.DOTALL)
# GitHub shows the generated badge table; on the site the sidebar and the header carry that.
BADGES = re.compile(r"<!-- readme-badges:start -->.*?<!-- readme-badges:end -->\n?", re.DOTALL)
# The family's sites, from the theme the site is built with: the hub's DocumANTation submodule.
FAMILY_JSON = (
    Path(__file__).resolve().parents[2]
    / "third_party/DocumANTation/sphinx-kataglyphis-theme/sphinx_kataglyphis/family.json"
)
GITHUB_REPO = re.compile(r"github\.com[:/]([^/]+/[^/]+?)(?:\.git)?/?$")
API_PAGE = "api/index.md"
FENCE = re.compile(r"^\s{0,3}(`{3,}|~{3,})")
SCHEME = re.compile(r"^[a-zA-Z][a-zA-Z0-9+.-]*:")


def tracked(root: Path) -> list[str]:
    """Every file git tracks at root, as repository paths."""
    out = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-z"], check=True, capture_output=True
    ).stdout
    return [p for p in out.decode().split("\0") if p]


def prose_lines(text: str) -> list[str]:
    """text's lines outside code fences."""
    out, fence = [], None
    for line in text.splitlines():
        match = FENCE.match(line)
        if fence:
            if match and match.group(1)[0] == fence[0] and len(match.group(1)) >= len(fence):
                fence = None
        elif match:
            fence = match.group(1)
        else:
            out.append(line)
    return out


def own_prefixes(repo: str, branch: str) -> tuple[str, ...]:
    """The GitHub URLs under which a repository's own files are linked."""
    return tuple(
        f"https://github.com/{repo}/{kind}/{ref}/"
        for kind in ("blob", "tree")
        for ref in dict.fromkeys((branch, "main", "master", "develop"))
    )


def linked_paths(root: Path, page: str, prefixes: tuple[str, ...]) -> list[str]:
    """The repository paths page links to, in the order it names them."""
    found = []
    for line in prose_lines((root / page).read_text(encoding="utf-8")):
        for match in LINK.finditer(line):
            link = match.group(2).strip("<>").partition("#")[0]
            prefix = next((p for p in prefixes if link.startswith(p)), "")
            if prefix:
                found.append(link[len(prefix) :])
            elif link and not link.startswith("/") and not SCHEME.match(link):
                found.append(posixpath.normpath(posixpath.join(posixpath.dirname(page), link)))
    return found


def pages_of(root: Path, files: list[str], prefixes: tuple[str, ...]) -> list[str]:
    """The pages to stage: README.md, the guides in the README's order, the rest by path, the tail.

    A guide is a page under docs/, or one the README or another guide links to. A Markdown file
    nobody links to, such as a vendored licence text, is no page.
    """
    known = {
        f
        for f in files
        if f.endswith(".md") and not f.startswith(SKIP_PREFIXES) and not f.startswith(".")
    }
    if "README.md" not in known:
        raise SystemExit("stage_markdown_site: no README.md at the repository root")
    links = {}
    queue = ["README.md", *sorted(f for f in known if f.startswith("docs/"))]
    while queue:
        page = queue.pop(0)
        if page not in links:
            links[page] = [p for p in linked_paths(root, page, prefixes) if p in known]
            queue += [p for p in links[page] if p not in TAIL]
    first = list(dict.fromkeys(p for p in links["README.md"] if p in links and p != "README.md"))
    rest = sorted(
        (p for p in links if p != "README.md" and p not in first),
        key=lambda p: (not p.startswith("docs/"), p),
    )
    return ["README.md", *first, *rest, *(t for t in TAIL if t in known)]


def site_page(site: dict, inner: str) -> str:
    """Where a repository's Markdown page lands on its own site; empty when the site lacks it."""
    pages = site.get("pages")
    if pages is None or not inner.endswith(".md") or not inner.startswith(pages):
        return ""
    page = inner[len(pages) :]
    # Which other pages a markdown site holds depends on its links, so only the sure ones are named.
    if pages == "" and not page.startswith("docs/") and page not in ("README.md", *TAIL):
        return ""
    return "index.html" if page in ("README.md", "index.md") else page[: -len(".md")] + ".html"


def family_sites(path: Path) -> dict[str, dict]:
    """The family's sites by GitHub repository, from family.json; empty without one."""
    if not path.is_file():
        return {}
    return {site["repo"]: site for site in json.loads(path.read_text(encoding="utf-8"))["sites"]}


def vendored_repos(root: Path) -> dict[str, str]:
    """Each GitHub submodule's path and owner/name, from .gitmodules."""
    if not (root / ".gitmodules").is_file():
        return {}
    out = subprocess.run(
        ["git", "-C", str(root), "config", "-f", ".gitmodules", "--get-regexp", r"\.(path|url)$"],
        # Exit 1 is "no match": a .gitmodules without a path or url entry.
        check=False,
        capture_output=True,
        text=True,
    ).stdout
    fields: dict[str, dict[str, str]] = {}
    for line in out.splitlines():
        key, _, value = line.partition(" ")
        name, _, field = key.rpartition(".")
        fields.setdefault(name, {})[field] = value
    found = {}
    for entry in fields.values():
        match = GITHUB_REPO.search(entry.get("url", ""))
        if match and entry.get("path"):
            found[entry["path"]] = match.group(1)
    return found


def site_path(page: str) -> str:
    """Where a page lands in the staged tree: the README is the root document."""
    return "index.md" if page == "README.md" else page


class Linker:
    """Rewrites one page's link targets so they resolve on the site."""

    def __init__(
        self,
        repo: str,
        branch: str,
        files: list[str],
        pages: list[str],
        vendored: dict[str, str] | None = None,
        sites: dict[str, dict] | None = None,
        root: Path | None = None,
    ) -> None:
        self.blob = f"https://github.com/{repo}/blob/{branch}/"
        self.tree = f"https://github.com/{repo}/tree/{branch}/"
        self.prefixes = own_prefixes(repo, branch)
        # Images outside images/ that a page shows or links: the stager copies them too.
        self.images: set[str] = set()
        # Those an HTML <img> shows: Sphinx copies none of them, so conf.py publishes them as they are.
        self.raw_images: set[str] = set()
        self.files = set(files)
        self.dirs = {posixpath.dirname(f) for f in files} | {
            "/".join(f.split("/")[: i + 1]) for f in files for i in range(f.count("/"))
        }
        self.pages = set(pages)
        owner = repo.split("/", 1)[0].lower()
        # Only the family's own submodules: another project's docs layout is unknown.
        self.vendored = {
            path: other
            for path, other in (vendored or {}).items()
            if other.split("/", 1)[0].lower() == owner
        }
        self.sites = {k.lower(): v for k, v in (sites or {}).items()}
        self.root = root

    def target(self, page: str, raw: str) -> str:
        """The rewritten target for a link written on page."""
        bracketed = raw.startswith("<") and raw.endswith(">")
        link = raw[1:-1] if bracketed else raw
        new = self._rewrite(page, link)
        return f"<{new}>" if bracketed else new

    def html_image(self, page: str, src: str) -> str:
        """src, noted for publishing when it is a tracked file."""
        path = posixpath.normpath(posixpath.join(posixpath.dirname(page), src))
        if path in self.files:
            self.raw_images.add(path)
        return src

    def _rewrite(self, page: str, link: str) -> str:
        for prefix in self.prefixes:
            if link.startswith(prefix):
                path, _, frag = link[len(prefix) :].partition("#")
                return self._relative(page, path, frag) if path in self.pages else link
        if not link or link.startswith(("#", "/")) or SCHEME.match(link):
            return link
        path, _, frag = link.partition("#")
        resolved = posixpath.normpath(posixpath.join(posixpath.dirname(page), path))
        if resolved == ".." or resolved.startswith("../"):
            return link
        return self._vendored(resolved, frag) or self._local(page, resolved, frag) or link

    def _vendored(self, resolved: str, frag: str) -> str:
        """A path inside a family submodule: its page on that repository's site, else its GitHub URL."""
        sub = next((p for p in self.vendored if resolved == p or resolved.startswith(p + "/")), "")
        if not sub:
            return ""
        repo, inner = self.vendored[sub], resolved[len(sub) + 1 :]
        root = self.root
        here = root / resolved if root else None
        # A checked-out submodule without the file is a broken link: left for Sphinx to report.
        if root and here and (root / sub / ".git").exists() and not here.exists():
            return ""
        anchor = f"#{frag}" if frag else ""
        site = self.sites.get(repo.lower(), {})
        published = site_page(site, inner) if site else ""
        if published:
            return f"{site['url']}{published}{anchor}"
        is_dir = here.is_dir() if here and here.exists() else not posixpath.splitext(inner)[1]
        kind = "tree" if is_dir else "blob"
        return f"https://github.com/{repo}/{kind}/develop/{inner}".rstrip("/") + anchor

    def _local(self, page: str, resolved: str, frag: str) -> str:
        """A repository path's site link or GitHub URL; empty when it names nothing tracked."""
        if resolved in self.pages:
            return self._relative(page, resolved, frag)
        if resolved in self.files and resolved.lower().endswith(IMAGE_SUFFIXES):
            self.images.add(resolved)
            return self._relative(page, resolved, frag, keep=True)
        anchor = f"#{frag}" if frag else ""
        if resolved in self.files:
            return f"{self.blob}{resolved}{anchor}"
        if resolved in self.dirs or resolved == ".":
            return f"{self.tree}{'' if resolved == '.' else resolved}{anchor}"
        return ""

    @staticmethod
    def _relative(page: str, path: str, frag: str, keep: bool = False) -> str:
        """path's staged location relative to page's, with its fragment."""
        dest = path if keep else site_path(path)
        rel = posixpath.relpath(dest, posixpath.dirname(site_path(page)) or ".")
        return f"{rel}#{frag}" if frag else rel


def titled(text: str, name: str) -> str:
    """The README as the start page: its title, its tagline as the hero, no logo, no badges.

    The family README's title is an HTML <h1> in its centred header, which Sphinx cannot see,
    so every ## section would become a page title. That <h1> becomes the Markdown H1 and the
    header's tagline the hero line. The header's logo goes: the sidebar shows the same one.
    """
    text = BADGES.sub("", text)
    if any(MD_H1.match(line) for line in prose_lines(text)):
        return text
    header = HEADER.match(text)
    block = header.group(0) if header else ""
    match = HTML_H1.search(block) or HTML_H1.search(text)
    if not match:
        return f"# {name}\n\n{text}"
    title = re.sub(r"<[^>]+>", "", match.group(1)).strip() or name
    if not (header and HTML_H1.search(block)):
        return f"# {title}\n\n" + (text[: match.start()] + text[match.end() :]).lstrip("\n")
    tagline = TAGLINE.search(HTML_H1.sub("", block))
    hero = re.sub(r"<[^>]+>", "", tagline.group(2)).strip() if tagline else ""
    rest = text[header.end() :].lstrip("\n")
    return f"# {title}\n\n" + (f'<p class="hero-section">{hero}</p>\n\n' if hero else "") + rest


def rewrite(text: str, page: str, linker: Linker) -> str:
    """page's text with every link outside a code fence rewritten."""
    out, fence = [], None
    for line in text.splitlines(keepends=True):
        match = FENCE.match(line)
        if fence:
            if match and match.group(1)[0] == fence[0] and len(match.group(1)) >= len(fence):
                fence = None
            out.append(line)
            continue
        if match:
            fence = match.group(1)
            out.append(line)
            continue
        line = INLINE_LINK.sub(
            lambda m: m.group(1) + linker.target(page, m.group(2)) + m.group(3), line
        )
        line = HTML_IMAGE.sub(
            lambda m: m.group(1) + linker.html_image(page, m.group(2)) + m.group(3), line
        )
        ref = REFERENCE_LINK.match(line.rstrip("\n"))
        if ref:
            ending = "\n" if line.endswith("\n") else ""
            line = ref.group(1) + linker.target(page, ref.group(2)) + ref.group(3) + ending
        out.append(line)
    return "".join(out)


def slug(heading: str) -> str:
    """GitHub's anchor for a heading."""
    text = re.sub(r"[^\w\- ]", "", plain(heading).lower())
    return text.strip().replace(" ", "-")


def plain(text: str) -> str:
    """text without its links, code marks, emphasis and tags."""
    text = re.sub(r"<[^>]+>", "", LINK.sub(r"\1", text))
    return text.replace("`", "").replace("**", "").strip()


def heading_at(text: str, frag: str) -> str:
    """The heading frag names in a page, its first heading without one; empty when there is none."""
    for line in prose_lines(text):
        match = HEADING.match(line)
        if match and (not frag or slug(match.group(1)) == frag):
            return plain(match.group(1))
    return ""


def card(title: str, href: str, body: str) -> str:
    """One card of the start page."""
    return f":::{{grid-item-card}} {title}\n:link: {href}\n:link-type: url\n\n{body}\n:::\n"


class StartPage:
    """The README as the site's start page."""

    def __init__(self, root: Path, linker: Linker, site_url: str, api: bool) -> None:
        self.root, self.linker, self.api = root, linker, api
        self.site_url = site_url.rstrip("/")

    def is_home(self, link: str) -> bool:
        """The link names this site's own start page."""
        return bool(self.site_url) and link.strip("<>").rstrip("/") == self.site_url

    def rows(self, section: str) -> list[tuple[str, str, str]]:
        """The documentation table's links as (topic, link text, link), without the header row."""
        found = []
        for line in section.splitlines():
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            if line.startswith("|") and len(cells) == 2:
                found += [(cells[0], m.group(1), m.group(2)) for m in LINK.finditer(cells[1])]
        return found

    def own_path(self, link: str) -> tuple[str, str]:
        """A README link's repository path, or the link itself when it leaves the repository; its anchor."""
        path, _, frag = link.strip("<>").partition("#")
        prefix = next((p for p in self.linker.prefixes if path.startswith(p)), "")
        own = bool(prefix) or not SCHEME.match(path)
        return (posixpath.normpath(path[len(prefix) :]) if own else path), frag

    def cards(self, section: str) -> str:
        """The documentation table as cards, one per page it names; links off the site stay a list."""
        cards: dict[str, list[str]] = {}
        more = []
        for topic, label, link in self.rows(section):
            path, frag = self.own_path(link)
            if self.is_home(path) or path in TAIL:
                continue
            if path not in self.linker.pages:
                more.append(f"- {topic}: [{plain(label)}]({self.linker.target('README.md', link)})")
                continue
            title = heading_at((self.root / path).read_text(encoding="utf-8"), frag)
            href = site_path(path)[: -len(".md")] + ".html" + (f"#{frag}" if frag else "")
            cards.setdefault(href, [title or plain(label)]).append(topic)
        if self.api:
            cards["api/index.html"] = ["API reference", "Every public type and function, from the source."]
        if not cards:
            return section
        body = "".join(
            card(title, href, ". ".join(t for t in topics if t.lower() != title.lower()))
            for href, (title, *topics) in cards.items()
        )
        listed = "\n" + "\n".join(more) + "\n" if more else ""
        return f"## Documentation\n\n::::{{grid}} 1 1 2 2\n:gutter: 3\n\n{body}::::\n{listed}\n"

    def render(self, text: str, name: str) -> str:
        """Title, tagline and introduction, then the cards, then the README's other sections."""
        text = titled(text, name)
        if self.site_url:
            home = rf"\*{{0,2}}\[[^\]]*\]\({re.escape(self.site_url)}/?\)\*{{0,2}}"
            head, sep, rest = text.partition("\n## ")
            head = re.sub(rf"(?m)^{home}\s*$\n?|{home} · | · {home}", "", head)
            text = head + sep + rest
        match = DOCS_SECTION.search(text)
        if match:
            rest = text[: match.start()] + text[match.end() :]
            at = rest.find("\n## ")
            at = len(rest) if at < 0 else at + 1
            text = rest[:at].rstrip("\n") + "\n\n" + self.cards(match.group(0)) + rest[at:]
        return rewrite(text, "README.md", self.linker)


def toctrees(pages: list[str], api: bool) -> str:
    """The sidebar: the guides, the API reference, then the project's own pages."""
    groups = [
        ("Guides", [site_path(p)[: -len(".md")] for p in pages if p not in TAIL]),
        ("Reference", [f"API reference <{API_PAGE[: -len('.md')]}>"] if api else []),
        ("Project", [f"{TAIL[p]} <{p[: -len('.md')]}>" for p in pages if p in TAIL]),
    ]
    return "".join(
        TOCTREE.format(caption=caption, entries="\n".join(entries))
        for caption, entries in groups
        if entries
    )


CONF = '''"""Written by ANTfrastructure's stage_markdown_site.py; edit the repository's Markdown, not this."""

from sphinx_kataglyphis import setup_theme

setup_theme(
    globals(),
    repository_url="https://github.com/{repo}",
    project_name="{name}",
    exclude_patterns=["_build", ".venv", "Thumbs.db", ".DS_Store", "{extra}"],
    myst_enable_extensions=["colon_fence", "deflist"],
    # A README that opens with H2 or H3 below its title is no error, nor is a fence in a language
    # Pygments lacks (slang, mermaid): it stays plain text.
    suppress_warnings=["myst.header", "misc.highlighting_failure"],
    html_extra_path=["{extra}"],
)
{logo}'''

# Published as it is: the images an HTML <img> shows.
EXTRA = "_published"

TOCTREE = """
```{{toctree}}
:hidden:
:caption: {caption}
:maxdepth: 1

{entries}
```
"""


def stage(
    root: Path,
    dest: Path,
    repo: str,
    branch: str,
    family: Path = FAMILY_JSON,
    api: bool = False,
) -> list[str]:
    """Write the Sphinx source tree for root into dest; returns the staged pages.

    api adds an "API reference" entry whose stub page the hub's API driver later replaces.
    """
    files = tracked(root)
    pages = pages_of(root, files, own_prefixes(repo, branch))
    if api and any(p.startswith("api/") for p in pages):
        raise SystemExit("stage_markdown_site: api/ is the API reference's; move the pages under it")
    sites = family_sites(family)
    linker = Linker(repo, branch, files, pages, vendored_repos(root), sites, root)
    start = StartPage(root, linker, sites.get(repo, {}).get("url", ""), api)
    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True)
    for page in pages:
        text = (root / page).read_text(encoding="utf-8")
        if page == "README.md":
            text = start.render(text, repo.rsplit("/", 1)[-1])
            text = text.rstrip("\n") + "\n" + toctrees(pages[1:], api)
        else:
            text = rewrite(text, page, linker)
        out = dest / site_path(page)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(text, encoding="utf-8")
    for f in files:
        if f.startswith("images/") or f in linker.images:
            (dest / f).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(root / f, dest / f)
    (dest / EXTRA).mkdir()
    for f in sorted(linker.raw_images):
        (dest / EXTRA / f).parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(root / f, dest / EXTRA / f)
    if api:
        (dest / API_PAGE).parent.mkdir(parents=True, exist_ok=True)
        (dest / API_PAGE).write_text(
            "# API reference\n\nThe hub's API driver replaces this page with the reference.\n",
            encoding="utf-8",
        )
    logo = next(
        (f for f in ("images/logo.svg", "images/logo.png") if f in files), ""
    )
    name = repo.rsplit("/", 1)[-1]
    (dest / "conf.py").write_text(
        CONF.format(
            repo=repo,
            name=name,
            extra=EXTRA,
            logo=f'\n# The repository\'s own logo.\nhtml_logo = "{logo}"\nhtml_favicon = html_logo\n' if logo else "",
        ),
        encoding="utf-8",
    )
    return pages


def repository_of(root: Path) -> str:
    """owner/name from the origin remote."""
    url = subprocess.run(
        ["git", "-C", str(root), "remote", "get-url", "origin"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()
    match = GITHUB_REPO.search(url)
    if not match:
        raise SystemExit(f"stage_markdown_site: origin {url!r} is no GitHub repository; pass --repository")
    return match.group(1)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("dest", type=Path, help="the Sphinx source tree to write (replaced)")
    parser.add_argument("--root", type=Path, default=Path("."), help="the repository (default .)")
    parser.add_argument("--repository", default="", help="owner/name (default: the origin remote)")
    parser.add_argument("--branch", default="develop", help="the branch GitHub links name")
    parser.add_argument(
        "--family", type=Path, default=FAMILY_JSON, help="family.json (default: the hub's theme)"
    )
    parser.add_argument("--api", action="store_true", help="add the API reference entry")
    args = parser.parse_args(argv)
    root = args.root.resolve()
    repo = args.repository or repository_of(root)
    pages = stage(root, args.dest.resolve(), repo, args.branch, args.family, args.api)
    print(f"stage_markdown_site: {len(pages)} page(s) of {repo} into {args.dest}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
