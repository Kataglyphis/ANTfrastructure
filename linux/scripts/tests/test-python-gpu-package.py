#!/usr/bin/env python3
"""Exercise finished Linux GPU packages against a single wheel-proven bundle."""
import io
import json
import os
import shutil
import subprocess
import tarfile
import tempfile
import unittest
import zipfile
from pathlib import Path

VERIFIER = Path(__file__).resolve().parents[1] / "06-packaging/verify-python-gpu-package.py"
CAPI = Path("runtime/lib/python3.15/site-packages/onnxruntime/capi")
LIBS = ("libonnxruntime.so.1.31.0", "libonnxruntime_providers_shared.so", "libonnxruntime_providers_cuda.so")
PLUGIN = "libmigraphx-ep.so"
CORE = "libonnxruntime.so.1"
NOTICES = Path("licenses/onnxruntime-ep-amdgpu/image")


class FinishedPackageProof(unittest.TestCase):
    def setUp(self) -> None:
        self.temp = tempfile.TemporaryDirectory(prefix="gpu-package-proof-")
        self.root = Path(self.temp.name)
        self.bundle = self.root / "bundle"
        (self.bundle / CAPI).mkdir(parents=True)
        (self.bundle / "bundle.json").write_text(json.dumps({"required_provider": "CUDAExecutionProvider", "host_gpu_sonames": ["libcuda.so.1"]}))
        (self.bundle / "REQUIRES-GPU-RUNTIME.txt").write_text("install the GPU runtime\n")
        elf = b"\x7fELF\x02\x01" + bytes(12) + b"\x3e\x00" + bytes(64)
        for index, name in enumerate(LIBS):
            (self.bundle / CAPI / name).write_bytes(elf + bytes([index]))
        self.wheels = self.root / "wheels"
        self.wheels.mkdir()
        with zipfile.ZipFile(self.wheels / "onnxruntime_gpu-1.0-py3-none-any.whl", "w") as wheel:
            for name in LIBS:
                wheel.write(self.bundle / CAPI / name, f"onnxruntime/capi/{name}")
            wheel.writestr("onnxruntime/LICENSE", "test license")
            wheel.writestr("onnxruntime/ThirdPartyNotices.txt", "test notices")

    def tearDown(self) -> None:
        self.temp.cleanup()

    def package(self, kind: str, mutation: str) -> tuple[Path, str]:
        payload = self.root / "payload"
        shutil.rmtree(payload, ignore_errors=True)
        shutil.copytree(self.bundle, payload)
        provider = payload / CAPI
        if mutation.startswith("missing-"):
            (provider / f"libonnxruntime_providers_{mutation[8:]}.so").unlink()
        elif mutation.startswith("altered-"):
            (provider / f"libonnxruntime_providers_{mutation[8:]}.so").write_bytes(b"altered")
        elif mutation == "extra":
            (provider / "libonnxruntime_providers_rogue.so").write_bytes(b"rogue")
        elif mutation == "metadata":
            (payload / "REQUIRES-GPU-RUNTIME.txt").write_text("changed")
        elif mutation == "core-altered":
            (provider / CORE).write_bytes(b"altered")
        elif mutation == "core-missing":
            (provider / CORE).unlink()
        elif mutation == "notice-altered":
            (payload / NOTICES / "licenses/LICENSE").write_text("another text")
        elif mutation == "notice-missing":
            (payload / NOTICES / "provenance.txt").unlink()
        elif mutation == "linked":
            file = provider / "libonnxruntime_providers_cuda.so"
            file.unlink()
            file.symlink_to("libonnxruntime_providers_shared.so")
        prefix = {"tar": "example", "deb": "opt/example", "appimage": "usr/lib/example"}[kind]
        tree = self.root / "tree"
        shutil.rmtree(tree, ignore_errors=True)
        (tree / prefix).parent.mkdir(parents=True)
        shutil.copytree(payload, tree / prefix, symlinks=True)
        if kind == "tar":
            artifact = self.root / "package.tar.gz"
            with tarfile.open(artifact, "w:gz") as archive:
                archive.add(tree / prefix, arcname=prefix)
                if mutation == "duplicate":
                    name = f"{prefix}/{CAPI}/libonnxruntime_providers_cuda.so"
                    data = (provider / "libonnxruntime_providers_cuda.so").read_bytes()
                    entry = tarfile.TarInfo(name)
                    entry.size = len(data)
                    archive.addfile(entry, io.BytesIO(data))
        elif kind == "deb":
            (tree / "DEBIAN").mkdir()
            (tree / "DEBIAN/control").write_text("Package: example\nVersion: 1\nArchitecture: all\nMaintainer: Test <test@example.invalid>\nDescription: test\n")
            artifact = self.root / "package.deb"
            subprocess.run(["dpkg-deb", "--build", str(tree), str(artifact)], check=True, stdout=subprocess.DEVNULL)
        else:
            archive_path = self.root / "appimage-payload.tar"
            with tarfile.open(archive_path, "w") as archive:
                archive.add(tree / "usr", arcname="usr")
            artifact = self.root / "package.AppImage"
            artifact.write_text(f'#!/bin/sh\n[ "$1" = --appimage-extract ] || exit 1\nmkdir squashfs-root\ntar -xf "{archive_path}" -C squashfs-root\n')
            artifact.chmod(0o755)
        return artifact, prefix

    def verify(self, kind: str, mutation: str) -> subprocess.CompletedProcess[str]:
        artifact, prefix = self.package(kind, mutation)
        return subprocess.run(["python3", str(VERIFIER), "--bundle", str(self.bundle), "--wheel-dir", str(self.wheels),
                               "--artifact", str(artifact), "--prefix", prefix], check=False, capture_output=True, text=True)

    def test_valid_and_mutated_finished_formats(self) -> None:
        for kind in ("tar", "deb", "appimage"):
            for mutation in ("valid", "missing-cuda", "altered-cuda", "extra", "metadata", "linked"):
                with self.subTest(kind=kind, mutation=mutation):
                    result = self.verify(kind, mutation)
                    self.assertEqual(result.returncode == 0, mutation == "valid", result.stdout + result.stderr)

    def test_duplicate_archive_provider_rejected(self) -> None:
        self.assertNotEqual(self.verify("tar", "duplicate").returncode, 0)

    def test_non_object_manifest_rejected_cleanly(self) -> None:
        (self.bundle / "bundle.json").write_text("[]")
        result = self.verify("tar", "valid")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("GPU bundle manifest must be an object", result.stderr)
        self.assertNotIn("Traceback", result.stderr)

    def test_source_provider_not_in_wheel_rejected(self) -> None:
        (self.bundle / CAPI / "libonnxruntime_providers_rogue.so").write_bytes((self.bundle / CAPI / LIBS[0]).read_bytes())
        self.assertNotEqual(self.verify("tar", "valid").returncode, 0)

    def test_source_provider_modified_after_wheel_build_rejected(self) -> None:
        (self.bundle / CAPI / LIBS[-1]).write_bytes((self.bundle / CAPI / LIBS[0]).read_bytes())
        self.assertNotEqual(self.verify("tar", "valid").returncode, 0)


