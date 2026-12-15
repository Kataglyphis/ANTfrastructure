#!/usr/bin/env bash
# seed-sccache-s3.sh: the disk-to-S3 key map and its excludes, the skip of what the bucket holds, dry run, the running-chain refusal and the size guard. Not a live bucket, curl's SigV4 or a real BuildKit cachemount.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"

SEED="${TESTS_DIR}/../../host-config/seed-sccache-s3.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
export KATAGLYPHIS_SCCACHE_S3_FILE="${WORK}/host-none.env"
SECRET_VALUE="s3cretVALUE"
export PUT_CODE=200

# A curl that answers ListObjectsV2 from LIST_PAGE<n>.xml and each PUT with PUT_CODE, logging what it saw.
mkdir -p "${WORK}/bin"
cat > "${WORK}/bin/curl" <<'EOF'
#!/usr/bin/env bash
log="${FAKE_LOG:?}"
printf 'ARGV %s\n' "$*" >> "${log}"
cat > /dev/null
cfg="" prev="" after=""
for a in "$@"; do
  if [ "${prev}" = -K ] && [ "${a}" != - ]; then cfg="${a}"; fi
  case "${a}" in start-after=*) after="${a#start-after=}" ;; esac
  prev="${a}"
done
if [ -z "${cfg}" ]; then
  if [ -z "${after}" ]; then cat "${FAKE_LIST}1.xml"; else cat "${FAKE_LIST}2.xml"; fi
  exit 0
fi
sed -n 's/^url = "\(.*\)"$/\1/p' "${cfg}" | while IFS= read -r url; do
  printf 'PUT %s\n' "${url}" >> "${log}"
  printf '%s %s\n' "${PUT_CODE}" "${url}"
done
EOF
chmod +x "${WORK}/bin/curl"

printf '%s\n' SCCACHE_BUCKET=sccache SCCACHE_ENDPOINT=http://s3.test:3900 SCCACHE_REGION=garage \
  AWS_ACCESS_KEY_ID=GKtest "AWS_SECRET_ACCESS_KEY=${SECRET_VALUE}" > "${WORK}/secret"

# A disk level as sccache 0.18 files it, plus what the seed must leave out.
CACHE="${WORK}/cache"
mkdir -p "${CACHE}/a/b" "${CACHE}/c/d" "${CACHE}/e/f" "${CACHE}/preprocessor/1/2/3" "${CACHE}/preseed" "${CACHE}/bazel/x" "${CACHE}/junk"
printf 'obj1' > "${CACHE}/a/b/ab1234"
printf 'obj22' > "${CACHE}/c/d/cd5678"
printf 'obj333' > "${CACHE}/e/f/ef9abc"
printf 'pp' > "${CACHE}/preprocessor/1/2/3/123def"
printf 'installer' > "${CACHE}/preseed/vs.exe"
printf 'bz' > "${CACHE}/bazel/x/action"
printf 'chk' > "${CACHE}/.sccache_check"
printf 'odd' > "${CACHE}/junk/zz"

# The bucket holds c/d/5/cd5678 at its size and e/f/9/ef9abc at another, over two pages.
printf '<ListBucketResult><IsTruncated>true</IsTruncated><Contents><Key>c/d/5/cd5678</Key><Size>5</Size></Contents></ListBucketResult>' > "${WORK}/list1.xml"
printf '<ListBucketResult><IsTruncated>false</IsTruncated><Contents><Key>e/f/9/ef9abc</Key><Size>99</Size></Contents></ListBucketResult>' > "${WORK}/list2.xml"

# _in_build <dry> [env...]: runs the RUN's half against the fixture; output in ${WORK}/out.txt, log in ${WORK}/curl.log.
_in_build() {
  local dry="$1"
  shift
  rm -rf "${WORK}/out" "${WORK}/curl.log"
  : > "${WORK}/curl.log"
  env PATH="${WORK}/bin:${PATH}" FAKE_LOG="${WORK}/curl.log" FAKE_LIST="${WORK}/list" \
    SCCACHE_S3_SECRET_FILE="${WORK}/secret" "$@" bash "${SEED}" --in-build "${CACHE}" "${dry}" 4 "${WORK}/out" > "${WORK}/out.txt" 2>&1
}

t_case "a real run PUTs each compile object one directory deeper, the preprocessor cache 1:1, and nothing excluded"
_in_build 0
t_assert_eq 0 "$?" "the in-build upload failed: $(cat "${WORK}/out.txt")"
t_assert_grep "${WORK}/curl.log" '^PUT http://s3.test:3900/sccache/a/b/1/ab1234$'
t_assert_grep "${WORK}/curl.log" '^PUT http://s3.test:3900/sccache/preprocessor/1/2/3/123def$'
t_assert_no_grep "${WORK}/curl.log" 'preseed|bazel|sccache_check|junk'
t_assert_grep "${WORK}/out/summary.env" '^excluded=3$'
t_assert_grep "${WORK}/out/summary.env" '^unknown=1$'

