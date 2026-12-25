<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Prove a GPU package on your own machine

No hosted runner has a GPU, and the family runs no self-hosted ones. A GPU package is therefore proven by a run on
the owner's own machine. [gpu-artifact-receipts.md](gpu-artifact-receipts.md) says what a receipt binds and what it
does not prove.

## From the build to the release

1. **Build.** The build uploads its packages as a [candidate](#upload-a-candidate), with a receipt of their bytes.
2. **Clean host.** A hosted runner installs exactly these packages and runs them on the CPU
   ([how](#check-a-candidate-on-a-clean-host)). It writes the second receipt.
3. **Your machine.** One command checks the same packages on the GPU
   ([how](#run-the-check-on-your-machine)). It files the third receipt.
4. **Release.** You approve the [promotion](#promote-the-packages). It compares the receipts with the candidate and gives
   the packages the name that a release collects.

A release never collects a candidate, because its name contains `candidate` or `unverified`. So a package without all
three receipts does not ship.

## The GPU variants

[`shared/contracts/gpu-variants.json`](../shared/contracts/gpu-variants.json) lists each platform, architecture and
vendor that the family's images can build GPU packages for. A row also has the image's tag and the ONNX Runtime
provider. A variant's name is `PLATFORM-VENDOR-ARCH`, such as `linux-nvidia-x64`. Artifacts, receipts and commands use
that name.

| Caller | One fact of a variant |
| --- | --- |
| Python | `gpu_variants.variant("linux-nvidia-x64").image_tag` |
| Shell command | `python3 -I shared/python/gpu_variants.py linux-nvidia-x64 image_tag` |
| Bash | `gpu_variant_fact linux-nvidia-x64 provider`, from `linux/scripts/lib/gpu-variants.sh` |
| PowerShell | `(Get-GpuVariant -Vendor amd).provider`, from `WindowsGpuVariants.Common.psm1` |

A row says what an image can build. It promises no release: each repository names the variants it ships. Windows
packages for AMD run on DirectML there, and a repository may choose DirectML for NVIDIA too.

## What a repository names

A repository names its GPU packages once, in `.github/gpu-packages.json`. All steps read them there:

```json
{
 "schema_version": 1,
 "variants": {
  "linux-nvidia-x64": {
   "candidate": "unverified-app-linux-nvidia-x64",
   "release": "app-gpu-linux-nvidia-x64",
   "profile": "bash scripts/linux/profile-gpu-packages.sh \"$GPU_PACKAGE_DIR\""
  },
  "linux-nvidia-arm64": {"candidate": "unverified-app-linux-nvidia-arm64"},
  "windows-amd-x64": {
   "candidate": "unverified-app-windows-amd-x64",
   "release": "app-gpu-windows-amd-x64",
   "layout": "installers",
   "profile": "scripts/windows/Test-GpuPackage.ps1"
  }
 }
}
```

| Key of a variant | Holds |
| --- | --- |
| `candidate` | the start of the candidate's name, with the word `candidate` or `unverified` in it |
| `release` | the upload that a release collects |
| `profile` | the check on the GPU: a Bash command on Linux, the path of a `.ps1` file on Windows |
| `layout` | which formats a Windows candidate has: `zip`, `installers`, `zip-installers` or `accelerantgine` |
| `provider` | an ONNX Runtime provider other than the table's |

- A variant without `release` and `profile` is built and checked on a clean host. It never ships. Use this for a
  variant that you have no machine for.
- The optional key `results`, beside `variants`, is the path of a Python script. It judges what your check writes to
  `results.json`. The command is `SCRIPT check RESULTS --variant NAME`. The script finds this repository at
  `ANTFRASTRUCTURE_DIR`, because the job that files a receipt checks out no submodule.

A workflow gets its matrix from the same file:

```bash
python3 -I third_party/ANTfrastructure/shared/python/gpu_packages.py matrix nvidia --platform linux
```

You can ask for `all`, a vendor, `VENDOR-ARCH` or one variant's name. In a job the command also writes the output
`matrix`. Each row has the names above, the variant's facts, a hosted runner and the size limits of the archive.

### What the lint compares

The workflow lint compares your workflows with this file. Its rule `gpu-packages` fails when:

- the file is wrong, or a script that it names is not there
- an upload or a clean-host call gives the candidate another name
- two variants, branches or calls share a job's concurrency group, so one would cancel the other
- another job than the promotion uploads something under a name that a release collects
- a release does not wait for the promotion, or its `if:` forgets one of the jobs that it needs, or it takes a skipped
  promotion outside a dry run
- your `gpu-receipt.yml` does not hand on its inputs

So a repository tests only its own checks.

## Upload a candidate

The build's last step is the upload. Here `select` is a small job that has the matrix and
[the scope's suffix](gpu-artifact-receipts.md#reusable-workflow-invocation-scopes) as outputs:

```yaml
build:
  needs: select
  runs-on: ${{ matrix.runner }}
  concurrency:
    group: app-build-${{ github.workflow }}-${{ github.ref }}-${{ matrix.variant }}${{ needs.select.outputs.suffix }}
    cancel-in-progress: true
  strategy:
    fail-fast: false
    matrix: ${{ fromJSON(needs.select.outputs.matrix) }}
  steps:
    - uses: Kataglyphis/ANTfrastructure/.github/actions/upload-gpu-candidate@develop
      with:
        name: ${{ matrix.candidate }}-attempt-${{ github.run_attempt }}${{ needs.select.outputs.suffix }}
        packages: |
          dist/*.deb
          dist/*.tar.gz
          dist/*.AppImage
        gpu-platform: linux
        gpu-vendor: ${{ matrix.vendor }}
        gpu-arch: ${{ matrix.arch }}
```

- The later steps look for exactly this name: the row's `candidate`, the attempt and the suffix.
- Read the attempt where you use it. A job output still has the old attempt after a rerun of the failed jobs.
- Each line of `packages` must find a file. Together they must be all formats of the variant and nothing else.
- For Windows, also give `package-layout`.

### Prove the bytes before the upload

A build that checks its own Linux packages can prove that it uploads the very bytes it checked. There is no artifact
id yet, so this proof is not a receipt, and no receipt check accepts it. Run three steps of
`shared/python/gpu_producer_proof.py`, inside the image or outside:

```bash
proof=third_party/ANTfrastructure/shared/python/gpu_producer_proof.py
python3 -I "$proof" capture build before.json                      # right after the packages are made
bash scripts/linux/verify-gpu-packages.sh build "$GPU_VENDOR" "$GPU_ARCH"
python3 -I "$proof" seal build proof.json --before before.json     # the checks changed nothing
python3 -I "$proof" verify build proof.json                        # still the same, just before the upload
```

The directory needs one DEB, one tarball and one AppImage, and may hold other build output. The proof belongs to one
commit, run attempt and variant, read from `GITHUB_*`, `GPU_VENDOR` and `GPU_ARCH`. It is never overwritten.

## Check a candidate on a clean host

A repository calls one workflow for each platform and gives it the commands:

```yaml
clean-host:
  needs: [select, build]
  # One variant's failed build does not stop the others.
  if: ${{ !cancelled() && needs.select.result == 'success' && (needs.build.result == 'success' || needs.build.result == 'failure') }}
  permissions:
    contents: read
    actions: read
  strategy:
    fail-fast: false
    matrix: ${{ fromJSON(needs.select.outputs.matrix) }}
  uses: Kataglyphis/ANTfrastructure/.github/workflows/clean-host.yml@develop
  with:
    artifact: ${{ matrix.candidate }}-attempt-${{ github.run_attempt }}${{ needs.select.outputs.suffix }}
    runner: ${{ matrix.runner }}
    gpu-vendor: ${{ matrix.vendor }}
    gpu-arch: ${{ matrix.arch }}
    deb-command: app self-check
    tarball-command: ./bin/app self-check
    appimage-command: '"$APPIMAGE" self-check'
```

- **Linux.** [`clean-host.yml`](../.github/workflows/clean-host.yml) wraps the `clean-host-package-check` action. Without
  `gpu-vendor` it checks CPU packages and writes no receipt.
  [`check-packaged-ort.sh`](linux-gpu-package-checks.md#check-which-onnx-runtime-loads) is a good command for a GPU package.
- **Windows.** [`windows-clean-host.yml`](../.github/workflows/windows-clean-host.yml) runs your `check-script`. The script
  gets `GPU_PACKAGE_DIR` and `GPU_VENDOR`, and must run a model on the CPU.
- `submodules` says what your checkout needs. `prepare` is a command that runs first, such as the fetch of a model.

## Run the check on your machine

Sign in with `gh auth login`. Check out the run's commit, and give the run and the variant:

```bash
git checkout --detach SHA && git submodule update --init
python3 third_party/ANTfrastructure/shared/python/gpu_hand_run.py RUN_ID linux-nvidia-x64
```

The command is the same on Windows, with `python`. It does this:

1. It refuses a machine or a checkout that does not fit.
2. It downloads the candidate, and compares it with the receipts of the build and of the clean host.
3. It runs your `profile` in the checkout.
4. It files the receipt, if the check passed, left evidence and changed no package.

| Option | Does |
| --- | --- |
| `--no-submit` | keeps the receipt on your machine |
| `--device-index N` | chooses another GPU than the first: by the number of CUDA or HIP, or by the DXGI adapter |
| `--scope NAME` | takes the candidate of another invocation scope |
| `--work DIR` | uses this new folder for the packages and the evidence |

Your check must run every package on the GPU, and prove it with
[a provider profile](gpu-artifact-receipts.md#repeated-ort-profile-runs). It gets these variables, and nothing of
another ANTfrastructure checkout:

| Variable | Holds |
| --- | --- |
| `GPU_PACKAGE_DIR` | the packages of the candidate |
| `GPU_EVIDENCE_DIR` | an empty folder for logs, profiles and `results.json` |
| `GPU_VARIANT`, `GPU_VENDOR`, `GPU_ARCH`, `GPU_PROVIDER` | the facts of the variant |
| `GPU_DEVICE_INDEX` | the GPU to use: DirectML's adapter, and always 0 for CUDA and HIP, which see only the chosen one |

[What a Linux machine needs](gpu-artifact-receipts.md#on-linux) is on the other page.

**Under WSL.** An AMD card needs native Linux, because it hangs under WSL. For NVIDIA the command runs your check in the
`:latest` image. `GPU_CUDA_LIBS` must name a folder with the libraries of CUDA and cuDNN, copied out of `:latest-nvidia`.
The check cannot write to the checkout there. Fetch a model that it needs before you start.

### Shared steps of a Windows check

`WindowsGpuPackageCheck.Common.psm1` has the steps that each `profile` script for Windows needs. Each one throws when it
finds a fault:

| Function | Does |
| --- | --- |
| `Expand-GpuPackage` | unpacks the one ZIP of `GPU_PACKAGE_DIR`, and returns the new folder |
| `Get-GpuPackageFile DIR FILTER` | returns the one file that matches |
| `Assert-GpuAdapter` | wants a real card of the vendor behind DirectML's adapter |
| `Assert-GpuProfile NAME` | wants one profile `NAME*.json` in `GPU_EVIDENCE_DIR`, with model operators on the provider |
| `Invoke-GpuCheckPython REFUSAL ARGUMENTS` | runs another Python check, and throws your text when it fails |

On Linux, [`gpu-profile-env.sh`](linux-gpu-package-checks.md#open-a-package-and-run-its-programs) has the same steps.

## File the receipt

The command starts the repository's own `gpu-receipt.yml` on `develop`. That file only passes its inputs on:

```yaml
on:
  workflow_dispatch:
    inputs:
      run-id: {type: string, required: true}
      variant: {type: string, required: true}
      receipt: {type: string, required: true}
      results: {type: string, default: ''}
permissions: {}
jobs:
  file:
    permissions:
      contents: read
    uses: Kataglyphis/ANTfrastructure/.github/workflows/gpu-receipt.yml@develop
    with:
      run-id: ${{ inputs.run-id }}
      variant: ${{ inputs.variant }}
      receipt: ${{ inputs.receipt }}
      results: ${{ inputs.results }}
```

GitHub starts a workflow by hand only if the default branch has it too. The shared workflow refuses a receipt of
another run, another variant or another repository. It keeps the receipt for 90 days.

## Promote the packages

```yaml
gpu-promote:
  needs: [gpu-linux, gpu-windows]
  if: ${{ !inputs.dry-run }}
  permissions:
    contents: read
    actions: read
  uses: Kataglyphis/ANTfrastructure/.github/workflows/gpu-promote.yml@develop
```

Create the environment `gpu-receipts` in the repository's settings first, with yourself as its required reviewer. Then
the promotion waits for your approval. Give it when every receipt is filed.

- Every variant with a `release` name needs its receipts. Without one, the release fails and says what is missing.
- A receipt counts only if the repository's owner started the run that filed it, and nobody else reran it. The newest
  one wins. The log names all others.
- A receipt belongs to one attempt of one run. After a rerun, build and check everything again in a new run.
- The release job needs `gpu-promote`. A dry run skips the promotion, so accept a skipped one only there:

  ```yaml
  if: >-
    !cancelled() && needs.gpu-linux.result == 'success' && needs.gpu-windows.result == 'success'
    && (needs.gpu-promote.result == 'success' || (inputs.dry-run && needs.gpu-promote.result == 'skipped'))
  ```
