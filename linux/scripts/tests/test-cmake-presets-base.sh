#!/usr/bin/env bash
# cmake/presets/KataglyphisPresets.json through a consumer's include, read by real CMake; not covered: Windows-conditioned presets, the Ninja generator and a compiler (Unix Makefiles, project NONE). See cmake/README.md#presets
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
BASE="$(cd "${TESTS_DIR}/../../../cmake/presets" && pwd)/KataglyphisPresets.json"
PY="${PREFLIGHT_PYTHON:-python3}"

# Presets version 10, which the base file declares, needs CMake 3.31.
_cmake_reads_v10() {
  local v
  v="$(cmake --version 2>/dev/null | sed -n '1s/^cmake version \([0-9][0-9]*\.[0-9][0-9]*\).*/\1/p')"
  [ -n "${v}" ] || return 1
  printf '3.31\n%s\n' "${v}" | sort -V -C
}
t_skip_unless "cmake 3.31 or newer" _cmake_reads_v10
t_skip_unless "make, for the Unix Makefiles generator" command -v make
t_skip_unless "python3" command -v "${PY}"

c="$(_cmake_project '' "$(mktemp -d)/c.XXXXXX")"
trap 'rm -rf "$(dirname "${c}")"' EXIT
mkdir -p "${c}/third_party/ANTfrastructure/cmake/presets"
cp "${BASE}" "${c}/third_party/ANTfrastructure/cmake/presets/"
# One visible v-<name> per hidden configure preset, inherited as a consumer inherits it, plus a coverage composition.
"${PY}" -I - "${BASE}" "${c}/CMakePresets.json" <<'EOF'
import json, sys
base = json.load(open(sys.argv[1], encoding="utf-8"))
visible = [{"name": "v-" + p["name"], "inherits": p["name"]} for p in base["configurePresets"]]
visible.append({"name": "v-coverage", "inherits": ["kataglyphis-linux-debug-clang", "kataglyphis-coverage"],
                "binaryDir": "${sourceDir}/build-coverage/"})
consumer = {"version": 10, "include": ["third_party/ANTfrastructure/cmake/presets/KataglyphisPresets.json"],
            "configurePresets": visible,
            "testPresets": [{"name": "v-test", "inherits": "kataglyphis-test", "configurePreset": "v-kataglyphis-linux-debug-clang"}]}
json.dump(consumer, open(sys.argv[2], "w", encoding="utf-8"), indent=2)
EOF
: > "${c}/stub-toolchain.cmake"
export RISCV64_CMAKE_TOOLCHAIN_FILE="${c}/stub-toolchain.cmake"

# _configure <preset> [cmake args...]: one configure in the fixture; the cache lands where the preset or -B puts it.
_configure() { (cd "${c}" && cmake --preset "$@" -G "Unix Makefiles"); }

t_case "the include resolves against the consumer's root, and every hidden base is inheritable"
out="$(cd "${c}" && cmake --list-presets=all 2>&1)"
t_assert_contains "${out}" '"v-kataglyphis-linux-debug-gnu"'
t_assert_contains "${out}" '"v-kataglyphis-linux-riscv64-cross"'
t_assert_eq "" "$(printf '%s\n' "${out}" | grep -F 'v-kataglyphis-windows-debug-clang-cl')" "a Windows base must stay off a Linux list"
t_assert_contains "$(cd "${c}" && ctest --list-presets 2>&1)" '"v-test"'

t_case "a GNU debug preset reaches the cache with sccache, its build type and testing, and no coverage"
t_assert_rc 0 _configure v-kataglyphis-linux-debug-gnu
t_assert_grep "${c}/build/CMakeCache.txt" '^COMPILER_CACHE:UNINITIALIZED=sccache$'
t_assert_grep "${c}/build/CMakeCache.txt" '^CMAKE_C_COMPILER:UNINITIALIZED=gcc$'
t_assert_grep "${c}/build/CMakeCache.txt" '^CMAKE_CXX_COMPILER:UNINITIALIZED=g\+\+$'
t_assert_grep "${c}/build/CMakeCache.txt" '^CMAKE_BUILD_TYPE:UNINITIALIZED=Debug$'
t_assert_grep "${c}/build/CMakeCache.txt" '^BUILD_TESTING:UNINITIALIZED=TRUE$'
t_assert_no_grep "${c}/build/CMakeCache.txt" '^myproject_ENABLE_COVERAGE'

t_case "coverage comes only from the coverage block"
t_assert_rc 0 _configure v-coverage
t_assert_grep "${c}/build-coverage/CMakeCache.txt" '^myproject_ENABLE_COVERAGE:UNINITIALIZED=ON$'

t_case "the TSan base builds in build-tsan-clang and turns ASan off beside it"
t_assert_rc 0 _configure v-kataglyphis-linux-debug-tsan-clang
t_assert_grep "${c}/build-tsan-clang/CMakeCache.txt" '^myproject_ENABLE_SANITIZER_THREAD:UNINITIALIZED=ON$'
t_assert_grep "${c}/build-tsan-clang/CMakeCache.txt" '^myproject_ENABLE_SANITIZER_ADDRESS:UNINITIALIZED=OFF$'
t_assert_grep "${c}/build-tsan-clang/CMakeCache.txt" '^CMAKE_C_COMPILER:UNINITIALIZED=clang$'

t_case "the riscv64 base takes its toolchain file from the environment, and the cargo target"
t_assert_rc 0 _configure v-kataglyphis-linux-riscv64-cross
t_assert_grep "${c}/build-riscv64/CMakeCache.txt" "^CMAKE_TOOLCHAIN_FILE:FILEPATH=${c}/stub-toolchain.cmake\$"
t_assert_grep "${c}/build-riscv64/CMakeCache.txt" '^Rust_CARGO_TARGET:UNINITIALIZED=riscv64gc-unknown-linux-gnu$'

t_case "the fuzz base builds in build-fuzz with FuzzTest's fuzzing mode and the project's ASan off"
t_assert_rc 0 _configure v-kataglyphis-linux-fuzz-clang
t_assert_grep "${c}/build-fuzz/CMakeCache.txt" '^KATAGLYPHIS_FUZZING_MODE:UNINITIALIZED=ON$'
t_assert_grep "${c}/build-fuzz/CMakeCache.txt" '^myproject_ENABLE_SANITIZER_ADDRESS:UNINITIALIZED=OFF$'

t_case "a consumer preset that reuses a kataglyphis- name fails the whole file"
cp "${c}/CMakePresets.json" "${c}/CMakePresets.json.orig"
"${PY}" -I -c 'import json, sys; d = json.load(open(sys.argv[1])); d["configurePresets"].append({"name": "kataglyphis-debug"}); json.dump(d, open(sys.argv[1], "w"))' "${c}/CMakePresets.json"
t_assert_contains "$(cd "${c}" && cmake --list-presets 2>&1)" 'Duplicate preset: "kataglyphis-debug"'
mv "${c}/CMakePresets.json.orig" "${c}/CMakePresets.json"

t_case "without the hub checkout no preset reads, and CMake names the missing file"
rm -rf "${c}/third_party"
t_assert_fails bash -c "cd '${c}' && cmake --list-presets"
t_assert_contains "$(cd "${c}" && cmake --list-presets 2>&1)" "File not found: ${c}/third_party/ANTfrastructure/cmake/presets/KataglyphisPresets.json"

t_summary
