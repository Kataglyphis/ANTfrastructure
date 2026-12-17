#!/usr/bin/env python3
"""Signed proof receipts: a local gate run binds its pass to one git tree. See docs/proof-receipts.md#storage-and-format"""

from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import os
import platform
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


def build_payload(args: argparse.Namespace, tree: str, gates: list[str]) -> bytes:
    ran = sorted(set(args.gate))
    if args.mutation_shard:
        ran = [g for g in ran if g != "mutations"]
    if not ran:
        raise Refused("no full gate ran, so there is nothing to prove")
    body = {"schema": SCHEMA, "tree": tree, "head": git("rev-parse", "HEAD", cwd=args.root), "gates": ran,
            "gate_list_sha256": list_digest(gates), "toolchain": toolchain(),
            "created": datetime.datetime.now(datetime.UTC).strftime("%Y-%m-%dT%H:%M:%SZ")}
    if args.base:
        body["base_tree"] = git("rev-parse", f"{args.base}^{{tree}}", cwd=args.root)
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
    payload = build_payload(args, tree, gate_list(args.root))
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


def covers_mutations(body: dict, base_tree: str) -> bool:
    """A full mutation run, or the pull request's own selection over the same base tree."""
    return "mutations" in body["gates"] or ("pr-mutations" in body["gates"] and body.get("base_tree") == base_tree)


def check_receipt(body: dict, folder: str, tree: str, digest: str) -> None:
    if body.get("tree") != tree:
        raise Refused(f"{folder}: proves tree {str(body.get('tree'))[:12]}, this run is tree {tree[:12]}")
    if body.get("gate_list_sha256") != digest:
        raise Refused(f"{folder}: recorded against another gate list")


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
        mutations_ok |= covers_mutations(body, args.base_tree or "")
        ids.append(folder.name)
    missing = sorted(required_gates(args.job, gates) - proven)
    if args.job == "pr-mutations" and not mutations_ok:
        missing.append("mutations (full, or pr-mutations over this base tree)")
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
    rec.add_argument("--key", default="")
    push = sub.add_parser("push", help="push the receipts of a tree (default: HEAD's)")
    push.add_argument("--remote", default="origin")
    push.add_argument("--tree", default="")
    ver = sub.add_parser("verify", help="print the ids of the receipts that prove a CI job, or refuse")
    ver.add_argument("--tree", required=True)
    ver.add_argument("--job", required=True, choices=sorted(JOB_EXTRAS))
    ver.add_argument("--base-tree", default="")
    ver.add_argument("--receipts", required=True, help="one sub-directory per receipt")
    ver.add_argument("--signers", required=True, help="an ssh-keygen allowed_signers file")
    ver.add_argument("--principal", required=True)
    return ap.parse_args(argv)


def main(argv: list[str]) -> int:
    args = parse(argv)
    handler = {"tree": cmd_tree, "record": cmd_record, "push": cmd_push, "verify": cmd_verify}[args.cmd]
    try:
        return handler(args)
    except Refused as exc:
        print(f"proof-receipt: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
