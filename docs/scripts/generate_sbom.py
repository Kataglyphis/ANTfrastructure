#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
"""Emit the curated SPDX 2.3 SBOM (docs/sbom.md § Why there are two halves); stdlib only, so hooks and CI install nothing."""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import license_obligations as lo
from deps_table import (
    CATALOGUE_PATH,
    load_deps_metadata,
    read_dependency_versions,
    resolve_dep_version,
)
from strict_json import loads as strict_loads

REPO_ROOT = Path(__file__).resolve().parents[2]
VERSIONS_ENV = REPO_ROOT / "linux/scripts/01-core/versions.env"
OUT_DIR = REPO_ROOT / "docs/deps"
OUT_FILE = OUT_DIR / "sbom-curated.spdx.json"

SPDX_VERSION = "SPDX-2.3"
DOC_NAME = "ANTfrastructure-curated"

LICENSE_REF = re.compile(r"LicenseRef-[\w.-]+")
# The texts of license_obligations.py's two coarse buckets.
EXTRACTED = {
    "LicenseRef-Proprietary-EULA": (
        "Proprietary vendor EULA (NVIDIA CUDA/cuDNN/TensorRT, Microsoft Visual Studio Build "
        "Tools and Windows base images). Redistribution is governed by the vendor's terms, "
        "not by an open-source grant."
    ),
    "LicenseRef-Distro-Bundle": (
        "A distribution or tool bundle comprising many packages under many licences (an Ubuntu "
        "base image, a TeX Live installation, a scoop tool set). Per-package licence texts "
        "travel inside the image itself; this id marks the bundle rather than asserting a "
        "single licence over it."
    ),
}


def license_texts(packages: list[dict]) -> dict[str, str]:
    """SPDX wants the text of each id outside its list: a bucket's from above, or a library's from the native license catalogue."""
    used = {ident for package in packages for ident in LICENSE_REF.findall(package["licenseDeclared"])}
    components = strict_loads(CATALOGUE_PATH.read_text(encoding="utf-8"))["components"]
    stored = {ident: part["texts"] for component in components for part in component.get("parts", [])
              for ident in used.intersection(LICENSE_REF.findall(part["spdx"]))}
    texts = EXTRACTED | {ident: "\n".join((CATALOGUE_PATH.parent / "texts" / path).read_text(encoding="utf-8") for path in paths)
                         for ident, paths in stored.items()}
    if used - set(texts):
        raise KeyError(f"no text for {', '.join(sorted(used - set(texts)))}: add it to EXTRACTED or to a part in {CATALOGUE_PATH.name}")
    return {ident: texts[ident] for ident in sorted(used)}


def parse_versions_env() -> dict[str, str]:
    return read_dependency_versions(VERSIONS_ENV)


def spdx_id(*parts: str) -> str:
    """SPDXID must match [a-zA-Z0-9.-]+ -- component names here do not."""
    raw = "-".join(parts)
    slug = re.sub(r"[^A-Za-z0-9.-]+", "-", raw).strip("-")
    # Names collide once punctuation is stripped, so a digest of the raw string keeps each SPDXID unique.
    digest = hashlib.sha256(raw.encode("utf-8")).hexdigest()[:8]
    return f"SPDXRef-Package-{slug[:60]}-{digest}"


def _license_notes(entry: dict, src: dict, spdx_expr: str, versions: dict[str, str]) -> list[str]:
    notes: list[str] = []
    obligations = lo.obligations_for(spdx_expr)
    notes.append("Obligations: " + ", ".join(obligations) if obligations else
                 "Obligations: none")
    if lo.requires_source(spdx_expr):
        ref = src.get("ref") or versions.get(src.get("ref_var", ""), "")
        notes.append(
            "Corresponding source required. Upstream: "
            f"{src.get('url', 'NOASSERTION')}"
            + (f" at {ref}" if ref else "")
        )
        if src.get("build_flags"):
            notes.append(f"Build configuration: {src['build_flags']}")
    if src.get("patches"):
        notes.append("Patched in this repository: " + ", ".join(src["patches"]))
    if entry.get("modified"):
        notes.append("MODIFIED before redistribution: "
                     + entry["modified"].get("note", ""))
    return notes


