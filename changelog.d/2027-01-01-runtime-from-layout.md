# 2027-01-01 — A family build packages its image during the upload

- A build of `family-run.sh` no longer waits for the android upload before it packages the image. It reads the android
  layout on the disk instead ([how](../docs/stage-uploads.md#the-runtime-stage)). The wait took 459 s and 579 s in the last
  two amd64 builds, with an idle CPU. riscv64 still waits, because its flutter image comes from the registry.
