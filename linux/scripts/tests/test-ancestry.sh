#!/usr/bin/env bash
# Local ancestry fixtures cover provenance policy, not registry access or container execution.
# shellcheck disable=SC2218
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE_DIR="${TESTS_DIR}/../01-core"
source "${TESTS_DIR}/test-harness.sh"

# ancestry.sh expects logging and the stage graph from its caller; stubbed here.
log()  { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }

CROSS_STAGE_ORDER=(base compiler sdk flutter media android runtime)
declare -A _PARENT=( [compiler]=base [sdk]=compiler [flutter]=sdk [media]=sdk [android]=media [runtime]=android )
declare -A _PARENT_ARCH=( [riscv64/media]=flutter )
cross_stage_parent() {
  if [ -n "${2:-}" ] && [ -n "${_PARENT_ARCH[${2}/$1]+set}" ]; then printf '%s' "${_PARENT_ARCH[${2}/$1]}"; return 0; fi
  printf '%s' "${_PARENT[$1]:-}"
}
cross_stage_is_per_arch() { case "$1" in sdk|flutter|media|android) return 0 ;; *) return 1 ;; esac; }
cross_stage_applicable_arches() { arch_list_to_words "${2:-}"; }
cross_stage_applies() { if [ "$1" = flutter ] && [ "${2:-}" != riscv64 ]; then return 1; fi; return 0; }
cross_stage_tag() {
  if cross_stage_is_per_arch "$1"; then printf 'repo/img:cross-%s-%s' "$1" "${2:-}"
  else printf 'repo/img:%s' "$1"; fi
}
arch_list_to_words() { printf '%s' "${1//,/ }"; }

source "${CORE_DIR}/ancestry.sh"

# ---------------------------------------------------------------------------
t_case "ancestry_output_annotations emits nothing without a parent (base stage)"
t_assert_eq "" "$(ancestry_output_annotations "" "")"
t_assert_eq "" "$(ancestry_output_annotations "" "base")"

t_case "ancestry_output_annotations records the pin and the parent stage name"
t_assert_eq ",annotation.org.kataglyphis.parent-digest=repo/img@sha256:aaa,annotation.org.kataglyphis.parent-stage=compiler" \
            "$(ancestry_output_annotations "repo/img@sha256:aaa" "compiler")"

t_case "ancestry_output_annotations omits the stage key when the name is unknown"
t_assert_eq ",annotation.org.kataglyphis.parent-digest=repo/img@sha256:aaa" \
            "$(ancestry_output_annotations "repo/img@sha256:aaa" "")"

t_case "a comma in the pin is refused, never emitted into the --output spec"
# A comma would split the exporter spec, so the annotation is dropped instead.
t_assert_eq "" "$(ancestry_output_annotations "repo/img@sha256:a,b" "sdk" 2>/dev/null)"

# ---------------------------------------------------------------------------
t_case "_ancestry_digest_of reduces a pinned ref to its digest"
t_assert_eq "sha256:abc" "$(_ancestry_digest_of "ghcr.io/o/r:tag@sha256:abc")"
t_assert_eq "sha256:abc" "$(_ancestry_digest_of "sha256:abc")"

# manifest-annotation.py: annotations live only in the base64 `Raw` of `nerdctl manifest inspect --verbose`.
_mk_inspect_json() {
  local annotations="$1"
  python3 - "${annotations}" <<'PY'
import base64
import json
import sys

manifest = {"schemaVersion": 2, "layers": []}
ann = json.loads(sys.argv[1])
if ann:
    manifest["annotations"] = ann
raw = base64.b64encode(json.dumps(manifest).encode()).decode()
print(json.dumps({"Ref": "repo/img:t", "Descriptor": {"digest": "sha256:x"}, "Raw": raw}))
PY
}

KEY="org.kataglyphis.parent-digest"

t_case "manifest-annotation.py extracts the annotation out of Raw"
out="$(_mk_inspect_json '{"org.kataglyphis.parent-digest":"repo/img@sha256:parent"}' \
       | python3 "${CORE_DIR}/manifest-annotation.py" "${KEY}")"
t_assert_eq "repo/img@sha256:parent" "${out}"

t_case "absent annotation exits 2 (unknown provenance, not a hard error)"
_mk_inspect_json '{}' | python3 "${CORE_DIR}/manifest-annotation.py" "${KEY}" >/dev/null 2>&1
t_assert_eq "2" "$?"

t_case "unusable input exits 1"
printf 'not json' | python3 "${CORE_DIR}/manifest-annotation.py" "${KEY}" >/dev/null 2>&1
t_assert_eq "1" "$?"

