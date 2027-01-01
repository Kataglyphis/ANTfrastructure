#!/usr/bin/env bash
# PY_VERSIONS defaults to the image interpreter. docs/python-ci.md#trap-3--onnx-runtime-comes-from-the-chain-not-pypi

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/ci-compiler-cache.sh" || { echo "Error: failed to source ci-compiler-cache.sh" >&2; exit 1; }

detect_workspace

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  echo "Usage: ci_tests.sh [package_name] [py_versions_string]"
  echo "  package_name defaults to \$PACKAGE_NAME or derived from pyproject.toml"
  echo "  py_versions_string defaults to \$PY_VERSIONS, else the pinned X.Y, plus X.Yt when pyproject.toml declares free-threading;"
  echo "  the word pinned in it stands for that X.Y (pinnedt for its free-threaded twin)"
  echo "  log file defaults to \$CI_TESTS_LOG_FILE or 'logs/test-results/ci_tests-<timestamp>.log'"
  echo "  test reports are written to 'logs/test-results'"
  echo "  \$PYTEST_PATHS (comma list) narrows pytest; empty runs the project's configured testpaths"
  echo "  \$PYTHON_COVERAGE_MIN requires that percentage of covered package lines; zero still requires measured code"
  echo "  \$PYTHON_COVERAGE_EXTRA (comma list of DIR=MIN) measures each further source tree with its own floor"
  echo "  \$FREE_THREADED_SYNC_EXTRAS (comma list) makes a free-threaded leg sync only those extras and gate"
  echo "  \$SYNC_EXTRAS (comma list) makes every leg sync only those extras and gate"
  echo "  \$PYTEST_WORKERS sets the workers of a project that has pytest-xdist (one per CPU, 8 at most)"
  echo "  \$PYTHON_BUILD_COMPILER_CACHE=on compiles what a sync builds through sccache; it needs \$CC and \$CXX"
  echo "  A bench/ directory runs as 'pytest bench/', and its failure fails the leg"
  exit 0
fi

PACKAGE_NAME="$(derive_package_name "${1:-${PACKAGE_NAME:-}}")"

# The pinned X.Y, and its free-threaded twin for a project that declares support, so a Python upgrade moves every leg.
default_py_versions() {
  : "${DEFAULT_PYTHON_VERSION:?no pinned Python: keep versions.env beside python_uv.sh, or pass a version}"
  if python3 -I "$SCRIPT_DIR/free-threaded-wheel.py" declares "$WORKSPACE_ROOT/pyproject.toml" >/dev/null 2>&1; then
    printf '%s %st\n' "$DEFAULT_PYTHON_VERSION" "$DEFAULT_PYTHON_VERSION"
  else
    printf '%s\n' "$DEFAULT_PYTHON_VERSION"
  fi
}
PY_VERSIONS="${2:-${PY_VERSIONS:-$(default_py_versions)}}"
# `pinned` in a caller's list is the pinned X.Y (`pinnedt` its twin), so a row that picks its legs names no version.
if [[ " ${PY_VERSIONS} " == *pinned* ]]; then
  PY_VERSIONS="${PY_VERSIONS//pinned/${DEFAULT_PYTHON_VERSION:?no pinned Python for the pinned leg: keep versions.env beside python_uv.sh}}"
fi
# EXPERIMENTAL_PYTHON_VERSIONS is owned and read by 01-core/python_uv.sh; nothing to set here.

# Empty runs the project's own testpaths: a hard-coded subdir once left a consumer's real suite on no lane.
PYTEST_PATHS="${PYTEST_PATHS:-}"
PYTHON_COVERAGE_MIN="${PYTHON_COVERAGE_MIN:-0}"
# Set, a free-threaded leg syncs only these extras and gates like any other; unset, it stays experimental.
FREE_THREADED_SYNC_EXTRAS="${FREE_THREADED_SYNC_EXTRAS:-}"
# Set, every leg syncs only these extras (a riscv64 row cannot build the full extra set under QEMU).
SYNC_EXTRAS="${SYNC_EXTRAS:-}"
# A tree beside the package (a consumer's benchmarks/) gets its own report and floor, so neither number hides the other.
coverage_extra=()
IFS=, read -r -a _extra_specs <<< "${PYTHON_COVERAGE_EXTRA:-}"
for spec in "${_extra_specs[@]}"; do
  [ -n "$spec" ] || continue
  if [[ ! "$spec" =~ ^[A-Za-z0-9_][A-Za-z0-9_./-]*=[0-9]+(\.[0-9]+)?$ || "$spec" == *..* ]]; then
    die "PYTHON_COVERAGE_EXTRA: '$spec' is not DIR=MIN with DIR inside the workspace"
  fi
  [ -d "$WORKSPACE_ROOT/${spec%%=*}" ] || die "PYTHON_COVERAGE_EXTRA: $WORKSPACE_ROOT/${spec%%=*} is no directory"
  coverage_extra+=("$spec")
