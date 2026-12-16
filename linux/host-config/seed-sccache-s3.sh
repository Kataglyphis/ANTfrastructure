#!/usr/bin/env bash
# Seeds sccache's shared S3 bucket from this host's sccache-<arch> cachemounts ([--dry-run] [--arches a,b] [--allow-large] [--workers N] [--image REF]): docs/linux-host-setup.md#b9-the-shared-s3-level-for-sccache

_SEED_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SEED_BATCH="${SEED_BATCH:-1000}"

_seed_say() { printf '[seed] %s\n' "$*"; }

_seed_gib() { awk -v b="$1" 'BEGIN { printf "%.1f", b / 1073741824 }'; }

# Reads the key from the RUN's secret through the level's own whitelist, so the seed and the build agree on it.
_seed_load_key() {
  # shellcheck source=linux/scripts/01-core/sccache-s3-level.sh
  source "${_SEED_DIR}/../scripts/01-core/sccache-s3-level.sh"
  local -A kv=()
  _sccache_s3_secret_read kv || return 1
  local ep="${kv[SCCACHE_ENDPOINT]%/}"
  case "${ep}" in
    *://*) ;;
    *) if [ "${kv[SCCACHE_S3_USE_SSL]:-true}" = true ]; then ep="https://${ep}"; else ep="http://${ep}"; fi ;;
  esac
  SEED_URL="${ep}/${kv[SCCACHE_BUCKET]}"
  SEED_REGION="${kv[SCCACHE_REGION]:-us-east-1}"
  SEED_KEY_ID="${kv[AWS_ACCESS_KEY_ID]}"
  SEED_SECRET="${kv[AWS_SECRET_ACCESS_KEY]}"
}

# The key reaches curl on stdin, since ps shows a command line.
_seed_curl() {
  printf 'user = "%s:%s"\n' "${SEED_KEY_ID}" "${SEED_SECRET}" \
    | curl -sS --retry 3 -K - --aws-sigv4 "aws:amz:${SEED_REGION}:s3" "$@"
}

# <cache-dir> <skip-file>: "<s3 key>\t<size>\t<file>" per object; a compile object sits one directory shallower on disk than in S3.
seed_local_objects() {
  find "$1" -type f -printf '%P\t%s\n' | awk -F'\t' -v dir="$1" -v skipfile="$2" '
    $1 ~ /^(preseed|bazel)\// || $1 ~ /(^|\/)\.sccache_check$/ { ex++; next }
    $1 ~ /^preprocessor\// { print $1 "\t" $2 "\t" dir "/" $1; next }
    {
      n = split($1, p, "/")
      if (n == 3 && length(p[3]) > 2 && substr(p[3], 1, 1) == p[1] && substr(p[3], 2, 1) == p[2]) {
        print p[1] "/" p[2] "/" substr(p[3], 3, 1) "/" p[3] "\t" $2 "\t" dir "/" $1
        next
      }
      odd++
    }
    END { print ex + 0 "\t" odd + 0 > skipfile }'
}

# "<key>\t<size>" for each <Contents> of one ListObjectsV2 page.
_seed_page_objects() {
  awk -v RS='<Contents>' 'NR > 1 {
    k = $0; sub(/.*<Key>/, "", k); sub(/<\/Key>.*/, "", k)
    s = $0; sub(/.*<Size>/, "", s); sub(/<\/Size>.*/, "", s)
    print k "\t" s
  }'
}

# "<key>\t<size>" for every object in the bucket; start-after pages on, since its keys need no escaping.
seed_bucket_objects() {
  local after="" page rows
  local -a q
  while :; do
    q=(-G --fail --data-urlencode list-type=2 --data-urlencode max-keys=1000)
    if [ -n "${after}" ]; then q+=(--data-urlencode "start-after=${after}"); fi
    page="$(_seed_curl "${q[@]}" "${SEED_URL}")" || { printf 'listing %s failed\n' "${SEED_URL%/*}" >&2; return 1; }
    rows="$(printf '%s' "${page}" | _seed_page_objects)"
    if [ -n "${rows}" ]; then printf '%s\n' "${rows}"; fi
    case "${page}" in *'<IsTruncated>true</IsTruncated>'*) ;; *) return 0 ;; esac
    after="$(printf '%s\n' "${rows}" | tail -n 1 | cut -f1)"
    [ -n "${after}" ] || { printf 'a truncated listing named no key\n' >&2; return 1; }
  done
}

# <local> <remote>: the local objects the bucket lacks, or holds at another size (s5cmd's --size-only).
seed_plan() {
  awk -F'\t' 'NR == FNR { have[$1] = $2; next } !(($1 in have) && have[$1] == $2)' "$2" "$1"
}

