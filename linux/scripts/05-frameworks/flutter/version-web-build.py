#!/usr/bin/env python3
"""Put a version into the address of every file a Flutter web build starts from; see linux/webserver/README.md#versioned-addresses-for-a-web-build."""

import hashlib
import re
import shutil
import sys
from pathlib import Path

FONT_LINE = '    fontFallbackBaseUrl: "fallback-fonts/",\n'
ENTRY = re.compile(r'("(?:mainWasmPath|jsSupportRuntimePath|mainJsPath)":")([^"?]+)(?:\?v=[0-9a-f]+)?(")')
REVALIDATE = """
# Added by version-web-build.py: no version in the address, so the browser asks again on every visit.
<IfModule mod_headers.c>
    <FilesMatch "(\\.(?!(js|mjs|wasm|css)$)[^.]+|^sqlite3\\.wasm|^NOTICES)$">
        Header set Cache-Control "no-cache"
    </FilesMatch>
</IfModule>
# Compress fonts and the app's text files; NOTICES has no extension. A compressed file's ETag never matches: the date decides.
<IfModule mod_deflate.c>
    AddOutputFilter DEFLATE ttf otf mjs json md csv txt
    <Files "NOTICES">
        SetOutputFilter DEFLATE
    </Files>
</IfModule>
FileETag None
"""
PAGE_LINK = re.compile(r'((?:src|href)=")([^":?]+\.(?:js|css|png))(?:\?v=[0-9a-f]+)?(")')


def versioned(web: Path, match: re.Match[str]) -> str:
    """The matched address with its file's hash appended."""
    before, name, after = match.groups()
    digest = hashlib.sha256((web / name).read_bytes()).hexdigest()[:12]
    return f"{before}{name}?v={digest}{after}"


def version_build(web: Path) -> None:
    """Rewrite the bootstrap first, since index.html carries the bootstrap's own hash."""
    bootstrap = web / "flutter_bootstrap.js"
    text = bootstrap.read_text(encoding="utf-8")
    revision = re.search(r'"engineRevision":"([0-9a-f]{12})', text)
    if revision is None or text.count(FONT_LINE) != 1:
        sys.exit(f"{bootstrap}: no engineRevision or no single fontFallbackBaseUrl line; a fresh build is expected")
    engine = f"canvaskit-{revision.group(1)}"
    text = re.sub(r' *canvasKitBaseUrl: "canvaskit-[0-9a-f]+/",\n', "", text)
    text = text.replace(FONT_LINE, f'{FONT_LINE}    canvasKitBaseUrl: "{engine}/",\n')
    text, entries = ENTRY.subn(lambda m: versioned(web, m), text)
    if entries == 0:
        sys.exit(f"{bootstrap}: names no main.dart file")
    for old in web.glob("canvaskit-*"):
        shutil.rmtree(old)
    shutil.copytree(web / "canvaskit", web / engine, ignore=shutil.ignore_patterns("*.symbols"))
    bootstrap.write_text(text, encoding="utf-8")

    index = web / "index.html"
    page, links = PAGE_LINK.subn(lambda m: versioned(web, m), index.read_text(encoding="utf-8"))
    if 'src="flutter_bootstrap.js?v=' not in page:
        sys.exit(f"{index}: does not load flutter_bootstrap.js")
    index.write_text(page, encoding="utf-8")
    htaccess = web / ".htaccess"
    rules = htaccess.read_text(encoding="utf-8")
    htaccess.write_text(rules.replace(REVALIDATE, "") + REVALIDATE, encoding="utf-8")
    print(f"versioned {entries} entry files, {links} page links and {engine}/")


if __name__ == "__main__":
    version_build(Path(sys.argv[1]))
