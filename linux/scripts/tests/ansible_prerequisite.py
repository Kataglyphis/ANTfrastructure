"""ansible-playbook for the suites that run real playbooks: a host may lack it, the gates image may not."""

from __future__ import annotations

import os
import shutil
import sys
import unittest

# Set, it is a promise: :latest-gates and check-playbooks.sh set it, and a path that does not run fails the suite.
PLAYBOOK = os.environ.get("ANSIBLE_PLAYBOOK") or shutil.which("ansible-playbook")
# Seconds for one playbook: it ends a hang, not a slow run, since the arm64 gates image is checked under QEMU.
RUN_LIMIT = 300


def needs_ansible[Case: unittest.TestCase](case: type[Case]) -> type[Case]:
    """Skip the class out loud where no ansible-playbook is promised or found."""
    if PLAYBOOK is None:
        print(f"  SKIP [{case.__name__}] this host lacks ansible-playbook; linux/ansible/scripts/check-playbooks.sh runs it", file=sys.stderr)
        return unittest.skip("this host lacks ansible-playbook")(case)
    if shutil.which(PLAYBOOK) is None:
        raise SystemExit(f"  FAIL [{case.__name__}] prerequisite missing: ansible-playbook, ANSIBLE_PLAYBOOK names {PLAYBOOK}")
    return case
