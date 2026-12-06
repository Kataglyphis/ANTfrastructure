#!/usr/bin/env bash
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
# fuzztest-run.sh - fuzzes every target of a KATAGLYPHIS_FUZZING_MODE suite from a kept, minimised corpus (cmake/README.md).
set -euo pipefail

usage() {
    cat >&2 <<'EOF'
usage: fuzztest-run.sh [--preset P] [--build-dir D] [--suite S] [--duration 3m] [--corpus logs/fuzz-corpus]
                       [--reproducers logs/fuzz-reproducers] [--skip-build]
  --preset       CMake configure preset with KATAGLYPHIS_FUZZING_MODE=ON (default linux-fuzz-clang)
  --build-dir    its binary directory (default build-fuzz)
  --suite        the kataglyphis_add_fuzz_suite target (default fuzzTestSuite)
  --duration     time per FuzzTest target: 90s, 3m or 1h (default 3m)
  --corpus       kept corpus, one directory per target (default logs/fuzz-corpus)
  --reproducers  where a finding's input lands (default logs/fuzz-reproducers)
  --skip-build   fuzz an already built suite
EOF
}

preset="linux-fuzz-clang"
build_dir="build-fuzz"
suite="fuzzTestSuite"
duration="3m"
corpus="logs/fuzz-corpus"
reproducers="logs/fuzz-reproducers"
skip_build=0
while [ "$#" -gt 0 ]; do
    case "$1" in
        --preset | --build-dir | --suite | --duration | --corpus | --reproducers)
            [ "$#" -ge 2 ] || { echo "fuzztest-run.sh: $1 needs a value" >&2; usage; exit 2; }
            case "$1" in
                --preset) preset="$2" ;;
                --build-dir) build_dir="$2" ;;
                --suite) suite="$2" ;;
                --duration) duration="$2" ;;
                --corpus) corpus="$2" ;;
                --reproducers) reproducers="$2" ;;
            esac
            shift 2
            ;;
        --skip-build) skip_build=1; shift ;;
        -h | --help) usage; exit 0 ;;
        *) echo "fuzztest-run.sh: unknown argument '$1'" >&2; usage; exit 2 ;;
    esac
done
[[ "${duration}" =~ ^[0-9]+[smh]$ ]] || { echo "fuzztest-run.sh: duration must look like 90s, 3m or 1h, not '${duration}'" >&2; exit 2; }

if [ "${skip_build}" -eq 0 ]; then
    cmake --preset "${preset}"
    cmake --build "${build_dir}" -j "${CMAKE_BUILD_PARALLEL_LEVEL:-$(nproc)}" --target "${suite}"
fi
mkdir -p "${corpus}" "${reproducers}"
corpus="$(cd "${corpus}" && pwd)"
# A caller's own FUZZTEST_REPRODUCERS_OUT_DIR wins.
FUZZTEST_REPRODUCERS_OUT_DIR="${FUZZTEST_REPRODUCERS_OUT_DIR:-$(cd "${reproducers}" && pwd)}"
export FUZZTEST_REPRODUCERS_OUT_DIR
[ -x "${build_dir}/${suite}" ] || { echo "fuzztest-run.sh: ${build_dir}/${suite} is missing; was the preset built?" >&2; exit 1; }
cd "${build_dir}"
listing="$("./${suite}" --list_fuzz_tests 2>&1)" || true
mapfile -t targets < <(printf '%s\n' "${listing}" | sed -n 's/^\[\*\] Fuzz test: //p')
if [ "${#targets[@]}" -eq 0 ]; then
    printf '%s\n' "${listing}" | tail -n 40 >&2
    echo "fuzztest-run.sh: ${suite} lists no fuzz test; is it a KATAGLYPHIS_FUZZING_MODE build? Its output is above" >&2
    exit 1
fi

# The engine only appends; this keeps the inputs that add coverage.
minimize_corpus() {
    local target="$1" dir="$2" kept
    kept="$(mktemp -d)"
    if FUZZTEST_MINIMIZE_TESTSUITE_DIR="${dir}" FUZZTEST_TESTSUITE_OUT_DIR="${kept}" \
        "./${suite}" --fuzz="${target}" >/dev/null 2>&1 && [ -n "$(ls -A "${kept}")" ]; then
        echo "   minimised: $(find "${dir}" -type f | wc -l) -> $(find "${kept}" -type f | wc -l) inputs"
        rm -rf "${dir}" && mv "${kept}" "${dir}"
    else
        echo "::warning title=Corpus not minimised::${target} kept its whole corpus" >&2
        rm -rf "${kept}"
    fi
}

# One directory per target: the targets' inputs differ in type.
failed=()
for target in "${targets[@]}"; do
    mkdir -p "${corpus}/${target}"
    echo "== ${target} for ${duration} (corpus: $(find "${corpus}/${target}" -type f | wc -l) inputs)"
    FUZZTEST_TESTSUITE_IN_DIR="${corpus}/${target}" FUZZTEST_TESTSUITE_OUT_DIR="${corpus}/${target}" \
        "./${suite}" --fuzz="${target}" --fuzz_for="${duration}" || failed+=("${target}")
    minimize_corpus "${target}" "${corpus}/${target}"
done
if [ "${#failed[@]}" -gt 0 ]; then
    echo "::error title=Fuzzing found a failure::${failed[*]}" >&2
    exit 1
fi
echo "fuzztest-run.sh: ${#targets[@]} targets, no finding; corpus: $(find "${corpus}" -type f | wc -l) inputs"