done

TEST_RESULTS_DIR="$WORKSPACE_ROOT/logs/test-results"
LOG_FILE="${CI_TESTS_LOG_FILE:-$TEST_RESULTS_DIR/ci_tests-$(timestamp).log}"
mkdir -p "$(dirname "$LOG_FILE")"

exec > >(tee -a "$LOG_FILE") 2>&1

info "Logging to: $LOG_FILE"
info "PACKAGE_NAME=$PACKAGE_NAME"
info "PY_VERSIONS=$PY_VERSIONS"
info "EXPERIMENTAL_PYTHON_VERSIONS=$EXPERIMENTAL_PYTHON_VERSIONS"

git config --global --add safe.directory "$WORKSPACE_ROOT" || true

mkdir -p "$TEST_RESULTS_DIR"
export COVERAGE_FILE="${COVERAGE_FILE:-$TEST_RESULTS_DIR/.coverage}"

# On riscv64 the image's seed holds what the lock builds from source under QEMU (108 min of the sync).
uv_cache_seed_restore

TEST_EXIT=0

read -r -a test_paths <<< "${PYTEST_PATHS//,/ }"

# With extra trees the package's report leaves them out, so its floor and the docs page read the package alone.
package_coverage_report() {
  [ "${#coverage_extra[@]}" -gt 0 ] || return 0
  local spec omit=()
  for spec in "${coverage_extra[@]}"; do omit+=("$WORKSPACE_ROOT/${spec%%=*}/*"); done
  uv_run coverage xml --omit="$(IFS=,; printf '%s' "${omit[*]}")" -o "$TEST_RESULTS_DIR/coverage-$1.xml"
}

extra_coverage_checks() {
  local spec dir report
  for spec in "${coverage_extra[@]}"; do
    dir="${spec%%=*}"
    report="$TEST_RESULTS_DIR/coverage-$1-${dir//\//-}.xml"
    uv_run coverage xml --include="$WORKSPACE_ROOT/$dir/*" -o "$report" || return 1
    python3 -I "$SCRIPT_DIR/verify-test-reports.py" --junit "$TEST_RESULTS_DIR/report-$1.xml" \
      --coverage "$report" --min-coverage "${spec#*=}" --label "$dir" || return 1
  done
}

# A project with pytest-xdist tests on one worker per CPU, 8 at most: on 32 threads, 16 were no faster than 8.
set_worker_args() {
  local count="${PYTEST_WORKERS:-}"
  worker_args=()
  uv_run python -c 'import xdist' > /dev/null 2>&1 || return 0
  if [ -z "$count" ]; then
    count="$(nproc)"
    [ "$count" -le 8 ] || count=8
  fi
  worker_args=(-n "$count" --dist worksteal)
}

slow_args=()
if [ "${TEST_TIER:-full}" != full ]; then
  slow="$(python3 -I "$SCRIPT_DIR/../../test_tier.py" --root "$WORKSPACE_ROOT" skip pytest)"
  [ -z "$slow" ] || mapfile -t slow_args <<< "$slow"
fi

