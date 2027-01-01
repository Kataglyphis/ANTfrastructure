#!/usr/bin/env bash
# lib/keep-stage-digest.py through the real stage recorder: docs/stage-uploads.md#the-same-content-keeps-its-digest
set -u
# test-deps: linux/scripts/01-core/*.sh linux/scripts/lib/keep-stage-digest.py
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
t_private_tmpdir
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
W="$(mktemp -d)"
trap 'rm -rf "${W}"' EXIT

# <dir> <time> <layer> [env] [parent]: the layout BuildKit would write; the embedded cache carries the time too.
cat > "${W}/layout.py" <<'PY'
import hashlib, json, pathlib, sys
out, time, layer, env, parent = (sys.argv[1:] + ["A=1", "p1"][len(sys.argv) - 4:])[:5]
root = pathlib.Path(out); (root / "blobs/sha256").mkdir(parents=True, exist_ok=True)
def put(value):
    data = json.dumps(value).encode(); name = hashlib.sha256(data).hexdigest()
    (root / "blobs/sha256" / name).write_bytes(data); return {"digest": "sha256:" + name, "size": len(data)}
config = put({"created": time, "moby.buildkit.cache.v0": time * 9, "config": {"Env": [env]}, "rootfs": {"diff_ids": [layer]}, "history": [{"created": time, "created_by": "COPY a"}]})
kind = "application/vnd.oci.image.manifest.v1+json"
entry = {"mediaType": kind, **put({"mediaType": kind, "config": config, "layers": [{"digest": layer}], "annotations": {"parent": parent}})}
(root / "index.json").write_text(json.dumps({"schemaVersion": 2, "manifests": [entry]}))
PY
_layout() { rm -rf "${W}/out"; python3 "${W}/layout.py" "${W}/out" "$@"; }
_digest() { python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["manifests"][0]["digest"])' "${W}/out/index.json"; }

# <tag>: records the layout in ${W}/out as that stage, and prints the log, the pin and what the upload would send.
_record() {
  CROSS_CONTEXT_ROOT="${W}/contexts" bash -c '
    source "$1/lib-orchestrator.sh"
    cross_handoff_name() { printf "%s-%s" "$1" "$2"; }
    _cross_stage_run_capture_pin() { echo "PIN ${5##*@}"; }
    stage_upload_queue() { echo "QUEUE $(oci_layout_digests "${_CROSS_STAGE_LAYOUT}")"; }
    cross_handoff_release_parent() { :; }
    _CROSS_STAGE_LAYOUT="$2"
    _cross_stage_uploads_record media amd64 media-amd64 "$3"; echo "RC=$?"' _ "${SCRIPTS}" "${W}/out" "reg.example/repo:$1" 2>&1
}

t_case "the same content with other timestamps keeps the first digest, for the pin and the upload"
_layout 2027-01-01 layer1; first="$(_digest)"
t_assert_contains "$(_record media)" "new content ${first}"
_layout 2027-01-02 layer1; second="$(_digest)"
t_assert_contains "$([ "${first}" != "${second}" ] && echo differ)" "differ" "BuildKit gives the second build another digest"
out="$(_record media)"
t_assert_contains "${out}" "${second} keeps the digest ${first}"
t_assert_contains "${out}" "PIN ${first}"
t_assert_contains "${out}" "QUEUE ${first}"

t_case "the layout stays complete: its index names a manifest and a config that are there, by hash and size"
t_assert_eq "ok" "$(python3 - "${W}/out" <<'PY'
import hashlib
import json
import pathlib
import sys

root = pathlib.Path(sys.argv[1])
entry = json.loads((root / "index.json").read_text())["manifests"][0]


def blob(d):
    data = (root / "blobs/sha256" / d["digest"][7:]).read_bytes()
    if hashlib.sha256(data).hexdigest() != d["digest"][7:] or len(data) != d["size"]:
        sys.exit(f"{d} is not in the layout")
    return data


blob(json.loads(blob(entry))["config"])
print("ok")
PY
)"

t_case "another layer, setting or parent is new content"
for change in "layer2" "layer1 A=2" "layer1 A=1 p2"; do
  _layout 2027-01-01 layer1; _record media > /dev/null
  # shellcheck disable=SC2086
  _layout 2027-01-03 ${change}; new="$(_digest)"
  out="$(_record media)"
  t_assert_contains "${out}" "new content ${new}" "${change}"
  t_assert_contains "${out}" "PIN ${new}" "${change}"
done

t_case "each tag remembers its own image"
_layout 2027-01-01 layer1; _record media > /dev/null; _layout 2027-01-02 layer1; other="$(_digest)"
t_assert_contains "$(_record media-nvidia)" "PIN ${other}"

t_case "a damaged memory counts as none, and a layout without its files keeps its own digest"
_layout 2027-01-04 layer1; fourth="$(_digest)"
printf '{' > "${W}/contexts-digests/media/config.json"
t_assert_contains "$(_record media)" "new content ${fourth}"
_layout 2027-01-05 layer1; fifth="$(_digest)"; rm -r "${W}/out/blobs"
out="$(_record media)"
t_assert_contains "${out}" "it keeps its new digest"
t_assert_contains "${out}" "PIN ${fifth}"
t_assert_contains "${out}" "RC=0"

t_summary