t_case "a manifest list uses its first entry"
out="$( { printf '['; _mk_inspect_json '{"org.kataglyphis.parent-digest":"repo/img@sha256:first"}'; printf ']'; } \
       | python3 "${CORE_DIR}/manifest-annotation.py" "${KEY}")"
t_assert_eq "repo/img@sha256:first" "${out}"

# _ancestry_check_link: the verdict, with the two registry reads stubbed.
RECORDED=""
CURRENT=""
ancestry_recorded_parent() { [ -n "${RECORDED}" ] || return 2; printf '%s' "${RECORDED}"; }
registry_pin_ref()         { [ -n "${CURRENT}" ]  || return 1; printf '%s' "${CURRENT}"; }

t_case "matching digests pass"
RECORDED="repo/img@sha256:same"; CURRENT="repo/img@sha256:same"
t_assert_ok _ancestry_check_link "repo/img:child" "repo/img:parent" "compiler->sdk"

t_case "a parent rebuilt after the child is a hard failure"
RECORDED="repo/img@sha256:old"; CURRENT="repo/img@sha256:new"
t_assert_fails _ancestry_check_link "repo/img:child" "repo/img:parent" "compiler->sdk"

t_case "repo prefix may differ; the digest is the identity claim"
# --image-repo can legitimately move the chain to another registry path.
RECORDED="old/repo@sha256:same"; CURRENT="new/repo@sha256:same"
t_assert_ok _ancestry_check_link "repo/img:child" "repo/img:parent" "compiler->sdk"

t_case "an image without the annotation warns but does not fail the build"
# Pre-existing images predate the annotation: provenance is unknown, not bad.
RECORDED=""; CURRENT="repo/img@sha256:new"
t_assert_ok _ancestry_check_link "repo/img:child" "repo/img:parent" "compiler->sdk"

t_case "an unresolvable parent tag is the build's problem, not an ancestry violation"
RECORDED="repo/img@sha256:old"; CURRENT=""
t_assert_ok _ancestry_check_link "repo/img:child" "repo/img:parent" "compiler->sdk"

# ---------------------------------------------------------------------------
t_case "ancestry_assert_chain is a no-op from base (nothing prior can be stale)"
RECORDED="repo/img@sha256:old"; CURRENT="repo/img@sha256:new"   # would fail if checked
t_assert_ok ancestry_assert_chain "base" "amd64"

t_case "a partial run walks the ancestors and fails on the stale one"
RECORDED="repo/img@sha256:old"; CURRENT="repo/img@sha256:new"
t_assert_fails ancestry_assert_chain "media" "amd64"

t_case "a partial run passes when every ancestor is current"
RECORDED="repo/img@sha256:same"; CURRENT="repo/img@sha256:same"
t_assert_ok ancestry_assert_chain "media" "amd64,arm64"

# Links are labelled parent->child; media's riscv64 edge is flutter, amd64's is sdk.
_link_count() { ancestry_assert_chain android "$1" 2>&1 | grep -c -F "$2"; }

t_case "a riscv64 partial run from android walks media's flutter edge"
RECORDED="repo/img@sha256:same"; CURRENT="repo/img@sha256:same"
t_assert_eq "1" "$(_link_count riscv64 'flutter→media (riscv64)')"
t_assert_eq "0" "$(_link_count riscv64 'sdk→media (riscv64)')"

t_case "a stale riscv64 flutter link fails the walk and names that link"
RECORDED="repo/img@sha256:old"; CURRENT="repo/img@sha256:new"
t_assert_fails ancestry_assert_chain android riscv64
t_assert_eq "1" "$(_link_count riscv64 'flutter→media (riscv64)')"

t_case "an amd64 partial run from android keeps media on sdk"
RECORDED="repo/img@sha256:same"; CURRENT="repo/img@sha256:same"
t_assert_eq "1" "$(_link_count amd64 'sdk→media (amd64)')"
t_assert_eq "0" "$(_link_count amd64 'flutter')"

# The real graph, where flutter stands beside media, with only the flutter image out of date.
_flutter_stale() {
  unset '_PARENT_ARCH[riscv64/media]'
  ancestry_recorded_parent() {
    if [ "$1" = repo/img:cross-flutter-riscv64 ]; then printf 'repo/img@sha256:older'; else printf 'repo/img@sha256:same'; fi
  }
  ancestry_assert_chain "$@" 2>&1
}

t_case "a riscv64 run that starts behind flutter refuses a stale flutter image"
for _from in media android runtime; do
  out="$(_flutter_stale "${_from}" riscv64; echo "rc=$?")"
  t_assert_contains "${out}" "sdk→flutter (riscv64)" "from ${_from}: the link is named"
  t_assert_contains "${out}" "rc=1" "from ${_from}: the run stops"
