#!/usr/bin/env python3
"""Archive every changelog section dated on or before a cutoff, with original bytes and rebased relative links."""

from __future__ import annotations

import argparse
import collections
import datetime
import hashlib
import json
import posixpath
import re
from pathlib import Path

HEADING = re.compile(r'^## ', re.MULTILINE)
DATED = re.compile(r'## (\d{4}-\d\d-\d\d)\b')
LINKS = re.compile(r'(\]\()(<[^>]+>|[^()\s]+)')


def split_sections(text: str) -> tuple[str, list[str]]:
    """The preamble before the first `## ` heading, then each section up to the next one."""
    starts = [match.start() for match in HEADING.finditer(text)]
    if not starts:
        return text, []
    bounds = starts + [len(text)]
    return text[:starts[0]], [text[bounds[index]:bounds[index + 1]] for index in range(len(starts))]


def section_date(section: str) -> str | None:
    """A `## YYYY-MM-DD` section's date; a `## [x.y.z]` release section has none."""
    match = DATED.match(section)
    return match[1] if match else None


def dated(section: str) -> str:
    """The date of a section the archive takes; an undated one there is a bug."""
    date = section_date(section)
    if date is None:
        raise SystemExit(f'an undated section reached the archive: {section.splitlines()[0]}')
    return date


def archived(section: str, through: str) -> bool:
    # Undated sections stay: publish-github-release.sh reads the `## [x.y.z]` notes from the root file.
    date = section_date(section)
    return date is not None and date <= through


def rebase_links(section: str, changes: list[dict[str, str]]) -> str:
    def rebase(match: re.Match[str]) -> str:
        target = match[2]
        angle = target.startswith('<') and target.endswith('>')
        value = target[1:-1] if angle else target
        if value.startswith(('#', '/')) or re.match(r'^[A-Za-z][A-Za-z0-9+.-]*:', value):
            return match[0]
        filename, anchor_mark, anchor = value.partition('#')
        filename, query_mark, query = filename.partition('?')
        replacement = posixpath.relpath(filename, 'docs') + query_mark + query + anchor_mark + anchor
        if angle:
            replacement = '<' + replacement + '>'
        changes.append({'before': target, 'after': replacement})
        return match[1] + replacement
    return LINKS.sub(rebase, section)


def link_neutral(text: str) -> str:
    return LINKS.sub(lambda match: match[1] + '@TARGET', text)


def plan(text: str, through: str) -> dict:
    """The sections the root keeps, and those the archive takes: newest date first, stable within a date."""
    preamble, sections = split_sections(text)
    moved = [section for section in sections if archived(section, through)]
    if not moved:
        raise SystemExit(f'no section is dated on or before {through}')
    if max(map(dated, moved)) != through:
        raise SystemExit(f'no section is dated {through}: the archive is named after its newest date')
    ordered = sorted(moved, key=dated, reverse=True)
    changes: list[dict[str, str]] = []
    rebased = [rebase_links(section, changes) for section in ordered]
    return {'preamble': preamble, 'kept': [section for section in sections if not archived(section, through)],
            'moved': moved, 'ordered': ordered, 'rebased': rebased, 'changes': changes}


def join_sections(sections: list[str]) -> str:
    return ''.join(section.rstrip('\n') + '\n\n' for section in sections).rstrip('\n') + '\n'


def verify(original: str, root: str, archive_body: str, through: str) -> None:
    """Every original section is in the root or the archive, changed in link targets only; the archive runs newest first."""
    _, before = split_sections(original)
    _, after_root = split_sections(root)
    _, after_archive = split_sections(archive_body)
    want = collections.Counter(link_neutral(section).rstrip('\n') for section in before)
    have = collections.Counter(link_neutral(section).rstrip('\n') for section in after_root + after_archive)
    if want != have:
        lost = [section.splitlines()[0] for section in (want - have).elements()]
        gained = [section.splitlines()[0] for section in (have - want).elements()]
        raise SystemExit(f'section mismatch: lost {lost}, gained {gained}')
    if any(archived(section, through) for section in after_root):
        raise SystemExit(f'the root still holds a section dated on or before {through}')
    dates = [dated(section) for section in after_archive]
    if max(dates) > through or dates != sorted(dates, reverse=True):
        raise SystemExit(f'the archive is not ordered newest date first: {dates}')


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', required=True, type=Path)
    parser.add_argument('--through', required=True)
    parser.add_argument('--receipt', required=True, type=Path)
    args = parser.parse_args()
    root = args.source.resolve(strict=True)
    datetime.date.fromisoformat(args.through)
    path = root / 'CHANGELOG.md'
    if any((root / 'changelog.d').glob('*.md')):
        raise SystemExit('changelog.d still holds entries: python3 docs/scripts/changelog_entries.py join')
    text = path.read_text()
    cut = plan(text, args.through)
    archive = root / 'docs' / ('changelog-archive-' + args.through + '.md')
    original = args.receipt.with_name('changelog-moved-original.md')
    for existing in (args.receipt, archive, original):
        if existing.exists():
            raise SystemExit(f'{existing} exists')
    dates = collections.Counter(map(dated, cut['ordered']))
    first = min(dates)
    label = args.through if first == args.through else first + ' … ' + args.through
    preamble = cut['preamble']
    previous = re.search(r'^> \[`([^`]+)`\]\(([^)]+)\)', preamble, re.MULTILINE)
    if not previous:
        raise SystemExit('the preamble names no earlier archive')
    preamble = preamble[:previous.start()] + f'> [`{label}`](docs/{archive.name}) ·\n' + preamble[previous.start():]
    root_text = (preamble + ''.join(cut['kept'])).rstrip() + '\n'
    archive_body = join_sections(cut['rebased'])
    verify(text, root_text, archive_body, args.through)
    header = f'''<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Changelog archive — {label}

Entries moved from the root `CHANGELOG.md` on {datetime.datetime.now(datetime.UTC).date()}: every section dated
on or before {args.through}, newest date first. Original text is preserved; relative links are rebased to this directory.
The preceding history is in [the {previous[1]} archive]({Path(previous[2]).name}).

'''
    moved_original = ''.join(cut['moved'])
    original.write_text(moved_original)
    archive.write_text(header + archive_body)
    path.write_text(root_text)
    verify(text, path.read_text(), archive.read_text()[len(header):], args.through)
    record = {'status': 'archived-dates-through-cutoff-relative-links-only', 'archive': str(archive), 'through': args.through,
              'moved_entry_dates': dict(dates), 'moved_entries': sum(dates.values()), 'kept_sections': len(cut['kept']),
              'nonlink_bytes_preserved': True, 'original_moved_text': str(original),
              'original_sha256': hashlib.sha256(moved_original.encode()).hexdigest(),
              'rebased_sha256': hashlib.sha256(archive_body.encode()).hexdigest(), 'rebased_links': cut['changes'],
              'remaining_root_lines': len(root_text.splitlines()), 'source_entries_deleted': False}
    args.receipt.write_text(json.dumps(record, indent=2) + '\n')
    print(json.dumps({key: record[key] for key in ['status', 'archive', 'moved_entries', 'kept_sections', 'remaining_root_lines']}))


if __name__ == '__main__':
    main()
