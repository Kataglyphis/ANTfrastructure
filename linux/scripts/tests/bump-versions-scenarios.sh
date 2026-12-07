#!/usr/bin/env bash
# test-bump-versions.sh's scenario harness: the real main() on a versions.env fixture with fake specs; source it after bump-versions-fixture.sh.

# The real module on the fixture with one named fake scenario; prints rc, stdout and stderr as three blocks.
_bv_prelude() {
  cat <<'PY'
import contextlib, io, os, sys
from pathlib import Path
repo, fixture = sys.argv[1], sys.argv[2]
cli = sys.argv[3:]
sys.path.insert(0, os.path.join(repo, "docs/scripts"))
import bump_versions as bv
bv.VERSIONS_ENV = Path(fixture)
# The real tool prints VERSIONS_ENV relative to REPO_ROOT; keep the fixture
# under the root it prints against rather than reach outside it.
bv.REPO_ROOT = Path(fixture).parent


def spec(latest, extras=None, boom=False):
    """A deterministic replacement for one upstream lookup."""
    def fn(cur):
        if boom:
            raise RuntimeError("boom-upstream")
        return latest, dict(extras or {})
    return fn


SCENARIOS = {
    "empty": ([], [], []),
    "only": ([("UP_VERSION", spec("1.0.0"), "fake layer")], [], []),
    "boom": ([("BOOM_VERSION", spec("2.0.0", boom=True), "fake layer"),
              ("LATE_VERSION", spec("4.0.0"), "fake layer")], [], []),
    "check": ([("UP_VERSION", spec("1.0.0"), "fake layer"),
               ("BUMP_VERSION", spec("2.0.0"), "fake layer")], [], []),
    "write": ([("BUMP_VERSION", spec("2.0.0", {"BUMP_SHA256": "b" * 64}), "fake layer"),
               ("HELD_VERSION", spec("3.0.0"), "fake layer")], [], []),
    "report": ([], [("REPORTED_VERSION", spec("5.0.0", {"REPORTED_SHA256": "r" * 64}))], []),
    "report-only": ([], [("PICKED_VERSION", spec("5.0.0")), ("BROKEN_VERSION", spec("9.0.0", boom=True))], []),
    "unclassified": ([], [], ["MANUAL_VERSION"]),
    "nowrite": ([("UP_VERSION", spec("1.0.0"), "fake layer")], [], []),
    "boom-nowrite": ([("UP_VERSION", spec("1.0.0", boom=True), "fake layer")], [], []),
}


def install(name):
    bv.SAFE, bv.REPORT, bv.MANUAL = SCENARIOS[name]


def run(argv):
    sys.argv = ["bump_versions.py"] + list(argv)
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        try:
            rc = bv.main()
        except SystemExit as exc:
            rc = exc.code if isinstance(exc.code, int) else 1
    print("__RC__", rc)
    print(out.getvalue(), end="")
    print("__STDERR__")
    print(err.getvalue(), end="")
PY
}

# _bv <scenario> <fixture> [cli args...] -- install the scenario, then run the real main().
_bv() {
  local scenario="$1" fixture="$2"; shift 2
  { _bv_prelude; printf 'install("%s")\nrun(cli)\n' "${scenario}"; } \
    | python3 - "${REPO}" "${fixture}" "$@"
}

_rc_of() { printf '%s\n' "$1" | sed -n 's/^__RC__ //p' | head -1; }

# _after <text> <start-marker> -- marker to stderr, so an order-sensitive case cannot match elsewhere.
_after() { printf '%s\n' "$1" | sed -n "/$2/,/^__STDERR__/p"; }

# _fixture <name> <<'ENV' ... ENV -- a versions.env fixture, printed by path.
_fixture() {
  local f="${_WORK}/$1.env"
  cat > "${f}"
  printf '%s\n' "${f}"
}