# <part> <codes>: the keys of <part> whose PUT did not answer 2xx, or did not answer at all.
_seed_failed_keys() {
  awk -F'\t' -v url="${SEED_URL}" 'NR == FNR { if ($0 ~ /^2/) { sub(/^[^ ]* /, ""); good[$0] = 1 }; next }
    !((url "/" $1) in good) { print $1 }' "$2" "$1"
}

# <plan> <workers> <failed-file>: PUTs the plan SEED_BATCH objects per curl; stops when a whole batch fails.
seed_upload() {
  local plan="$1" workers="$2" failed="$3" part ok n total tried=0 codes cfg stop=0
  total="$(wc -l < "${plan}")"
  codes="${plan}.codes"; cfg="${plan}.curlrc"
  split -l "${SEED_BATCH}" "${plan}" "${plan}.part."
  for part in "${plan}".part.*; do
    [ -f "${part}" ] || continue
    if [ "${stop}" = 1 ]; then cut -f1 "${part}" >> "${failed}"; continue; fi
    awk -F'\t' -v url="${SEED_URL}" '{ printf "url = \"%s/%s\"\nupload-file = \"%s\"\noutput = \"/dev/null\"\n", url, $1, $3 }' "${part}" > "${cfg}"
    _seed_curl -K "${cfg}" --parallel --parallel-max "${workers}" -w '%{http_code} %{url_effective}\n' > "${codes}" 2>/dev/null || true
    n="$(wc -l < "${part}")"
    ok="$(awk '$1 ~ /^2/ { c++ } END { print c + 0 }' "${codes}")"
    _seed_failed_keys "${part}" "${codes}" >> "${failed}"
    tried=$((tried + n))
    _seed_say "uploaded ${ok} of ${n} in this batch; ${tried} of ${total} planned objects tried"
    if [ "${ok}" -eq 0 ]; then
      _seed_say "the bucket took no PUT of a whole batch, so the seed stops"
      stop=1
    fi
  done
  return 0
}

# <file> <name>: the value of name= in a summary file, 0 when absent.
_seed_field() { awk -F= -v k="$2" '$1 == k { v = $2 } END { print v + 0 }' "$1"; }

# <list>: "<lines>\t<summed sizes>" of a "<key>\t<size>..." file.
_seed_tally() { awk -F'\t' '{ s += $2 } END { printf "%d\t%d\n", NR, s }' "$1"; }

# <work> <summary>: the plan's numbers as name=value lines, then one human line.
_seed_summarize() {
  local work="$1" out="$2" ex odd n b un ub
  IFS=$'\t' read -r ex odd < "${work}/skipped"
  IFS=$'\t' read -r n b < <(_seed_tally "${work}/local")
  IFS=$'\t' read -r un ub < <(_seed_tally "${work}/plan")
  printf 'objects=%s\nbytes=%s\nupload_objects=%s\nupload_bytes=%s\nexcluded=%s\nunknown=%s\n' \
    "${n}" "${b}" "${un}" "${ub}" "${ex}" "${odd}" > "${out}"
  _seed_say "${n} objects on disk; ${un} ($(_seed_gib "${ub}") GiB) not in the bucket; ${ex} excluded (preseed/, bazel/, .sccache_check), ${odd} of unknown layout left out"
}

# <cache-dir> <dry 0|1> <workers> <out-dir>: one arch's plan, written to <out-dir>/summary.env, and its upload unless dry.
seed_in_build() {
  local work rc=0
  work="$(mktemp -d)"
  _seed_in_build_work "${work}" "$@" || rc=$?
  rm -rf -- "${work:?}"
  return "${rc}"
}

_seed_in_build_work() {
  local work="$1" dir="$2" dry="$3" workers="$4" out="$5" failed
  mkdir -p "${out}"
  _seed_load_key || { _seed_say "no complete S3 key in the RUN's secret"; return 1; }
  seed_local_objects "${dir}" "${work}/skipped" > "${work}/local"
  if [ ! -s "${work}/local" ]; then
    _seed_say "the mounted sccache-<arch> cachemount holds no compile object; nothing to seed"
    return 1
  fi
  seed_bucket_objects > "${work}/remote" || return 1
  seed_plan "${work}/local" "${work}/remote" > "${work}/plan"
  _seed_summarize "${work}" "${out}/summary.env"
  if [ "${dry}" = 1 ]; then
    head -n 20 "${work}/plan" | cut -f1 | sed 's/^/  would upload /'
    return 0
  fi
  : > "${work}/failed"
  seed_upload "${work}/plan" "${workers}" "${work}/failed"
  failed="$(wc -l < "${work}/failed")"
  printf 'failed=%s\n' "${failed}" >> "${out}/summary.env"
  if [ "${failed}" -gt 0 ]; then
    head -n 20 "${work}/failed" | sed 's/^/  not uploaded: /'
    _seed_say "${failed} object(s) not uploaded; a rerun uploads only what the bucket still lacks"
    return 1
  fi
  return 0
}

