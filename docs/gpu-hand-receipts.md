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

A release never collects a candidate, because its name contains `candidate` or `unverified`. It may collect any other
upload, whatever is in it. So the [workflow lint](#what-the-lint-compares) refuses other uploads beside a candidate, and
names that look like a GPU package.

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
- `clean-host` lists what your Linux commands must start on the clean host ([more](#prove-the-commands)).
- The optional key `hub` lists what you need inside files of the hub, such as a function or an option:
  `{"linux/scripts/lib/gpu-profile-env.sh": ["gpu_package_open()"]}`.

A workflow gets its matrix from the same file:

```bash
python3 -I third_party/ANTfrastructure/shared/python/gpu_packages.py matrix nvidia --platform linux
```

You can ask for `all`, `shipped`, a vendor, `VENDOR-ARCH` or one variant's name. A release asks for `shipped`, so that it
does not wait for a variant without a release name. In a job the command also writes the output `matrix`. Each row has
the names above, the variant's facts, a hosted runner and the size limits of the archive.

The command fails when your pinned hub lacks something that you call. It looks for the words of `hub`, and for each hub
script that a file in `.github`, `cmake`, `packaging` or `scripts` names; it skips `tests`. So a wrong pin stops the first
job, before the large image is pulled.

### What the lint compares

The workflow lint compares your workflows with this file. Its rule `gpu-packages` fails when:

- the file is wrong, or a script that it names is not there
- the pinned hub lacks something that you call
- a clean host checks Linux packages, and the file has no `clean-host`
- an upload or a clean-host call gives the candidate another name
- two variants, branches or calls share a job's concurrency group, so one would cancel the other
- a workflow with a candidate has another upload whose name lacks `candidate`, `unverified` and `inventory-only`, or one
  that may overwrite. `${{ matrix.candidate }}` in the name is enough
- an upload elsewhere is named like a released package, or has `gpu`, a vendor or a provider in its name. Only the folder
  `source-offer` may have any name: it holds no package, and a release has to collect it
- a release does not need the promotion, or its `if:` could go on without the success of one of its needs
- a job makes a release without `release-publish.yml`: with `gh release create` or `upload`, a `gh api` call that writes
  to `/releases`, or a release action
- your `gpu-receipt.yml` does not hand on its inputs

So a repository tests only its own checks.

The lint reads names, as you write them in a workflow or in an action of your own. It cannot see what an upload holds,
nor a name that a script makes up. So a job in another workflow could still put a GPU package into `linux-packages`. A
release that chooses uploads by name and uses
[`--strict`](branch-and-release-strategy.md#collecting-the-release-files) leaves less room for that.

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
- Each line of `packages` must find a file. Together they must be all formats of the variant and nothing else. So name
  the files and not their folder: the folder [`source-offer`](consumer-image-contract.md#the-ffmpeg-source-offer) beside
  them gets an upload of its own.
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

### Prove the commands

After a small edit a command can pass and check nothing, and the package still gets its receipt. So write into
`gpu-packages.json` what the commands must start, such as
`"clean-host": ["check-packaged-ort.sh --gpu {provider} --gpu-by-default", "media-check"]`. Each package must start every
text of the list. Then prove the commands beside your other script tests, before a long build:

```bash
python3 third_party/ANTfrastructure/linux/scripts/verify_clean_host_commands.py
```

The script runs the commands of your workflow in the clean host's own script. Every program and every script is a
stand-in there, so it installs nothing and runs no model. It refuses

- a package without a command of its own, and a Linux variant that no call checks,
- a command that never starts one of the texts. A start reads as its settings by name, the program and its words, such
  as `ORT_DEVICE=cpu app --check`,
- a start whose failure does not fail the job. So `|| true` and `;` do not pass,
- for a command that tests for 124, the status of `timeout`: a program that ends early, also without an error,
- a script that your repository or the pinned hub does not have.

It needs each command in one line, and knows only the matrix's columns. It cannot judge what your script or program
really checks.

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
| `--no-submit` | keeps the receipt on your machine, until you give the command without this option |
| `--device-index N` | chooses another GPU than the first: by the number of CUDA or HIP, by `rocminfo`'s order [under WSL](#under-wsl), or by the DXGI adapter |
| `--scope NAME` | takes the candidate of another invocation scope |
| `--copy-cuda` | copies the libraries of CUDA and cuDNN, once, for a run [under WSL](#under-wsl) |
| `--work DIR` | uses this folder for the download, the evidence and the receipt |

**If it stops, give the same command again.** It keeps its folder, whose name it prints:

- A whole download is used again. A broken one is replaced.
- A check that failed starts again in a new `try-N`. The evidence of the last one stays.
- A receipt that was not filed is filed now, without another check.

The check has one hour, and with MIGraphX four, because that compiles a model for minutes at its first start. Then the
command ends it, with everything that it started, as it does for Ctrl+C. To check the same packages once more after a success, name another folder with `--work`. You can delete the folder when the receipt
is filed.

Your check must run every package on the GPU, and prove it with
[a provider profile](gpu-artifact-receipts.md#repeated-ort-profile-runs). It gets these variables, but no GitHub token
and nothing of another ANTfrastructure checkout:

| Variable | Holds |
| --- | --- |
| `GPU_PACKAGE_DIR` | the packages of the candidate |
| `GPU_EVIDENCE_DIR` | an empty folder for logs, profiles and `results.json` |
| `GPU_VARIANT`, `GPU_VENDOR`, `GPU_ARCH`, `GPU_PROVIDER` | the facts of the variant |
| `GPU_DEVICE_INDEX` | the GPU to use: DirectML's adapter, and always 0 for CUDA and HIP |
| `CUDA_VISIBLE_DEVICES` or `HIP_VISIBLE_DEVICES` | the chosen GPU, which is the only one that CUDA or HIP then sees |
| `PROFILE_GPU_TIMEOUT` | on Linux, the seconds for one start of a program: 2700, or what you set yourself |

On Linux, start each program with `timeout "$PROFILE_GPU_TIMEOUT"`. A program that hangs then ends after 45 minutes, and
not with the whole check. [A cold compile](linux-cross-failures.md#an-appimage-gpu-profile-times-out-while-the-deb-passes)
takes up to nine minutes on an idle machine.

[What a Linux machine needs](gpu-artifact-receipts.md#on-linux) is on the other page.

### NVIDIA on Windows

A package for Windows leaves CUDA and cuDNN to its host. The check looks for them on `PATH`, before the download. If they
are not installed, name a folder with their libraries in `GPU_CUDA_LIBS`.

### Error 1304 or 1603 while an MSI unpacks

Windows Installer writes no path over 259 characters, whatever `LongPathsEnabled` says. The default folder leaves room for
a Flutter app. If yours still fails, give a short folder: `--work C:\card`.

### Under WSL

A run under WSL counts like one on native Linux. The command runs your check in an image of the family there. The check
cannot write to the checkout, so fetch a model that it needs before you start.

- **AMD.** The image is `:latest-rocm`, which has HIP and MIGraphX. The command takes the first card that is no
  processor graphics, and prints its name. It gives ONNX Runtime the PCI entry of the card, which
  [WSL hides](linux-amd-wsl.md#onnx-runtime-under-wsl). So the receipt proves the package on the card, not that a program
  finds the card under WSL by itself.
- **An AMD card that hangs.** Before the download, the command copies four bytes to the card. An image without
  [the rebuilt librocdxg](linux-amd-wsl.md#the-rebuilt-librocdxg) hangs at that, and the command stops after two minutes.
  Pull the image again. If that does not help,
  [build the library](linux-amd-wsl.md#an-image-without-the-fix) and name the file in `GPU_ROCDXG_LIB`.
- **NVIDIA.** The image is `:latest`, which has no CUDA. Add `--copy-cuda` the first time. It copies the libraries of CUDA
  and cuDNN out of `:latest-nvidia` into the command's cache, and later runs find them there. That image is large. If you
  have the libraries already, name their folder in `GPU_CUDA_LIBS` instead.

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
another run, another variant or another repository. It keeps the receipt for 90 days, under a name that ends with the
number of the checked upload. So each scope of a variant has a receipt of its own.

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
- **Ship one version without the check on a card.** Only the owner decides that. Give the call
  `with: {untested-version: '2.5.1'}`, and `version-file` when it is not `pubspec.yaml`. The clean host's receipt and your
  approval stay needed. With `untested-packages: nvidia` the exception covers these packages alone, and all others need their
  receipts; it takes a vendor, `nvidia-x64` or a variant's name. The exception covers that version only, so the next release asks for every receipt again. Say it
  in the release's CHANGELOG section.
- A receipt counts only if the repository's owner started the run that filed it, and nobody else reran it. The newest
  one wins, also after a rerun. The log names all others that were filed since the build began.
- A receipt belongs to one attempt of one run. After a rerun, build and check everything again in a new run.
- The release job needs `gpu-promote`. A dry run skips the promotion, so accept a skipped one only there. The lint
  refuses any other `||`, a `!` before another word than `cancelled()`, and `always()`:

  ```yaml
  if: >-
    !cancelled() && needs.gpu-linux.result == 'success' && needs.gpu-windows.result == 'success'
    && (needs.gpu-promote.result == 'success' || (inputs.dry-run && needs.gpu-promote.result == 'skipped'))
  ```
