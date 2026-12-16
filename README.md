<div align="center">
  <a href="https://jonasheinle.de">
    <img src="images/logo.svg" alt="ANTfrastructure logo: an ant hauling a shipping container" width="200" />
  </a>

  <h1>ANTfrastructure</h1>

  <h4>The build images, CI actions, reusable workflows and quality gates every Kataglyphis repository builds on.</h4>
</div>

<!-- readme-badges:start -->
<table align="center">
<tr><td align="right"><b>Build</b></td><td><a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/linux-x64.yml"><img alt="Linux x64" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/linux-x64.yml?branch=develop&amp;label=Linux%20x64&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/linux-arm64-image-acceptance.yml"><img alt="Linux arm64" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/linux-arm64-image-acceptance.yml?branch=develop&amp;label=Linux%20arm64&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/windows-x64.yml"><img alt="Windows x64" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/windows-x64.yml?branch=develop&amp;label=Windows%20x64&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/windows-arm64.yml"><img alt="Windows arm64" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/windows-arm64.yml?branch=develop&amp;label=Windows%20arm64&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/docs.yml"><img alt="Docs" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/docs.yml?branch=develop&amp;label=Docs&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/nightly.yml"><img alt="Nightly" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/nightly.yml?branch=develop&amp;label=Nightly&amp;style=flat-square"></a></td></tr>
<tr><td align="right"><b>Release</b></td><td><a href="https://github.com/Kataglyphis/ANTfrastructure/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/Kataglyphis/ANTfrastructure?label=Latest%20release&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/sccache-release.yml"><img alt="sccache release" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/sccache-release.yml?branch=develop&amp;label=sccache%20release&amp;style=flat-square"></a></td></tr>
<tr><td align="right"><b>Quality</b></td><td><a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/submodule-pins.yml"><img alt="Submodule pins" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/submodule-pins.yml?branch=develop&amp;label=Submodule%20pins&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/code-quality-report.yml"><img alt="Code quality" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/code-quality-report.yml?branch=develop&amp;label=Code%20quality&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/python-static.yml"><img alt="Python static" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/python-static.yml?branch=develop&amp;label=Python%20static&amp;style=flat-square"></a></td></tr>
<tr><td align="right"><b>Security</b></td><td><a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/security-audit.yml"><img alt="Security audit" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/security-audit.yml?branch=develop&amp;label=Security%20audit&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/renovate-entrypoint.yml"><img alt="Renovate" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/renovate-entrypoint.yml?branch=develop&amp;label=Renovate&amp;style=flat-square"></a></td></tr>
<tr><td align="right"><b>Tools</b></td><td><a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/riscv64-sysroot-probe.yml"><img alt="riscv64 sysroot" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/riscv64-sysroot-probe.yml?branch=develop&amp;label=riscv64%20sysroot&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/windows-image-census-probe.yml"><img alt="Image census" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/windows-image-census-probe.yml?branch=develop&amp;label=Image%20census&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/windows-nsis-probe.yml"><img alt="NSIS probe" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/windows-nsis-probe.yml?branch=develop&amp;label=NSIS%20probe&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/windows-arm-debugger-probe.yml"><img alt="Debugger probe" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/windows-arm-debugger-probe.yml?branch=develop&amp;label=Debugger%20probe&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/actions-selftest.yml"><img alt="Actions self-test" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/actions-selftest.yml?branch=develop&amp;label=Actions%20self-test&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/develop-red-selftest.yml"><img alt="Develop red self-test" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/develop-red-selftest.yml?branch=develop&amp;label=Develop%20red%20self-test&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/disk-refusal-selftest.yml"><img alt="Disk retry self-test" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/disk-refusal-selftest.yml?branch=develop&amp;label=Disk%20retry%20self-test&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/ansible.yml"><img alt="Ansible and monitoring" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/ansible.yml?branch=develop&amp;label=Ansible%20and%20monitoring&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/ci-host-speed-probe.yml"><img alt="Speed probe" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/ci-host-speed-probe.yml?branch=develop&amp;label=Speed%20probe&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/consumer-inventory.yml"><img alt="Consumer inventory" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/consumer-inventory.yml?branch=develop&amp;label=Consumer%20inventory&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/develop-red.yml"><img alt="Develop red" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/develop-red.yml?branch=develop&amp;label=Develop%20red&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/fleet-health.yml"><img alt="Fleet health" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/fleet-health.yml?branch=develop&amp;label=Fleet%20health&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/ghcr-cleanup.yml"><img alt="GHCR cleanup" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/ghcr-cleanup.yml?branch=develop&amp;label=GHCR%20cleanup&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/llm-stack-serving.yml"><img alt="LLM stack" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/llm-stack-serving.yml?branch=develop&amp;label=LLM%20stack&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/ort-web-parity.yml"><img alt="ORT Web parity" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/ort-web-parity.yml?branch=develop&amp;label=ORT%20Web%20parity&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/python-refactor.yml"><img alt="Refactor preview" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/python-refactor.yml?branch=develop&amp;label=Refactor%20preview&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/retry-disk-refusal.yml"><img alt="Disk retry" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/retry-disk-refusal.yml?branch=develop&amp;label=Disk%20retry&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/sbom.yml"><img alt="SBOM" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/sbom.yml?branch=develop&amp;label=SBOM&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/stale-docs-check.yml"><img alt="Stale docs" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/stale-docs-check.yml?branch=develop&amp;label=Stale%20docs&amp;style=flat-square"></a> <a href="https://github.com/Kataglyphis/ANTfrastructure/actions/workflows/zstd-pull-probe.yml"><img alt="zstd pull probe" src="https://img.shields.io/github/actions/workflow/status/Kataglyphis/ANTfrastructure/zstd-pull-probe.yml?branch=develop&amp;label=zstd%20pull%20probe&amp;style=flat-square"></a></td></tr>
<tr><td align="right"><b>Community</b></td><td><a href="https://github.com/Kataglyphis/ANTfrastructure"><img alt="Top language" src="https://img.shields.io/github/languages/top/Kataglyphis/ANTfrastructure?style=flat-square"></a> <a href="https://www.youtube.com/channel/UC3LZiH4sZzzaVBCUV8knYeg"><img alt="YouTube" src="https://img.shields.io/badge/YouTube-Kataglyphis-FF0000?logo=youtube&amp;logoColor=white&amp;style=flat-square"></a> <a href="https://twitter.com/Cataglyphis_"><img alt="X" src="https://img.shields.io/badge/X-@Cataglyphis__-000000?logo=x&amp;logoColor=white&amp;style=flat-square"></a> <a href="https://www.paypal.com/donate/?hosted_button_id=BX9AVVES2P9LN"><img alt="Donate" src="https://img.shields.io/badge/Donate-PayPal-00457C?logo=paypal&amp;logoColor=white&amp;style=flat-square"></a></td></tr>
</table>
<!-- readme-badges:end -->

