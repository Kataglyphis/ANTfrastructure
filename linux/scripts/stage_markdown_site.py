#!/usr/bin/env python3
"""Stage a repository's Markdown as a Sphinx source tree in the family theme.

See docs/docs-sites.md#the-markdown-builder. The README becomes index.md, every other
tracked Markdown page keeps its path, and a hidden toctree lists them for the sidebar.
Links keep working on the site: a link to a staged page stays relative, a link to any
other tracked file or directory becomes its GitHub URL, and a GitHub URL of a staged
page becomes relative. A link to nothing is left alone, so Sphinx's -W reports it.
"""

from __future__ import annotations

import argparse
import posixpath
import re
import shutil
import subprocess
import sys
from pathlib import Path

# Not pages: the hub's checkout, other submodules' mirrors, CI and editor config.
SKIP_PREFIXES = ("third_party/", ".github/", ".vscode/", "antfrastructure-tools/")
# Last in the sidebar, in this order; everything else sorts by path, docs/ first.
TAIL = ("CHANGELOG.md", "BACKLOG.md", "AGENTS.md")
INLINE_LINK = re.compile(r"(\]\()(<[^>]+>|[^)\s]+)((?:\s+\"[^\"]*\")?\))")
REFERENCE_LINK = re.compile(r"^(\s{0,3}\[[^\]]+\]:\s*)(\S+)(.*)$")
HTML_H1 = re.compile(r"<h1>(.*?)</h1>", re.DOTALL)
MD_H1 = re.compile(r"^# \S", re.MULTILINE)
HEADER = re.compile(r"\s*<div[^>]*>.*?</div>", re.DOTALL)
FENCE = re.compile(r"^\s{0,3}(`{3,}|~{3,})")
SCHEME = re.compile(r"^[a-zA-Z][a-zA-Z0-9+.-]*:")


def tracked(root: Path) -> list[str]:
    """Every file git tracks at root, as repository paths."""
    out = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-z"], check=True, capture_output=True
    ).stdout
    return [p for p in out.decode().split("\0") if p]


def pages_of(files: list[str]) -> list[str]:
    """The Markdown pages to stage: README.md first, then docs/, the rest, the tail."""
    pages = [
        f
        for f in files
        if f.endswith(".md") and not f.startswith(SKIP_PREFIXES) and not f.startswith(".")
    ]
    if "README.md" not in pages:
        raise SystemExit("stage_markdown_site: no README.md at the repository root")
    body = sorted(
        (p for p in pages if p != "README.md" and p not in TAIL),
        key=lambda p: (not p.startswith("docs/"), p),
    )
    return ["README.md", *body, *(t for t in TAIL if t in pages)]


def site_path(page: str) -> str:
    """Where a page lands in the staged tree: the README is the root document."""
    return "index.md" if page == "README.md" else page


