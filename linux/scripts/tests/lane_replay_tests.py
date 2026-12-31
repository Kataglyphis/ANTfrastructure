"""lane_replay.py over small workflow files: which jobs and steps it takes, what each command sees, and what it refuses; not covered: a real container."""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tempfile
import textwrap
import unittest
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parents[1]
# By its path: Windows looks for a bare "bash" in System32 first, which is WSL's.
BASH = shutil.which("bash") or "bash"
sys.path.insert(0, str(SCRIPTS))
import lane_replay as L

CALLER = """
    on: {pull_request: {branches: [develop]}}
    jobs:
      gate:
        if: github.event_name == 'push'
        uses: Kataglyphis/ANTfrastructure/.github/workflows/green-tree-gate.yml@develop
      build:
        needs: gate
        if: ${{ !cancelled() && needs.gate.outputs.run != 'false' && github.event.schedule != '1 2 * * *' && !inputs.sweep }}
        uses: ./.github/workflows/called.yml
        with:
          runner: ubuntu-26.04
          full: ${{ github.event_name != 'pull_request' }}
"""
CALLED = """
    on:
      workflow_call:
        inputs:
          runner: {type: string, required: true}
          full: {type: boolean, default: true}
          note: {type: string}
    env: {MODE: Debug}
    jobs:
      test:
        runs-on: ${{ inputs.runner }}
        env: {DIR: "b-${{ env.MODE }}", FLAGS: "-e A=1 -e B='two words'"}
        steps:
          - uses: Kataglyphis/ANTfrastructure/.github/actions/prepare-linux-ci-host@develop
            with: {registry-password: "${{ secrets.PAT }}"}
          - id: cc
            uses: Kataglyphis/ANTfrastructure/.github/actions/compiler-cache-restore@develop
          - name: Build
            id: made
            uses: Kataglyphis/ANTfrastructure/.github/actions/run-in-linux-container@develop
            with:
              extra-args: --platform linux/amd64 ${{ env.FLAGS }} ${{ steps.cc.outputs.docker-args }}
              script: bash show.sh "${{ env.DIR }}" "${MODE}"
              log-file: logs/build.log
          - name: Only in the full round
            if: inputs.full && steps.nobody.outputs.reads == 'this'
            run: exit 9
          - name: Count
            if: ${{ !cancelled() && steps.made.outcome == 'success' }}
            run: grep -c . logs/build.log
"""


def scope(**more: object) -> dict:
    return L.pull_request("me", "x86_64") | more


