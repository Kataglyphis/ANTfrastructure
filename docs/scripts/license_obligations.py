#!/usr/bin/env python3
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
"""What each licence in deps.json obliges the distributor to do, keyed by SPDX id; an unmapped licence fails. Not legal advice."""

from __future__ import annotations

import re

# Obligation codes: each is one thing the distributor must do.

KEEP_NOTICE = "keep-notice"
INCLUDE_TEXT = "include-text"
STATE_CHANGES = "state-changes"
NOTICE_FILE = "notice-file"
OFFER_SOURCE = "offer-source"
ALLOW_RELINK = "allow-relink"
NETWORK_SOURCE = "network-source"
SAME_LICENCE = "same-licence"
EULA_REVIEW = "eula-review"

DESCRIPTIONS: dict[str, str] = {
    KEEP_NOTICE: "Reproduce the upstream copyright notice with the distributed binary.",
    INCLUDE_TEXT: "Ship the full licence text alongside the binary.",
    STATE_CHANGES: "Mark modified files as changed, and say what was changed.",
    NOTICE_FILE: "Propagate the upstream NOTICE file if one exists.",
    OFFER_SOURCE: (
        "Provide the complete corresponding source, or a written offer valid for "
        "three years. Publishing the binary without either is the obligation most "
        "often missed."
    ),
    ALLOW_RELINK: (
        "Let the recipient replace the library and relink. Shipping it as a shared "
        "object, as this project does, satisfies the mechanism; the notice and text "
        "are still required."
    ),
    NETWORK_SOURCE: (
        "AGPL section 13: users interacting with the software OVER A NETWORK must be "
        "offered its source. This reaches further than the GPL and is worth checking "
        "against how the component is actually exposed."
    ),
    SAME_LICENCE: "Derivative works of this component must carry the same licence.",
    EULA_REVIEW: (
        "Proprietary terms. Redistribution is NOT automatically granted -- the vendor "
        "EULA decides whether this component may ship in a published image at all. "
        "This is a legal question, not a documentation one."
    ),
}

# SPDX id -> obligations; OFFER_SOURCE marks the families the generator gates a source pointer on.