# Half the cap in the tracked unit: eviction keeps 90 % of it, so a bigger seed crowds out every other host's working set.
seed_limit_bytes() {
  local cap
  cap="$(sed -n 's/.*[[:space:]=]CAP_GB=\([0-9][0-9]*\).*/\1/p' "${_SEED_DIR}/../sccache-s3/sccache-evict.service" | head -n 1)"
  [ -n "${cap}" ] || return 1
  printf '%s\n' "$(( cap * 1073741824 / 2 ))"
}

# The chain's own cachemount id, read-only, with the key as a secret and /tmp kept off the layer.
_seed_write_context() {
  local ctx="$1"
  cp "${_SEED_DIR}/seed-sccache-s3.sh" "${_SEED_DIR}/../scripts/01-core/sccache-s3-level.sh" "${ctx}/"
  cat > "${ctx}/Dockerfile" <<'EOF'
ARG SEED_IMAGE
FROM ${SEED_IMAGE} AS seed
ARG SEED_ARCH
ARG SEED_DRY_RUN=1
ARG SEED_WORKERS=32
ARG SEED_RUN_ID
RUN --mount=type=cache,target=/var/cache/sccache,id=sccache-${SEED_ARCH},ro \
    --mount=type=secret,id=sccache_s3,required=true \
    --mount=type=bind,source=seed-sccache-s3.sh,target=/seed/host-config/seed-sccache-s3.sh \
    --mount=type=bind,source=sccache-s3-level.sh,target=/seed/scripts/01-core/sccache-s3-level.sh \
    --mount=type=tmpfs,target=/tmp \
    bash /seed/host-config/seed-sccache-s3.sh --in-build /var/cache/sccache "${SEED_DRY_RUN}" "${SEED_WORKERS}" /out
FROM scratch
COPY --from=seed /out/ /
EOF
}

# <arch> <dry 0|1>: one seed build; its summary lands in ${SEED_CTX}/out-<arch>-<dry>/summary.env.
seed_build_arch() {
  # Never --no-cache: it resets every cache mount the build touches, and emptied the chain's sccache-<arch> once.
  run_nerdctl_build "${NERDCTL_BIN:-nerdctl}" --progress=plain "${SEED_SECRET_ARGS[@]}" \
    --build-arg "SEED_RUN_ID=$(date +%s%N)-$1-$2" \
    --build-arg "SEED_IMAGE=${SEED_IMAGE}" --build-arg "SEED_ARCH=$1" --build-arg "SEED_DRY_RUN=$2" \
    --build-arg "SEED_WORKERS=${SEED_WORKERS}" --output "type=local,dest=${SEED_CTX}/out-$1-$2" \
    -f "${SEED_CTX}/Dockerfile" "${SEED_CTX}"
}

_seed_switch() {
  case "$1" in
    --dry-run) SEED_DRY=1; return 1 ;;
    --allow-large) SEED_ALLOW_LARGE=1; return 1 ;;
  esac
  return 0
}

# Kept apart from the main, so a test can replace what it loads.
seed_host_load() {
  # shellcheck source=linux/scripts/01-core/artifact-common.sh
  source "${_SEED_DIR}/../scripts/01-core/artifact-common.sh"
  # shellcheck source=linux/scripts/01-core/disk-guard.sh
  source "${_SEED_DIR}/../scripts/01-core/disk-guard.sh"
  # shellcheck source=linux/host-config/host-cli.sh
  source "${_SEED_DIR}/host-cli.sh"
}

# The plan pass over every arch; prints "<objects> <bytes>" to upload.
_seed_plan_all() {
  local arch objects=0 bytes=0 s
  for arch in "${SEED_ARCH_LIST[@]}"; do
    _seed_say "planning ${arch} (cachemount sccache-${arch})" >&2
    seed_build_arch "${arch}" 1 >&2 || return 1
    s="${SEED_CTX}/out-${arch}-1/summary.env"
    objects=$((objects + $(_seed_field "${s}" upload_objects)))
    bytes=$((bytes + $(_seed_field "${s}" upload_bytes)))
  done
  printf '%s %s\n' "${objects}" "${bytes}"
}

