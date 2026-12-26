"""Renders docs/deps/deps.json for sync_versions.py and generate-website-licenses.py; a missing "var" raises before anything is written."""

from __future__ import annotations

from pathlib import Path

from strict_json import loads as strict_loads

REPO_ROOT = Path(__file__).resolve().parents[2]
DEPS_JSON_PATH = REPO_ROOT / "docs/deps/deps.json"
CATALOGUE_PATH = REPO_ROOT / "shared/licenses/native-components.json"


def load_deps_metadata() -> dict:
    """The register; an entry that names a `component` takes its spdx from the native license catalogue."""
    metadata = strict_loads(DEPS_JSON_PATH.read_text(encoding="utf-8"))
    catalogue = strict_loads(CATALOGUE_PATH.read_text(encoding="utf-8"))
    licenses = {component["id"]: component["spdx"] for component in catalogue["components"]}
    entries = [e for section in metadata["sections"] for sub in section["subsections"] for e in sub["entries"]]
    for entry in entries:
        if "component" not in entry:
            continue
        if "spdx" in entry or entry["component"] not in licenses:
            raise KeyError(f"deps.json entry {entry['name']!r}: give a component of shared/licenses/native-components.json or an spdx, not both")
        entry["spdx"] = licenses[entry["component"]]
    return metadata


def read_dependency_versions(versions_path: Path) -> dict[str, str]:
    """Image and host-tool pins used by the published inventory and SBOM."""
    paths = [versions_path]
    tool_pins = versions_path.with_name("tool-pins.env")
    if tool_pins.exists():
        paths.append(tool_pins)
    versions = {}
    for path in paths:
        for line in path.read_text(encoding="utf-8").splitlines():
            line = line.strip()
            if line and not line.startswith("#") and "=" in line:
                key, _, value = line.partition("=")
                versions[key.strip()] = value.strip()
    return versions


def resolve_dep_version(entry: dict, versions: dict[str, str]) -> str:
    var = entry.get("var")
    if var:
        if var not in versions:
            # A renamed key must not degrade silently on the published pages.
            raise KeyError(
                f"deps.json entry {entry.get('name')!r}: var {var!r} "
                f"not found in versions.env"
            )
        return versions[var]
    fixed = entry.get("version_fixed")
    if fixed:
        return fixed
    return "—"


def _resolve_ref(src: dict, versions: dict[str, str]) -> str:
    if src.get("ref_var"):
        return versions.get(src["ref_var"], "—")
    return src.get("ref", "—")


def render_obligations_lines() -> list[str]:
    """What the licences present in this tree require of the distributor."""
    import license_obligations as lo

    metadata = load_deps_metadata()
    present: dict[str, list[str]] = {}
    for section in metadata["sections"]:
        for subsection in section["subsections"]:
            for entry in subsection["entries"]:
                for ob in lo.obligations_for(entry["spdx"]):
                    present.setdefault(ob, []).append(entry["name"])

    order = [o for o in lo.DESCRIPTIONS if o in present]
    lines = ["", "## What these licences require", "",
             ("Every obligation below is triggered by at least one component actually shipped in "
              "an image on this page. This is a structured reading of the licence texts, not legal "
              "advice."), ""]
    for ob in order:
        lines.append(f"- **{ob}** — {lo.DESCRIPTIONS[ob]}")
    lines.append("")
    return lines


def _anchor(heading: str) -> str:
    """The GitHub-style anchor of a heading: lower case, punctuation dropped, spaces as hyphens."""
    kept = "".join(c for c in heading.lower() if c.isalnum() or c in " -_")
    return kept.replace(" ", "-")


def _source_lines(lines: list[str], url: str, ref: str, flags: str) -> None:
    """The source, revision and flags rows of one corresponding-source entry."""
    if url:
        lines.append(f"- **Source:** <{url}>")
    lines.append(f"- **Revision:** {ref}")
    if flags:
        lines.append(f"- **Build configuration:** `{flags}`")


