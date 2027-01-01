# 2027-01-01 — A stage from the cache no longer rebuilds its children

- The media stage came wholly from the cache and still got a new digest, because BuildKit had picked records with other
  timestamps. Android then built again for 28 minutes. A stage with the same content now keeps the digest of its last build
  ([how](../docs/stage-uploads.md#the-same-content-keeps-its-digest)).
