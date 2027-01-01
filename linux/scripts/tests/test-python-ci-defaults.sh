#!/usr/bin/env bash
# The python-ci drivers and the host probes default to the pinned CPython; see docs/python-ci.md#trap-3--onnx-runtime-comes-from-the-chain-not-pypi
set -u
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${TESTS_DIR}/test-harness.sh"
# shellcheck source=linux/scripts/tests/python-ci-fixture.sh
source "${TESTS_DIR}/python-ci-fixture.sh"
SCRIPTS="$(cd "${TESTS_DIR}/.." && pwd)"
IMAGE_PY="$(sed -n 's/^PYTHON_VERSION=\([0-9][0-9]*\.[0-9][0-9]*\)\..*/\1/p' "${SCRIPTS}/01-core/versions.env")"

_work="$(mktemp -d)"; trap 'rm -rf "${_work}"' EXIT
python_ci_tests_fixture "${_work}" "${SCRIPTS}" 02-toolchain/python/ci_build_docs.sh test_tier.py || exit 1
REC="${CALLS}"
mkdir -p "${WS}/docs"
printf '#!/usr/bin/env bash\nprintf "make %%s\\n" "$*" >> "${REC}"\n' > "${_work}/bin/make"; chmod +x "${_work}/bin/make"
# ci_build_docs.sh clicks the site's sidebar toggles through docs-site.sh; the stub records it (test-docs-sidebars.sh owns the check).
printf '#!/usr/bin/env bash\necho "docs-site $*" >> "${REC}"\n' > "${TREE}/docs-site.sh"
# The start page's own suite is stage_markdown_site_tests.py; this stub records that the docs build asks for it.
printf 'import os, sys\nopen(os.environ["REC"], "a").write("start page " + " ".join(sys.argv[1:]) + "\\n")\n' > "${TREE}/stage_markdown_site.py"
# The real python_uv.sh (is_experimental_python and its knob), with every uv and workspace effect recorded instead.
cat >> "${TREE}/02-toolchain/python/ci-common.sh" <<'CI_COMMON'
prepare_ci_workspace() { :; }
derive_package_name() { printf 'pkg'; }
uv_venv_create() { echo "interpreter $2" >> "${REC}"; _LEG="$2"; }
uv_venv_ensure() { echo "interpreter $2" >> "${REC}"; printf -v "$4" 1; }
uv_run() {
  if [ "$1" = python ]; then [ -n "${FIXTURE_XDIST:-}" ]; return; fi
  echo "run $*" >> "${REC}"; echo "coverage_file ${COVERAGE_FILE:-}" >> "${REC}"
  if [ "$1" = pytest ]; then
    echo "pytest-cc ${CC:-}" >> "${REC}"
    local arg junit="" coverage=""
    for arg in "$@"; do
      case "$arg" in
        --junitxml=*) junit="${arg#*=}" ;;
        --cov-report=xml:*) coverage="${arg#*:}" ;;
      esac
    done
    if [ -z "${OMIT_TEST_REPORTS:-}" ]; then
      printf '<testsuite tests="1" failures="0" errors="0"><testcase name="pass"/></testsuite>\n' > "$junit"
      if [ -n "${ZERO_COVERAGE:-}" ]; then
        printf '<coverage lines-valid="10" lines-covered="0"/>\n' > "$coverage"
      else
        printf '<coverage lines-valid="10" lines-covered="7"/>\n' > "$coverage"
      fi
    fi
  fi
  # coverage xml: the package alone (--omit) covers 5 of 10 lines, an extra tree (--include) 9; pytest's whole report 7.
  if [ "$1" = coverage ]; then
    local arg prev="" out="" covered=5
    for arg in "$@"; do
      case "$arg" in --include=*) covered=9 ;; esac
      [ "$prev" != -o ] || out="$arg"
      prev="$arg"
    done
    printf '<coverage lines-valid="10" lines-covered="%s"/>\n' "$covered" > "$out"
  fi
  ! { [ "$1" = pytest ] && [ -n "${FAIL_TEST_LEG:-}" ] && [ "${FAIL_TEST_LEG}" = "${_LEG:-}" ]; }
}
uv_sync_project() { echo "sync ${_LEG:-} extras=${UV_SYNC_EXTRAS:-}" >> "${REC}"; echo "sync-cc ${_LEG:-} ${CC:-}" >> "${REC}"; [ -z "${FAIL_SYNC_LEG:-}" ] || [ "${FAIL_SYNC_LEG}" != "${_LEG:-}" ]; }
uv_cache_seed_restore() { echo "seed restore" >> "${REC}"; }
CI_COMMON
python_ci_venv_noops
python_ci_cache_fixture || exit 1

