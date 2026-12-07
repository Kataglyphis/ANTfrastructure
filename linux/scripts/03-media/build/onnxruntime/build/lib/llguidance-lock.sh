#!/usr/bin/env bash
# shellcheck shell=bash
# Sourced by 60-build-genai.sh and the Android GenAI build; the caller defines err.

# <llguidance src> <upstream dir>: llguidance's lock pins crates with advisories; the hub's bumps go in before Corrosion builds (CON333).
genai_patch_llguidance_lock() {
  bash "${GENAI_APPLY_PATCH:-/opt/scripts/core/apply-patch.sh}" "$2/patches/0001-cargo-lock-security-bumps.patch" "$1" \
    "llguidance Cargo.lock: the security pins of $2/security-pins.txt" || err "cannot apply llguidance's lock bumps to $1"
  genai_check_llguidance_lock "$1" "$2"
}

# <llguidance src> <upstream dir>: after the build too, so a lock cargo rewrote cannot ship a refused version.
genai_check_llguidance_lock() {
  "${HOST_PYTHON:-python3}" -I "$2/check-cargo-lock.py" --lock "$1/Cargo.lock" --pins "$2/security-pins.txt" \
    || err "llguidance at $1 locks a crate its security pin refuses"
}

# <llguidance src> <out_dir> <upstream dir> <rust target>: the crates llguidance links in ship their own texts too (CON327).
genai_install_llguidance_crate_licenses() {
  local dest="$2/licenses/onnxruntime-genai/llguidance-crates" home
  rm -rf "${dest}" || err "cannot clear ${dest}"
  # A scratch CARGO_HOME, so the whole lock's crates never land in the image's /usr/local/cargo layer.
  home="$(mktemp -d "${TMPDIR:-/tmp}/genai-crate-licenses.XXXXXX")" || err "cannot create a scratch CARGO_HOME"
  # The build downloads only what it compiles; cargo metadata reads every locked crate, the host's too.
  local failed=""
  (cd "$1" && CARGO_HOME="${home}" "${GENAI_CARGO:-cargo}" fetch --locked) || failed="cargo cannot fetch llguidance's locked crates into ${home}"
  [ -n "${failed}" ] || CARGO_HOME="${home}" "${HOST_PYTHON:-python3}" "${GENAI_CARGO_LICENSE_STAGER:-/opt/scripts/06-packaging/stage-cargo-licenses.py}" \
    --workspace "$1" --root-package llguidance --target "$4" --policy "$3/crate-license-policy.json" --output-dir "${dest}" \
    || failed="cannot stage the licence texts of llguidance's crates from $1 into ${dest}"
  # The scratch CARGO_HOME goes before a refusal, so a failed stage leaves nothing in TMPDIR.
  rm -rf "${home}"
  [ -z "${failed}" ] || err "${failed}"
}
