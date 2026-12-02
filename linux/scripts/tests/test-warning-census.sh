#!/usr/bin/env bash
# verify_warning_census.py over fixture build logs: what counts as an own warning, and the census verdicts.
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
_PY="${PREFLIGHT_PYTHON:-python3}"
GATE="${TESTS_DIR}/../verify_warning_census.py"
w="$(t_mktemp -d)"

# A GitHub-timestamped GCC log: own warnings twice through one header, a foreign one, and two compile lines.
cat > "${w}/gcc.log" <<'LOG'
2026-11-23T12:00:00.0000000Z [1/2] Building CXX object Src/CMakeFiles/app.dir/app.cpp.o
2026-11-23T12:00:01.0000000Z /workspace/Src/app.hpp:10:5: warning: declaration of 'x' shadows a member [-Wshadow]
2026-11-23T12:00:02.0000000Z [2/2] Building CXX object Src/CMakeFiles/app.dir/main.cpp.o
2026-11-23T12:00:03.0000000Z /workspace/Src/app.hpp:10:5: warning: declaration of 'x' shadows a member [-Wshadow]
2026-11-23T12:00:04.0000000Z /workspace/Src/main.cpp:3:1: warning: "GLM_FORCE_RADIANS" redefined
2026-11-23T12:00:05.0000000Z /workspace/third_party/SPDLOG/include/spdlog/fmt/bundled/format.h:1209:11: warning: writing 2 bytes [-Wstringop-overflow=]
2026-11-23T12:00:06.0000000Z /usr/include/c++/16/bits/stl_vector.h:5:1: warning: in a system header [-Wconversion]
2026-11-23T12:00:07.0000000Z /workspace/Src/main.cpp:9:1: warning: use a trailing return type [modernize-use-trailing-return-type]
LOG
# census <lane> <census file> [--write]: the gate's exit status and what it said.
census() { "${_PY}" "${GATE}" --lane "$1" --census "$2" "${@:3}" "${w}/gcc.log" 2>&1; }

t_case "a header's warning counts once; foreign code, system headers and clang-tidy findings not at all"
t_assert_contains "$(census gcc "${w}/new.census" --write)" "2 own warning(s) over 2 flag(s), 2 compile line(s)"
t_assert_eq "gcc | -W(unnamed) | 1
gcc | -Wshadow | 1" "$(cat "${w}/new.census")" "the rows are the counts per flag, sorted"

t_case "the census as written holds: same counts, green"
census gcc "${w}/new.census" >/dev/null
t_assert_eq 0 "$?" "an unchanged count must pass"

t_case "a grown flag is red"
printf 'gcc | -W(unnamed) | 1\n' > "${w}/grew.census"
t_assert_contains "$(census gcc "${w}/grew.census")" "-Wshadow GREW from 0 to 1"
census gcc "${w}/grew.census" >/dev/null
t_assert_eq 1 "$?" "a new warning must fail the lane"

t_case "a fixed warning is red until its row is lowered in the same commit"
printf 'gcc | -W(unnamed) | 1\ngcc | -Wshadow | 3\n' > "${w}/drop.census"
t_assert_contains "$(census gcc "${w}/drop.census")" "lower the row to 1 in this commit"

t_case "another lane's rows are kept and not graded here"
printf 'clang | -Wshadow | 9\n' > "${w}/lanes.census"
census gcc "${w}/lanes.census" --write >/dev/null
t_assert_contains "$(cat "${w}/lanes.census")" "clang | -Wshadow | 9"
census gcc "${w}/lanes.census" >/dev/null
t_assert_eq 0 "$?" "the clang rows must not fail the gcc lane"

t_case "a log that compiled nothing grades nothing, and says so"
printf 'ninja: no work to do.\n' > "${w}/empty.log"
out="$("${_PY}" "${GATE}" --lane gcc --census "${w}/new.census" "${w}/empty.log" 2>&1)"
t_assert_eq 1 "$?" "an empty build must not pass as zero warnings"
t_assert_contains "${out}" "compiled nothing"

# A verbose clang-cl log: ./ and ../ spellings, vendored and MSVC headers, and a clang-tidy finding.
cat > "${w}/clang-cl.log" <<'LOG'
2026-11-26T04:40:35.0000000Z [9/846] C:\Users\ContainerAdministrator\.cargo\bin\sccache.exe C:\llvm\bin\clang-cl.exe -TP /W4 /FoSrc\app.cpp.obj -c -- C:\ws\Src\app.cpp
2026-11-26T04:40:35.1000000Z C:\ws\Src\scene\Mesh.ixx(82,5): warning: missing field 'offset' initializer [-Wmissing-field-initializers]
2026-11-26T04:40:35.2000000Z C:\ws\Src\app\..\scene\./Mesh.ixx(82,5): warning: missing field 'offset' initializer [-Wmissing-field-initializers]
2026-11-26T04:40:35.3000000Z C:\ws\Src\app\..\..\third_party\FUZZTEST\./common/remote_file.h(66,54): warning: pointer is missing a nullability type specifier [-Wnullability-completeness]
2026-11-26T04:40:35.4000000Z C:\Program Files\Microsoft Visual Studio\2022\VC\Tools\MSVC\14.51\include\xutility(1209,11): warning: 'fopen' is deprecated [-Wdeprecated-declarations]
2026-11-26T04:40:35.5000000Z C:\ws\Src\app.cpp:35:13: warning: use a trailing return type for this function [modernize-use-trailing-return-type]
2026-11-26T04:40:35.6000000Z C:\ws\Src\app.cpp(7,9): warning: 'GLM_FORCE_RADIANS' macro redefined [-Wmacro-redefined]
LOG