# <arch>: bytes in BuildKit's sccache-<arch> cachemount, nothing when it holds no such record.
seed_cachemount_bytes() {
  _disk_guard_du_json --filter type==exec.cachemount \
    | jq -r --arg id "with id \"/sccache-$1\"" '[.[] | select((.description // "") | endswith($id)) | .size] | if length == 0 then empty else add end'
}

# A missing or empty record would have the seed mount a fresh, empty cachemount and report nothing to upload.
_seed_cachemounts_present() {
  local arch bytes
  for arch in "${SEED_ARCH_LIST[@]}"; do
    bytes="$(seed_cachemount_bytes "${arch}")"
    if [ -z "${bytes}" ] || [ "${bytes}" -lt 1048576 ]; then
      _seed_say "REFUSED: BuildKit holds no filled sccache-${arch} cachemount (${bytes:-no record}); build ${arch} first, or leave it out with --arches"
      return 3
    fi
    _seed_say "sccache-${arch}: $(_seed_gib "${bytes}") GiB in BuildKit's cachemount"
  done
  return 0
}

# Every refusal before a build: a running chain, an empty cachemount, no cap, no key; 0 when the seed may plan.
_seed_preconditions() {
  local busy
  busy="$(_disk_guard_build_procs)"
  if [ -n "${busy}" ]; then
    _seed_say "REFUSED: a chain or build is running, and the seed reads its cachemounts; stop it (stop-cross-chain.sh) or wait:"
    printf '%s\n' "${busy}" | sed 's/^/  /'
    return 3
  fi
  _seed_cachemounts_present || return $?
  SEED_LIMIT="$(seed_limit_bytes)" || { _seed_say "no CAP_GB in linux/sccache-s3/sccache-evict.service"; return 2; }
  SEED_SECRET_ARGS=()
  _cross_build_append_sccache_s3_secret SEED_SECRET_ARGS
  if [ "${#SEED_SECRET_ARGS[@]}" -eq 0 ]; then
    _seed_say "no S3 level on this host: run linux/host-config/set-sccache-s3-level.sh (or unset KATAGLYPHIS_SCCACHE_S3=off)"
    return 2
  fi
  return 0
}

# <bytes>: 0 when the upload may go ahead; a dry run only says what a real run would need.
_seed_size_guard() {
  _seed_say "total to upload: $(_seed_gib "$1") GiB (limit without --allow-large: $(_seed_gib "${SEED_LIMIT}") GiB, half the bucket cap)"
  if [ "$1" -le "${SEED_LIMIT}" ] || [ "${SEED_ALLOW_LARGE}" = 1 ]; then return 0; fi
  if [ "${SEED_DRY}" = 1 ]; then _seed_say "a real run needs --allow-large"; return 0; fi
  _seed_say "REFUSED: past half the cap the seed evicts the other hosts' working set; pass --allow-large to seed anyway"
  return 3
}

seed_host_main() {
  SEED_DRY=0 SEED_ALLOW_LARGE=0 SEED_ARCHES="${CROSS_DEFAULT_ARCHES:-amd64,arm64,riscv64}" SEED_WORKERS=32 SEED_IMAGE=""
  # shellcheck disable=SC2034  # read by name in parse_cli_value_options
  local -A opts=([--arches]=SEED_ARCHES [--workers]=SEED_WORKERS [--image]=SEED_IMAGE)
  host_cli_parse "${_SEED_DIR}/seed-sccache-s3.sh" opts _seed_switch "$@"
  SEED_ARCHES="$(normalize_target_arches "${SEED_ARCHES}")" || return 2
  IFS=',' read -r -a SEED_ARCH_LIST <<< "${SEED_ARCHES}"
  [ -n "${SEED_IMAGE}" ] || SEED_IMAGE="$(cross_base_tag)"
  local plan objects bytes arch rc=0
  _seed_preconditions || return $?
  SEED_CTX="$(mktemp -d)"
  trap 'rm -rf -- "${SEED_CTX:?}"' EXIT
  _seed_write_context "${SEED_CTX}"
  plan="$(_seed_plan_all)" || return 1
  read -r objects bytes <<< "${plan}"
  _seed_say "${objects} objects to upload"
  _seed_size_guard "${bytes}" || return $?
  if [ "${SEED_DRY}" = 1 ]; then _seed_say "dry run: nothing uploaded"; return 0; fi
  for arch in "${SEED_ARCH_LIST[@]}"; do
    _seed_say "seeding ${arch}"
    seed_build_arch "${arch}" 0 || rc=1
  done
  return "${rc}"
}

if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  set -euo pipefail
  if [ "${1:-}" = --in-build ]; then
    shift
    seed_in_build "$@"
    exit $?
  fi
  seed_host_load
  seed_host_main "$@"
  exit $?
fi