# _driver <ci_tests|ci_build_docs> [positionals...]: a caller that sets no version knob, as the reusable lane.
_driver() {
  : > "${REC}"
  env -u PY_VERSIONS -u COVERAGE_VERSION -u EXPERIMENTAL_PYTHON_VERSIONS PATH="${_work}/bin:${PATH}" \
    REC="${REC}" FIXTURE_WS="${WS}" GIT_CONFIG_GLOBAL="${_work}/gitconfig" CI_TESTS_LOG_FILE="${_work}/tests.log" \
    bash "${TREE}/02-toolchain/python/$1.sh" "${@:2}" > "${_work}/out" 2>&1
}
_legs() { sed -n 's/^interpreter //p' "${REC}" | tr '\n' ' ' | sed 's/ $//'; }

t_case "versions.env names the image interpreter this suite holds the defaults to"
t_assert_ok test -n "${IMAGE_PY}"

t_case "ci_tests.sh with no version runs one leg, on the image interpreter the chain ORT wheels are built for"
t_assert_ok _driver ci_tests
t_assert_eq "${IMAGE_PY}" "$(_legs)" "no other stable leg: an older venv cannot take the chain's wheels for the pinned tag"
t_assert_fails test -e "${WS}/docs/test_results"

t_case "a caller that opts in compiles each leg's sync through the cache, and the tests see the plain compiler"
PYTHON_BUILD_COMPILER_CACHE=on CC="${FIXTURE_CC}" CXX="${FIXTURE_CXX}" FREE_THREADED_SYNC_EXTRAS=test \
  t_assert_ok _driver ci_tests pkg "pinned pinnedt"
t_assert_contains "$(cat "${REC}")" "sync-cc ${IMAGE_PY} ${FAKE_CACHE_LAUNCHER} ${FIXTURE_CC}"
t_assert_contains "$(cat "${REC}")" "sync-cc ${IMAGE_PY}t ${FAKE_CACHE_LAUNCHER} ${FIXTURE_CC}"
t_assert_contains "$(cat "${REC}")" "sync ${IMAGE_PY}t extras=test" "the leg's own extras reach the cached sync"
t_assert_contains "$(cat "${REC}")" "pytest-cc ${FIXTURE_CC}"
CC=plain t_assert_ok _driver ci_tests
t_assert_contains "$(cat "${REC}")" "sync-cc ${IMAGE_PY} plain" "without the opt-in nothing changes"

t_case "a project with pytest-xdist tests on several workers, any other on one"
printf '#!/usr/bin/env bash\necho "${FIXTURE_CPUS:-4}"\n' > "${_work}/bin/nproc"; chmod +x "${_work}/bin/nproc"
t_assert_ok _driver ci_tests
t_assert_fails grep -q -- '--dist' "${REC}"
FIXTURE_XDIST=1 t_assert_ok _driver ci_tests
t_assert_contains "$(cat "${REC}")" "-n 4 --dist worksteal"
FIXTURE_XDIST=1 FIXTURE_CPUS=32 t_assert_ok _driver ci_tests
t_assert_contains "$(cat "${REC}")" "-n 8 --dist worksteal"
FIXTURE_XDIST=1 PYTEST_WORKERS=2 t_assert_ok _driver ci_tests
t_assert_contains "$(cat "${REC}")" "-n 2 --dist worksteal"

t_case "a green pytest without reports cannot certify a stable test leg"
OMIT_TEST_REPORTS=1 t_assert_fails _driver ci_tests
t_assert_contains "$(cat "${_work}/out")" "test report check failed"

t_case "a green pytest with zero package coverage cannot certify a stable test leg"
ZERO_COVERAGE=1 t_assert_fails _driver ci_tests
t_assert_contains "$(cat "${_work}/out")" "no measured, covered package lines"

t_case "a consumer's coverage floor is checked on every stable leg"
PYTHON_COVERAGE_MIN=70 t_assert_ok _driver ci_tests
PYTHON_COVERAGE_MIN=71 t_assert_fails _driver ci_tests
t_assert_contains "$(cat "${_work}/out")" "below the 71% floor"

