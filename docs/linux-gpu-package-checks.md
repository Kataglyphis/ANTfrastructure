<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Check a finished Linux GPU package

A GPU candidate comes as a tarball, a DEB and an AppImage. The hub owns the steps that every repository needs
for them: check the whole candidate, run its programs, and name the upload for the next job. The repository
keeps its layout, its programs and its model.

## Check a whole candidate

Run one command inside the image that built the packages. The options say where your files lie:

```bash
bash third_party/ANTfrastructure/linux/scripts/06-packaging/verify-gpu-packages.sh \
  --at tar=app --at deb=opt/app --at appimage=usr/lib/app \
  --lib lib --notices licenses/onnxruntime --plugin-notices licenses/onnxruntime-ep-amdgpu \
  --models resources/models --lock resources/models/models.lock \
  --program bin/app --deb-field Package=app --deb-field 'Version=*+gpu-nvidia' \
  nvidia x64 dist/*.tar.gz dist/*.deb dist/*.AppImage
```

- `--at FORMAT=DIR` is the application's directory in that format. `*` stands for the one top directory of a
  tarball whose name has the version in it. All other directories and programs lie below it.
- Each package must have [the image's ONNX Runtime files](#prove-the-onnx-runtime-files) and the locked model.
  A package may lack the model only if you leave out `--models` and `--lock`.
- A program must be an executable file, with the same bytes in every package.
- The DEB must be for the given architecture. `--deb-field NAME=PATTERN` checks more of its fields.
- `--core NAME` names the ONNX Runtime file that your program loads, if that is not `libonnxruntime.so.1`.
- `--reject-links` refuses linked ONNX Runtime libraries.
- A pattern that finds no file, or two of one format, fails. You can also check one package alone, such as an
  AppImage right after CPack made it.

## Test your layout

The hub tests the command itself. A repository only has to test that its own call names the right places. Source
`linux/scripts/tests/gpu-package-fixture.sh`. It builds stand-in packages in your layout and has the image's side of
the comparison:

```bash
source third_party/ANTfrastructure/linux/scripts/tests/gpu-package-fixture.sh
GPU_FIXTURE_AT=([tar]=app [deb]=opt/app [appimage]=usr/lib/app)
GPU_FIXTURE_PLACE=([lib]=lib [notices]=licenses/onnxruntime [plugin]=licenses/onnxruntime-ep-amdgpu [models]=models)
gpu_fixture_start
gpu_fixture_repo "$PWD" resources/models/models.lock
check() { bash "$GPU_FIXTURE/repo/scripts/linux/verify.sh" "$GPU_FIXTURE/packages"; }
gpu_fixture_places_count nvidia
t_summary
```

- `GPU_FIXTURE_PROGRAMS=(bin/app)` adds programs, and `GPU_FIXTURE_CORES` names other core files.
- `gpu_fixture_repo ROOT LOCK` copies your `scripts/linux`, so your script reads the fixture's model lock and not
  the real one.
- `gpu_fixture_places_count` wants your `check` to pass on complete packages. Then it changes one file in each place
  and wants a refusal that names the package.
- `gpu_fixture_refused REASON COMMAND...` does the same for a change of your own to `$GPU_FIXTURE/app`.

## Prove the ONNX Runtime files

`verify-gpu-packages.sh` runs this proof on each package. To run it on an unpacked tree, source
`ort-runtime-bundle.sh` and `ort-package-proof.sh` from `linux/scripts/06-packaging/`:

```bash
ort_package_verify_gpu_tree cuda "$root" "$root/$lib" "$root/$notices" libonnxruntime.so.1
ort_package_verify_gpu_tree --plugin-notices "$root/$texts" migraphx "$root" "$root/$lib" "$root/$notices" libonnxruntime.so.1
```

- Every library and text must lie inside the package. A bundled host GPU runtime fails.
- All ORT files must match one chain wheel: NVIDIA's byte for byte, AMD's core after `strip`.
- On AMD the plugin module and its texts must be the image's. An in-tree provider beside it fails.
- `--reject-invalid` also refuses a dangling library, `--reject-links` a linked one.

`ort_package_require_program ROOT FILE` checks a required launcher: a regular, executable file inside `ROOT`. None of
this proves GPU inference.

The packaged model has a check of its own: [Checking packaged files](data-repositories.md#checking-packaged-files).

## Open a package and run its programs

Source `linux/scripts/lib/gpu-profile-env.sh`:

```bash
deb="$(gpu_package_only DEB "$packages"/*.deb)"
gpu_package_open deb "$deb" "$work"
gpu_package_env "${GPU_PACKAGE_ENV[@]}" KATAGLYPHIS_ORT_DEVICE=cuda "$GPU_PACKAGE_ROOT/usr/bin/app"
```

- `gpu_package_only WHAT FILE...` fails unless its pattern found exactly one file. `gpu_package_format FILE` prints
  the format of a file.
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
