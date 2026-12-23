#!/usr/bin/env bash
# enable_doxygen: the shared settings reach Doxygen's folder with the project's name and version, the project's own win, and only doc_doxygen runs it.
set -u
# test-deps: cmake/Doxygen.cmake cmake/Doxyfile.base.in
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/cmake-project-fixture.sh
source "${TESTS_DIR}/cmake-project-fixture.sh"
t_skip_unless "a Linux cmake with make (enable_doxygen has no Windows target)" sh -c '[ "$(uname -s)" = Linux ] && command -v cmake && command -v make'
HUB_CMAKE="$(cmake_fixture_module_root --native)"
{ read -r _; read -r work; } < <(t_suite_init)

# A stand-in Doxygen: it reads its file and what that includes from its working directory, and the last value of a tag wins.
cat > "${work}/doxygen" <<'SH'
#!/usr/bin/env bash
case "$1" in
  --version) echo 1.15.0; exit 0 ;;
  # find_package asks for a template of the defaults.
  -s) : > "$3"; exit 0 ;;
esac
read_settings() {
  local tag value
  while IFS='=' read -r tag value; do
    tag="${tag// /}" value="${value# }"
    case "${tag}" in
      '' | '#'*) ;;
      @INCLUDE) read_settings "${value}" || return 1 ;;
      *) settings["${tag}"]="${value}" ;;
    esac
  done < "$1"
}
declare -A settings=()
read_settings "$1" || exit 1
for tag in "${!settings[@]}"; do printf '%s=%s\n' "${tag}" "${settings[${tag}]}"; done | sort > doxygen.settings
echo run >> doxygen.runs
SH
chmod +x "${work}/doxygen"

mkdir "${work}/app"
printf '%s\n' 'cmake_minimum_required(VERSION 3.20)' 'project(Probe VERSION 1.2.3 LANGUAGES NONE)' \
  "include(\"${HUB_CMAKE}/Doxygen.cmake\")" 'enable_doxygen()' > "${work}/app/CMakeLists.txt"
printf '%s\n' '@INCLUDE = Doxyfile.base' 'INPUT = ../Src' 'CALL_GRAPH = NO' > "${work}/app/Doxyfile.in"
# configure <folder> [cmake args...]: the project in a build tree of its own.
configure() { t_logged "${work}/$1.log" cmake -S "${work}/app" -B "${work}/$1" "-DDOXYGEN_EXECUTABLE=${work}/doxygen" "${@:2}"; }
built() { t_logged "${work}/build.log" cmake --build "${work}/$1" "${@:2}"; }
setting() { sed -n "s/^$1=//p" "${work}/docs/doxygen.settings" 2>/dev/null; }

t_case "a plain build runs no Doxygen; the target does, once"
t_assert_ok configure docs
t_assert_ok built docs
t_assert_fails test -e "${work}/docs/doxygen.runs"
t_assert_ok built docs --target doc_doxygen
t_assert_eq run "$(cat "${work}/docs/doxygen.runs")"

t_case "the shared settings carry the project's name and version, and write the XML but no LaTeX"
t_assert_eq '"Probe"' "$(setting PROJECT_NAME)"
t_assert_eq '"1.2.3"' "$(setting PROJECT_NUMBER)"
t_assert_eq YES "$(setting GENERATE_XML)"
t_assert_eq NO "$(setting GENERATE_LATEX)"

t_case "the project's own lines come on top of the shared ones"
t_assert_eq ../Src "$(setting INPUT)"
t_assert_eq NO "$(setting CALL_GRAPH)" "the base says YES"

t_case "a project with a complete Doxyfile.in of its own needs no include"
printf '%s\n' 'PROJECT_NAME = @PROJECT_NAME@' 'GENERATE_XML = NO' > "${work}/app/Doxyfile.in"
t_assert_ok configure docs
t_assert_ok built docs --target doc_doxygen
t_assert_eq 'GENERATE_XML=NO PROJECT_NAME=Probe' "$(paste -sd' ' "${work}/docs/doxygen.settings")"

t_case "without Doxygen, or with BUILD_DOC off, the tree configures and has no target"
t_assert_ok configure bare -DCMAKE_DISABLE_FIND_PACKAGE_Doxygen=ON
t_assert_contains "$(cat "${work}/bare.log")" 'Doxygen not found: this tree has no doc_doxygen target'
t_assert_fails built bare --target doc_doxygen
t_assert_ok configure off -DBUILD_DOC=OFF
t_assert_fails built off --target doc_doxygen

t_summary
