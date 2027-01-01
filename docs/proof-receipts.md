# Proof receipts: a local run stands in for a pull request's CI jobs

A proof receipt is a signed record that the owner's host ran a set of gates on one git tree and
every gate passed. On the owner's own pull request into `develop`, a receipt for GitHub's merge tree
lets the `preflight`, `script-tests` and `pr-mutations` jobs of `linux-x64.yml` pass in under a minute instead of
repeating the work. Without one, or with one that does not match, they run in full.

The apps use the same receipts for their long Linux builds: [lane receipts](lane-receipts.md).

## Make a receipt

Merge `develop` into the branch first, so that the branch's tree is the tree GitHub will merge.
Commit everything, then run:

```bash
flock ~/.cache/kataglyphis/preflight.lock nice -n 10 bash linux/scripts/prove-locally.sh --push
```

`prove-locally.sh` refuses a work tree that differs from `HEAD` and a branch that does not contain
`origin/develop`. It runs the preflight job's two extra steps, `PREFLIGHT_SKIP=mutations
preflight.sh`, and the `pr-mutations` selection over `origin/develop...HEAD`. That receipt records the
scope and the `selection_sha256` that `--print-scope` printed before the run; `proof_receipt.py record
--gate pr-mutations` refuses without them, or with a scope other than `selected`. Each passing run signs
one receipt; `--push` sends them to `origin`. With `--full-mutations`, or when `--print-scope` is not
`selected`, it runs the whole mutation gate instead of the selection, as CI's shards would. Push the branch after the receipts, so the jobs find them.

`preflight.sh` itself writes a receipt after every full pass of the gates it ran, so `make preflight`
on a clean tree is a receipt too. A sharded mutation run proves no `mutations`. Receipts of one tree
add up, so two partial runs can together cover a job. Without a signing key nothing is written and
nothing fails. Push the receipts of the current tree by hand with
`python3 linux/scripts/proof_receipt.py push`.

## What CI accepts

The first step after the checkout in `preflight`, `script-tests` and `pr-mutations` runs `ci-proof-receipt.sh`. It
sets `proved=true` only when all of these hold:

- The event is a pull request into `develop`, from a branch of this repository.
- The author, the actor and the re-runner of the run are the repository owner.
- The pull request changes nothing under `.github/`.
- A receipt under `refs/proofs/<tree>/` names the tree of GitHub's merge commit. A merge or rebase
  that yields the same tree keeps it valid; a moved `develop` gives a new tree.
- Its signature verifies against an SSH signing key on the owner's GitHub account.
- It was recorded against the gate list that `preflight.sh --list-gates` prints for this tree.
- Its gates cover the job. For `preflight` that is every listed slug except `mutations`, the suites
  included, plus `ci:verify-uv-exports` and `ci:check-webdav-types`. `script-tests` accepts the same receipt. For `pr-mutations` it is a full mutation run,
  or, when the pull request's scope is `selected`, a run of its own selection over the same base tree.
  The base branch's `verify_mutations.py --print-scope` over `HEAD^1...HEAD` gives that scope and its
  `selection_sha256`; a receipt that recorded another scope or digest does not count. A full-scope
  pull request needs a full mutation run, or its shards run.

With `proved=true` every later step of the job is skipped. The job succeeds, its summary says
"Proved locally by receipt" with the receipt ids, and the check names stay the same, so branch
protection and `PR verdict` grade them as before. On any other outcome the summary names the reason
and the job runs as it always did.

## Never skipped

A receipt is a full local run of what the job runs, never a sample. The rule that CI never samples the
mutation gate therefore still holds: `pr-mutations` accepts only a full mutation run or the same
selection CI would make. In the hub, nothing else reads a receipt. These always run in full:

- the nightly run on `develop` (T2), with its mutation shards;
- a pull request into `main`, the promotion (T3);
- a push, a dispatch, a fork's or a bot's pull request, and any pull request that changes `.github/`;
- every other workflow, `submodule-cycles` and `PR verdict` included.

## Storage and format

A receipt is a parentless commit at `refs/proofs/<tree>/<id>`. Its tree holds `receipt.json` and
`receipt.json.sig`, an `ssh-keygen -Y sign` signature in the `kataglyphis-proof-receipt` namespace.
A file inside the repository's tree could not work, because adding it changes the tree it proves.
The id is the start of the record's SHA-256.

`receipt.json` records the tree, the commit, the sorted gates that passed, the SHA-256 of the gate
list, the base tree, scope and selection digest of a `pr-mutations` run, and the creation time. It also records the versions of
the host's Python, bash, git and uv, for audit only: CI does not compare them. The linters come from
`tool-pins.env`, so the tree fixes their versions. It names no host. The pre-push hook skips `refs/proofs/*`, which carry no source to grade.
Fetches do not get them by default, so clones stay as they are.

## Threat model

- Anyone with write access, including a bot, Renovate or a workflow token, can push under
  `refs/proofs/`. Only the signature makes a receipt count, and only the owner can add a signing key
  to the owner's GitHub account. CI reads the keys from that account, never from the tree.
- A receipt proves one tree. Replayed onto another pull request with the same tree, it proves the
  same bytes again; any other tree has no receipt.
- `ci-proof-receipt.sh`, `proof_receipt.py` and the mutation selector run as the base commit
  (`HEAD^1`) has them, so a pull request cannot loosen the check that judges it.
- A pull request can still edit its own workflow, as it could before receipts. A `.github/` change
  never skips, and review owns that boundary.
- The signing key has no passphrase, so whoever can read it can sign. It sits on the owner's host
  beside the owner's `gh` token, which can push to `develop` anyway. Delete the key on GitHub to
  revoke every receipt it signed.

## What a receipt does not prove

It proves the owner's host, not the runner. A failure only a runner shows waits for the nightly run:
a broken setup step, a tool the runner lacks, or a submodule CI does not check out. The record of
the host's tool versions helps to explain such a difference.

## Owner setup

Make one key on each host that runs the checks. On Windows, do it in the WSL distro that runs the Linux
suites. `gh auth status` there must show the owner's account.

```bash
mkdir -p ~/.config/kataglyphis/proof-receipt
ssh-keygen -t ed25519 -N '' -C proof-receipt -f ~/.config/kataglyphis/proof-receipt/id_ed25519
gh auth refresh -h github.com -s admin:ssh_signing_key
gh ssh-key add ~/.config/kataglyphis/proof-receipt/id_ed25519.pub --type signing --title proof-receipt
```

- `ssh-keygen` makes a key without a passphrase, because the scripts sign unattended.
- `gh auth refresh` opens the browser and lets `gh` manage signing keys.
- `gh ssh-key add` registers the public half. Give a second host its own title, such as
  `proof-receipt-laptop`. Titles are public.

Verify: this prints the key once GitHub knows it.

```bash
gh api "users/$(gh api user --jq .login)/ssh_signing_keys" --jq '.[].key' \
  | grep -F "$(cut -d' ' -f2 ~/.config/kataglyphis/proof-receipt/id_ed25519.pub)"
```

Never copy the private key to another host. When a host retires, delete its key on GitHub. To take the
extra permission back, run `gh auth refresh -h github.com -r admin:ssh_signing_key`.

`KATAGLYPHIS_PROOF_KEY` names another key file. An authentication key on the account does not count.

## Tests

`test-proof-receipt.sh` proves each fallback red: a forged or tampered signature, a stale tree,
a partial or foreign gate list, another base tree, a `pr-mutations` receipt of another selection or
on a full-scope pull request, a pull request that loosens its selector, a non-owner, a fork, a push, a pull request into
`main`, a `.github/` change, a loosened verifier and an owner without a key. `test-hub-nightly.sh`
holds the workflow wiring and `test-prepush-hook.sh` the hook's skip. Each check has a mutant in
`docs/scripts/mutations.d/`. Not covered: GitHub's API, its ref storage and a real runner.
