# 2027-01-02 — BuildKit's limit of four parallel steps takes effect

`max-parallelism = 4` stood below the `gcpolicy` blocks of `linux/host-config/buildkitd.toml`. In TOML
it belonged to the last of them, and BuildKit dropped it without a word, so every branch of the media
stage ran at once. An arm64 media build used up 40 GB of memory and 34 GB of swap that way, and
BuildKit lost its client. The limit now stands in the worker's own table, and
`test-buildkitd-config.sh` checks both hosts' files for keys in the wrong place
([how the limit is used](../docs/build-parallelism-memory-tuning.md)).

A Linux build host needs `bash linux/host-config/apply-host-config.sh` and a restart of BuildKit.
