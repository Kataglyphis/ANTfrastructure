#!/usr/bin/env python3
"""graphviz-page.py: graphviz_files.rst in the current Sphinx source directory, a page of every SVG in its _static/."""

from pathlib import Path

HEAD = """Include graphs
==============

Doxygen's include graph of each source file. Click a graph to open it alone.

.. raw:: html

"""


# What Doxygen appends to the name of each kind of graph; the longer suffix first.
KINDS = {
    "__dep__incl": "who includes it",
    "__incl": "what it includes",
    "__inherit__graph": "inheritance",
    "__coll__graph": "collaboration",
}


def title(stem: str) -> str:
    """The source file or class behind a graph: Doxygen writes a dot as _8, a slash as _2, an underscore twice."""
    suffix = next((s for s in KINDS if stem.endswith(s)), "")
    name = stem.removesuffix(suffix).replace("__", "\0").replace("_8", ".").replace("_2", "/").replace("\0", "_")
    return f"{name}: {KINDS[suffix]}" if suffix else name


def main() -> None:
    body = "".join(
        f'   <details><summary>{title(svg.stem)}</summary>'
        f'<a href="_static/{svg.name}"><img loading="lazy" src="_static/{svg.name}" alt="{title(svg.stem)}"></a></details>\n'
        for svg in sorted(Path("_static").glob("*.svg"))
    )
    Path("graphviz_files.rst").write_text(HEAD + (body or "   <p>This build has no graphs.</p>\n"), encoding="utf-8")


if __name__ == "__main__":
    main()
