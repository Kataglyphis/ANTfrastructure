<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Check a finished Linux GPU package

A GPU candidate comes as a tarball, a DEB and an AppImage. The hub owns the steps that every repository needs
for them: open a package, prove its ONNX Runtime files, run its programs, and name the upload for the next job.
The repository keeps its layout, its programs and its model.

## Prove the ONNX Runtime files

Source `ort-runtime-bundle.sh` and `ort-package-proof.sh` from `linux/scripts/06-packaging/`. Then run one of these
on each unpacked package, inside the image that built it:

```bash
ort_package_verify_gpu_tree cuda "$root" "$root/$lib" "$root/$notices" libonnxruntime.so.1
ort_package_verify_gpu_tree --plugin-notices "$root/$texts" migraphx "$root" "$root/$lib" "$root/$notices" libonnxruntime.so.1
```

- Every library and text must lie inside the package. A bundled host GPU runtime fails.
- All ORT files must match one chain wheel: NVIDIA's byte for byte, AMD's core after `strip`.
- On AMD the plugin module and its texts must be the image's. An in-tree provider beside it fails.
- `--reject-invalid` also refuses a dangling library, `--reject-links` a linked one.

`verify-ort-appimage-payload.sh` runs the same proof on an AppImage. `ort_package_require_program ROOT FILE` checks a
required launcher: a regular, executable file inside `ROOT`. None of this proves GPU inference.

The packaged model has a check of its own: [Checking packaged files](data-repositories.md#checking-packaged-files).

## Open a package and run its programs

Source `linux/scripts/lib/gpu-profile-env.sh`:

```bash
deb="$(gpu_package_only DEB "$packages"/*.deb)"
gpu_package_open deb "$deb" "$work"
gpu_package_env "${GPU_PACKAGE_ENV[@]}" KATAGLYPHIS_ORT_DEVICE=cuda "$GPU_PACKAGE_ROOT/usr/bin/app"
```

- `gpu_package_only WHAT FILE...` fails unless its pattern found exactly one file.
- `gpu_package_open tar|deb|appimage FILE WORK` unpacks into `WORK/FORMAT` and sets `GPU_PACKAGE_ROOT`.
- For an AppImage it also sets `GPU_PACKAGE_IMAGE`, the file to start, and `GPU_PACKAGE_ENV`, its settings.
  The download stays as it is: without the executable bit, a copy in `WORK` starts. `gpu_package_image FILE WORK`
  sets the same two without unpacking.
- `gpu_package_env` starts a command without the host's `KATAGLYPHIS_*`, `ORT_*`, `MIGRAPHX_*` and `GST_*`
  variables, loader injections and Python paths. `LD_LIBRARY_PATH` stays, because it can name the GPU runtime.
  Your own settings, and options of `env`, go in front of the command.

Then compare the results of all runs: [detector parity](gpu-artifact-receipts.md#detector-parity).

## Name the upload for the next job

`shared/python/gpu_artifact_metadata.py` passes an upload's identity from the job that made it to the jobs that
check it:

- `select DIRECTORY` names the three packages.
- `create FILE` records the upload.
- `resolve FILE` accepts that record only for the same commit, run attempt, vendor and architecture.

A repository with package names or values of its own states them once, in a script that all its jobs call:

```python
sys.path.insert(0, str(repo / "third_party/ANTfrastructure/shared/python"))
import gpu_artifact_metadata as metadata

NAMES = ("app-{vendor}-linux-{arch}.tar.gz", "app-{vendor}_*_{deb}.deb", "app-{vendor}-*-{machine}.AppImage")
sys.exit(metadata.main(metadata.Contract(names=NAMES, values={"proof_sha256": "GPU_PROOF_SHA256"})))
```

A value's key ends in `_id`, `_digest` or `_sha256`, which names its format. The record says which bytes a job must
check. Only a [receipt](gpu-artifact-receipts.md) says that a check passed.
