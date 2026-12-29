# Local runs under a rootless engine

How [`run-in-ci-image.sh`](shared-script-libraries.md#run-in-ci-imagesh--run-a-command-in-the-ci-image) runs a command
when the engine is rootless, as nerdctl is in WSL and on the family's Linux hosts.

## The run works on a copy

CI runs a command as the image's user. Under a rootless engine only the container's root maps to the host user, so only
root can write the bind mount, and a test of a refusal never refuses for root. Without `--user` the container therefore
starts as root, copies the checkout from `/host-checkout` to `/workspace` and runs the command there as the image's user
through `setpriv`. Files whose ctime changed go back; deletions do not. What is in a `--volume` stays there.

A root image, or `--user 0:0`, runs as root on the bind mount with `TAR_OPTIONS=--no-same-owner`
([why](linux-build-basics.md#a-lane-under-a-rootless-engine-on-a-linux-host-runs-as-root)). A caller's `--user` and
`TAR_OPTIONS` are kept.

## What the copy leaves out

`linux/scripts/ci-image-copy-run.sh` is the container's side of the copy. A bind mount leaves nothing out.

| Left out | Direction | Why |
|---|---|---|
| A directory with a valid `CACHEDIR.TAG`, such as a cargo target directory | both | It costs tens of GB. `--volume` keeps one between runs. |
| `*.lock` under `.git` | both | Nobody holds the lock on the other side. |
| A file under `.git` that the host changed during the run | back | Any `git status` in the run rewrites the index, and that older index would undo a commit made on the host. |

- One stderr line names the caches of each direction, and one the files of the last row.
- A virtual environment (`pyvenv.cfg`) travels although uv tags it: a later run starts its Python.
- While the host's `.git` is idle, a commit or a submodule update made in the run comes back whole.
- cargo tags only a directory it creates itself. A target directory made with `mkdir` before the build still comes back.

`tests/test-run-in-ci-image-copy.sh` holds it over a fake engine.