OBLIGATIONS: dict[str, tuple[str, ...]] = {
    # Permissive
    "MIT": (KEEP_NOTICE, INCLUDE_TEXT),
    "BSD-2-Clause": (KEEP_NOTICE, INCLUDE_TEXT),
    "BSD-3-Clause": (KEEP_NOTICE, INCLUDE_TEXT),
    "BSD-3-Clause-Clear": (KEEP_NOTICE, INCLUDE_TEXT),
    "ISC": (KEEP_NOTICE, INCLUDE_TEXT),
    "Unicode-3.0": (KEEP_NOTICE, INCLUDE_TEXT),
    "CDLA-Permissive-2.0": (KEEP_NOTICE, INCLUDE_TEXT),
    "Zlib": (KEEP_NOTICE, INCLUDE_TEXT),
    "ZPL-2.1": (KEEP_NOTICE, INCLUDE_TEXT),
    "BSD-1-Clause": (KEEP_NOTICE, INCLUDE_TEXT),
    "BSD-Source-Code": (KEEP_NOTICE, INCLUDE_TEXT),
    "BSD-2-Clause-Views": (KEEP_NOTICE, INCLUDE_TEXT),
    "BSD-2-Clause-Patent": (KEEP_NOTICE, INCLUDE_TEXT),
    "BSD-3-Clause-Open-MPI": (KEEP_NOTICE, INCLUDE_TEXT),
    "HPND": (KEEP_NOTICE, INCLUDE_TEXT),
    "IJG": (KEEP_NOTICE, INCLUDE_TEXT),
    "IJG-short": (KEEP_NOTICE, INCLUDE_TEXT),
    "MIT-0": (KEEP_NOTICE, INCLUDE_TEXT),
    "MIT-Modern-Variant": (KEEP_NOTICE, INCLUDE_TEXT),
    "OFL-1.1": (KEEP_NOTICE, INCLUDE_TEXT),
    "SunPro": (KEEP_NOTICE, INCLUDE_TEXT),
    "Unicode-DFS-2016": (KEEP_NOTICE, INCLUDE_TEXT),
    "libpng-2.0": (KEEP_NOTICE, INCLUDE_TEXT),
    "libtiff": (KEEP_NOTICE, INCLUDE_TEXT),
    "LicenseRef-BRISQUE": (KEEP_NOTICE, INCLUDE_TEXT),
    "LicenseRef-Giesen-float16": (KEEP_NOTICE, INCLUDE_TEXT),
    # Intel lets the unmodified binary be passed on with its notice and terms.
    "LicenseRef-Intel-Simplified-Software-License": (KEEP_NOTICE, INCLUDE_TEXT),
    "LicenseRef-ORourke": (KEEP_NOTICE, INCLUDE_TEXT),
    "LicenseRef-SoX": (KEEP_NOTICE, INCLUDE_TEXT),
    "LicenseRef-Turkowski": (KEEP_NOTICE, INCLUDE_TEXT),
    "LicenseRef-videoInput": (KEEP_NOTICE, INCLUDE_TEXT),
    "bzip2-1.0.6": (KEEP_NOTICE, INCLUDE_TEXT, STATE_CHANGES),
    "curl": (KEEP_NOTICE, INCLUDE_TEXT),
    "Unlicense": (),
    # SQLite's public-domain dedication: it asks for nothing, not even a notice.
    "blessing": (),
    # Takuya Ooura's Bessel function: use, copy and modify for any purpose and without fee.
    "LicenseRef-Ooura-Bessel": (),
    # Gary S. Brown's CRC-32 table: use as desired without restriction.
    "LicenseRef-Brown-crc32": (),
    "0BSD": (),
    "BSL-1.0": (KEEP_NOTICE, INCLUDE_TEXT),
    "PSF-2.0": (KEEP_NOTICE, INCLUDE_TEXT),
    "NCSA": (KEEP_NOTICE, INCLUDE_TEXT),
    "FTL": (KEEP_NOTICE, INCLUDE_TEXT),
    "Apache-2.0": (KEEP_NOTICE, INCLUDE_TEXT, STATE_CHANGES, NOTICE_FILE),
    "Apache-2.0 WITH LLVM-exception": (KEEP_NOTICE, INCLUDE_TEXT, STATE_CHANGES, NOTICE_FILE),
    "ImageMagick": (KEEP_NOTICE, INCLUDE_TEXT, STATE_CHANGES),
    "LPPL-1.3c": (KEEP_NOTICE, INCLUDE_TEXT, STATE_CHANGES),
    "MS-RL": (KEEP_NOTICE, INCLUDE_TEXT, SAME_LICENCE),

    # Weak copyleft -- source required for the component itself
    "LGPL-2.0-only": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, ALLOW_RELINK),
    "LGPL-2.0-or-later": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, ALLOW_RELINK),
    "LGPL-2.1-only": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, ALLOW_RELINK),
    "LGPL-2.1-or-later": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, ALLOW_RELINK),
    "LGPL-3.0-or-later": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, ALLOW_RELINK),
    "MPL-2.0": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, STATE_CHANGES),
    "CPL-1.0": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE),

    # Strong copyleft
    "GPL-2.0-only": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, STATE_CHANGES, SAME_LICENCE),
    "GPL-2.0-or-later": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, STATE_CHANGES, SAME_LICENCE),
    "GPL-3.0-only": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, STATE_CHANGES, SAME_LICENCE),
    "GPL-3.0-or-later": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, STATE_CHANGES, SAME_LICENCE),
    # The exception covers programs compiled with GCC, not shipping GCC itself, which the runtime image does.
    "GPL-3.0-or-later WITH GCC-exception-3.1": (
        KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, STATE_CHANGES, SAME_LICENCE,
    ),
    "AGPL-3.0-or-later": (
        KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE, STATE_CHANGES, SAME_LICENCE, NETWORK_SOURCE,
    ),

    # Proprietary
    "LicenseRef-Proprietary-EULA": (EULA_REVIEW,),

    # Coarse on purpose: the bundle's own copyright files stay in the image and discharge the notice.
    "LicenseRef-Distro-Bundle": (KEEP_NOTICE, INCLUDE_TEXT, OFFER_SOURCE),
}

SOURCE_REQUIRED = frozenset(
    spdx for spdx, obs in OBLIGATIONS.items() if OFFER_SOURCE in obs
)


def obligations_for(expression: str) -> tuple[str, ...]:
    """Union of obligations across an SPDX expression; OR counts as the union until deps.json records an election."""
    # Split on AND/OR only: `X WITH Y` is one licence id whose obligations differ from X's.
    parts = [
        p.strip()
        for p in re.sub(r"[()]", "", expression).replace(" OR ", " AND ").split(" AND ")
        if p.strip()
    ]
    unknown = [p for p in parts if p not in OBLIGATIONS]
    if unknown:
        raise KeyError(
            f"no obligation mapping for {', '.join(unknown)!r} (in {expression!r}). "
            f"Add it to docs/scripts/license_obligations.py."
        )
    out: list[str] = []
    for p in parts:
        for ob in OBLIGATIONS[p]:
            if ob not in out:
                out.append(ob)
    return tuple(out)


def requires_source(expression: str) -> bool:
    return OFFER_SOURCE in obligations_for(expression)