class Linker:
    """Rewrites one page's link targets so they resolve on the site."""

    def __init__(self, repo: str, branch: str, files: list[str], pages: list[str]) -> None:
        self.blob = f"https://github.com/{repo}/blob/{branch}/"
        self.tree = f"https://github.com/{repo}/tree/{branch}/"
        self.prefixes = tuple(
            f"https://github.com/{repo}/{kind}/{ref}/"
            for kind in ("blob", "tree")
            for ref in (branch, "main", "master", "develop")
        )
        self.files = set(files)
        self.dirs = {posixpath.dirname(f) for f in files} | {
            "/".join(f.split("/")[: i + 1]) for f in files for i in range(f.count("/"))
        }
        self.pages = set(pages)

    def target(self, page: str, raw: str) -> str:
        """The rewritten target for a link written on page."""
        bracketed = raw.startswith("<") and raw.endswith(">")
        link = raw[1:-1] if bracketed else raw
        new = self._rewrite(page, link)
        return f"<{new}>" if bracketed else new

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
        return self._local(page, resolved, frag) or link

    def _local(self, page: str, resolved: str, frag: str) -> str:
        """A repository path's site link or GitHub URL; empty when it names nothing tracked."""
        if resolved in self.pages:
            return self._relative(page, resolved, frag)
        if resolved.startswith("images/") and resolved in self.files:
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
    """The README with a Markdown H1 first, which Sphinx takes as the page title.

    The family README's title is an HTML <h1> in its centred header, which Sphinx cannot see,
    so every ## section would become a page title. That <h1> moves out as the Markdown H1;
    the logo and tagline stay centred below it.
    """
    if MD_H1.search(text):
        return text
    match = HTML_H1.search(text)
    if not match:
        return f"# {name}\n\n{text}"
    title = re.sub(r"<[^>]+>", "", match.group(1)).strip() or name
    text = text[: match.start()] + text[match.end() :]
    # A blank line ends an HTML block, so the header's would split it into blocks with gaps between.
    header = HEADER.match(text)
    if header:
        text = re.sub(r"\n[ \t]*(?=\n)", "", header.group(0)) + text[header.end() :]
    return f"# {title}\n\n{text}"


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
        ref = REFERENCE_LINK.match(line.rstrip("\n"))
        if ref:
            ending = "\n" if line.endswith("\n") else ""
            line = ref.group(1) + linker.target(page, ref.group(2)) + ref.group(3) + ending
        out.append(line)
    return "".join(out)


CONF = '''"""Written by ANTfrastructure's stage_markdown_site.py; edit the repository's Markdown, not this."""

from sphinx_kataglyphis import setup_theme

setup_theme(
    globals(),
    repository_url="https://github.com/{repo}",
    project_name="{name}",
    exclude_patterns=["_build", ".venv", "Thumbs.db", ".DS_Store"],
    myst_enable_extensions=["colon_fence", "deflist"],
    # A page's first heading is its title; a README that opens with H2 or H3 below it is no error.
    suppress_warnings=["myst.header"],
)
{logo}'''

TOCTREE = """

```{{toctree}}
:hidden:
:maxdepth: 1

{entries}
```
"""


def stage(root: Path, dest: Path, repo: str, branch: str) -> list[str]:
    """Write the Sphinx source tree for root into dest; returns the staged pages."""
    files = tracked(root)
    pages = pages_of(files)
    linker = Linker(repo, branch, files, pages)
    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True)
    for page in pages:
        text = rewrite((root / page).read_text(encoding="utf-8"), page, linker)
        if page == "README.md":
            text = titled(text, repo.rsplit("/", 1)[-1])
            entries = "\n".join(site_path(p)[: -len(".md")] for p in pages[1:])
            text = text.rstrip("\n") + (TOCTREE.format(entries=entries) if entries else "\n")
        out = dest / site_path(page)
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(text, encoding="utf-8")
    for f in files:
        if f.startswith("images/"):
            (dest / f).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(root / f, dest / f)
    logo = next(
        (f for f in ("images/logo.svg", "images/logo.png") if f in files), ""
    )
    name = repo.rsplit("/", 1)[-1]
    (dest / "conf.py").write_text(
        CONF.format(
            repo=repo,
            name=name,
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
    match = re.search(r"github\.com[:/]([^/]+/[^/]+?)(?:\.git)?/?$", url)
    if not match:
        raise SystemExit(f"stage_markdown_site: origin {url!r} is no GitHub repository; pass --repository")
    return match.group(1)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("dest", type=Path, help="the Sphinx source tree to write (replaced)")
    parser.add_argument("--root", type=Path, default=Path("."), help="the repository (default .)")
    parser.add_argument("--repository", default="", help="owner/name (default: the origin remote)")
    parser.add_argument("--branch", default="develop", help="the branch GitHub links name")
    args = parser.parse_args(argv)
    root = args.root.resolve()
    repo = args.repository or repository_of(root)
    pages = stage(root, args.dest.resolve(), repo, args.branch)
    print(f"stage_markdown_site: {len(pages)} page(s) of {repo} into {args.dest}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