for V in $PY_VERSIONS; do
  # A free-threaded leg with its own extras is a real leg; its sync can no longer fail on GIL-only wheels.
  leg_extras=""
  experimental=0
  if [ -n "$SYNC_EXTRAS" ]; then
    leg_extras="$SYNC_EXTRAS"
    info "[stable] Running Python $V with extras '${leg_extras}' only"
  elif [[ "$V" == *t ]] && [ -n "$FREE_THREADED_SYNC_EXTRAS" ]; then
    leg_extras="$FREE_THREADED_SYNC_EXTRAS"
    info "[stable] Running Python $V with extras '${leg_extras}' only"
  elif is_experimental_python "$V"; then
    experimental=1
    info "[experimental] Running Python $V in non-blocking mode"
  else
    info "[stable] Running Python $V"
  fi

  VENV_DIR="$WORKSPACE_ROOT/.venv-${V}"

  if [ "$experimental" -eq 1 ]; then
    if ! uv_venv_create "$VENV_DIR" "$V"; then
      echo "::warning title=Python ${V} not tested::its venv could not be created (experimental leg)"
      warn "[experimental] Failed to create venv for $V; continuing"
      continue
    fi
  else
    uv_venv_create "$VENV_DIR" "$V"
  fi

  uv_venv_activate "$VENV_DIR"

  # An experimental interpreter may fail its sync without failing the matrix, but never silently.
  if [ "$experimental" -eq 1 ]; then
    if ! python_ci_cached_command uv_sync_project; then
      echo "::warning title=Python ${V} not tested::its dependencies did not sync, so no test ran on it (experimental leg)"
      warn "[experimental] Failed to sync dependencies for $V; continuing"
      uv_venv_deactivate
      uv_venv_remove "$VENV_DIR"
      continue
    fi
  elif [ -n "$leg_extras" ]; then
    UV_SYNC_EXTRAS="$leg_extras" python_ci_cached_command uv_sync_project
  else
    python_ci_cached_command uv_sync_project
  fi

  pytest_args=(
    "${test_paths[@]}" -v
    --cov="$PACKAGE_NAME"
    --cov-report=term-missing
    --cov-report="html:$TEST_RESULTS_DIR/coverage-html-${V}"
    --cov-report="xml:$TEST_RESULTS_DIR/coverage-${V}.xml"
    --junitxml="$TEST_RESULTS_DIR/report-${V}.xml"
    --html="$TEST_RESULTS_DIR/pytest-report-${V}.html"
    --self-contained-html
    --md-report
    --md-report-verbose=1
    --md-report-output "$TEST_RESULTS_DIR/pytest-report-${V}.md"
  )
  pytest_args+=("${slow_args[@]}")
  set_worker_args
  pytest_args+=("${worker_args[@]}")
  for spec in "${coverage_extra[@]}"; do pytest_args+=(--cov="$WORKSPACE_ROOT/${spec%%=*}"); done

  # A previous leg run cannot certify a new pytest invocation that wrote no report.
  rm -f "$TEST_RESULTS_DIR/report-${V}.xml" "$TEST_RESULTS_DIR/coverage-${V}.xml" "$TEST_RESULTS_DIR/coverage-${V}"-*.xml
  test_status=0
  uv_run pytest "${pytest_args[@]}" || test_status=$?
  if [ "$test_status" -eq 0 ]; then
    package_coverage_report "$V" || test_status=$?
  fi
  if [ "$test_status" -eq 0 ]; then
    python3 -I "$SCRIPT_DIR/verify-test-reports.py" \
      --junit "$TEST_RESULTS_DIR/report-${V}.xml" \
      --coverage "$TEST_RESULTS_DIR/coverage-${V}.xml" \
      --min-coverage "$PYTHON_COVERAGE_MIN" || test_status=$?
  fi
  if [ "$test_status" -eq 0 ]; then
    extra_coverage_checks "$V" || test_status=$?
  fi
  if [ "$test_status" -ne 0 ]; then
    if [ "$experimental" -eq 1 ]; then
      echo "::warning title=Python ${V} tests failed::the experimental leg's tests or reports failed; see report-${V}.xml"
      warn "[experimental] Tests or reports failed for $V; continuing"
    else
      TEST_EXIT="$test_status"
    fi
  fi

  if [ ! -d "$WORKSPACE_ROOT/bench" ]; then
    info "No bench/ directory; benchmark suite skipped"
  else
    bench_status=0
    (cd "$WORKSPACE_ROOT" && uv_run pytest bench/) || bench_status=$?
    if [ "$bench_status" -ne 0 ] && [ "$experimental" -eq 1 ]; then
      warn "[experimental] pytest bench/ failed for $V; continuing"
    elif [ "$bench_status" -ne 0 ]; then
      echo "::error title=Python ${V} benchmarks failed::pytest bench/ exited ${bench_status}"
      TEST_EXIT="$bench_status"
    fi
  fi

  uv_venv_deactivate
  uv_venv_remove "$VENV_DIR"
done

exit "$TEST_EXIT"
