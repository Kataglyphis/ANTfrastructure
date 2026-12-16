#!/usr/bin/env python3
"""Exercise frozen sources, ownership and observer parsing; no image build or native library is proved."""

import argparse
import importlib.util
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import ModuleType
from unittest.mock import patch

import proof_workflow_capture_tests as capture_checks
import proof_workflow_cleanup_tests as cleanup_checks
import proof_workflow_ft_tests as ft_checks

SCRIPTS = Path(sys.argv.pop(1)).resolve()
FIXTURE = Path(sys.argv.pop(1)).resolve()
# The runner's default sccache volume for the fixture: its directory name, lowercased, other characters as dashes.
SCCACHE_DEFAULT_MOUNT = "type=volume,source=%s-sccache,target=/var/cache/sccache" % (
    re.sub(r"[^a-z0-9_.-]", "-", FIXTURE.name.lower()).lstrip("-_.") or "repo"
)
REVISION = sys.argv.pop(1)
sys.path.insert(0, str(SCRIPTS))


def load(name: str, filename: str) -> ModuleType:
    spec = importlib.util.spec_from_file_location(name, SCRIPTS / filename)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


RUNNER = load("fixture_preflight_runner", "run-isolated-preflight.py")
WATCH = load("fixture_build_watch", "watch-build-units.py")
PROBE = load("fixture_preflight_status", "preflight-status.py")
OWNER = load("fixture_owned_containers", "owned_containers.py")


