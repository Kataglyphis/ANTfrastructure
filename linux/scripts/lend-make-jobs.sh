#!/usr/bin/env bash
# Lends jobs to the make of a running ONNX Runtime GPU build while memory allows; see docs/build-resource-monitoring.md § A CUDA build that is already running.
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
usage: lend-make-jobs.sh --while-unit UNIT [--extra N] [--low-gb N] [--high-gb N] [--interval SECONDS] [--proc DIR]
  --while-unit  systemd user unit of the chain; the helper ends with it
  --extra       jobs to lend on top of the build's own (default 4)
  --low-gb      take a job back below this much available memory (default 20)
  --high-gb     lend a job only from this much available memory on (default 32)
  --interval    seconds between two looks (default 10)
  --proc        proc tree to read (default /proc)
EOF
  exit 2
}

unit="" extra=4 low_gb=20 high_gb=32 interval=10 proc=/proc
while [ "$#" -gt 0 ]; do
  [ "$#" -ge 2 ] || usage
  case "$1" in
    --while-unit) unit="$2" ;;
    --extra) extra="$2" ;;
    --low-gb) low_gb="$2" ;;
    --high-gb) high_gb="$2" ;;
    --interval) interval="$2" ;;
    --proc) proc="$2" ;;
    *) usage ;;
  esac
  shift 2
done
[ -n "${unit}" ] || usage
for number in "${extra}" "${low_gb}" "${high_gb}" "${interval}"; do
  [[ "${number}" =~ ^[0-9]+$ ]] || usage
done
[ "${low_gb}" -lt "${high_gb}" ] || usage

say() { printf '%s %s\n' "$(date +%H:%M:%S)" "$*"; }

available_gb() { awk '/^MemAvailable:/ { printf "%d", $2 / 1048576 }' "${proc}/meminfo"; }

# Prints "<pid> <jobserver fifo>" of the top make of a GPU build; only that make owns the queue every child shares.
find_make() {
  local dir command fifo
  for dir in "${proc}"/[0-9]*; do
    command="$(tr '\0' ' ' 2>/dev/null < "${dir}/cmdline")" || continue
    [[ "${command}" =~ ^(/usr/bin/)?g?make\ -f\ Makefile\ -j[0-9]+\ $ ]] || continue
    [[ "$(readlink "${dir}/cwd" 2>/dev/null)" == */onnxruntime/build*gpu* ]] || continue
    fifo="${dir}/root/tmp/GMfifo$(awk '/^NSpid:/ { print $NF }' "${dir}/status" 2>/dev/null)"
    [ -p "${fifo}" ] || continue
    printf '%s %s\n' "${dir##*/}" "${fifo}"
    return 0
  done
  return 1
}

make_pid="" fifo="" lent=0

lend_one() {
  timeout 5 bash -c 'printf + > "$1"' _ "${fifo}" || return 0
  lent=$((lent + 1))
  say "lent a job to make ${make_pid}: ${lent} of ${extra}, ${1} GB available"
}

take_one() {
  timeout 60 head -c1 "${fifo}" > /dev/null || return 0
  lent=$((lent - 1))
  say "took a job back from make ${make_pid}: ${lent} of ${extra} left"
}

give_back() {
  while [ "${lent}" -gt 0 ] && [ -p "${fifo}" ]; do
    local before="${lent}"
    take_one
    [ "${lent}" -lt "${before}" ] || return 0
  done
}
trap give_back EXIT
trap 'exit 143' TERM INT

look() {
  local found pid gb
  found="$(find_make)" || return 0
  pid="${found%% *}"
  if [ "${pid}" != "${make_pid}" ]; then
    make_pid="${pid}" fifo="${found#* }" lent=0
  fi
  gb="$(available_gb)"
  if [ "${gb}" -lt "${low_gb}" ]; then
    [ "${lent}" -eq 0 ] || take_one
  elif [ "${gb}" -ge "${high_gb}" ] && [ "${lent}" -lt "${extra}" ]; then
    lend_one "${gb}"
  fi
}

while systemctl --user is-active --quiet "${unit}"; do
  look
  sleep "${interval}"
done
say "${unit} ended"