def _package(section: dict, subsection: dict, entry: dict, versions: dict[str, str]) -> dict:
    name = entry["name"]
    version = resolve_dep_version(entry, versions)
    spdx_expr = entry["spdx"]
    src = entry.get("source") or {}
    download = src.get("url") or entry.get("url") or "NOASSERTION"

    pkg = {
        "SPDXID": spdx_id(section["title"], name),
        "name": name,
        "versionInfo": version if version != "—" else "NOASSERTION",
        "downloadLocation": download,
        "filesAnalyzed": False,
        "supplier": "NOASSERTION",
        "licenseDeclared": spdx_expr,
        "licenseConcluded": spdx_expr,
        "copyrightText": "NOASSERTION",
        "comment": (
            f"Image section: {section['title']} / {subsection['title']}"
            + (f" ({subsection['dockerfile']})" if subsection.get("dockerfile") else "")
        ),
    }
    pkg["licenseComments"] = " | ".join(_license_notes(entry, src, spdx_expr, versions))
    return pkg


def build_document(versions: dict[str, str]) -> dict:
    metadata = load_deps_metadata()
    packages: list[dict] = []
    relationships: list[dict] = []

    for section in metadata["sections"]:
        for subsection in section["subsections"]:
            for entry in subsection["entries"]:
                pkg = _package(section, subsection, entry, versions)
                packages.append(pkg)
                relationships.append({
                    "spdxElementId": "SPDXRef-DOCUMENT",
                    "relationshipType": "DESCRIBES",
                    "relatedSpdxElement": pkg["SPDXID"],
                })

    return {
        "spdxVersion": SPDX_VERSION,
        "dataLicense": "CC0-1.0",
        "SPDXID": "SPDXRef-DOCUMENT",
        "name": DOC_NAME,
        # No timestamp or random namespace: the document must be byte-reproducible for --check.
        "documentNamespace": (
            "https://github.com/Kataglyphis/ANTfrastructure/spdx/curated"
        ),
        "creationInfo": {
            "created": "1970-01-01T00:00:00Z",
            "creators": [
                "Tool: docs/scripts/generate_sbom.py",
                "Organization: Kataglyphis",
            ],
            "comment": (
                "CURATED half of the inventory: components built from source, which an image "
                "scanner cannot see because they carry no package metadata. The scanner half "
                "is produced by .github/workflows/sbom.yml. The fixed timestamp keeps this "
                "document reproducible so it can be gated in CI."
            ),
        },
        "hasExtractedLicensingInfos": [
            {"licenseId": lid, "extractedText": text, "name": lid}
            for lid, text in license_texts(packages).items()
        ],
        "packages": packages,
        "relationships": relationships,
    }


def render(doc: dict) -> str:
    return json.dumps(doc, indent=2, ensure_ascii=False, sort_keys=False) + "\n"


def main() -> int:
    ap = argparse.ArgumentParser(description="Emit the curated SPDX SBOM.")
    ap.add_argument("--write", action="store_true")
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--stdout", action="store_true")
    args = ap.parse_args()

    content = render(build_document(parse_versions_env()))

    if args.stdout:
        # Windows text streams would turn LF into CRLF and break byte-for-byte comparisons.
        sys.stdout.buffer.write(content.encode("utf-8"))
        return 0
    if args.write:
        OUT_DIR.mkdir(parents=True, exist_ok=True)
        OUT_FILE.write_text(content, encoding="utf-8", newline="\n")
        pkgs = len(json.loads(content)["packages"])
        print(f"Written: {OUT_FILE.relative_to(REPO_ROOT)} ({pkgs} packages)")
        return 0

    # Default is --check, matching the other generators in this directory.
    if OUT_FILE.exists() and OUT_FILE.read_text(encoding="utf-8") == content:
        print(f"Curated SBOM is up to date ({len(json.loads(content)['packages'])} packages).")
        return 0
    print("Curated SBOM is out of date.", file=sys.stderr)
    print("Run: python docs/scripts/generate_sbom.py --write", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