class EngineFixture(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(prefix="ant-proof-workflow-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name) / "with spaces"
        self.root.mkdir()
        self.engine = self.root / "nerdctl"
        shutil.copy2(SCRIPTS / "tests/proof_workflow_engine.py", self.engine)
        self.engine.chmod(0o755)
        self.trace = self.root / "engine.jsonl"
        self.state = self.root / "owned-state"
        self.output = self.root / "logs/run"
        self.environment = patch.dict(
            os.environ,
            {
                "PROOF_ENGINE_TRACE": str(self.trace),
                "PROOF_ENGINE_STATE": str(self.state),
                "PATH": str(self.root) + os.pathsep + os.environ["PATH"],
                # The runner mounts the host's S3 key file on its own; a path that does not exist keeps the runs alike.
                "KATAGLYPHIS_SCCACHE_S3_FILE": str(self.root / "no-sccache-s3.env"),
            },
        )
        self.environment.start()
        self.addCleanup(self.environment.stop)
        self.origin = patch.object(RUNNER, "ROOT", FIXTURE)
        self.origin.start()
        self.addCleanup(self.origin.stop)


class RunnerTests(capture_checks.WorkerTranscriptChecks, ft_checks.FreeThreadedBootstrapChecks, EngineFixture):
    scripts = SCRIPTS

    def runner_args(self) -> argparse.Namespace:
        return argparse.Namespace(
            revision=REVISION,
            output=self.output,
            name="a-retained-run",
            jobs=4,
            memory="12g",
            engine=str(self.engine),
            image=None,
            native_tools_cache=None,
            fast_ubuntu_mirror_url=None,
            run_id="1" * 32,
        )

    def run_fixture(
        self, mode: str, args: argparse.Namespace | None = None
    ) -> tuple[int, dict[str, object], list[list[str]]]:
        args = args or self.runner_args()
        with patch.dict(os.environ, {"PROOF_ENGINE_MODE": mode}):
            status = RUNNER.run(args)
        record = json.loads((self.output / "run.json").read_text())
        commands = [json.loads(line) for line in self.trace.read_text().splitlines()]
        self.assertEqual((self.output / "reports").stat().st_mode & 0o777, 0o755)
        self.assertNotIn(["rm", "--force", "b" * 64], commands)
        return status, record, commands

    def test_snapshot_uses_the_selected_commit_and_readonly_source_mount(self) -> None:
        status, record, commands = self.run_fixture("success")
        self.assertEqual(status, 0)
        self.assertEqual(record["status"], "passed")
        self.assertEqual(record["source_revision"], REVISION)
        self.assertEqual((self.output / "source/marker").read_text(), "old\n")
        self.assertEqual((FIXTURE / "marker").read_text(), "dirty\n")
        self.assertEqual((self.output / "preflight.log").read_bytes(), b"worker\xff\n")
        run = next(args for args in commands if args[0] == "run")
        self.assertIn("--init", run)
        self.assertIn(f"{self.output / 'source'}:/source:ro", run)
        self.assertIn(f"{self.output / 'reports'}:/evidence", run)
        self.assertNotIn(f"{self.output}:/evidence", run)
        self.assertIn(["rm", "--force", "a" * 64], commands)
        self.assertIn("ISOLATED_PREFLIGHT_UBUNTU_MIRROR_URL=", run)
        self.assertIsNone(record["fast_ubuntu_mirror_url"])

    def test_explicit_mirror_reaches_one_container_environment_and_receipt(
        self,
    ) -> None:
        args = self.runner_args()
        args.fast_ubuntu_mirror_url = "http://de.archive.ubuntu.com/ubuntu/"
        status, record, commands = self.run_fixture("success", args)
        self.assertEqual(status, 0)
        self.assertEqual(record["fast_ubuntu_mirror_url"], args.fast_ubuntu_mirror_url)
        run = next(argv for argv in commands if argv[0] == "run")
        values = [
            value
            for value in run
            if value.startswith("ISOLATED_PREFLIGHT_UBUNTU_MIRROR_URL=")
        ]
        self.assertEqual(
            values,
            ["ISOLATED_PREFLIGHT_UBUNTU_MIRROR_URL=" + args.fast_ubuntu_mirror_url],
        )

    def test_mirror_argument_refusals_precede_output_allocation(self) -> None:
        base = [
            "runner",
            "--output",
            str(self.output),
            "--name",
            "fixture",
            "--fast-ubuntu-mirror-url",
        ]
        for value in [
            "file:///tmp/mirror",
            "http://",
            "http://user:password@mirror.invalid/ubuntu/",
            "http://mirror.invalid/ubuntu/?key=value",
            "http://mirror.invalid/ubuntu/#part",
            "http://mirror.invalid/with space",
            "http://[broken",
            "http://mirror.invalid:bad/ubuntu/",
        ]:
            with (
                self.subTest(value=value),
                patch.object(sys, "argv", [*base, value]),
                self.assertRaises(SystemExit) as error,
            ):
                RUNNER.arguments()
            self.assertEqual(error.exception.code, 2)
            self.assertFalse(self.output.exists())
        for value in [
            "http://de.archive.ubuntu.com/ubuntu/",
            "https://mirror.invalid/ubuntu/",
        ]:
            with self.subTest(value=value), patch.object(sys, "argv", [*base, value]):
                self.assertEqual(RUNNER.arguments().fast_ubuntu_mirror_url, value)

    def test_bootstrap_mirror_precedes_apt_preserves_sources_and_raw_failure(
        self,
    ) -> None:
        text = (SCRIPTS / "isolated-preflight/bootstrap.sh").read_text()
        prefix = text.split("apt-get install", 1)[0]
        anchor = "configure_preflight_mirror /source/linux/scripts"
        self.assertEqual(prefix.count(anchor), 1)
        for mode in ["disabled", "enabled", "failed"]:
            with self.subTest(mode=mode):
                root = self.root / mode
                core = root / "scripts/01-core"
                core.mkdir(parents=True)
                for name in [
                    "use-fast-ubuntu-mirror.sh",
                    "ubuntu-mirror.sh",
                    "platform.sh",
                ]:
                    shutil.copy2(SCRIPTS / "01-core" / name, core / name)
                if mode == "failed":
                    (core / "use-fast-ubuntu-mirror.sh").write_text(
                        "#!/bin/bash\nexit 47\n"
                    )
                sources = root / "etc/apt/sources.list.d/ubuntu.sources"
                sources.parent.mkdir(parents=True)
                original = (
                    "Types: deb\nURIs: http://archive.ubuntu.com/ubuntu/ http://security.ubuntu.com/ubuntu/\n"
                    "Suites: resolute resolute-updates resolute-security\nComponents: main\n"
                    "Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg\n"
                )
                sources.write_text(original)
                apt = root / "apt-get"
                apt.write_text(
                    '#!/bin/bash\ncat "$UBUNTU_SOURCES_ROOT/etc/apt/sources.list.d/ubuntu.sources" > "$APT_TRACE"\n'
                )
                apt.chmod(0o755)
                trace = root / "apt-trace"
                script = root / "bootstrap-prefix.sh"
                mirror = f"configure_preflight_mirror {shlex.quote(str(root / 'scripts'))}"
                script.write_text(
                    prefix.replace(anchor, mirror).replace(
                        "/source/linux/scripts/01-core", shlex.quote(str(core))
                    )
                )
                environment = dict(
                    os.environ,
                    PATH=str(root) + os.pathsep + os.environ["PATH"],
                    UBUNTU_SOURCES_ROOT=str(root),
                    APT_TRACE=str(trace),
                    ISOLATED_PREFLIGHT_UBUNTU_MIRROR_URL=""
                    if mode == "disabled"
                    else "http://de.archive.ubuntu.com/ubuntu/",
                )
                result = subprocess.run(
                    ["bash", str(script)],
                    env=environment,
                    capture_output=True,
                    text=True,
                    timeout=30,
                    check=False,
                )
                self.assertEqual(
                    result.returncode, 47 if mode == "failed" else 0, result.stderr
                )
                if mode == "failed":
                    self.assertFalse(trace.exists())
                else:
                    expected = (
                        original
                        if mode == "disabled"
                        else original.replace(
                            "http://archive.ubuntu.com/ubuntu/",
                            "http://de.archive.ubuntu.com/ubuntu/",
                        ).replace(
                            "http://security.ubuntu.com/ubuntu/",
                            "http://de.archive.ubuntu.com/ubuntu/",
                        )
                    )
                    self.assertEqual(trace.read_text(), expected)
                    self.assertEqual(sources.read_text(), expected)

    def test_explicit_image_and_readonly_native_cache_reach_the_canonical_runner(
        self,
    ) -> None:
        args = self.runner_args()
        args.image = "example.invalid/cached-tool@sha256:" + "d" * 64
        args.native_tools_cache = self.root / "retained SDK"
        args.native_tools_cache.mkdir()
        with patch.object(
            RUNNER,
            "base_image",
            side_effect=AssertionError("explicit image was ignored"),
        ):
            status, record, commands = self.run_fixture("success", args)
        self.assertEqual(status, 0)
        self.assertEqual(record["owner_run_id"], args.run_id)
        self.assertEqual(record["image"], args.image)
        self.assertEqual(record["image_selection"], "explicit")
        self.assertEqual(record["native_tools_cache"], str(args.native_tools_cache))
        run = next(argv for argv in commands if argv[0] == "run")
        self.assertIn(args.image, run)
        self.assertIn(f"{args.native_tools_cache}:/opt/preflight-native-tools:ro", run)
        self.assertIn("--init", run)

    def test_missing_native_cache_refuses_before_allocating_a_run(self) -> None:
        argv = [
            "runner",
            "--output",
            str(self.output),
            "--name",
            "fixture",
            "--native-tools-cache",
            str(self.root / "absent"),
        ]
        with patch.object(sys, "argv", argv), self.assertRaises(SystemExit) as error:
            RUNNER.arguments()
        self.assertEqual(error.exception.code, 2)
        self.assertFalse(self.output.exists())

    def test_malformed_ownership_token_refuses_before_allocating_a_run(self) -> None:
        argv = [
            "runner",
            "--output",
            str(self.output),
            "--name",
            "fixture",
            "--run-id",
            "not-a-token",
        ]
        with patch.object(sys, "argv", argv), self.assertRaises(SystemExit) as error:
            RUNNER.arguments()
        self.assertEqual(error.exception.code, 2)
        self.assertFalse(self.output.exists())

    def test_worker_failure_keeps_raw_status_and_removes_only_owned_container(
        self,
    ) -> None:
        status, record, _ = self.run_fixture("worker-failure")
        self.assertEqual(status, 37)
        self.assertEqual(record["command_exit_status"], 37)
        self.assertEqual(record["status"], "failed")

    def test_failed_cleanup_cannot_pass(self) -> None:
        status, record, _ = self.run_fixture("cleanup-failure")
        self.assertEqual(status, 1)
        self.assertEqual(record["cleanup_exit_status"], 9)
        self.assertEqual(record["status"], "failed")

    def test_name_collision_never_removes_a_preexisting_container(self) -> None:
        status, record, commands = self.run_fixture("name-collision")
        self.assertEqual(status, 125)
        self.assertEqual(record["status"], "failed")
        self.assertFalse(any(args[0] == "rm" for args in commands))

    def test_success_without_created_container_evidence_fails(self) -> None:
        status, record, _ = self.run_fixture("no-cid")
        self.assertEqual(status, 1)
        self.assertEqual(record["status"], "failed")

    def test_interrupted_worker_does_not_invent_a_command_exit_status(self) -> None:
        with (
            patch.object(RUNNER, "run_logged", side_effect=SystemExit(143)),
            self.assertRaises(SystemExit) as interrupted,
        ):
            RUNNER.run(self.runner_args())
        self.assertEqual(interrupted.exception.code, 143)
        record = json.loads((self.output / "run.json").read_text())
        self.assertIsNone(record["command_exit_status"])
        self.assertEqual(record["interrupted_exit_status"], 143)
        self.assertEqual(record["status"], "failed")
        self.assertEqual(record["cleanup_exit_status"], 0)
        self.assertEqual((self.output / "reports").stat().st_mode & 0o777, 0o755)

    def test_native_probe_keeps_its_cleanup_trap_and_raw_failure_status(self) -> None:
        tree = self.root / "probe-tree"
        (tree / "01-core").mkdir(parents=True)
        (tree / "tests").mkdir()
        (tree / "03-media/runtime").mkdir(parents=True)
        shutil.copy2(SCRIPTS / "probe-ort-plugin.sh", tree / "probe-ort-plugin.sh")
        (tree / "01-core/python-probe.sh").write_text(
            'ci_image_python_require() { PREFLIGHT_PYTHON="$PROBE_PYTHON"; export PREFLIGHT_PYTHON; }\n'
        )
        (tree / "03-media/runtime/assemble-torch-app.sh").write_text("fixture source\n")
        (tree / "tests/test-harness.sh").write_text(
            "trap 'printf exited > \"$PROBE_HARNESS_EXIT\"' EXIT\n"
            + 't_fn_src() { printf \'%s\\n\' \'verify_ort_plugin_library() { printf "%s\\n" "$1" "$2" > "$PROBE_CALL_TRACE"; return "$PROBE_NATIVE_STATUS"; }\'; }\n'
        )
        binary = self.root / "probe-bin"
        binary.mkdir()
        uv = binary / "uv"
        uv.write_text(
            '#!/usr/bin/env bash\nmkdir -p "$2"\nprintf "%s" "$2" > "$PROBE_VENV_TRACE"\n'
        )
        uv.chmod(0o755)
        modules = self.root / "modules/lib"
        modules.mkdir(parents=True)
        (modules / "libonnxruntime_ep_tensorrt.so").write_bytes(b"fixture module bytes")
        environment = dict(
            os.environ,
            PATH=str(binary) + os.pathsep + os.environ["PATH"],
            PROBE_PYTHON=sys.executable,
            PROBE_HARNESS_EXIT=str(self.root / "harness-exit"),
            PROBE_CALL_TRACE=str(self.root / "probe-call"),
            PROBE_VENV_TRACE=str(self.root / "venv"),
            ORT_TENSORRT_EP_ROOT=str(modules.parent),
        )
        for status in (0, 27):
            environment["PROBE_NATIVE_STATUS"] = str(status)
            evidence = self.root / f"native-{status}"
            result = subprocess.run(
                ["bash", str(tree / "probe-ort-plugin.sh"), "tensorrt", str(evidence)],
                env=environment,
                capture_output=True,
                check=False,
            )
            self.assertEqual(result.returncode, status, result.stderr)
            record = json.loads((evidence / "evidence.json").read_text())
            self.assertEqual(record["exit_code"], status)
            self.assertEqual(
                record["status"], "passed-native-load-only" if status == 0 else "failed"
            )
            self.assertTrue((evidence / "verify-function.sh").is_file())
            self.assertFalse(Path((self.root / "venv").read_text()).exists())
            self.assertTrue((self.root / "harness-exit").is_file())
            self.assertEqual(
                (self.root / "probe-call").read_text().splitlines(),
                ["ORT_TENSORRT_EP_ROOT", "libonnxruntime_ep_tensorrt.so"],
            )

    def test_explicit_image_and_nerdctl_security_option_reach_existing_runner(
        self,
    ) -> None:
        image = "example.invalid/image@sha256:" + "c" * 64
        result = subprocess.run(
            [
                "bash",
                str(SCRIPTS / "run-in-ci-image.sh"),
                str(FIXTURE),
                "--engine",
                str(self.engine),
                "--image",
                image,
                "--",
                "printf",
                "literal $value",
            ],
            capture_output=True,
            check=False,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        args = json.loads(self.trace.read_text().splitlines()[-1])
        self.assertIn(image, args)
        self.assertIn("apparmor=unconfined", args)
        self.assertIn("literal\\ \\$value", args[-1])

    def test_existing_runner_value_options_and_empty_refusals(self) -> None:
        command = [
            "bash",
            str(SCRIPTS / "run-in-ci-image.sh"),
            str(FIXTURE),
            "--engine",
            str(self.engine),
            "--image",
            "example.invalid/image",
            "--platform",
            "linux/arm64",
            "--workdir",
            "/tmp/with spaces",
            "--name",
            "fixture",
            "--user",
            "1000:1000",
            "--keep-container",
            "--mount-hub-scripts",
            "--",
            "true",
        ]
        result = subprocess.run(command, capture_output=True, check=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        args = json.loads(self.trace.read_text().splitlines()[-1])
        self.assertNotIn("--rm", args)
        for option, value in (
            ("--platform", "linux/arm64"),
            ("--name", "fixture"),
            ("--user", "1000:1000"),
            ("-w", "/tmp/with spaces"),
        ):
            self.assertEqual(args[args.index(option) + 1], value)
        self.assertIn(f"{SCRIPTS.parents[1]}:/opt/kataglyphis-scripts:ro", args)
        trace = self.trace.read_text()
        for option in (
            "--image",
            "--engine",
            "--platform",
            "--workdir",
            "--name",
            "--user",
        ):
            for value in ([], ["", "--", "true"]):
                result = subprocess.run(
                    [
                        "bash",
                        str(SCRIPTS / "run-in-ci-image.sh"),
                        str(FIXTURE),
                        option,
                        *value,
                    ],
                    capture_output=True,
                    check=False,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(self.trace.read_text(), trace)

    def helper(
        self, *options: str, **environment: str
    ) -> tuple[subprocess.CompletedProcess[bytes], list[list[str]]]:
        """run-in-ci-image.sh on the fixture with the recording engine; its result and the engine calls it made."""
        before = len(self.trace.read_text().splitlines()) if self.trace.exists() else 0
        result = subprocess.run(
            [
                "bash",
                str(SCRIPTS / "run-in-ci-image.sh"),
                str(FIXTURE),
                "--engine",
                str(self.engine),
                "--image",
                "example.invalid/image",
                *options,
                "--",
                "true",
            ],
            capture_output=True,
            check=False,
            # The fixed stamps are months old; the refresh of a stale copy has its own suite (test-run-in-ci-image-age.sh).
            env={**os.environ, "RUN_IN_CI_IMAGE_MAX_AGE_DAYS": "0", **environment},
        )
        lines = (
            self.trace.read_text().splitlines()[before:] if self.trace.exists() else []
        )
        return result, [json.loads(line) for line in lines]

    def test_volumes_environment_and_privilege_reach_the_run(self) -> None:
        result, calls = self.helper(
            "--volume",
            "cargo-cache:/var/cache/cargo",
            "--volume",
            "build:/workspace/build",
            "--env",
            "CARGO_HOME=/var/cache/cargo",
            "--env",
            "EMPTY=",
            "--privileged",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        run = calls[-1]
        mounts = [run[i + 1] for i, word in enumerate(run) if word == "--mount"]
        self.assertEqual(
            mounts,
            [
                "type=volume,source=cargo-cache,target=/var/cache/cargo",
                "type=volume,source=build,target=/workspace/build",
                SCCACHE_DEFAULT_MOUNT,
            ],
        )
        self.assertEqual(
            [run[i + 1] for i, word in enumerate(run) if word == "-e"],
            ["CARGO_HOME=/var/cache/cargo", "EMPTY=", "KATAGLYPHIS_IN_CONTAINER=1"],
        )
        self.assertIn("--privileged", run)
        self.assertLess(run.index("--privileged"), run.index("example.invalid/image"))
        _, calls = self.helper()
        for absent in ("--privileged", "--user"):
            self.assertNotIn(absent, calls[-1])
        # A bare run carries only the cache defaults.
        run = calls[-1]
        self.assertEqual(
            [run[i + 1] for i, word in enumerate(run) if word == "--mount"],
            [SCCACHE_DEFAULT_MOUNT],
        )
        self.assertEqual(
            [run[i + 1] for i, word in enumerate(run) if word == "-e"],
            ["KATAGLYPHIS_IN_CONTAINER=1"],
        )
        for option, value in (
            ("--volume", "cache"),
            ("--volume", "cache:relative"),
            ("--volume", ":/abs"),
            ("--volume", "a,b:/abs"),
            ("--volume", "a:/abs:ro"),
            ("--volume", ""),
            ("--env", "NAME"),
            ("--env", "1X=y"),
            ("--env", "=y"),
            ("--env", ""),
        ):
            refused, calls = self.helper(option, value)
            self.assertEqual(refused.returncode, 2, (option, value))
            self.assertEqual(calls, [], (option, value))

    def test_a_rootless_engine_on_linux_runs_as_root_and_keeps_tar_from_restoring_owners(
        self,
    ) -> None:
        rootless = {
            "PROOF_ENGINE_INFO": "[name=seccomp,profile=builtin name=cgroupns name=rootless]"
        }
        user = lambda run: [
            run[i + 1] for i, word in enumerate(run) if word == "--user"
        ]
        pairs = lambda run: [run[i + 1] for i, word in enumerate(run) if word == "-e"]
        result, calls = self.helper(**rootless)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            (user(calls[-1]), pairs(calls[-1])),
            (["0:0"], ["KATAGLYPHIS_IN_CONTAINER=1", "TAR_OPTIONS=--no-same-owner"]),
        )
        result, calls = self.helper("--user", "1000:1000", **rootless)
        self.assertEqual(
            (user(calls[-1]), pairs(calls[-1])),
            (["1000:1000"], ["KATAGLYPHIS_IN_CONTAINER=1"]),
        )
        result, calls = self.helper("--env", "TAR_OPTIONS=--numeric-owner", **rootless)
        self.assertEqual(
            (user(calls[-1]), pairs(calls[-1])),
            (["0:0"], ["TAR_OPTIONS=--numeric-owner", "KATAGLYPHIS_IN_CONTAINER=1"]),
        )
        result, calls = self.helper(
            PROOF_ENGINE_INFO="[name=seccomp,profile=builtin name=cgroupns]"
        )
        self.assertEqual(
            (user(calls[-1]), pairs(calls[-1])), ([], ["KATAGLYPHIS_IN_CONTAINER=1"])
        )

    def test_a_rootless_engine_runs_the_command_as_the_image_user_on_a_copy(
        self,
    ) -> None:
        env = {"PROOF_ENGINE_INFO": "rootless", "PROOF_ENGINE_CREATED": "2026-10-01"}
        result, calls = self.helper("--volume", "c:/c", PROOF_ENGINE_IMAGE_USER="ci", **env)
        self.assertEqual(result.returncode, 0, result.stderr)
        run, script = calls[-1], calls[-1][-4]
        mounts = [word.rsplit(":", 1)[1] for word in run if word.endswith("-checkout")]
        self.assertEqual((run[run.index("--user") + 1], mounts), ("0:0", ["/host-checkout"]))
        self.assertEqual(run[-3:-1], ["run-in-ci-image", "ci"])
        self.assertNotIn("TAR_OPTIONS=--no-same-owner", run)
        steps = ["cp -a /host-checkout/. /workspace/", 'chown -R "$u:$g" /workspace',
                 'setpriv --reuid="$u" --regid="$g" --init-groups bash -lc "$2"',
                 "find . -cnewer /tmp/run-in-ci-image.copied ! -type d -print0",
                 "tar -C /host-checkout -xf - --no-same-owner"]
        self.assertEqual(sorted(steps, key=script.find), steps)
        self.assertNotIn(-1, [script.find(step) for step in steps])
        self.assertIn(b"run-in-ci-image.sh: user ci, as in CI;", result.stderr)
        self.assertIn(["ci", "/c"], [call[-2:] for call in calls if "chown" in call])
        for root in ("", "0", "root"):
            _, calls = self.helper(PROOF_ENGINE_IMAGE_USER=root, **env)
            self.assertIn("TAR_OPTIONS=--no-same-owner", calls[-1], root)
            self.assertTrue(any(w.endswith(":/workspace") for w in calls[-1]), root)

    def test_every_run_says_how_old_the_local_image_is(self) -> None:
        result, calls = self.helper(PROOF_ENGINE_CREATED="2026-10-01T08:00:00Z")
        self.assertIn(
            b"run-in-ci-image.sh: image example.invalid/image, local copy created 2026-10-01T08:00:00Z\n",
            result.stderr,
        )
        self.assertEqual(result.stdout, b"worker\xff\n")
        result, calls = self.helper()
        self.assertIn(
            b"image example.invalid/image, no local copy; the engine pulls it\n",
            result.stderr,
        )
        self.assertNotIn(["pull", "example.invalid/image"], calls)

    def test_a_named_volume_is_handed_to_the_user_the_run_has(self) -> None:
        handed = lambda calls: [
            call for call in calls if call[0] == "run" and "chown" in call
        ]
        result, calls = self.helper(
            "--user",
            "1000:1000",
            "--volume",
            "cache:/cache",
            "--platform",
            "linux/arm64",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        first = handed(calls)
        self.assertEqual(len(first), 1)
        self.assertEqual(
            first[0][-4:], ["example.invalid/image", "chown", "1000:1000", "/cache"]
        )
        self.assertEqual(first[0][first[0].index("--user") + 1], "0:0")
        self.assertIn("type=volume,source=cache,target=/cache", first[0])
        self.assertEqual(first[0][first[0].index("--platform") + 1], "linux/arm64")
        self.assertLess(calls.index(first[0]), len(calls) - 1)
        for root in ("0:0", "0", "root", "root:root"):
            result, calls = self.helper("--user", root, "--volume", "cache:/cache")
            self.assertEqual(handed(calls), [], root)
        result, calls = self.helper("--user", "1000:1000")
        self.assertEqual(handed(calls), [])
        # Without --user the image's own user runs, and only a local copy names it.
        result, calls = self.helper(
            "--volume",
            "cache:/cache",
            PROOF_ENGINE_CREATED="2026-10-01T08:00:00Z",
            PROOF_ENGINE_IMAGE_USER="1001",
        )
        self.assertEqual(handed(calls)[0][-2:], ["1001", "/cache"])
        self.assertNotIn("pull", [call[0] for call in calls])
        result, calls = self.helper(
            "--volume",
            "cache:/cache",
            "--platform",
            "linux/arm64",
            PROOF_ENGINE_IMAGE_USER="1001",
        )
        self.assertIn(
            ["pull", "--platform", "linux/arm64", "example.invalid/image"], calls
        )
        self.assertEqual(handed(calls)[0][-2:], ["1001", "/cache"])
        result, calls = self.helper(
            "--volume", "cache:/cache", PROOF_ENGINE_CREATED="2026-10-01T08:00:00Z"
        )
        self.assertEqual(handed(calls), [])


class CleanupTests(cleanup_checks.OwnedContainerCleanupChecks, EngineFixture):
    scripts = SCRIPTS
    container_api = OWNER


class StatusTests(unittest.TestCase):
    def test_running_success_field_is_not_a_terminal_verdict(self) -> None:
        unit = {
            "Id": "live.service",
            "LoadState": "loaded",
            "ActiveState": "active",
            "MainPID": "42",
            "Result": "success",
            "ExecMainStatus": "0",
            "ExecMainExitTimestampMonotonic": "0",
        }
        text = "\n".join(f"{key}={value}" for key, value in unit.items())
        self.assertEqual(WATCH.parse_units(text), [unit])
        self.assertFalse(WATCH.terminal(unit))
        self.assertFalse(
            WATCH.terminal(dict(unit, ActiveState="inactive", MainPID="0"))
        )
        self.assertTrue(
            WATCH.terminal(
                dict(
                    unit,
                    ActiveState="inactive",
                    MainPID="0",
                    ExecMainExitTimestampMonotonic="123",
                )
            )
        )
        self.assertFalse(WATCH.terminal(dict(unit, SubState="exited", MainPID="0")))
        self.assertTrue(
            WATCH.terminal(
                dict(
                    unit,
                    SubState="exited",
                    MainPID="0",
                    ExecMainExitTimestampMonotonic="123",
                )
            )
        )
        with self.assertRaises(ValueError):
            WATCH.parse_units(text.replace("LoadState=loaded", "LoadState=not-found"))

    def test_preflight_probe_finds_semantic_outputs_after_job_order_changes(
        self,
    ) -> None:
        with tempfile.TemporaryDirectory(prefix="ant-preflight-status-") as temporary:
            root = Path(temporary)
            jobs = root / "ordered-jobs.fixture"
            jobs.mkdir()
            (jobs / "0.out").write_text("no w/crlf shell scripts\n")
            (jobs / "0.rc").write_text("0\n")
            (jobs / "17.out").write_text(
                "=== mutation gate: can these tests fail? ===\n[1/4]   bites   good\n[2/4] FAIL: rejected baseline\n"
            )
            (jobs / "17.rc").write_text("1\n")
            (jobs / "8.out").write_text(
                "All linux script test suites passed (12 suites, 34 assertions).\n"
            )
            (jobs / "8.rc").write_text("0\n")
            status = PROBE.read_status(PROBE.find_jobs(root))
            self.assertEqual(status["completed_jobs"], 3)
            self.assertEqual(status["failed_jobs"], {"17": 1})
            self.assertEqual(status["mutation"]["proved"], 1)
            self.assertEqual(len(status["mutation"]["failures"]), 1)
            self.assertEqual(status["script_tests"]["assertions"], 34)
            (jobs / "9.rc").write_text("\n")
            self.assertEqual(PROBE.read_status(jobs)["completed_jobs"], 3)
            second = root / "ordered-jobs.second"
            second.mkdir()
            (second / "0.out").write_text("no w/crlf shell scripts\n")
            with self.assertRaises(ValueError):
                PROBE.find_jobs(root)
            self.assertIsNone(PROBE.read_status(None)["mutation"])

    def test_native_probe_refuses_unknown_provider_and_unmarked_host(self) -> None:
        with tempfile.TemporaryDirectory(prefix="ant-probe-cli-") as temporary:
            environment = dict(os.environ)
            environment.pop("PYTHON_MAJOR_MINOR", None)
            for provider in ("unknown", "tensorrt"):
                result = subprocess.run(
                    [
                        "bash",
                        str(SCRIPTS / "probe-ort-plugin.sh"),
                        provider,
                        temporary + "/output",
                    ],
                    env=environment,
                    capture_output=True,
                    check=False,
                )
                self.assertEqual(result.returncode, 2)
                self.assertFalse(Path(temporary, "output").exists())


if __name__ == "__main__":
    unittest.main()