class PluginMigraphxPackageProof(FinishedPackageProof):
    """An AMD bundle carries the wheel's core, the image's plugin MIGraphX EP and the chain core it links; each has its own proof."""

    def setUp(self) -> None:
        super().setUp()
        for name in LIBS[1:]:
            (self.bundle / CAPI / name).unlink()
        elf = b"\x7fELF\x02\x01" + bytes(12) + b"\x3e\x00" + bytes(64)
        (self.bundle / CAPI / PLUGIN).write_bytes(elf + b"\x09")
        self.ep_root = self.root / "ep root"
        (self.ep_root / "lib").mkdir(parents=True)
        shutil.copy(self.bundle / CAPI / PLUGIN, self.ep_root / "lib" / PLUGIN)
        self.chain = self.root / "chain"
        (self.chain / "lib").mkdir(parents=True)
        (self.chain / "lib" / CORE).write_bytes(elf + b"\x0a")
        shutil.copy(self.chain / "lib" / CORE, self.bundle / CAPI / CORE)
        (self.bundle / "bundle.json").write_text(json.dumps({"required_provider": "MIGraphX", "host_gpu_sonames": ["libmigraphx_c.so.3"]}))
        (self.ep_root / "licenses/third_party").mkdir(parents=True)
        (self.ep_root / "licenses/LICENSE").write_text("MIT\n")
        (self.ep_root / "licenses/third_party/half.txt").write_text("half\n")
        (self.ep_root / "provenance.txt").write_text("commit abc\n")
        shutil.copytree(self.ep_root / "licenses", self.bundle / NOTICES / "licenses")
        shutil.copy(self.ep_root / "provenance.txt", self.bundle / NOTICES / "provenance.txt")
        with zipfile.ZipFile(self.wheels / "onnxruntime_gpu-1.0-py3-none-any.whl", "w") as wheel:
            wheel.write(self.bundle / CAPI / LIBS[0], f"onnxruntime/capi/{LIBS[0]}")
            wheel.writestr("onnxruntime/LICENSE", "test license")
            wheel.writestr("onnxruntime/ThirdPartyNotices.txt", "test notices")

    def verify(self, kind: str, mutation: str) -> subprocess.CompletedProcess[str]:
        artifact, prefix = self.package(kind, mutation)
        env = {**os.environ, "ORT_AMDGPU_EP_ROOT": str(self.ep_root), "ONNXRUNTIME_OUTPUT_DIR": str(self.chain)}
        return subprocess.run(["python3", str(VERIFIER), "--bundle", str(self.bundle), "--wheel-dir", str(self.wheels),
                               "--artifact", str(artifact), "--prefix", prefix], check=False, capture_output=True, text=True, env=env)

    def test_valid_and_mutated_finished_formats(self) -> None:
        for kind in ("tar", "deb", "appimage"):
            for mutation in ("valid", "metadata", "core-altered", "core-missing", "notice-altered", "notice-missing"):
                with self.subTest(kind=kind, mutation=mutation):
                    result = self.verify(kind, mutation)
                    self.assertEqual(result.returncode == 0, mutation == "valid", result.stdout + result.stderr)

    def test_plugin_module_must_match_the_image(self) -> None:
        (self.ep_root / "lib" / PLUGIN).write_bytes(b"other build")
        result = self.verify("tar", "valid")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("is not the image's plugin MIGraphX EP", result.stderr)

    def test_plugin_core_must_match_the_chain(self) -> None:
        (self.chain / "lib" / CORE).write_bytes(b"another build")
        result = self.verify("tar", "valid")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(f"is not the chain's {self.chain / 'lib' / CORE}", result.stderr)

    def test_plugin_notices_must_match_the_image_root(self) -> None:
        cases = {"altered": lambda: (self.ep_root / "licenses/LICENSE").write_text("other build"),
                 "extra": lambda: (self.ep_root / "licenses/NEW.txt").write_text("new"),
                 "stale": lambda: (self.bundle / NOTICES / "licenses/STALE.txt").write_text("stale"),
                 "beside": lambda: (self.bundle / NOTICES / "README").write_text("x"),
                 "absent": lambda: shutil.rmtree(self.bundle / NOTICES)}
        for name, change in cases.items():
            with self.subTest(case=name):
                self.tearDown()
                self.setUp()
                change()
                result = self.verify("tar", "valid")
                self.assertNotEqual(result.returncode, 0, name)
                self.assertNotIn("Traceback", result.stderr)

    def test_linked_plugin_notice_rejected(self) -> None:
        text = self.bundle / NOTICES / "licenses/LICENSE"
        text.unlink()
        text.symlink_to(self.ep_root / "licenses/LICENSE")
        self.assertIn("linked", self.verify("tar", "valid").stderr)

    def test_missing_plugin_core_rejected(self) -> None:
        (self.bundle / CAPI / CORE).unlink()
        self.assertNotEqual(self.verify("tar", "valid").returncode, 0)

    def test_missing_plugin_module_rejected(self) -> None:
        (self.bundle / CAPI / PLUGIN).unlink()
        self.assertNotEqual(self.verify("tar", "valid").returncode, 0)

    def test_duplicate_archive_provider_rejected(self) -> None:
        self.skipTest("the duplicate fixture names the CUDA provider")

    def test_source_provider_not_in_wheel_rejected(self) -> None:
        self.skipTest("a rogue provider beside the plugin is the parent class's case")

    def test_source_provider_modified_after_wheel_build_rejected(self) -> None:
        (self.bundle / CAPI / PLUGIN).write_bytes(b"changed after the proof")
        self.assertNotEqual(self.verify("tar", "valid").returncode, 0)


if __name__ == "__main__":
    unittest.main()