t_case "an object the bucket holds at the same size is skipped; another size is uploaded again"
t_assert_no_grep "${WORK}/curl.log" '^PUT .*cd5678'
t_assert_grep "${WORK}/curl.log" '^PUT http://s3.test:3900/sccache/e/f/9/ef9abc$'
t_assert_grep "${WORK}/curl.log" 'start-after=c/d/5/cd5678'
t_assert_grep "${WORK}/out/summary.env" '^upload_objects=3$'
t_assert_grep "${WORK}/out/summary.env" '^upload_bytes=12$'

t_case "the secret reaches curl on stdin only, never its argv or the output"
t_assert_no_grep "${WORK}/curl.log" "${SECRET_VALUE}"
t_assert_no_grep "${WORK}/out.txt" "${SECRET_VALUE}"

t_case "a dry run lists and plans but PUTs nothing"
_in_build 1
t_assert_eq 0 "$?" "the dry run failed: $(cat "${WORK}/out.txt")"
t_assert_no_grep "${WORK}/curl.log" '^PUT '
t_assert_grep "${WORK}/out.txt" 'would upload a/b/1/ab1234'
t_assert_grep "${WORK}/out/summary.env" '^upload_objects=3$'

t_case "a refused PUT fails the run, names the key and stops after the batch"
_in_build 0 PUT_CODE=403 SEED_BATCH=1
t_assert_eq 1 "$?" "a refused upload passed"
t_assert_grep "${WORK}/out.txt" '3 object\(s\) not uploaded'
t_assert_grep "${WORK}/out.txt" 'not uploaded: a/b/1/ab1234'
t_assert_eq 1 "$(grep -c '^PUT ' "${WORK}/curl.log")" "the seed kept going after a whole batch was refused"

# The host half, with the build, the busy check and the secret stubbed.
_host() {
  (
    # shellcheck source=linux/host-config/seed-sccache-s3.sh
    source "${SEED}"
    seed_host_load >/dev/null 2>&1
    _disk_guard_build_procs() { printf '%s' "${FAKE_BUSY:-}"; }
    _cross_build_append_sccache_s3_secret() { local -n _a="$1"; _a+=(--secret "id=sccache_s3,src=${WORK}/secret"); }
    run_nerdctl_build() {
      local a arch="" dry="" dest=""
      for a in "$@"; do
        case "${a}" in
          SEED_ARCH=*) arch="${a#*=}" ;;
          SEED_DRY_RUN=*) dry="${a#*=}" ;;
          type=local,dest=*) dest="${a#type=local,dest=}" ;;
        esac
      done
      printf 'build %s %s\n' "${arch}" "${dry}" >> "${WORK}/builds.log"
      mkdir -p "${dest}"
      printf 'upload_objects=2\nupload_bytes=%s\n' "${FAKE_BYTES:-1024}" > "${dest}/summary.env"
    }
    seed_host_main "$@"
  ) > "${WORK}/host.txt" 2>&1
}

GIB=1073741824
CAP="$(sed -n 's/.*CAP_GB=\([0-9]*\).*/\1/p' "${TESTS_DIR}/../../sccache-s3/sccache-evict.service" | head -n 1)"

t_case "the limit is half the cap the tracked eviction unit sets"
# shellcheck source=linux/host-config/seed-sccache-s3.sh
t_assert_eq "$((CAP * GIB / 2))" "$(source "${SEED}"; seed_limit_bytes)"

t_case "a running chain or build stops the seed before any build"
rm -f "${WORK}/builds.log"
FAKE_BUSY='process 4242 (live chain pidfile)' _host
t_assert_eq 3 "$?" "the seed ran beside a chain"
t_assert_eq 0 "$(t_count_lines "${WORK}/builds.log" 0)" "a build started beside a chain"
t_assert_grep "${WORK}/host.txt" 'REFUSED: a chain or build is running'

t_case "a dry run plans each arch and uploads nothing"
rm -f "${WORK}/builds.log"
_host --dry-run --arches amd64,arm64
t_assert_eq 0 "$?" "the dry run failed: $(cat "${WORK}/host.txt")"
t_assert_eq $'build amd64 1\nbuild arm64 1' "$(cat "${WORK}/builds.log")"

t_case "a real run plans, then uploads each arch"
rm -f "${WORK}/builds.log"
_host --arches amd64
t_assert_eq 0 "$?" "the real run failed: $(cat "${WORK}/host.txt")"
t_assert_eq $'build amd64 1\nbuild amd64 0' "$(cat "${WORK}/builds.log")"

t_case "past half the cap the real run refuses without --allow-large; a dry run only says so"
rm -f "${WORK}/builds.log"
FAKE_BYTES="$((CAP * GIB / 2 + 1))" _host --arches amd64
t_assert_eq 3 "$?" "an oversized seed went ahead"
t_assert_eq 'build amd64 1' "$(cat "${WORK}/builds.log")"
t_assert_grep "${WORK}/host.txt" 'pass --allow-large'
rm -f "${WORK}/builds.log"
FAKE_BYTES="$((CAP * GIB / 2 + 1))" _host --arches amd64 --allow-large
t_assert_eq 0 "$?" "--allow-large did not let the seed go ahead"
t_assert_eq $'build amd64 1\nbuild amd64 0' "$(cat "${WORK}/builds.log")"
FAKE_BYTES="$((CAP * GIB / 2 + 1))" _host --arches amd64 --dry-run
t_assert_grep "${WORK}/host.txt" 'a real run needs --allow-large'

t_summary
