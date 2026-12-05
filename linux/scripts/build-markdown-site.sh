#!/usr/bin/env bash
# The markdown builder: a repository's README and Markdown pages as a site in the family theme. See docs/docs-sites.md#the-markdown-builder
set -euo pipefail

HUB="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# The repository root is the working directory, as for every docs-site.sh builder.
OUT="${MARKDOWN_SITE_DIR:-.docs-markdown}"
case "${OUT}" in
  /* | *..* | '') echo "ERROR: MARKDOWN_SITE_DIR must be a plain path inside the repository, got '${OUT}'" >&2; exit 1 ;;
esac

rm -rf "${OUT}"
python3 "${HUB}/linux/scripts/stage_markdown_site.py" "${OUT}/source" ${MARKDOWN_SITE_REPOSITORY:+--repository "${MARKDOWN_SITE_REPOSITORY}"}
DOCS_SOURCE_DIR="$(pwd)/${OUT}/source" DOCS_HTML_DIR="$(pwd)/${OUT}/html" bash "${HUB}/linux/scripts/build-docs.sh"
