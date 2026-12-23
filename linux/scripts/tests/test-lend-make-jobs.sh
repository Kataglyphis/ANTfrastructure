#!/usr/bin/env bash
# A fake proc tree and a real fifo: pins when a job is lent, taken back and returned. A live make and real memory pressure are outside this fixture.
set -uo pipefail
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
SCRIPT="${TESTS_DIR}/../lend-make-jobs.sh"

WORK="$(t_mktemp -d)"
PROC="${WORK}/proc"
FIFO="${PROC}/77/root/tmp/GMfifo9"
mkdir -p "${WORK}/bin" "${PROC}/77/root/tmp" "${WORK}/onnxruntime/build_native_gpu/Release" "${WORK}/onnxruntime/build_native_cpu/Release"
# The unit is active for as many looks as the file holds lines; each look may change the memory.
cat > "${WORK}/bin/systemctl" <<EOF
#!/usr/bin/env bash
next="\$(sed -n 1p "${WORK}/looks")"
[ -n "\${next}" ] || exit 3
sed -i 1d "${WORK}/looks"
printf 'MemAvailable: %s kB\n' "\$((next * 1048576))" > "${PROC}/meminfo"
EOF
chmod +x "${WORK}/bin/systemctl"
mkfifo "${FIFO}"
exec 7<>"${FIFO}"
printf 'Name:\tgmake\nNSpid:\t77\t9\n' > "${PROC}/77/status"

# <build dir> <make argument>...
make_runs_in() {
  ln -sfn "${WORK}/onnxruntime/$1/Release" "${PROC}/77/cwd"
  shift
  printf '%s\0' /usr/bin/gmake "$@" > "${PROC}/77/cmdline"
}

# <GB per look, space separated> [option...]: prints the helper's log without its clock.
lend() {
  tr ' ' '\n' <<<"$1" > "${WORK}/looks"
  shift
  PATH="${WORK}/bin:${PATH}" timeout 60 bash "${SCRIPT}" --while-unit chain --interval 0 --proc "${PROC}" "$@" | cut -d' ' -f2-
}

t_case "jobs are lent up to the limit while memory is plentiful, and returned at the end"
make_runs_in build_native_gpu -f Makefile -j2
out="$(lend '40 40 40 40' --extra 2)"
t_assert_eq "2" "$(grep -c '^lent a job to make 77' <<<"${out}")" "the limit holds over four looks"
t_assert_eq "2" "$(grep -c '^took a job back' <<<"${out}")" "both jobs are returned when the chain ends"
t_assert_contains "${out}" "chain ended" "the helper ends with the unit"

t_case "short memory takes a job back before the chain ends"
out="$(lend '40 40 10' --extra 2)"
t_assert_eq "lent lent took chain took" "$(cut -d' ' -f1 <<<"${out}" | paste -sd' ' -)" "the third look takes one, the end returns the other"

t_case "between the two limits nothing moves"
out="$(lend '25 25')"
t_assert_eq "chain ended" "${out}" "25 GB neither lends nor takes"

t_case "a build that is not the GPU build is left alone"
make_runs_in build_native_cpu -f Makefile -j2
t_assert_eq "chain ended" "$(lend '40 40')" "the CPU build keeps its own job count"
make_runs_in build_native_gpu -s -f CMakeFiles/Makefile2 all
t_assert_eq "chain ended" "$(lend '40 40')" "a child make does not own the queue"

t_case "malformed calls refuse with status 2"
t_assert_rc 2 bash "${SCRIPT}"
t_assert_rc 2 bash "${SCRIPT}" --while-unit
t_assert_rc 2 bash "${SCRIPT}" --while-unit x --extra many
t_assert_rc 2 bash "${SCRIPT}" --while-unit x --low-gb 32 --high-gb 32

t_summary