done

t_case "a run that builds flutter, ends before runtime or has no riscv64 does not ask for it"
for _run in 'sdk riscv64' 'flutter riscv64' 'media riscv64 android' 'runtime amd64,arm64'; do
  read -r -a _args <<< "${_run}"
  t_assert_eq "rc=0" "$(_flutter_stale "${_args[@]}" >/dev/null; echo "rc=$?")" "${_run}"
done

t_case "the chain tells the check where its run ends"
t_assert_eq "media riscv64 android" "$(
  eval "$(t_fn_src "${TESTS_DIR}/../build-cross-chain.sh" _chain_assert_ancestry)"
  is_dry_run() { return 1; }
  ancestry_assert_chain() { printf '%s' "$*"; }
  FROM_STAGE=media TARGET_ARCHES=riscv64 TO_STAGE=android CROSS_NO_PUSH=0 CROSS_VERIFY_ANCESTRY=1 _chain_assert_ancestry
)"

# XC3: run-id annotation + generation coherence
t_case "ancestry_run_id_annotation emits the run-id annotation fragment"
t_assert_eq ",annotation.org.kataglyphis.run-id=r-123" \
            "$(ancestry_run_id_annotation "r-123")"

t_case "ancestry_run_id_annotation emits nothing for an empty run id"
t_assert_eq "" "$(ancestry_run_id_annotation "")"

t_case "ancestry_run_id_annotation refuses a comma (would corrupt --output)"
t_assert_eq "" "$(ancestry_run_id_annotation "a,b" 2>/dev/null)"

t_case "manifest-annotation.py extracts the run-id key too"
out="$(_mk_inspect_json '{"org.kataglyphis.run-id":"20260813-run"}' \
       | python3 "${CORE_DIR}/manifest-annotation.py" "org.kataglyphis.run-id")"
t_assert_eq "20260813-run" "${out}"

t_case "_ancestry_distinct_nonempty dedups and drops empties"
t_assert_eq $'a\nb' "$(_ancestry_distinct_nonempty a b a "" b)"
t_assert_eq "" "$(_ancestry_distinct_nonempty "" "" "")"

t_case "a coherent single-run wrapper set passes silently"
t_assert_ok ancestry_run_ids_coherent "run-A" "run-A" "run-A"

t_case "one arch on a different generation is INCOHERENT (refused)"
t_assert_fails ancestry_run_ids_coherent "run-A" "run-A" "run-B"

t_case "absent run-ids are unknown provenance, not a distinct generation"
t_assert_ok ancestry_run_ids_coherent "run-A" "" "run-A"
t_assert_ok ancestry_run_ids_coherent "" "" ""

t_case "a single arch is trivially coherent"
t_assert_ok ancestry_run_ids_coherent "run-A"

# XC2: annotation threading helpers (runtime-build-fns.sh + tag-naming.sh)
source "${CORE_DIR}/tag-naming.sh"
source "${CORE_DIR}/runtime-build-fns.sh"

t_case "runtime_android_pin_varname sanitizes the arch into a legal identifier"
t_assert_eq "RUNTIME_ANDROID_PIN_amd64"   "$(runtime_android_pin_varname amd64)"
t_assert_eq "RUNTIME_ANDROID_PIN_riscv64" "$(runtime_android_pin_varname riscv64)"
t_assert_eq "RUNTIME_ANDROID_PIN_a_b"     "$(runtime_android_pin_varname "a-b")"

t_case "runtime_android_pin: threaded pin wins, and a resume resolves instead of dropping"
# Unset, it resolves the android tag when a repo is configured, so a resume keeps its parent-digest.
unset RUNTIME_ANDROID_PIN_arm64 || true
( unset IMAGE_REPO IMAGE_REGISTRY_PREFIX 2>/dev/null || true
  t_assert_eq "" "$(runtime_android_pin arm64)" )
RUNTIME_ANDROID_PIN_arm64="repo@sha256:android"
t_assert_eq "repo@sha256:android" "$(runtime_android_pin arm64)"
unset RUNTIME_ANDROID_PIN_arm64

t_case "runtime_image_output_arg folds parent-digest + run-id into the exporter"
CROSS_RUN_ID="run-XYZ"
out="$(runtime_image_output_arg "repo:runtime-arm64" "repo@sha256:android" "android" "run-XYZ")"
t_assert_eq "type=image,name=repo:runtime-arm64,annotation.org.kataglyphis.parent-digest=repo@sha256:android,annotation.org.kataglyphis.parent-stage=android,annotation.org.kataglyphis.run-id=run-XYZ" \
            "${out}"