t_case "an extra source tree is measured beside the package and gated on its own"
mkdir -p "${WS}/tools/sub"
PYTHON_COVERAGE_MIN=50 PYTHON_COVERAGE_EXTRA=tools=90,tools/sub=85 t_assert_ok _driver ci_tests
t_assert_contains "$(cat "${REC}")" "--cov=pkg --cov-report=term-missing"
t_assert_contains "$(cat "${REC}")" "--cov=${WS}/tools --cov=${WS}/tools/sub"
t_assert_contains "$(cat "${REC}")" "run coverage xml --omit=${WS}/tools/*,${WS}/tools/sub/* -o ${WS}/logs/test-results/coverage-${IMAGE_PY}.xml"
t_assert_contains "$(cat "${REC}")" "run coverage xml --include=${WS}/tools/sub/* -o ${WS}/logs/test-results/coverage-${IMAGE_PY}-tools-sub.xml"
t_assert_contains "$(cat "${_work}/out")" "package coverage 50.00% (minimum 50%)"
t_assert_contains "$(cat "${_work}/out")" "tools coverage 90.00% (minimum 90%)"

t_case "the package floor reads the package alone, not the report that holds the extra tree"
# pytest's whole report says 70 %, which would pass; the package alone is 50 %.
PYTHON_COVERAGE_MIN=60 PYTHON_COVERAGE_EXTRA=tools=90 t_assert_fails _driver ci_tests
t_assert_contains "$(cat "${_work}/out")" "50.00% is below the 60% floor"

t_case "an extra tree under its own floor fails the leg"
PYTHON_COVERAGE_EXTRA=tools=91 t_assert_fails _driver ci_tests
t_assert_contains "$(cat "${_work}/out")" "coverage-${IMAGE_PY}-tools.xml: 90.00% is below the 91% floor"

t_case "a malformed extra or one outside the workspace stops before any leg"
for spec in tools ../tools=50 /etc=50 missing=50 'tools=*'; do
  PYTHON_COVERAGE_EXTRA="${spec}" t_assert_fails _driver ci_tests
  t_assert_eq "" "$(_legs)" "no leg after PYTHON_COVERAGE_EXTRA=${spec}"
done

t_case "the default test log and raw coverage stay under logs"
env -u CI_TESTS_LOG_FILE -u PY_VERSIONS -u EXPERIMENTAL_PYTHON_VERSIONS \
  PATH="${_work}/bin:${PATH}" REC="${REC}" FIXTURE_WS="${WS}" GIT_CONFIG_GLOBAL="${_work}/gitconfig" \
  bash "${TREE}/02-toolchain/python/ci_tests.sh" > "${_work}/out" 2>&1
t_assert_ok test -d "${WS}/logs/test-results"
t_assert_eq 1 "$(find "${WS}/logs/test-results" -maxdepth 1 -name 'ci_tests-*.log' | wc -l)"
t_assert_contains "$(cat "${REC}")" "--junitxml=${WS}/logs/test-results/report-${IMAGE_PY}.xml"
t_assert_contains "$(cat "${REC}")" "coverage_file ${WS}/logs/test-results/.coverage"

t_case "an explicit raw coverage path still wins"
COVERAGE_FILE="${_work}/chosen.coverage" _driver ci_tests
t_assert_contains "$(cat "${REC}")" "coverage_file ${_work}/chosen.coverage"

t_case "the empty positional the reusable lane passes falls through to the same default"
t_assert_ok _driver ci_tests pkg ''
t_assert_eq "${IMAGE_PY}" "$(_legs)"

t_case "a project that declares free-threading gets the free-threaded twin leg too, from the same pin"
printf '[project]\nname = "pkg"\nclassifiers = ["Programming Language :: Python :: Free Threading :: 2 - Beta"]\n' > "${WS}/pyproject.toml"
t_assert_ok _driver ci_tests
t_assert_eq "${IMAGE_PY} ${IMAGE_PY}t" "$(_legs)"
rm -f "${WS}/pyproject.toml"

t_case "the image's own PYTHON_MAJOR_MINOR wins over the checkout's pin"
_driver_mm() { : > "${REC}"; env -u PY_VERSIONS PYTHON_MAJOR_MINOR=3.99 PATH="${_work}/bin:${PATH}" REC="${REC}" FIXTURE_WS="${WS}" \
  GIT_CONFIG_GLOBAL="${_work}/gitconfig" CI_TESTS_LOG_FILE="${_work}/tests.log" bash "${TREE}/02-toolchain/python/ci_tests.sh" > "${_work}/out" 2>&1; }
t_assert_ok _driver_mm
t_assert_eq "3.99" "$(_legs)"