def render_source_offer_lines(versions: dict[str, str]) -> list[str]:
    """Corresponding-source pointers for every copyleft component, generated from the build's own pins."""
    import license_obligations as lo

    metadata = load_deps_metadata()
    rows: list[tuple[str, dict, dict]] = []
    for section in metadata["sections"]:
        for subsection in section["subsections"]:
            for entry in subsection["entries"]:
                if lo.requires_source(entry["spdx"]) and entry.get("source"):
                    # Qualified by image: FFmpeg and GStreamer ship different patch sets per section.
                    label = f"{entry['name']} — {section['title']}"
                    rows.append((label, entry, entry["source"]))

    lines = ["", "## Corresponding source", "",
             ("The components below are copyleft-licensed, so their source must accompany the "
              "binaries. Each entry names the exact upstream and the revision this project builds, "
              "any patches applied on top, and — where the build configuration is what determines "
              "the licence — the flags used."), "",
             ("If a link ever fails to resolve, the obligation stands: request the corresponding "
              "source and it will be provided."), ""]
    seen: dict[tuple[str, str, str], str] = {}
    for name, entry, src in rows:
        ref = _resolve_ref(src, versions)
        url = src.get("url", "")
        lines.append(f"### {name}")
        lines.append("")
        # A component at the same revision and flags in a second image points at the first entry.
        key = (url, ref, src.get("build_flags", ""))
        if entry.get("component") and key in seen:
            same = "Licence, source, revision and build configuration" if key[2] else "Licence, source and revision"
            lines.append(f"- **{same}:** as [{seen[key]}](#{_anchor(seen[key])})")
        else:
            seen[key] = name
            lines.append(f"- **Licence:** {entry['spdx']}")
            _source_lines(lines, url, ref, src.get("build_flags", ""))
        if src.get("patches"):
            lines.append(f"- **Patches applied:** {', '.join(f'`{p}`' for p in src['patches'])}")
        if src.get("note"):
            lines.append(f"- {src['note']}")
        lines.append("")
    return lines


def render_modified_lines() -> list[str]:
    """Components patched before redistribution, which Apache-2.0 4(b) and the GPL family require stating."""
    metadata = load_deps_metadata()
    rows = [
        (f"{e['name']} — {s['title']}", e["modified"])
        for s in metadata["sections"] for sub in s["subsections"] for e in sub["entries"]
        if e.get("modified")
    ]
    if not rows:
        return []
    lines = ["", "## Modified components", "",
             ("This project patches the following upstreams before redistributing them. Both the "
              "Apache-2.0 and the GPL families require that modification be stated."), ""]
    for name, mod in rows:
        patches = ", ".join(f"`{p}`" for p in mod.get("patches", []))
        lines.append(f"- **{name}** — {mod.get('note', '')}"
                     + (f" Patches: {patches}." if patches else ""))
    lines.append("")
    lines.append("Each patch is in this repository at the path shown, and travels with the "
                 "corresponding source above.")
    lines.append("")
    return lines


def render_deps_table_lines(versions: dict[str, str]) -> list[str]:
    """The table body without markers, starting and ending with an empty line, which both callers rely on."""
    metadata = load_deps_metadata()
    lines: list[str] = []

    for section in metadata["sections"]:
        title = section["title"]
        tag = section.get("tag", "")
        heading = f"## {title}"
        if tag:
            heading += f" (`{tag}`)"
        lines.append("")
        lines.append(heading)
        lines.append("")

        for subsection in section["subsections"]:
            subtitle = subsection["title"]
            df = subsection.get("dockerfile", "")
            sub_heading = f"### {subtitle}"
            if df:
                sub_heading += f" (`{df}`)"
            lines.append(sub_heading)
            lines.append("")
            lines.append("| Software | Version | Repository | License |")
            lines.append("| --- | --- | --- | --- |")

            for entry in subsection["entries"]:
                name = entry["name"]
                ver = resolve_dep_version(entry, versions)
                url = entry.get("url", "")
                lic = entry.get("license", "")
                if url:
                    display = url.replace("https://", "").replace("http://", "").rstrip("/")
                    repo = f"[{display}]({url})"
                else:
                    repo = "—"
                lines.append(f"| {name} | {ver} | {repo} | {lic} |")

            lines.append("")

    return lines
