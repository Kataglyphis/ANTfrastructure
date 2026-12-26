#!/usr/bin/env bash
# Build the repaired librocdxg out of an AMD image that does not have it yet. docs/linux-amd-wsl.md#an-image-without-the-fix
set -euo pipefail
usage() {
  cat <<'USAGE'
usage: build-rocdxg.sh NEW_DIR [IMAGE]

Runs the image's own step (build/rocdxg/build-image.sh) in a throw-away container of IMAGE, by default the family's
:latest-rocm, and leaves librocdxg.so.1 in NEW_DIR. The image itself stays as it is.
USAGE
}
[[ "${1:-}" != --help ]] || { usage; exit 0; }
[[ $# -ge 1 && $# -le 2 ]] || { usage >&2; exit 2; }
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
engine="$(command -v nerdctl || command -v docker)" || { echo "ERROR: nerdctl or docker is missing" >&2; exit 1; }
image="${2:-$(bash "${root}/linux/scripts/ci-image-ref.sh")-rocm}"
mkdir -- "$1"
out="$(realpath -e "$1")"
work="$(mktemp -d)"; trap 'rm -rf "${work}"' EXIT
python3 "${root}/linux/scripts/stage-script-closure.py" migraphx-image --output "${work}/scripts" >/dev/null
chmod 755 "${work}"
"${engine}" run --rm --user 0 --entrypoint bash -v "${work}/scripts:/opt/scripts:ro" -v "${out}:/out" "${image}" -c \
  'bash /opt/scripts/03-media/build/rocdxg/build-image.sh /opt/rocm && cp -L /opt/rocm/lib/librocdxg.so.1 /out/'
[[ -f "${out}/librocdxg.so.1" ]] || { echo "ERROR: the container left no librocdxg.so.1 in ${out}" >&2; exit 1; }
echo "Built ${out}/librocdxg.so.1"