t_case "a consumer's own list still wins"
t_assert_ok _driver ci_tests pkg "${IMAGE_PY} ${IMAGE_PY}t"
t_assert_eq "${IMAGE_PY} ${IMAGE_PY}t" "$(_legs)"

t_case "the word pinned in a caller's list is the pinned X.Y, pinnedt its free-threaded twin"
t_assert_ok _driver ci_tests pkg "pinned"
t_assert_eq "${IMAGE_PY}" "$(_legs)" "a row that wants only the GIL leg names no version"
t_assert_ok _driver ci_tests pkg "pinned pinnedt"
t_assert_eq "${IMAGE_PY} ${IMAGE_PY}t" "$(_legs)"

t_case "ci_build_docs.sh with no version publishes the coverage of the default leg, not another leg's beside it"
t_assert_ok _driver ci_tests
_html="$(sed -n 's/^run pytest .*--cov-report=html:\([^ ]*\) .*/\1/p' "${REC}")"
_xml="$(sed -n 's/^run pytest .*--cov-report=xml:\([^ ]*\) .*/\1/p' "${REC}")"
t_assert_eq "${WS}/logs/test-results/coverage-html-${IMAGE_PY}" "${_html}" "the default leg's HTML report"
mkdir -p "${_html}" "${WS}/logs/test-results/coverage-html-3.13"
echo "default leg" > "${_html}/index.html"; echo "default leg" > "${_xml}"
echo "other leg" > "${WS}/logs/test-results/coverage-html-3.13/index.html"; echo "other leg" > "${WS}/logs/test-results/coverage-3.13.xml"
t_assert_ok _driver ci_build_docs
t_assert_eq "${IMAGE_PY}" "$(_legs)" "the docs venv syncs on the image interpreter too"
t_assert_eq "default leg" "$(cat "${WS}/docs/source/_static/coverage/index.html" 2>&1)"
t_assert_eq "default leg" "$(cat "${WS}/docs/source/_static/coverage.xml" 2>&1)"
t_assert_contains "$(cat "${REC}")" "start page --beside --root ${WS} ${WS}/docs/source
make html" "and the docs are built, from a start page made of the README"
t_assert_contains "$(cat "${REC}")" "docs-site check ${WS}/docs/build/html --if-chrome" "and their sidebar toggles clicked"

t_case "ci_build_docs.sh also publishes the default leg's reports under names without a version"
echo "gil report" > "${WS}/logs/test-results/pytest-report-${IMAGE_PY}.html"
echo "ft report" > "${WS}/logs/test-results/pytest-report-${IMAGE_PY}t.html"
echo "gil md" > "${WS}/logs/test-results/pytest-report-${IMAGE_PY}.md"
t_assert_ok _driver ci_build_docs
t_assert_eq "gil report" "$(cat "${WS}/docs/source/_static/test_results/pytest-report.html" 2>&1)" "a docs page links one name across Python upgrades"
t_assert_eq "ft report" "$(cat "${WS}/docs/source/_static/test_results/pytest-report-free-threaded.html" 2>&1)"
t_assert_eq "gil md" "$(cat "${WS}/docs/source/_static/pytest-report.md" 2>&1)"

t_case "with no PYTEST_PATHS pytest runs the project's own testpaths, not a hard-coded subdirectory"
t_assert_ok _driver ci_tests
t_assert_contains "$(cat "${REC}")" "run pytest -v --cov=pkg" "no path before the options: pyproject's testpaths decide"

t_case "PYTEST_PATHS narrows pytest to the listed paths, comma-separated"
export PYTEST_PATHS=tests/unit,tests/integration
t_assert_ok _driver ci_tests
unset PYTEST_PATHS
t_assert_contains "$(cat "${REC}")" "run pytest tests/unit tests/integration -v"

t_case "TEST_TIER=quick leaves out the listed slow tests, and a list with a renamed test stops the run"
mkdir -p "${WS}/scripts" "${WS}/tests"
echo 'def test_slow(): pass' > "${WS}/tests/test_x.py"
echo 'tests/test_x.py::test_slow # 90 s' > "${WS}/scripts/nightly-tests.txt"
git -C "${WS}" init -q && git -C "${WS}" add tests/test_x.py
export TEST_TIER=quick
t_assert_ok _driver ci_tests
t_assert_contains "$(cat "${REC}")" "--deselect=tests/test_x.py::test_slow"
echo 'tests/test_x.py::test_renamed' > "${WS}/scripts/nightly-tests.txt"
t_assert_fails _driver ci_tests
unset TEST_TIER
t_assert_ok _driver ci_tests
t_assert_eq "0" "$(grep -c deselect "${REC}")" "without a tier every test runs"

