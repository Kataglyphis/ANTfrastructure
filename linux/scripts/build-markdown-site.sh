#!/usr/bin/env bash
# The markdown builder: a repository's README and Markdown pages as a site in the family theme. See docs/docs-site-structure.md#build-it-locally
set -euo pipefail

HUB="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# Run at the repository root, as every docs-site.sh builder; its markdown site-dir is .docs-markdown/html.
OUT=.docs-markdown

rm -rf "${OUT}"
# DOCS_API (build-docs.yml's api input) adds the API reference entry; docs-site.sh builds the reference after this.
python3 "${HUB}/linux/scripts/stage_markdown_site.py" "${OUT}/source" ${MARKDOWN_SITE_REPOSITORY:+--repository "${MARKDOWN_SITE_REPOSITORY}"} \
  ${DOCS_API:+--api}
DOCS_SOURCE_DIR="$(pwd)/${OUT}/source" DOCS_HTML_DIR="$(pwd)/${OUT}/html" bash "${HUB}/linux/scripts/build-docs.sh"
