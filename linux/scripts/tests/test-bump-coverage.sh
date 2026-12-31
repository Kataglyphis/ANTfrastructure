#!/usr/bin/env bash
# bump_coverage.py: who moves each pin, drift and stale table rows; it does not look up upstream versions. See docs/dependency-pins-and-lockfiles.md#what-one-call-does-not-move
set -u
# test-deps: docs/scripts/*.py windows/scripts/host/scoop-pins.json
TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=linux/scripts/tests/bump-versions-fixture.sh
source "${TESTS_DIR}/bump-versions-fixture.sh" || exit 1

t_case "--audit-coverage on the REAL pin files: who updates each pin, the drift pins and the pins outside them"
t_needs "a POSIX Python that can read the fixture paths" t_posix_python
_real="$(_audit_expr "bump_coverage.audit_coverage()")"
t_assert_contains "${_real}" "rc 0" "every committed pin has a class and no table row is stale"
t_assert_eq "0" "$(printf '%s\n' "${_real}" | grep -c -e '^DRIFT (' || true)" "no pin is hand-moved while its owner one call moves: the Flet and Playwright pins are sweep rows"
for _moved in LLVM_COMMIT TVM_COMMIT LIBVPX_MESON_COMMIT ONNXRUNTIME_WINDOWS_SOURCE_COMMIT ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT ONNXRUNTIME_GENAI_EXTENSIONS_COMMIT ONNXRUNTIME_GENAI_LLGUIDANCE_COMMIT ORT_WEBGPU_WINDOWS_DAWN_VERSION ORT_DNNL_WINDOWS_VERSION ORT_DNNL_WINDOWS_COMMIT; do
  t_assert_eq "0" "$(printf '%s\n' "${_real}" | grep -c -e "${_moved} .*(renovate)" || true)" "${_moved}, a sweep row, is no drift"
done
t_assert_eq "0" "$(printf '%s\n' "${_real}" | grep -c -e 'OUTSIDE THE PIN FILES' || true)" "source-pins.txt follows versions.env through sync_versions.py, so nothing is listed outside"
t_assert_eq "0" "$(printf '%s\n' "${_real}" | grep -c -e 'OPENCV_COMMIT .*(renovate)' || true)" "an empty commit pin follows its tag and is no drift"

_audit_rows "the ORT source commits, the Dawn tag and the oneDNN tag are sweep rows; the Dawn SHA256 and the oneDNN commit are their extras (CON305)" \
  "'ONNXRUNTIME_WINDOWS_SOURCE_COMMIT', 'ONNXRUNTIME_GENAI_WINDOWS_SOURCE_COMMIT', 'ORT_WEBGPU_WINDOWS_DAWN_VERSION', 'ORT_WEBGPU_WINDOWS_DAWN_SHA256', 'ORT_DNNL_WINDOWS_VERSION', 'ORT_DNNL_WINDOWS_COMMIT'" \
  "[('bump', ''), ('bump', ''), ('bump', ''), ('bump extra', 'with ORT_WEBGPU_WINDOWS_DAWN_VERSION'), ('bump', ''), ('bump extra', 'with ORT_DNNL_WINDOWS_VERSION')]" \
  "the two commits and the tag are safe rows, the SHA256 rides along with the tag"

_audit_rows "the Flet and Playwright pins are sweep rows: the build date and the Firefox revision own their extras (CON305)" \
  "'FLET_PYTHON_BUILD_DATE', 'FLET_PYTHON_BUILD_SOURCE_SHA256', 'FLET_DART_BRIDGE_VERSION', 'FLET_DART_BRIDGE_SOURCE_SHA256', 'FLET_BUILD_TEMPLATE_SHA256', 'PLAYWRIGHT_FIREFOX_REVISION', 'PLAYWRIGHT_FIREFOX_LINUX_X64_SHA256'" \
  "[('bump', ''), ('bump extra', 'with FLET_PYTHON_BUILD_DATE'), ('bump extra', 'with FLET_PYTHON_BUILD_DATE'), ('bump extra', 'with FLET_PYTHON_BUILD_DATE'), ('checksum', ''), ('bump', ''), ('bump extra', 'with PLAYWRIGHT_FIREFOX_REVISION')]" \
  "the build date is a row, its sources and the bridge are its extras; the template digest stays a checksum"

