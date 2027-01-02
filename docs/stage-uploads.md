# Stage uploads

A Linux chain with `--push` publishes every stage. Each stage uploads while the next one builds. The code is
`linux/scripts/lib-stage-uploads.sh`; `build-cross-chain.sh` starts it.

An upload needs the network and almost no CPU, so a build that waits for it wastes the host. In the nvidia chain one
GPU stage took between half an hour and an hour to upload.

## How it works

1. BuildKit writes the finished stage as an OCI layout into the chain's workdir.
2. The chain pins the digest from that layout and queues the upload.
3. The next stage gets the layout as its build context, under the name `repo@sha256:…`. It starts at once.
4. One background process uploads the queue in order, one stage at a time, with `crane push`.
5. It then asks the registry for the tag's digest. A digest other than the pinned one fails the upload.

`crane` sends the layout's bytes as they are, so the digest cannot change. `nerdctl` would first unpack the layout into
its own store. The pin is `CRANE_VERSION` in `tool-pins.env`. The chain downloads it once per host and checks its
SHA256.

## The same content keeps its digest

BuildKit can hold two cache records for one step. A stage that comes wholly from the cache then has the same layers as
before, but other timestamps in its config, and so a new digest. BuildKit finds a child's steps by the parent's digest,
so every child stage builds again. Once that cost android half an hour.

So `linux/scripts/lib/keep-stage-digest.py` compares the layout with the stage's last manifest and config. When only
timestamps and the embedded cache differ, the layout gets the old manifest and config back. Any other difference in a
layer, a setting or an annotation is new content. The memory is two small files per tag in
`~/.cache/opencode/cross-stage-contexts-digests/`. Without it the stage only keeps its new digest.

## Rules

- The runtime stage waits for every upload, except in [a family run](#the-runtime-stage).
- A failed upload stops the next stage that starts. A stage that is already building still finishes and uploads.
- A chain that fails still uploads the stages it built, so it can resume after them. An interrupt stops the upload.
- A layout stays until its upload and [its last reader](linux-cross-builds.md#the-handoff-layouts-lifetime) are done.
- A stage uploads inline when its layout would not fit beside the disk floor. The estimate is one and a half times
  the parent's layout, or 60 GiB without one.
- A broken connection is retried like any other push (`PUSH_MAX_ATTEMPTS`). One attempt ends after three hours.

## The runtime stage

The package build and the wheels usually name the android image by its registry digest, so they need its upload. On one
host that wait took 8 to 10 minutes per image, with an idle CPU.

A build of [`family-run.sh`](family-run.md) does not wait. It packages from the android layout on the disk and exports the
wheels from the same layout ([`RUNTIME_WHEELS_SOURCE=export`](linux-cross-builds.md#the-wrappers-wheelhouse-two-deliveries)).
The chain still waits for the uploads before it reports success, and only then does the family publish the image.

The stage waits as before in these cases:

- The chain publishes by itself (`CROSS_RUNTIME_DEFER_PUBLISH` is not 1).
- `RUNTIME_WHEELS_SOURCE=image` is set.
- An arch has a flutter stage, as riscv64 does. The package names that image by its registry digest.
- A layout is missing, or it holds another image than the pinned one.

## Turning it off

`CROSS_ASYNC_PUSH=0` makes each stage wait for its own upload. `CROSS_LOCAL_CONTEXT_HANDOFF=0` and `BUILD_ATTEST` do
the same: the first forbids layouts, and attestations add a second manifest to them.

`build-cross-stage.sh` builds one stage and always uploads inline.

## In the log

The lines start with `[stage-upload]`, `[runtime-push]` and `[push <stage>-<arch>]`. The wrapper uploads of the runtime
lane use [the same queue code](linux-cross-builds.md#the-wrapper-push-runs-beside-the-next-build). `queue drained` says
how long the chain still waited at the end.

## What the tests cover

`linux/scripts/tests/test-no-push-android-pin.sh` covers what the runtime stage hands to the package build.
`linux/scripts/tests/test-stage-uploads.sh` runs the real stage functions with a stub `nerdctl` and a stub `crane`. It
covers the order, the digest check, retries, a full disk and a chain that fails. It does not cover BuildKit's export or a
real registry. `test-keep-stage-digest.sh` covers the kept digest over written layouts.