t_case "FREE_THREADED_SYNC_EXTRAS makes the free-threaded leg sync only those extras, the GIL leg all of them"
export FREE_THREADED_SYNC_EXTRAS=test
t_assert_ok _driver ci_tests pkg "${IMAGE_PY} ${IMAGE_PY}t"
t_assert_contains "$(cat "${REC}")" "sync ${IMAGE_PY}t extras=test"
t_assert_contains "$(cat "${REC}")" "sync ${IMAGE_PY} extras="

t_case "and that leg gates: its failing tests fail the run"
export FAIL_TEST_LEG="${IMAGE_PY}t"
t_assert_fails _driver ci_tests pkg "${IMAGE_PY} ${IMAGE_PY}t"
unset FREE_THREADED_SYNC_EXTRAS FAIL_TEST_LEG

t_case "SYNC_EXTRAS makes every leg sync only those extras, GIL legs included"
export SYNC_EXTRAS=test
t_assert_ok _driver ci_tests pkg "${IMAGE_PY}"
t_assert_contains "$(cat "${REC}")" "sync ${IMAGE_PY} extras=test"
unset SYNC_EXTRAS

t_case "without it the free-threaded leg stays experimental, and a failed sync leaves a warning annotation"
export FAIL_SYNC_LEG="${IMAGE_PY}t"
t_assert_ok _driver ci_tests pkg "${IMAGE_PY} ${IMAGE_PY}t"
unset FAIL_SYNC_LEG
t_assert_contains "$(cat "${_work}/out")" "::warning title=Python ${IMAGE_PY}t not tested::"

# _stubs <dir> <name=exit>...: interpreters that answer -c with that exit code, and nothing else on PATH but sed.
_stubs() {
  local d="$1" s; shift; rm -rf "${d}"; mkdir -p "${d}"
  for s in "$@"; do printf '#!/bin/sh\nexit %s\n' "${s#*=}" > "${d}/${s%%=*}"; chmod +x "${d}/${s%%=*}"; done
}
_SED_DIR="$(dirname "$(command -v sed)")"

t_case "install-deps-preamble.sh without a working python3 answers the pin, never a version of its own"
_pre="${_work}/pre"; mkdir -p "${_pre}"; cp "${SCRIPTS}/01-core/versions.env" "${_pre}/"
# The fallback block alone: in the image the preamble sources cross-env.sh, whose canonical function wins.
sed -n '/^if ! command -v host_python_major_minor /,/^fi$/p' "${SCRIPTS}/01-core/install-deps-preamble.sh" > "${_pre}/fallback.sh"
_stubs "${_work}/nopy" python3=1
_hpmm() { env -u PYTHON_MAJOR_MINOR "$@" PATH="${_work}/nopy:${_SED_DIR}" "${BASH}" -c ". '${_pre}/fallback.sh'; host_python_major_minor"; }
t_assert_eq "${IMAGE_PY}" "$(_hpmm -u PYTHON_VERSION)" "versions.env beside it, as in the repo and /opt/scripts/core"
t_assert_eq "9.87" "$(_hpmm PYTHON_VERSION=9.87.6)" "the image's PYTHON_VERSION first"

t_case "preflight.sh tries the pinned X.Y before python3, and a host without it still finds python3"
_pf_src="$(sed -n '/^\. linux\/scripts\/01-core\/pinned-python\.sh$/,/^export PREFLIGHT_PYTHON$/p' "${SCRIPTS}/preflight.sh")"
mkdir -p "${_work}/pfroot/linux/scripts/01-core"; cp "${SCRIPTS}/01-core/versions.env" "${SCRIPTS}/01-core/pinned-python.sh" "${_work}/pfroot/linux/scripts/01-core/"
_pf() { (cd "${_work}/pfroot" && env -u PREFLIGHT_PYTHON HOME="${_work}/pfhome" PATH="${_work}/pf:${_SED_DIR}" "${BASH}" -c "${_pf_src}"$'\nprintf %s "${PREFLIGHT_PYTHON}"'); }
_stubs "${_work}/pf" "python${IMAGE_PY}=0" python3=0
t_assert_eq "python${IMAGE_PY}" "$(_pf)"
_stubs "${_work}/pf" "python${IMAGE_PY}=1" python3=0
t_assert_eq "python3" "$(_pf)" "a pin that does not run, like the Store stub, falls through"

t_summary