t_case "the ESP32 pins: each digest is a bump extra of its espup or espflash version; ESP-IDF and ESP-WHO are hand pins"
t_needs "a POSIX Python that can read the fixture paths" t_posix_python
_esp="$(_audit_expr "' | '.join(k + ': ' + ' '.join(bump_coverage.classify(bv.read_env())[k]) for k in ('ESPUP_X86_64_SHA256', 'ESPUP_AARCH64_SHA256', 'ESPFLASH_X86_64_SHA256', 'ESPFLASH_AARCH64_SHA256', 'ESP_IDF_VERSION', 'ESP_IDF_COMMIT', 'ESP_WHO_COMMIT'))")"
t_assert_contains "${_esp}" "ESPUP_X86_64_SHA256: bump extra with ESPUP_VERSION | ESPUP_AARCH64_SHA256: bump extra with ESPUP_VERSION | ESPFLASH_X86_64_SHA256: bump extra with ESPFLASH_VERSION | ESPFLASH_AARCH64_SHA256: bump extra with ESPFLASH_VERSION | ESP_IDF_VERSION: hand MANUAL | ESP_IDF_COMMIT: hand with ESP_IDF_VERSION | ESP_WHO_COMMIT: hand ESP-WHO tags no releases; the owner picks the commit" \
  "a digest with no spec row would be a checksum, and a hand pin needs MANUAL, a FOLLOWS row or a STANDALONE row"

t_case "the browser engines' coupled pins ride along with their release"
t_needs "a POSIX Python that can read the fixture paths" t_posix_python
t_assert_eq "rc bump, bump extra with WLLAMA_VERSION, bump extra with WLLAMA_VERSION, bump, bump extra with EXECUTORCH_VERSION, bump extra with EXECUTORCH_VERSION" \
  "$(_audit_expr "', '.join(' '.join(bump_coverage.classify(bv.read_env())[k]).strip() for k in ('WLLAMA_VERSION', 'WLLAMA_COMMIT', 'EMDAWNWEBGPU_SHA256', 'EXECUTORCH_VERSION', 'EXECUTORCH_COMMIT', 'EXECUTORCH_TORCH_COMMIT'))")"

t_case "a new commit or asset pin no longer hides behind the non-version filter"
t_needs "a POSIX Python that can read the fixture paths" t_posix_python
_mut="$(_audit_pins audit_unclassified versions.env NEWLIB_COMMIT=0123456789abcdef0123456789abcdef01234567 versions.env NEWLIB_ASSET=newlib.zip)"
t_assert_contains "${_mut}" "rc 1" "--audit-unclassified fails on a commit or asset pin with no owner"
t_assert_contains "${_mut}" "NEWLIB_COMMIT" "the commit pin is named"
t_assert_contains "${_mut}" "NEWLIB_ASSET" "the asset pin is named"
_cov="$(_audit_expr "bump_coverage.audit_coverage(brief=True)" versions.env NEWLIB_COMMIT=0123456789abcdef0123456789abcdef01234567)"
t_assert_contains "${_cov}" "rc 1" "--audit-coverage fails on the same pin, so the Renovate run refuses"
t_assert_contains "${_cov}" "  NEWLIB_COMMIT" "and names it"

t_case "a stale FOLLOWS row fails, drift needs a set pin and a one-call owner, and a held pin says so (offline)"
_out="$(_bv_offline <<'PY'
import bump_coverage as cov
cov.FOLLOWS.update(NOPE_COMMIT="LLVM_RELEASE", FLUTTER_COMMIT="FLUTTER_VERSION")
print("rc", cov.audit_coverage())
classes = dict(A_COMMIT=("hand", "with A_VERSION"), A_VERSION=("renovate", ""),
               B_COMMIT=("hand", "with B_VERSION"), B_VERSION=("hand", "MANUAL"))
cov.FOLLOWS = dict(A_COMMIT="A_VERSION", B_COMMIT="B_VERSION")
print("drift", cov.drift(dict(A_COMMIT="abc", B_COMMIT="def", A_VERSION="1", B_VERSION="2"), classes))
print("empty", cov.drift(dict(A_COMMIT="", A_VERSION="1"), classes))
cov.bv.read_holds = lambda: {"A_COMMIT"}
cov._print_report(dict(A_COMMIT="abc", A_VERSION="1"), classes, True)
PY
)"
t_assert_contains "${_out}" "rc 1" "a stale row fails the audit"
t_assert_contains "${_out}" "FOLLOWS NOPE_COMMIT -> LLVM_RELEASE: no such pin" "a row naming no pin is reported"
t_assert_contains "${_out}" "FOLLOWS FLUTTER_COMMIT: already bump extra, delete the row" "a row another class covers is reported"
t_assert_contains "${_out}" "drift [('A_COMMIT', 'A_VERSION', 'renovate')]" "only a set pin whose owner one call moves is drift"
t_assert_contains "${_out}" "empty []" "an empty pin follows its tag"
t_assert_contains "${_out}" "with A_VERSION (renovate), held" "a held drift pin says so (stubbed holds)"

t_case "a spec's quoted keys: overlapping literals count, and a key in no quotes does not"
_lit="$(_bv_offline <<'PY'
import bump_coverage as cov
print(sorted(cov.quoted_literals("w('A_PIN'B_PIN', C_PIN, 'D_PIN\")")))
PY
)"
t_assert_contains "${_lit}" "['A_PIN', 'B_PIN', 'D_PIN']" "B_PIN shares its opening quote with A_PIN's closing one; C_PIN is unquoted"

t_summary
