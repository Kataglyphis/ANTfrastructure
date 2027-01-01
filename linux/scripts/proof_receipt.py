#!/usr/bin/env python3
"""Signed proof receipts: a local gate run binds its pass to one git tree. See docs/proof-receipts.md#storage-and-format"""

from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import platform
import re
import subprocess
import sys
import tempfile
from pathlib import Path

SCHEMA = 1
NAMESPACE = "kataglyphis-proof-receipt"
REF_PREFIX = "refs/proofs"
PREFLIGHT = "linux/scripts/preflight.sh"
# The preflight job's steps outside preflight.sh; prove-locally.sh runs them under these names.
JOB_EXTRAS = {"preflight": ("ci:verify-uv-exports", "ci:check-webdav-types"), "pr-mutations": ()}
# The host tools the gates take from PATH; the linters come from tool-pins.env, so the tree fixes them.
TOOLS = (("bash", "--version"), ("git", "--version"), ("uv", "--version"))


class Refused(Exception):
    """A receipt cannot be written or accepted; the message says why."""


def git(*args: str, cwd: str = ".", data: bytes | None = None, env: dict | None = None) -> str:
    """Run git and return its stripped stdout; a failure raises Refused."""
    proc = subprocess.run(["git", *args], cwd=cwd, input=data, capture_output=True,
                          env={**os.environ, **(env or {})}, check=False)
    if proc.returncode != 0:
        raise Refused(f"git {' '.join(args)}: {proc.stderr.decode(errors='replace').strip()}")
    return proc.stdout.decode().strip()


def clean_tree(cwd: str) -> str:
    """HEAD's tree, refused when the work tree differs from it in any tracked or untracked path."""
    dirty = git("status", "--porcelain=v1", "--untracked-files=normal", "--ignore-submodules=dirty", cwd=cwd)
    if dirty:
        raise Refused(f"the work tree differs from HEAD ({len(dirty.splitlines())} path(s)), so no tree was proved")
    return git("rev-parse", "HEAD^{tree}", cwd=cwd)


def gate_list(cwd: str) -> list[str]:
    """The gate list preflight.sh owns, as its --list-gates prints it."""
    proc = subprocess.run(["bash", PREFLIGHT, "--list-gates"], cwd=cwd, capture_output=True, check=False)
    gates = proc.stdout.decode().split()
    if proc.returncode != 0 or not gates:
        raise Refused(f"{PREFLIGHT} --list-gates failed: {proc.stderr.decode(errors='replace').strip()}")
    return gates


def list_digest(gates: list[str]) -> str:
    return hashlib.sha256("\n".join(gates).encode()).hexdigest()


def toolchain() -> dict[str, str]:
    """Versions of the host tools the gates call; recorded for audit, not compared."""
    found = {"python": platform.python_version(), "system": f"{platform.system()} {platform.machine()}"}
    for tool, flag in TOOLS:
        try:
            out = subprocess.run([tool, flag], capture_output=True, timeout=20, check=False).stdout.decode()
        except (OSError, subprocess.TimeoutExpired):
            out = ""
        found[tool] = next((line.strip() for line in out.splitlines() if any(c.isdigit() for c in line)), "absent")
    return found


def default_key() -> Path:
    base = os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")
    return Path(os.environ.get("KATAGLYPHIS_PROOF_KEY") or Path(base) / "kataglyphis" / "proof-receipt" / "id_ed25519")