t_case "runtime_image_output_arg with no parent pin records only the run-id"
t_assert_eq "type=image,name=repo:runtime-arm64,annotation.org.kataglyphis.run-id=run-XYZ" \
            "$(runtime_image_output_arg "repo:runtime-arm64" "" "" "run-XYZ")"

t_case "runtime_image_output_arg with nothing recordable reduces to a plain -t equivalent"
t_assert_eq "type=image,name=repo:runtime-arm64" \
            "$(runtime_image_output_arg "repo:runtime-arm64" "" "" "")"

# `-t` plus labels: the annotated exporter creates no local tag here, and config-blob labels survive `-t` and push.
t_case "append_runtime_image_output stamps -t plus provenance labels (not pushed)"
_out=()
append_runtime_image_output _out "repo:runtime-arm64" 0 "repo@sha256:android" android
t_assert_eq "-t repo:runtime-arm64 --output type=docker,compression=zstd,oci-mediatypes=true --label org.kataglyphis.run-id=run-XYZ --label org.kataglyphis.parent-digest=repo@sha256:android --label org.kataglyphis.parent-stage=android" \
            "${_out[*]}"

t_case "append_runtime_image_output stamps the same labels on the push path (RTCACHE3: still -t)"
_out=()
append_runtime_image_output _out "repo:runtime-arm64" 1 "repo@sha256:android" android
t_assert_eq "-t repo:runtime-arm64 --output type=docker,compression=zstd,oci-mediatypes=true --label org.kataglyphis.run-id=run-XYZ --label org.kataglyphis.parent-digest=repo@sha256:android --label org.kataglyphis.parent-stage=android" \
            "${_out[*]}"

t_case "append_runtime_image_output emits no label when nothing is recordable, and leaves the packing to nerdctl for gzip"
_out=()
( CROSS_RUN_ID="" ; export CROSS_LAYER_COMPRESSION=gzip ; append_runtime_image_output _out "repo:runtime-arm64" 1 "" "" ; printf '%s' "${_out[*]}" ) \
  > /tmp/_ario_none.$$ 2>/dev/null
t_assert_eq "-t repo:runtime-arm64" "$(cat /tmp/_ario_none.$$)"
rm -f /tmp/_ario_none.$$

t_case "ancestry_label_args: run-id only, no parent -> no parent labels"
_out=()
ancestry_label_args _out "" "" "run-ONLY"
t_assert_eq "--label org.kataglyphis.run-id=run-ONLY" "${_out[*]}"

t_case "ancestry_label_args: parent-stage is dropped when the pin is empty"
_out=()
ancestry_label_args _out "" android ""
t_assert_eq "" "${_out[*]}"

# `$(printf '\n')` is empty after substitution, so a newline guard built on it matches every value.
t_case "ancestry_label_args: an ordinary value is NOT mistaken for a newline"
_out=()
ancestry_label_args _out "repo@sha256:deadbeef" android "run-1"
t_assert_eq "--label org.kataglyphis.run-id=run-1 --label org.kataglyphis.parent-digest=repo@sha256:deadbeef --label org.kataglyphis.parent-stage=android" \
            "${_out[*]}"

t_case "ancestry_label_args: a genuine embedded newline IS refused"
_out=()
ancestry_label_args _out "$(printf 'repo@sha256:a\nevil')" android "run-1"
t_assert_eq "--label org.kataglyphis.run-id=run-1" "${_out[*]}"

t_case "ancestry_recorded_label reports absent (exit 2) for an unstamped image"
NERDCTL_BIN="$(command -v true)" ancestry_recorded_label "repo:whatever" "org.kataglyphis.run-id" >/dev/null 2>&1
t_assert_eq "2" "$?"

# The label/registry reader layer

# An env-driven fake nerdctl, so fresh, diverged and no-registry are all reachable.
_stub_nerdctl="$(mktemp)"
cat >"${_stub_nerdctl}" <<'STUB'
#!/usr/bin/env bash
case "$1 $2" in
  "image inspect")
    case "$*" in
      *RepoDigests*) printf '["repo@%s"]' "${STUB_LOCAL_DIGEST:-sha256:LOCAL}" ;;
      *) printf '%s' "${STUB_LABEL_VALUE:-}" ;;
    esac
    ;;
esac
exit 0
STUB
chmod +x "${_stub_nerdctl}"

# Exported: the stub is external, and a `VAR=x` prefix applies only after `$(fn)` has expanded.
export NERDCTL_BIN="${_stub_nerdctl}"

