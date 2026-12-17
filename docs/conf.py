# Sphinx configuration: https://www.sphinx-doc.org/en/master/usage/configuration.html

import sys
from pathlib import Path

from sphinx.application import Sphinx

# The docs lock installs the DocumANTation theme editable from the pinned submodule.
from sphinx_kataglyphis import brand, setup_theme

# Project information

PROJECT = "ANTfrastructure"

# Author and copyright come from brand.json's identity; the URL is passed since a GitHub name may differ from the project name.
setup_theme(
    globals(),
    repository_url=f"{brand()['identity']['github_url']}/{PROJECT}",
    project_name=PROJECT,
    exclude_patterns=["_build", ".venv", "Thumbs.db", ".DS_Store"],
)

# The repository's own logo, in place of setup_theme()'s shared default.
html_logo = "../images/logo.svg"
html_favicon = html_logo



def setup(app: Sphinx) -> dict[str, bool]:
    """Fill each {derived:<name>} token with its measured value, so no pull request commits the number."""
    sys.path.insert(0, str(Path(__file__).resolve().parent / "scripts"))
    from doc_numbers import Values, render

    values = Values()

    def fill(_app: Sphinx, _docname: str, source: list[str]) -> None:
        source[0] = render(source[0], values)

    app.connect("source-read", fill)
    return {"parallel_read_safe": True}