t_case "clang-cl: path(line,col) lines count, ./ and ../ normalise to one warning, a drive-letter path outside the checkout is foreign"
out="$("${_PY}" "${GATE}" --lane win --census "${w}/win.census" --write "${w}/clang-cl.log" 2>&1)"
t_assert_contains "${out}" "2 own warning(s) over 2 flag(s), 1 compile line(s)"
t_assert_eq "win | -Wmacro-redefined | 1
win | -Wmissing-field-initializers | 1" "$(cat "${w}/win.census")" "the Windows rows name the repository-relative headers once"

# One cl build's own log (no CI timestamps): a header twice, MSVC STL and Windows SDK headers, /analyze, a note, errors.
cat > "${w}/cl.log" <<'LOG'
[1/2] C:\PROGRA~1\MICROS~1\2022\BUILDT~1\VC\Tools\MSVC\1444~1.352\bin\Hostx64\x64\cl.exe /nologo /TP /W4 /sdl /FoEngine\main.cpp.obj -c C:\ws\Engine\main.cpp
C:\ws\Engine\render\Shader.h(10): warning C4100: 'x': unreferenced formal parameter
C:\ws\Engine\core\..\render\Shader.h(10): warning C4100: 'x': unreferenced formal parameter
C:\ws\Engine\main.cpp(12,20): warning C4244: 'argument': conversion from 'double' to 'float', possible loss of data
C:\ws\Engine\main.cpp(12): note: see declaration of 'scale'
C:\ws\Engine\main.cpp(40): warning C5045: Compiler will insert Spectre mitigation for memory load if /Qspectre switch specified
C:\Program Files\Microsoft Visual Studio\2022\BuildTools\VC\Tools\MSVC\14.44.35207\include\xutility(4537): warning C4244: '=': conversion from 'int' to 'char', possible loss of data
C:\Program Files (x86)\Windows Kits\10\Include\10.0.26100.0\um\winnt.h(2559): warning C4005: 'NOMINMAX': macro redefinition
C:\ws\Engine\main.cpp(30): warning C6011: Dereferencing NULL pointer 'p'.
C:\ws\Engine\main.cpp(31): warning C26495: Variable 'Shader::count' is uninitialized. Always initialize a member variable (type.6).
C:\ws\Engine\main.cpp(50): error C4996: 'getenv': This function or variable may be unsafe.
C:\ws\Engine\main.cpp(51): error C2065: 'y': undeclared identifier
cl : command line warning D9025 : overriding '/W3' with '/W4'
LOG

t_case "MSVC cl: a warning C4xxx or C5xxx counts under its code; /analyze checks, notes and errors do not"
out="$("${_PY}" "${GATE}" --lane msvc --census "${w}/msvc.census" --write "${w}/cl.log" 2>&1)"
t_assert_contains "${out}" "3 own warning(s) over 3 flag(s), 1 compile line(s)"
t_assert_eq "msvc | C4100 | 1
msvc | C4244 | 1
msvc | C5045 | 1" "$(cat "${w}/msvc.census")" "one row per cl code, the header's warning once, the STL's and the SDK's not at all"

t_case "clang's colour codes do not hide a warning, and a GNU path through ../ is normalised"
{
  printf '[1/1] Building CXX object Src/CMakeFiles/a.dir/a.cpp.o\n'
  printf '\033[1m/workspace/Src/b.cpp:4:1: \033[0m\033[0;1;35mwarning: \033[0m\033[1munused variable [-Wunused-variable]\033[0m\n'
  printf '/workspace/Src/sub/../a.cpp:3:7: warning: unused variable [-Wunused-variable]\n'
  printf '/workspace/Src/a.cpp:3:7: warning: unused variable [-Wunused-variable]\n'
} > "${w}/colour.log"
out="$("${_PY}" "${GATE}" --lane colour --census "${w}/colour.census" --write "${w}/colour.log" 2>&1)"
t_assert_contains "${out}" "2 own warning(s) over 1 flag(s), 1 compile line(s)"
t_assert_eq "colour | -Wunused-variable | 2" "$(cat "${w}/colour.census")" "the coloured line counts, the ../ spelling does not count twice"

t_case "a malformed census row is refused"
printf 'gcc | -Wshadow\n' > "${w}/bad.census"
t_assert_contains "$(census gcc "${w}/bad.census")" "expected '<lane> | <flag> | <count>'"

t_summary
