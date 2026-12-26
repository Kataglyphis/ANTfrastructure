#!/usr/bin/env bash
# A GPU package from its upload through the owner's own machine to the release, with fake packages and a fake GitHub.
set -u
# shellcheck source=linux/scripts/tests/test-harness.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/test-harness.sh"
# test-deps: shared/python/*.py shared/contracts/gpu-variants.json linux/scripts/ci-image-ref.sh linux/scripts/verify_workflow_conventions.py linux/scripts/workflow_*.py linux/scripts/verify_clean_host_commands.py linux/scripts/06-packaging/check-packaged-ort.sh .github/actions/clean-host-package-check/clean-host-package-check.sh .github/workflows/gpu-*.yml .github/workflows/*clean-host.yml .github/actions/upload-gpu-candidate/action.yml docs/gpu-hand-*
tests="${_T_SCRIPTS}/../../shared/python/tests"
python_test() { t_assert_ok "${PREFLIGHT_PYTHON:-python3}" "${tests}/$1"; }

_section_names() {
  t_case "a repository's file names its packages, and no row can ship an unproven one"
  python_test test_gpu_packages.py
  t_case 'an upload holds the packages of one variant, and its receipt names their bytes'
  python_test test_gpu_candidate.py
}

_section_hand() {
  t_case "the hand command files a receipt for exactly the bytes that passed the repository's own check"
  python_test test_gpu_hand_run.py
  t_case 'one HIP copy says which card it asks, and which call failed'
  python_test test_hip_copy.py
}

_section_receipts() {
  t_case "a receipt counts only for its run and package, and only from the repository's owner"
  python_test test_gpu_hand_receipt.py
}

_section_workflows() {
  t_case 'the workflows ask for the names that the others upload, and stage before they publish'
  python_test test_gpu_release_workflows.py
  t_case "the workflow lint holds a repository's own workflows to its package list"
  python_test test_workflow_gpu_packages.py
  t_case "the promotion lists only this workflow's receipts for this package"
  t_assert_ok node "${tests}/test_gpu_promote_receipt_list.js"
}

_section_clean_host() {
  t_case "a repository's clean-host commands start each package, and no failure of one stays unseen"
  python_test test_clean_host_commands.py
}

t_sections _section_names _section_hand _section_receipts _section_workflows _section_clean_host -- "$@"
t_summary