def ssh_keygen(*args: str, data: bytes | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(["ssh-keygen", *args], input=data, capture_output=True, check=False)


def sign(payload: bytes, key: Path) -> bytes:
    with tempfile.TemporaryDirectory() as tmp:
        body = Path(tmp) / "receipt.json"
        body.write_bytes(payload)
        proc = ssh_keygen("-Y", "sign", "-q", "-f", str(key), "-n", NAMESPACE, str(body))
        if proc.returncode != 0:
            raise Refused(f"ssh-keygen could not sign with {key}: {proc.stderr.decode(errors='replace').strip()}")
        return (Path(tmp) / "receipt.json.sig").read_bytes()


def store(cwd: str, tree: str, payload: bytes, signature: bytes) -> str:
    """Write the receipt as a parentless commit at refs/proofs/<tree>/<id>; returns the id."""
    rid = hashlib.sha256(payload).hexdigest()[:16]
    body = git("hash-object", "-w", "--stdin", cwd=cwd, data=payload)
    sig = git("hash-object", "-w", "--stdin", cwd=cwd, data=signature)
    listing = f"100644 blob {body}\treceipt.json\n100644 blob {sig}\treceipt.json.sig\n"
    holder = git("mktree", cwd=cwd, data=listing.encode())
    ident = {"GIT_AUTHOR_NAME": "proof-receipt", "GIT_AUTHOR_EMAIL": "proof-receipt@invalid",
             "GIT_COMMITTER_NAME": "proof-receipt", "GIT_COMMITTER_EMAIL": "proof-receipt@invalid",
             "GIT_AUTHOR_DATE": "@0 +0000", "GIT_COMMITTER_DATE": "@0 +0000"}
    commit = git("commit-tree", holder, "-m", f"proof receipt {rid}", cwd=cwd, env=ident)
    git("update-ref", f"{REF_PREFIX}/{tree}/{rid}", commit, cwd=cwd)
    return rid


def selection_record(args: argparse.Namespace) -> dict[str, str]:
    """The scope and selection a pr-mutations run proved, as --print-scope printed them before it."""
    if args.scope != "selected" or not re.fullmatch(r"[0-9a-f]{64}", args.selection_sha256):
        raise Refused("pr-mutations needs --scope selected and the --selection-sha256 that --print-scope printed;"
                      " a full scope is proved only by the whole mutation gate")
    if not args.base:
        raise Refused("pr-mutations needs the --base its selection ran against")
    return {"mutation_scope": args.scope, "selection_sha256": args.selection_sha256}


def lane_payload(args: argparse.Namespace, tree: str) -> bytes:
    """A replayed lane of a workflow file: the tree fixes its commands, and the digest names the image they ran in."""
    if not re.fullmatch(r"[\w.-]+\.ya?ml", args.lane) or not re.fullmatch(r"sha256:[0-9a-f]{64}", args.image_digest):
        raise Refused("a lane needs the file name of its workflow and the --image-digest it ran in")
    if args.gate:
        raise Refused("a lane's receipt names no preflight gate")
    body = {"schema": SCHEMA, "tree": tree, "head": git("rev-parse", "HEAD", cwd=args.root), "gates": [f"lane:{args.lane}"],
            "image_digest": args.image_digest, "toolchain": toolchain(), "created": now()}
    return (json.dumps(body, indent=1, sort_keys=True) + "\n").encode()


def now() -> str:
    return datetime.datetime.now(datetime.UTC).strftime("%Y-%m-%dT%H:%M:%SZ")


def build_payload(args: argparse.Namespace, tree: str, gates: list[str]) -> bytes:
    ran = sorted(set(args.gate))
    if args.mutation_shard:
        ran = [g for g in ran if g != "mutations"]
    if not ran:
        raise Refused("no full gate ran, so there is nothing to prove")
    body = {"schema": SCHEMA, "tree": tree, "head": git("rev-parse", "HEAD", cwd=args.root), "gates": ran,
            "gate_list_sha256": list_digest(gates), "toolchain": toolchain(),
            "created": now()}
    if args.base:
        body["base_tree"] = git("rev-parse", f"{args.base}^{{tree}}", cwd=args.root)
    if "pr-mutations" in ran:
        body.update(selection_record(args))
    return (json.dumps(body, indent=1, sort_keys=True) + "\n").encode()


def cmd_tree(args: argparse.Namespace) -> int:
    print(clean_tree(args.root))
    return 0


def cmd_record(args: argparse.Namespace) -> int:
    key = Path(args.key) if args.key else default_key()
    if not key.is_file():
        print(f"proof-receipt: no signing key at {key}, so no receipt; see docs/proof-receipts.md")
        return 0
    tree = clean_tree(args.root)
    if tree != args.start_tree:
        raise Refused(f"HEAD's tree moved during the run ({args.start_tree[:12]} -> {tree[:12]})")
    payload = lane_payload(args, tree) if args.lane else build_payload(args, tree, gate_list(args.root))
    rid = store(args.root, tree, payload, sign(payload, key))
    print(f"proof-receipt: {rid} proves {len(json.loads(payload)['gates'])} gate(s) on tree {tree[:12]}")
    return 0


def cmd_push(args: argparse.Namespace) -> int:
    tree = args.tree or git("rev-parse", "HEAD^{tree}", cwd=args.root)
    refs = git("for-each-ref", "--format=%(refname)", f"{REF_PREFIX}/{tree}/", cwd=args.root).split()
    if not refs:
        raise Refused(f"no local receipt for tree {tree[:12]}")
    subprocess.run(["git", "push", "-q", args.remote, *refs], cwd=args.root, check=True)
    print(f"proof-receipt: pushed {len(refs)} receipt(s) for tree {tree[:12]}")
    return 0


def verify_one(folder: Path, signers: str, principal: str) -> dict:
    """The receipt's payload, once its signature verifies against the allowed signers."""
    payload = (folder / "receipt.json").read_bytes()
    proc = ssh_keygen("-Y", "verify", "-f", signers, "-I", principal, "-n", NAMESPACE,
                      "-s", str(folder / "receipt.json.sig"), data=payload)
    if proc.returncode != 0:
        raise Refused(f"{folder.name}: signature does not verify for {principal}")
    body = json.loads(payload)
    if body.get("schema") != SCHEMA:
        raise Refused(f"{folder.name}: schema {body.get('schema')!r}, expected {SCHEMA}")
    return body


def required_gates(job: str, gates: list[str]) -> set[str]:
    if job == "pr-mutations":
        return set()
    return {g for g in gates if g != "mutations"} | set(JOB_EXTRAS[job])


def covers_mutations(body: dict, base_tree: str, scope: str, selection: str) -> bool:
    """A full mutation run, or, on a selected scope only, a run of the pull request's own selection over its base tree."""
    if "mutations" in body["gates"]:
        return True
    if scope != "selected" or "pr-mutations" not in body["gates"]:
        return False
    if body.get("base_tree") != base_tree:
        return False
    return body.get("mutation_scope") == "selected" and body.get("selection_sha256") == selection


def check_receipt(body: dict, folder: str, tree: str, digest: str) -> None:
    if body.get("tree") != tree:
        raise Refused(f"{folder}: proves tree {str(body.get('tree'))[:12]}, this run is tree {tree[:12]}")
    if body.get("gate_list_sha256") != digest:
        raise Refused(f"{folder}: recorded against another gate list")


def cmd_verify_lane(args: argparse.Namespace) -> int:
    """The ids of the receipts that replayed this lane on this tree, in an image the registry's tag still names."""
    images = set(re.findall(r"sha256:[0-9a-f]{64}", Path(args.images).read_text(encoding="utf-8")))
    ids, reasons = [], []
    for folder in sorted(p for p in Path(args.receipts).iterdir() if p.is_dir()):
        try:
            body = verify_one(folder, args.signers, args.principal)
            if body.get("tree") != args.tree:
                raise Refused(f"{folder.name}: proves tree {str(body.get('tree'))[:12]}, this run is tree {args.tree[:12]}")
            if f"lane:{args.lane}" not in body["gates"]:
                raise Refused(f"{folder.name}: proves {', '.join(body['gates'])[:80]}, not {args.lane}")
            if body.get("image_digest") not in images:
                raise Refused(f"{folder.name}: ran in {str(body.get('image_digest'))[:19]}, which the image tag no longer names")
        except (Refused, OSError, ValueError) as exc:
            reasons.append(str(exc))
            continue
        ids.append(folder.name)
    if not ids:
        raise Refused("; ".join(reasons) or "no receipt")
    print(" ".join(ids))
    return 0


def cmd_verify(args: argparse.Namespace) -> int:
    gates = gate_list(args.root)
    digest, proven, ids, reasons, mutations_ok = list_digest(gates), set(), [], [], False
    for folder in sorted(p for p in Path(args.receipts).iterdir() if p.is_dir()):
        try:
            body = verify_one(folder, args.signers, args.principal)
            check_receipt(body, folder.name, args.tree, digest)
        except (Refused, OSError, ValueError) as exc:
            reasons.append(str(exc))
            continue
        proven |= set(body["gates"])
        mutations_ok |= covers_mutations(body, args.base_tree or "", args.scope, args.selection_sha256)
        ids.append(folder.name)
    missing = sorted(required_gates(args.job, gates) - proven)
    if args.job == "pr-mutations" and not mutations_ok:
        missing.append("mutations (a full run: the pull request's mutation scope is full)" if args.scope != "selected"
                       else f"mutations (full, or pr-mutations of selection {args.selection_sha256[:12]} over this base tree)")
    if not ids or missing:
        reasons.append(f"gates without a valid receipt: {', '.join(missing) or 'all'}")
        raise Refused("; ".join(reasons))
    print(" ".join(ids))
    return 0


def parse(argv: list[str]) -> argparse.Namespace:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--root", default=".")
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("tree", help="print HEAD's tree when the work tree is clean")
    rec = sub.add_parser("record", help="sign and store a receipt for the gates that passed")
    rec.add_argument("--start-tree", required=True)
    rec.add_argument("--gate", action="append", default=[])
    rec.add_argument("--mutation-shard", default="", help="a sharded mutation run proves no mutations")
    rec.add_argument("--base", default="", help="the base revision a pr-mutations run selected against")
    rec.add_argument("--scope", default="", help="with --gate pr-mutations: the scope --print-scope printed")
    rec.add_argument("--selection-sha256", default="", help="with --gate pr-mutations: the selection_sha256 it printed")
    rec.add_argument("--lane", default="", help="instead of gates: the workflow file whose lane prove-lane.sh replayed")
    rec.add_argument("--image-digest", default="", help="with --lane: the digest of the image it ran in")
    rec.add_argument("--key", default="")
    push = sub.add_parser("push", help="push the receipts of a tree (default: HEAD's)")
    push.add_argument("--remote", default="origin")
    push.add_argument("--tree", default="")
    ver = sub.add_parser("verify", help="print the ids of the receipts that prove a CI job, or refuse")
    ver.add_argument("--tree", required=True)
    ver.add_argument("--job", required=True, choices=sorted(JOB_EXTRAS))
    ver.add_argument("--base-tree", default="")
    ver.add_argument("--scope", default="full", choices=("full", "selected"),
                     help="the pull request's mutation scope; only a full mutation run proves a full one")
    ver.add_argument("--selection-sha256", default="", help="the selection_sha256 of the pull request's scope")
    lane = sub.add_parser("verify-lane", help="print the ids of the receipts that replayed a workflow file's lane, or refuse")
    lane.add_argument("--tree", required=True)
    lane.add_argument("--lane", required=True)
    lane.add_argument("--images", required=True, help="a file with every digest the registry names for the image tag")
    for reader in (ver, lane):
        reader.add_argument("--receipts", required=True, help="one sub-directory per receipt")
        reader.add_argument("--signers", required=True, help="an ssh-keygen allowed_signers file")
        reader.add_argument("--principal", required=True)
    return ap.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse(argv)
    handler = {"tree": cmd_tree, "record": cmd_record, "push": cmd_push, "verify": cmd_verify,
               "verify-lane": cmd_verify_lane}[args.cmd]
    try:
        return handler(args)
    except Refused as exc:
        print(f"proof-receipt: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
