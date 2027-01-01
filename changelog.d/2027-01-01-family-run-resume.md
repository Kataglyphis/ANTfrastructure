# 2027-01-01 — A stopped image run goes on, and it clears between its builds

- `family-run.sh --resume DIR` skips what the stopped run uploaded, and uploads a green build without building it again
  ([docs](../docs/family-run.md#going-on-after-a-stop)). Before, every new start began at the first arch of a variant.
- A `--split-arches` run drops the finished arch's own layers before the next arch starts
  ([docs](../docs/family-run.md#a-disk-too-small-for-all-arches)). The rebuild lost 11 hours to a full disk.
- The runtime lane packs each image once, as zstd. Before, nerdctl's default packed it with gzip on one core, 27 minutes
  for amd64's two exports, and the push packed it again
  ([docs](../docs/cross-build-verification.md#runtime-image-push-retries)).
