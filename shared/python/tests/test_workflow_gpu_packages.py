#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis. All rights reserved.
# SPDX-License-Identifier: MIT
"""The gpu-packages workflow rule: the page's own examples pass, and an edit that loses a check or a package does not."""

import copy
import importlib
import json
import re
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path
from typing import Any
from unittest import mock

from gpu_release_fixture import CONFIG, ROOT, Repository

sys.path.insert(0, str(ROOT / "linux/scripts"))
conventions = importlib.import_module("verify_workflow_conventions")
PAGE = (ROOT / "docs/gpu-hand-receipts.md").read_text(encoding="utf-8")
HEAD = "name: test\non: workflow_dispatch\npermissions:\n  contents: read\njobs:\n"
RELEASE = """  release:
    needs: [gpu-linux, gpu-promote]
    if: >-
      !cancelled() && needs.gpu-linux.result == 'success'
      && (needs.gpu-promote.result == 'success' || (inputs.dry-run && needs.gpu-promote.result == 'skipped'))
    uses: Kataglyphis/ANTfrastructure/.github/workflows/release-publish.yml@develop
    with:
      stage: publish
"""
NAME = "${{ matrix.candidate }}-attempt-${{ github.run_attempt }}"
LINUX = "linux-nvidia-x64"
CANDIDATE = "Kataglyphis/ANTfrastructure/.github/actions/upload-gpu-candidate"