ANTfrastructure builds the Linux and Windows Server Core images that every Kataglyphis repository compiles in:
pinned GCC and LLVM, Vulkan, MSVC, media and inference libraries, and an arm64 artifact bundle. Its actions, workflows,
shell libraries and quality gates serve the family at `@develop`. The [docs site](https://containerization.jonasheinle.de) has every guide.

## Highlights

- One multi-arch `:latest` for Linux: ONNX Runtime with GenAI, OpenCV, FFmpeg, GStreamer, LiteRT, TVM and IREE.
- Accelerator images: Hailo-10H in `:latest`, CUDA and DeepStream in `:latest-nvidia`, MIGraphX in `:latest-rocm`.
- A Windows build image, `:winamd64`, with MSVC, clang-cl, DirectML and HailoRT; `:winarm64` is its arm64 bundle.
- Composite actions, reusable workflows and shell and PowerShell libraries that every repository calls.
- Gates that fail loudly: preflight, ratchets, mutation proofs and package checks, here and in every consumer.
- Home-lab stacks, deliberately here: Ollama with Open WebUI, Home Assistant, Nextcloud AIO and Ansible.

## Quick start

```bash
# use the image; its default CMD is a shell
nerdctl run -it --rm ghcr.io/kataglyphis/kataglyphis_beschleuniger:latest
git clone --recurse-submodules --branch develop https://github.com/Kataglyphis/ANTfrastructure.git
cd ANTfrastructure
bash linux/scripts/build-cross-chain.sh --target-arches amd64,arm64,riscv64 --log-dir ./logs/build-logs --push
```

```pwsh
.\windows\Build-Buildkit.ps1          # the Windows image, :winamd64 (non-admin shell; -Gpu for :winamd64-nvidia)
```

A fresh host starts at [Linux Host Setup](docs/linux-host-setup.md) or [Windows Host Setup](docs/windows-host-setup.md).

## Documentation

| I want to… | Read |
| --- | --- |
| Find a topic, or see what is published | [INDEX.md](docs/INDEX.md) · [Overview](docs/overview.md) |
| Pick an image tag | [Published images](docs/overview.md#published-images-and-tag-hints) |
| See the images' toolchain versions | [Version snapshot](docs/overview.md#source-controlled-version-snapshot) |
| Wire a new project, or reuse a shared script | [Adoption](docs/adopting-in-a-new-project.md) · [Shared libraries](docs/shared-script-libraries.md) |
| Upgrade dependencies, in one repo or in all of them | [Dependency updates](docs/dependency-updates.md) |
| Build the Linux images | [Basics](docs/linux-build-basics.md) · [Cross builds](docs/linux-cross-builds.md) |
| Build and accept the accelerator images | [Accelerators](docs/linux-accelerator-images.md) · [Acceptance](docs/image-acceptance.md) |
| Build the Windows image and its arm64 bundle | [Windows builds](docs/windows-builds.md) · [Invariants](docs/windows-build-invariants.md) |
| Package an app and check its licences | [Python app bundles](docs/python-app-bundles.md) · [Licences](docs/third-party-licenses.md) |
| Run the local proofs and the hub's own tools | [Local proofs](docs/local-proof-workflows.md) |
| Know every quality gate and its exceptions | [Quality tooling](docs/code-quality-tooling.md) · [Gate registry](docs/code-quality-gates.md) |
| Write a docs page, a rule or a README | [Writing docs](docs/writing-docs.md) · [The README rule](docs/repository-family.md#the-readme-rule) |
| Serve LLMs on the family's reference server | [linux/llm-stack/README.md](linux/llm-stack/README.md) |
| Run a coding agent on-device on a Snapdragon (GenieX) | [GenieX setup](docs/geniex-local-ai-setup.md) |
| Read the rules and the owner's decisions | [AGENTS.md](AGENTS.md) · [Decisions](docs/decisions.md) |
| Find open work, changes and error messages | [BACKLOG.md](BACKLOG.md) · [CHANGELOG.md](CHANGELOG.md) · [Failure modes](docs/failure-modes.md) |

## Contributing and contact

Run `make hooks` once and `make preflight` before a push. The family rules are in
[AGENTS.md](AGENTS.md#rules-for-every-family-repository). Contributing and contact: [the family page](docs/repository-family.md).
Licence: MIT, see [LICENSE](LICENSE).