t_case "ancestry_recorded_label returns the label when local bytes ARE the registry copy"
registry_pin_ref() { printf 'repo@sha256:LOCAL'; }
export STUB_LABEL_VALUE="run-FRESH" STUB_LOCAL_DIGEST="sha256:LOCAL"
t_assert_eq "run-FRESH" "$(ancestry_recorded_label repo:tag org.kataglyphis.run-id)"

t_case "ancestry_recorded_label REFUSES a stale local tag rather than answering from the wrong image"
registry_pin_ref() { printf 'repo@sha256:REMOTE'; }
export STUB_LABEL_VALUE="run-STALE" STUB_LOCAL_DIGEST="sha256:LOCAL"
ancestry_recorded_label repo:tag org.kataglyphis.run-id >/dev/null 2>&1
t_assert_eq "1" "$?"

t_case "ancestry_recorded_label answers for a local-only image (registry unresolvable)"
registry_pin_ref() { return 1; }
export STUB_LABEL_VALUE="run-LOCALONLY"
t_assert_eq "run-LOCALONLY" "$(ancestry_recorded_label repo:tag org.kataglyphis.run-id)"

t_case "ancestry_recorded_label reports absent(2) when the image carries no such label"
registry_pin_ref() { return 1; }
export STUB_LABEL_VALUE=""
ancestry_recorded_label repo:tag org.kataglyphis.run-id >/dev/null 2>&1
t_assert_eq "2" "$?"

t_case "ancestry_recorded_provenance falls back to the registry when the local store cannot answer"
registry_pin_ref() { return 1; }
ancestry_recorded_registry_label() { printf 'run-FROM-REGISTRY'; }
export STUB_LABEL_VALUE=""
t_assert_eq "run-FROM-REGISTRY" "$(ancestry_recorded_provenance repo:tag org.kataglyphis.run-id)"

t_case "ancestry_recorded_provenance falls back to ANNOTATIONS (cross lane) when no label exists"
ancestry_recorded_registry_label() { return 2; }
ancestry_recorded_annotation() { printf 'run-FROM-ANNOTATION'; }
export STUB_LABEL_VALUE=""
t_assert_eq "run-FROM-ANNOTATION" "$(ancestry_recorded_provenance repo:tag org.kataglyphis.run-id)"

t_case "ancestry_recorded_provenance keeps 'absent'(2) distinct from 'unreadable'(1)"
ancestry_recorded_registry_label() { return 2; }
ancestry_recorded_annotation() { return 1; }
export STUB_LABEL_VALUE=""
ancestry_recorded_provenance repo:tag org.kataglyphis.run-id >/dev/null 2>&1
t_assert_eq "2" "$?"

t_case "ancestry_recorded_provenance reports unreadable(1) when NO reader could look at the image"
ancestry_recorded_label() { return 1; }
ancestry_recorded_registry_label() { return 1; }
ancestry_recorded_annotation() { return 1; }
ancestry_recorded_provenance repo:tag org.kataglyphis.run-id >/dev/null 2>&1
t_assert_eq "1" "$?"

_assert_requested_stamp() {
  local expected="$1" reader_status="$2" reader_value="$3" requested="$4" status=0
  (
    ancestry_recorded_label() { printf '%s' "$reader_value"; return "$reader_status"; }
    CROSS_RUN_ID="$requested" runtime_assert_provenance_stamped repo:wrapper >/dev/null 2>&1
  ) || status=$?
  t_assert_eq "$expected" "$status"
}

# An inert stamp must fail the build; an unreadable image must not.
t_case "runtime_assert_provenance_stamped FAILS when the requested label did not land"
_assert_requested_stamp 1 2 '' run-XYZ

t_case "runtime_assert_provenance_stamped PASSES when the label is there"
_assert_requested_stamp 0 0 run-XYZ run-XYZ

t_case "runtime_assert_provenance_stamped does NOT fail a build merely because inspect is unavailable"
_assert_requested_stamp 0 1 '' run-XYZ

t_case "runtime_assert_provenance_stamped is inert when no run id was requested"
_assert_requested_stamp 0 2 '' ''

unset NERDCTL_BIN STUB_LABEL_VALUE STUB_LOCAL_DIGEST
rm -f "${_stub_nerdctl}"


# From --from-stage compiler there is no link above, which is legitimate.
t_case "no ancestor links above the start stage is not a failure"
t_assert_contains "$(cat "${TESTS_DIR}/../01-core/ancestry.sh")" "_ANCESTRY_LINKS_FOUND" \
  "the guard must separate 'nothing to compare' from 'nothing resolved'"
t_assert_contains "$(cat "${TESTS_DIR}/../01-core/ancestry.sh")" "no ancestor links to compare above"

t_summary