class LaneTests(unittest.TestCase):
    def setUp(self) -> None:
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        (self.root / ".github/workflows").mkdir(parents=True)

    def lane(self, caller: str = CALLER, called: str = CALLED, machine: str = "x86_64") -> list[dict]:
        for name, text in (("linux-x64.yml", caller), ("called.yml", called)):
            (self.root / ".github/workflows" / name).write_text(textwrap.dedent(text), encoding="utf-8")
        return L.lane(self.root, "linux-x64.yml", "me", machine)

    def refused(self, reason: str, **files: str) -> None:
        with self.assertRaisesRegex(L.Unprovable, reason):
            self.lane(**files)

    def run_job(self, job: dict) -> subprocess.CompletedProcess:
        text = (SCRIPTS / "lane-prelude.sh").read_text(encoding="utf-8") + job["script"] + "\n"
        (self.root / "job.sh").write_text(text, encoding="utf-8", newline="\n")
        # In a container the job's temporary files go with it.
        env = os.environ | {"TMPDIR": self.root.as_posix()}
        return subprocess.run([BASH, "job.sh"], cwd=self.root, env=env, capture_output=True, text=True, timeout=60, check=False)

    def test_a_pull_request_runs_its_steps_and_no_other(self) -> None:
        (job,) = self.lane()
        self.assertEqual("build-test", job["name"])
        self.assertFalse(job["privileged"])
        begun = [line for line in job["script"].splitlines() if line.startswith("lane_begin")]
        self.assertEqual(["lane_begin Build", "lane_begin Count"], begun)

    def test_the_command_sees_its_flags_and_not_the_jobs_env(self) -> None:
        (self.root / "show.sh").write_text('echo "args=$1,$2 A=$A B=$B MODE=${MODE-unset} in=$KATAGLYPHIS_IN_CONTAINER"\n', newline="\n")
        (job,) = self.lane()
        done = self.run_job(job)
        self.assertEqual(0, done.returncode, done.stdout + done.stderr)
        self.assertIn("args=b-Debug,Debug A=1 B=two words MODE=unset in=1", done.stdout)
        self.assertIn("args=b-Debug", (self.root / "logs/build.log").read_text(encoding="utf-8"))

    def test_the_first_red_step_ends_the_job_through_its_log(self) -> None:
        (self.root / "show.sh").write_text("exit 3\n", newline="\n")
        (job,) = self.lane()
        done = self.run_job(job)
        self.assertEqual(3, done.returncode)
        self.assertNotIn("=== Count", done.stdout)

    def test_a_step_that_may_fail_does_not_end_the_job(self) -> None:
        called = CALLED.replace("run: grep -c . logs/build.log", "run: exit 4\n            continue-on-error: true")
        (self.root / "show.sh").write_text("true\n", newline="\n")
        (job,) = self.lane(called=called)
        self.assertEqual(0, self.run_job(job).returncode)

    def test_a_run_step_hands_its_env_to_the_next(self) -> None:
        called = CALLED.replace("run: grep -c . logs/build.log",
                                'run: echo "NEXT=v 1" >> "$GITHUB_ENV"\n          - run: echo "got $NEXT on $RUNNER_ARCH"')
        (self.root / "show.sh").write_text("true\n", newline="\n")
        (job,) = self.lane(called=called)
        done = self.run_job(job)
        self.assertEqual(0, done.returncode, done.stderr)
        self.assertIn("got v 1 on", done.stdout)

    def test_every_matrix_cell_is_a_job(self) -> None:
        called = CALLED.replace("env: {DIR:", "strategy: {matrix: {share: [1, 2]}}\n        env: {DIR:") \
            .replace('"${MODE}"', "${{ matrix.share }},,${{ strategy.job-total }}")
        jobs = self.lane(called=called)
        self.assertEqual(["build-test-1", "build-test-2"], [job["name"] for job in jobs])
        self.assertIn("1,,2", jobs[0]["script"])
        self.assertIn("2,,2", jobs[1]["script"])

    def test_a_privileged_container_is_named(self) -> None:
        (job,) = self.lane(called=CALLED.replace("--platform linux/amd64", "--privileged"))
        self.assertTrue(job["privileged"])

    def test_what_it_does_not_know_is_refused(self) -> None:
        self.refused(r"the docker argument -v", called=CALLED.replace("--platform linux/amd64", "-v /a:/b"))
        self.refused(r"the step actions/download-artifact", called=CALLED.replace("run: grep -c . logs/build.log", "uses: actions/download-artifact@v1"))
        self.refused(r"no local value for steps\.made\.outputs", called=CALLED.replace("steps.made.outcome", "steps.made.outputs.size"))
        self.refused(r"no local value for secrets", called=CALLED.replace("grep -c . logs/build.log", "echo ${{ secrets.PAT }}"))
        self.refused(r"the expression function hashFiles", called=CALLED.replace("steps.made.outcome == 'success'", "hashFiles('x') != ''"))
        self.refused(r"the input image", called=CALLED.replace("log-file: logs/build.log", "image: other"))
        self.refused(r"include or exclude", called=CALLED.replace("env: {DIR:", "strategy: {matrix: {include: [{a: 1}]}}\n        env: {DIR:"))
        self.refused(r"a pwsh step", called=CALLED.replace("run: grep -c . logs/build.log", "run: dir\n            shell: pwsh"))

    def test_another_machine_is_refused(self) -> None:
        self.refused(r"runs on windows-2025", caller=CALLER.replace("ubuntu-26.04", "windows-2025"))
        self.refused(r"runs on ubuntu-26.04-arm, not on a x86_64", caller=CALLER.replace("ubuntu-26.04", "ubuntu-26.04-arm"))
        self.assertEqual(1, len(self.lane(caller=CALLER.replace("ubuntu-26.04", "ubuntu-26.04-arm"), machine="aarch64")))

    def test_a_workflow_outside_the_tree_is_refused(self) -> None:
        self.refused(r"only a workflow file of this tree", caller=CALLER.replace("./.github/workflows/called.yml", "o/hub/.github/workflows/x.yml@develop"))

    def test_a_job_that_github_would_skip_unproved_is_refused(self) -> None:
        after = CALLER + "      after:\n        needs: build\n        if: ${{ needs.build.result == 'success' }}\n        uses: ./.github/workflows/called.yml\n"
        self.refused(r"the job after, which waits for the lane", caller=after)
        nightly = after.replace("needs.build.result == 'success'", "github.event_name != 'pull_request'")
        self.assertEqual(1, len(self.lane(caller=nightly)))

    def test_a_lane_without_the_gate_is_refused(self) -> None:
        self.refused(r"0 green-tree gates", caller=CALLER.replace("green-tree-gate.yml", "other.yml"))


class ExpressionTests(unittest.TestCase):
    def value(self, text: str, **more: object) -> object:
        return L.Expression(text, scope(**more)).value()

    def test_operators_follow_github(self) -> None:
        self.assertEqual("quick", self.value("inputs.full && 'full' || 'quick'"))
        self.assertEqual("a", self.value("'a' || 'b'"))
        self.assertIs(True, self.value("'A' == 'a'"))
        self.assertIs(True, self.value("inputs.nothing == ''"))
        self.assertIs(False, self.value("!(1 == 1) || 'x' != 'x'"))
        self.assertEqual("it's 2", self.value("format('it''s {0}', 2)"))
        self.assertEqual(["a", "b"], self.value("fromJSON(true && '[\"a\",\"b\"]' || '[]')"))

    def test_a_branch_that_is_not_taken_is_not_read(self) -> None:
        self.assertIs(False, self.value("false && secrets.PAT"))
        self.assertIs(True, self.value("true || hashFiles('x')"))
        with self.assertRaises(L.Unprovable):
            self.value("true && secrets.PAT")

    def test_an_unknown_name_or_sign_is_refused(self) -> None:
        for text in ("github.sha", "1 < 2", "github['ref']", "'open", "true false", "(true"):
            with self.subTest(text), self.assertRaises(L.Unprovable):
                self.value(text)

    def test_two_expressions_in_one_text(self) -> None:
        self.assertEqual("x64-0", L.resolve("${{ inputs.arch }}-${{ github.run_id }}", scope(inputs={"arch": "x64"})))
        self.assertIs(False, L.resolve(" ${{ inputs.full && true || false }} ", scope()))


if __name__ == "__main__":
    unittest.main()