class RuleTests(unittest.TestCase):
    def setUp(self) -> None:
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name) / "app"
        self.repository = Repository(self.root)
        upload, clean, filing, promote = re.findall(r"^```yaml\n(.*?)^```$", PAGE, re.MULTILINE | re.DOTALL)
        self.files = {
            "gpu-receipt.yml": f"name: receipt\n{filing}",
            "linux-gpu.yml": HEAD + textwrap.indent(upload + clean, "  "),
            "release.yml": HEAD + textwrap.indent(promote, "  ") + RELEASE,
        }

    def findings(self, name: str = "", old: str = "", new: str = "") -> list[str]:
        """What the rule says about the examples after one edit."""
        folder = self.root / ".github/workflows"
        folder.mkdir(parents=True, exist_ok=True)
        for file, text in self.files.items():
            if file == name:
                self.assertIn(old, text)
                text = text.replace(old, new, 1)
            (folder / file).write_text(text, encoding="utf-8")
        found = conventions.collect(self.root, conventions.yaml_files(self.root))
        return [f"{rel}:{line} {why}" for rel, check, _detail, line, why in found if check == "gpu-packages"]

    def refuses(self, expected: str, *edit: str) -> None:
        """Exactly one finding, and it says what is wrong."""
        found = self.findings(*edit)
        self.assertEqual(len(found), 1, found)
        self.assertIn(expected, found[0])

    def config(self, variant: str = "", **changes: Any) -> None:
        """Write the package list with other values for one variant, or for the file itself."""
        data = copy.deepcopy(CONFIG)
        (data["variants"][variant] if variant else data).update(changes)
        self.repository.write(".github/gpu-packages.json", json.dumps(data))

    def test_the_pages_examples_pass_and_the_rule_needs_no_switch(self) -> None:
        self.assertEqual(self.findings(), [])
        with mock.patch.dict("os.environ", {"WORKFLOW_CONVENTIONS_GATE": ""}):
            self.assertIn("gpu-packages", conventions.armed())

    def test_every_step_calls_the_candidate_by_the_same_name(self) -> None:
        look = "the hand command and the promotion look for ${{ matrix.candidate }}-attempt-"
        self.refuses(f".github/workflows/linux-gpu.yml:16 job 'build' calls the candidate 'app-attempt-1${{{{ needs.select.outputs.suffix }}}}'; {look}",
                     "linux-gpu.yml", f"name: {NAME}", "name: app-attempt-1")
        self.refuses(look, "linux-gpu.yml", f"artifact: {NAME}", "artifact: ${{ matrix.candidate }}")
        self.refuses(look, "linux-gpu.yml", "artifact: ", "other: ")
        whole = self.files["linux-gpu.yml"]
        gpu = "      gpu-vendor: ${{ matrix.vendor }}\n      gpu-arch: ${{ matrix.arch }}\n      deb-command"
        self.assertIn(gpu, whole)
        cpu = whole.replace(gpu, "      deb-command")
        self.assertEqual(self.findings("linux-gpu.yml", whole, cpu.replace(f"artifact: {NAME}", "artifact: packages")), [])
        handed = whole.replace("matrix.candidate", "inputs.candidate").replace("needs.select.outputs.suffix", "inputs.suffix")
        self.assertEqual(self.findings("linux-gpu.yml", whole, handed), [])

    def test_the_package_list_says_what_the_clean_host_must_start(self) -> None:
        self.config(**{"clean-host": []})
        self.refuses("gpu-packages.json does not say under clean-host what the commands of job 'clean-host' must start")
        clean = "Kataglyphis/ANTfrastructure/.github/workflows/clean-host.yml@develop"
        windows = clean.replace("/clean-host.yml", "/windows-clean-host.yml")
        self.assertEqual(self.findings("linux-gpu.yml", clean, windows), [], "a check on Windows is a script")

    def test_the_pinned_hub_has_what_the_repository_calls(self) -> None:
        pin = self.root / "third_party/ANTfrastructure"
        pin.mkdir(parents=True)
        self.repository.write(".github/build.sh", 'bash "$hub/linux/scripts/new.sh"\n')
        self.assertEqual(self.findings(), [], "only the pin is judged, and not the hub that runs the lint")
        with mock.patch("gpu_packages.HUB", pin.resolve()):
            self.refuses(".github/gpu-packages.json:0 the pinned hub lacks linux/scripts/new.sh, which .github/build.sh calls")

    def test_two_jobs_of_a_gpu_workflow_never_share_a_group(self) -> None:
        for lost in ("github.workflow", "github.ref", "matrix.variant"):
            self.refuses(f"the concurrency group of job 'build' lacks {lost}, so", "linux-gpu.yml", f"${{{{ {lost} }}}}", "")
        suffix = "${{ needs.select.outputs.suffix }}\n      cancel-in-progress"
        self.refuses("lacks .suffix, so", "linux-gpu.yml", suffix, "\n      cancel-in-progress")
        whole = self.files["linux-gpu.yml"]
        alone = whole.replace("${{ needs.select.outputs.suffix }}", "")
        self.assertEqual(self.findings("linux-gpu.yml", whole, alone), [])
        block = whole.partition("    concurrency:\n")[2].partition("    strategy:")[0]
        self.assertEqual(self.findings("linux-gpu.yml", f"    concurrency:\n{block}", ""), [])
        self.refuses("lacks github.workflow, github.ref, matrix.variant, .suffix, so", "linux-gpu.yml",
                     f"    concurrency:\n{block}", "    concurrency: build\n")

    def upload(self, name: str, uses: str = "actions/upload-artifact@" + "a" * 40, path: str = "dist") -> list[str]:
        """What the rule says about an upload in a workflow that builds no candidate."""
        given = f"        with:\n          name: {name}\n          path: {path}\n"
        self.files["linux.yml"] = HEAD + f"  pack:\n    steps:\n      - uses: {uses}\n{given}"
        return self.findings()

    def action(self, name: str, uses: str) -> None:
        """Give the repository a composite action with one step."""
        path = self.root / ".github/actions/pack/action.yml"
        path.parent.mkdir(parents=True, exist_ok=True)
        step = f"    - uses: {uses}\n      with:\n        name: {name}\n"
        path.write_text(f"name: pack\nruns:\n  using: composite\n  steps:\n{step}", encoding="utf-8")

    def test_only_the_promotion_gives_a_package_the_name_that_ships(self) -> None:
        shipped = "app-gpu-linux-nvidia-x64"
        for name, taken in (
            (shipped, shipped),
            ("app-gpu-${{ matrix.platform }}-${{ matrix.vendor }}-x64${{ needs.select.outputs.suffix }}", shipped),
            ("app-${{ matrix.kind }}", shipped),
            (f"{shipped}-scope-nightly", shipped),
            (f"{shipped}-2", shipped),
            (f"my-{shipped}", shipped),
            ("APP-GPU-linux-nvidia-x64", shipped),
            ("${{ matrix.release }}", "a GPU package"),
            ("${{ matrix.release }}${{ inputs.suffix }}", "a GPU package"),
            ("${{ inputs.release }}", "a GPU package"),
            ("${{ matrix.name }}-${{ matrix.vendor }}", "a GPU package"),
            ("app-linux-gpu-packages", "a GPU package"),
            ("app-directml-${{ inputs.draft && 'inventory' || 'candidate' }}", "a GPU package"),
        ):
            found = self.upload(name)
            self.assertEqual([f"uploads {name!r}, which a release can take for {taken}; only" in why for why in found], [True], found)
        self.assertIn("over several lines", self.upload(f">-\n            {shipped}")[0])

    def test_beside_a_candidate_every_upload_says_that_no_release_takes_it(self) -> None:
        step = "    steps:\n      - uses: {}\n        with:\n          {}: {}\n"
        uses = "actions/upload-artifact@v7"
        for name, taken in (
            ("logs", True),
            ("linux-packages", True),
            ("${{ matrix.name }}-x64", True),
            ("logs-unverified", False),
            ("${{ matrix.candidate }}-logs", False),
        ):
            found = self.findings("linux-gpu.yml", "    steps:\n", step.format(uses, "name", name))
            self.assertEqual([f"uploads {name!r}, which a release can take for a GPU package" in why for why in found], [True] * taken, name)
        for call, key, taken in (
            ("./.github/actions/up", "name", True),
            ("Kataglyphis/ANTfrastructure/.github/actions/up@develop", "artifact-name", True),
            ("Kataglyphis/ANTfrastructure/.github/actions/up@develop", "package-name", False),
            ("other/action@v1", "name", False),
        ):
            found = self.findings("linux-gpu.yml", "    steps:\n", step.format(call, key, "packages"))
            self.assertEqual(len(found), taken, (call, key))
        for other in (uses, "Actions/Upload-Artifact@v7", "actions/upload-artifact/merge@v7"):
            self.refuses("uploads 'artifact', which", "linux-gpu.yml", "    steps:\n", f"    steps:\n      - uses: {other}\n")
        self.action("${{ inputs.candidate }}-attempt-${{ github.run_attempt }}", f"{CANDIDATE}@develop")
        steps = "      - uses: ./.github/actions/pack\n      - uses: actions/upload-artifact@v7\n        with:\n          name: logs\n"
        self.files["linux.yml"] = HEAD + f"  pack:\n    steps:\n{steps}"
        self.refuses("linux.yml:9 job 'pack' uploads 'logs'")

    def test_an_upload_that_no_release_takes_may_have_any_name(self) -> None:
        for name in (
            "${{ matrix.name }}-x64",
            "${{ inputs.name }}",
            "app-packages-amd64",
            "GPU-logs-Unverified",
            "${{ matrix.candidate }}-runner-attempt-${{ github.run_attempt }}",
            "app-directml-${{ inputs.draft && 'inventory-only' || 'candidate' }}",
        ):
            self.assertEqual(self.upload(name), [], name)
        self.assertEqual(self.upload("app-gpu-linux-nvidia-x64", "actions/download-artifact@" + "a" * 40), [])
        self.assertEqual(self.findings("release.yml", "stage: publish", "stage: publish\n      name: GPU app"), [])

    def test_the_sources_that_a_licence_wants_may_have_a_name_that_ships(self) -> None:
        step = "    steps:\n      - uses: actions/upload-artifact@v7\n        with:\n          name: sources\n          path: {}\n"
        paths = (
            ("${{ runner.temp }}/app-directml/source-offer*", False),
            ("dist/source-offer", False),
            ("dist/source-offer/**", False),
            ("dist/packages/*", True),
            ("dist/source-offer/../*.zip", True),
            ("|\n            dist/source-offer*\n            dist/*.zip", True),
            ("${{ inputs.path }}", True),
        )
        for path, wrong in paths:
            found = self.findings("linux-gpu.yml", "    steps:\n", step.format(path))
            self.assertEqual(["uploads 'sources', which" in why for why in found], [True] * wrong, path)
        for path, wrong in paths:
            found = self.upload("app-gpu-sources-${{ matrix.vendor }}", path=path)
            self.assertEqual(["which a release can take for" in why for why in found], [True] * wrong, path)

    def test_every_way_to_upload_counts(self) -> None:
        name = "app-gpu-windows-amd-x64"
        for uses in ("Actions/Upload-Artifact@v7", "actions/upload-artifact/merge@v7", "./.github/actions/up"):
            self.assertEqual(["which a release can take for" in why for why in self.upload(name, uses)], [True], uses)
        self.files["linux.yml"] = HEAD + f"  up:\n    uses: ./.github/workflows/up.yml\n    with:\n      artifact-name: {name}\n"
        self.refuses(f"linux.yml:7 job 'up' uploads '{name}'")
        self.files["linux.yml"] = HEAD + "  up:\n    uses: ./.github/workflows/up.yml\n"
        self.action(name, "actions/upload-artifact@v7")
        self.refuses(f".github/actions/pack/action.yml:5 job 'runs' uploads '{name}'")

    def test_a_composite_action_may_upload_the_candidate(self) -> None:
        self.action("${{ inputs.candidate }}-attempt-${{ github.run_attempt }}", f"{CANDIDATE}@develop")
        self.assertEqual(self.findings(), [])
        self.action("app", f"{CANDIDATE}@develop")
        self.refuses(".github/actions/pack/action.yml:5 job 'runs' calls the candidate 'app'")

    def test_no_upload_beside_a_candidate_replaces_another(self) -> None:
        call = "  raw:\n    uses: Kataglyphis/ANTfrastructure/.github/workflows/python-ci-windows.yml@develop\n    with:\n"
        for text, wrong in (("false", 0), ("true", 1), ("${{ inputs.again }}", 1)):
            job = f"{call}      artifact-name: app-unverified\n      overwrite-artifact: {text}\n"
            found = self.findings("linux-gpu.yml", HEAD, HEAD + job)
            self.assertEqual([f"has overwrite-artifact: {text}, so it can replace" in why for why in found], [True] * wrong, text)
        self.files["linux.yml"] = HEAD + call + "      overwrite-artifact: true\n"
        self.assertEqual(self.findings(), [])

    def test_a_release_waits_for_the_promotion(self) -> None:
        self.refuses("job 'release' publishes without a need of 'gpu-promote'", "release.yml", "needs: [gpu-linux, gpu-promote]", "needs: gpu-linux")
        self.files["release.yml"] += "  other:\n    needs: gpu-linux\n    if: needs.gpu-linux.result == 'success'\n    runs-on: ubuntu-26.04\n"
        self.assertEqual(self.findings(), [])
        self.refuses("the if: of job 'release' does not ask for needs.gpu-linux.result == 'success'", "release.yml",
                     "!cancelled() && needs.gpu-linux.result == 'success'", "!cancelled()")
        self.refuses(".github/gpu-packages.json:0 no job calls gpu-promote.yml", "release.yml", "workflows/gpu-promote.yml@", "workflows/other.yml@")
        expression = self.files["release.yml"].replace("stage: publish", "stage: ${{ 'publish' }}")
        self.refuses("publishes without a need of 'gpu-promote'", "release.yml", self.files["release.yml"],
                     expression.replace("needs: [gpu-linux, gpu-promote]", "needs: gpu-linux"))
        self.assertEqual(self.findings("release.yml", "stage: publish", "stage: check"), [])

    def condition(self, text: str) -> list[str]:
        """What the rule says about another if: of the release job."""
        old = RELEASE.partition("    if:")[2].partition("    uses:")[0]
        found = self.findings("release.yml", f"    if:{old}", text)
        self.assertTrue(all("the if: of job 'release' " in why for why in found), found)
        return [why.partition("job 'release' ")[2] for why in found]

    def test_no_if_lets_a_release_go_on_without_a_need(self) -> None:
        build, promoted = "needs.gpu-linux.result == 'success'", "needs.gpu-promote.result == 'success'"
        skipped = "needs.gpu-promote.result == 'skipped'"
        both = f"{build} && {promoted}"
        loose = "has {} outside the dry-run form of docs/gpu-hand-receipts.md#promote-the-packages"
        for text, sign in (
            (f"({both}) || always()", "||"),
            (f"always() && {both}", "always()"),
            (f"failure() && {both}", "failure()"),
            (f"!cancelled() && ({both} || needs.gpu-promote.result == 'failure')", "||"),
            (f"!cancelled() && ({build} || {promoted})", "||"),
            (f"!cancelled() && !({both})", "!"),
            (f"!cancelled() && {build} && ({promoted} || {skipped})", "||"),
            (f"!cancelled() && {build} && ({promoted} || needs.gpu-promote.result=='skipped')", "||"),
            (f"!cancelled() && {build} && ({promoted} || 'skipped' == needs.gpu-promote.result)", "||"),
            (f"!cancelled() && {build} && ({promoted} || contains(fromJSON('[\"skipped\"]'), needs.gpu-promote.result))", "||"),
        ):
            self.assertEqual(self.condition(f"    if: {text}\n"), [loose.format(sign)], text)
        lost = [f"does not ask for {text}" for text in (build, promoted)]
        for other in ("!= 'failure'", "== 'skipped'"):
            self.assertEqual(self.condition(f"    if: ${{{{ !cancelled() && {build} && needs.gpu-promote.result {other} }}}}\n"), lost[1:])
        self.assertEqual(self.condition(f"    if: ${{{{ !cancelled() }}}} # && {both}\n"), lost)

    def test_a_right_if_may_be_written_in_other_ways(self) -> None:
        both = "needs.gpu-linux.result == 'success' && needs['gpu-promote'].result == 'success'"
        for text in (
            "",
            "    if: ${{ inputs.publish || github.event_name == 'schedule' }}\n",
            f"    if: ${{{{ !cancelled() && {both} }}}}\n",
            f"    if: >-\n      !Cancelled() && ({both})\n      && github.ref != 'refs/heads/develop'\n",
        ):
            self.assertEqual(self.condition(text), [], text)

    def test_a_release_outside_the_promotions_file_is_refused(self) -> None:
        self.files["release.yml"] = self.files["release.yml"].replace(RELEASE, "")
        self.files["publish.yml"] = HEAD + RELEASE.replace("needs: [gpu-linux, gpu-promote]", "needs: gpu-linux")
        self.refuses("publish.yml:11 job 'release' publishes without a need of a job of the same file that calls gpu-promote.yml")
        for step in (
            "run: gh release create v1 dist/*",
            "run: gh release upload v1 dist/*",
            "run: gh  release   create v1",
            "run: gh release -R a/b create v1",
            "run: gh release --repo=a/b create v1",
            'run: gh release -R "${{ github.repository }}" upload v1 app.deb',
            "run: gh release -R ${{ github.repository }} create v1",
            "run: gh api repos/a/b/releases -f tag_name=v1",
            "run: gh api -X POST /repos/a/b/releases --input release.json",
            "run: gh api --method=PATCH repos/a/b/releases/1",
            "run: |\n          gh api repos/a/b/releases \\\n            -F tag_name=v1",
            "uses: softprops/action-gh-release@v2",
        ):
            self.files["publish.yml"] = HEAD + f"  own:\n    runs-on: ubuntu-26.04\n    steps:\n      - {step}\n"
            self.refuses(f"publish.yml:{10 if '|' in step else 9} a release of its own waits for no promotion")
        for step in (
            "gh release view",
            "gh release -R a/b download v1 --pattern create.zip",
            "gh api repos/a/b/releases/latest --jq .tag_name",
            "gh api -X GET repos/a/b/releases -f per_page=100",
            "gh api repos/a/b/issues -f title=new",
        ):
            self.files["publish.yml"] = HEAD + f"  own:\n    runs-on: ubuntu-26.04\n    steps:\n      # gh release create is not used\n      - run: {step}\n"
            self.assertEqual(self.findings(), [], step)

    def test_the_receipt_file_hands_on_what_the_hand_command_sends(self) -> None:
        expected = ".github/workflows/gpu-receipt.yml:0 it must hand run-id, variant, receipt, results on"
        self.refuses(expected, "gpu-receipt.yml", "      results: ${{ inputs.results }}\n", "")
        self.refuses(expected, "gpu-receipt.yml", "${{ inputs.variant }}", LINUX)

    def test_a_check_that_is_not_there_is_found_before_a_build(self) -> None:
        for variant, changes in (
            (LINUX, {"profile": 'bash other.sh "$GPU_PACKAGE_DIR"'}),
            ("windows-amd-x64", {"profile": "Other.ps1"}),
            ("", {"results": "other.py"}),
        ):
            self.config(variant, **changes)
            self.refuses("which is not there")
        self.config(LINUX, profile="bash third_party/ANTfrastructure/check.sh")
        self.assertEqual(self.findings(), [])
        self.config(LINUX, candidate="app-linux-nvidia-x64")
        self.refuses(f"{LINUX}: the candidate's name needs one of the words")

    def test_a_repository_asks_for_receipts_only_if_it_ships_a_gpu_package(self) -> None:
        for name in ("gpu-receipt.yml", "release.yml"):
            self.files[name] = HEAD + "  other:\n    runs-on: ubuntu-26.04\n"
        self.assertEqual(len(self.findings()), 2)
        self.config(variants={"linux-nvidia-arm64": CONFIG["variants"]["linux-nvidia-arm64"]})
        self.assertEqual(self.findings(), [])
        self.refuses("calls the candidate", "linux-gpu.yml", f"name: {NAME}", "name: app")
        self.root = self.root.parent / "without-a-list"
        self.assertEqual(self.findings("linux-gpu.yml", f"name: {NAME}", "name: app"), [])


if __name__ == "__main__":
    unittest.main()
