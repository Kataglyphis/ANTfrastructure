# escape=`
# Copyright (c) 2025 Kataglyphis
# SPDX-License-Identifier: MIT
# hadolint shell=pwsh
# Final dev image: only cheap trimmings on top of the torch stage (media -> torch -> final).

ARG BASE_IMAGE=local/kataglyphis:windows-torch
FROM ${BASE_IMAGE}

ARG BUILD_DATE=""
ARG VCS_REF=""

# Payload arch for VsDevCmd -arch; the image itself stays windows/amd64 (see docs/windows-cross-builds.md).
ARG WINDOWS_TARGET_ARCH=amd64
ENV WINDOWS_TARGET_ARCH=${WINDOWS_TARGET_ARCH} `
    VSDEVCMD_ARCH=${WINDOWS_TARGET_ARCH}

# onnxruntime.dll lives in bin\, not lib\; without it ORT consumers die with STATUS_DLL_NOT_FOUND.
ENV PATH=C:\runtime\lib\onnxruntime-source\bin;$PATH

# The ort crate links the chain ORT, never pyke's download; see docs/consumer-image-contract.md § The ort crate links the chain ONNX Runtime.
ENV ORT_LIB_LOCATION=$ONNX_ROOT\lib `
    ORT_PREFER_DYNAMIC_LINK=1 `
    ORT_SKIP_DOWNLOAD=1 `
    ORT_DYLIB_PATH=$ONNX_ROOT\bin\onnxruntime.dll

# Server Core has no Vulkan loader; rocm already installed one and the zip is x64 only, so both skip.
ARG VULKAN_RT_WINDOWS_VERSION=1.4.370.0
ARG VULKAN_RT_WINDOWS_ZIP_SHA256=c6da9e9a9cd77302e93fa4d1c5e1bbe7587abad80108d5dbebebe0d9ee9dd82f
COPY windows\scripts\host\Install-VulkanLoader.ps1 C:\temp\scripts\
RUN --mount=type=bind,source=windows/scripts/modules/WindowsContainerImage.Common.psm1,target=C:\temp\scripts\modules\WindowsContainerImage.Common.psm1 `
    if ($env:WINDOWS_TARGET_ARCH -eq 'amd64' -and -not $env:VULKAN_LOADER_DIR) { & 'C:\temp\scripts\Install-VulkanLoader.ps1' -TempDir $env:TEMP_DIR -InstallDir 'C:\vulkan-loader' -SystemDir '' }
# Server Core carries Media Foundation disabled, and gstmediafoundation.dll imports it; the arm64 bundle runs on its device, not here.
RUN if ($env:WINDOWS_TARGET_ARCH -eq 'amd64') { $null = Enable-WindowsOptionalFeature -Online -FeatureName ServerMediaFoundation -NoRestart -ErrorAction Stop }
# lavapipe's loader and vulkaninfo live beside its ICD; the ICD itself is registered in HKLM at install time.
ENV PATH=$PATH;C:\vulkan-loader;C:\runtime\lavapipe

# Consumers' MSIs declare their firewall exceptions with it; base keeps the UI extension, this stage keeps a bump cheap.
ARG WIX_FIREWALL_EXT_VERSION=7.0.1
RUN & 'C:\WiX\wix.exe' extension add --global "WixToolset.Firewall.wixext/$env:WIX_FIREWALL_EXT_VERSION"; `
    if ($LASTEXITCODE -ne 0) { throw "wix extension add WixToolset.Firewall.wixext/$env:WIX_FIREWALL_EXT_VERSION failed ($LASTEXITCODE)" }

# The image's only NSIS: base installs none, so a bump rebuilds this stage alone (BACKLOG CON302).
ARG NSIS_VERSION=3.13
ARG NSIS_WINDOWS_ZIP_SHA256=ba63dffc4410ee89193e1cb5a41989991bd77c61068da17e3156d136b7b0b3d8
# pub's create-then-rename fails on a cache mount (os error 3), so its cache stays in RUN scratch.
RUN --mount=type=bind,source=windows/scripts/host/Install-Nsis.ps1,target=C:\temp\nsis-install\Install-Nsis.ps1 `
    --mount=type=bind,source=windows/scripts/modules/WindowsContainerImage.Common.psm1,target=C:\temp\nsis-install\modules\WindowsContainerImage.Common.psm1 `
    --mount=type=bind,source=windows/scripts/modules/WindowsScripts.Shared.psm1,target=C:\temp\nsis-install\modules\WindowsScripts.Shared.psm1 `
    --mount=type=bind,source=windows/scripts/build/Install-PinnedGoogletest.ps1,target=C:\temp\googletest\Install-PinnedGoogletest.ps1 `
    --mount=type=bind,source=windows/scripts/modules/WindowsGoogletest.Common.psm1,target=C:\temp\googletest\modules\WindowsGoogletest.Common.psm1 `
    --mount=type=bind,source=windows/scripts/modules/WindowsScripts.Shared.psm1,target=C:\temp\googletest\modules\WindowsScripts.Shared.psm1 `
    --mount=type=bind,source=linux/scripts/01-core/tool-pins.env,target=C:\temp\googletest\tool-pins.env `
    --mount=type=bind,source=windows/scripts/build/Install-FletClient.ps1,target=C:\temp\flet\scripts\build\Install-FletClient.ps1 `
    --mount=type=bind,source=windows/scripts/build/Save-PinnedTarball.ps1,target=C:\temp\flet\scripts\build\Save-PinnedTarball.ps1 `
    --mount=type=bind,source=windows/scripts/patches/flet-plugins,target=C:\temp\flet\scripts\patches\flet-plugins `
    --mount=type=bind,source=windows/scripts/modules/WindowsScripts.Shared.psm1,target=C:\temp\flet\scripts\modules\WindowsScripts.Shared.psm1 `
    --mount=type=bind,source=windows/scripts/modules/WindowsTargetArch.Common.psm1,target=C:\temp\flet\scripts\modules\WindowsTargetArch.Common.psm1 `
    --mount=type=bind,source=linux/scripts/06-packaging/flet-client-trim.py,target=C:\temp\flet\flet-client-trim.py `
    --mount=type=bind,source=linux/scripts/06-packaging/flet-client.pubspec.lock,target=C:\temp\flet\flet-client.pubspec.lock `
    & 'C:\temp\nsis-install\Install-Nsis.ps1' -TempDir $env:TEMP_DIR -InstallDir 'C:\nsis'; `
    & 'C:\temp\googletest\Install-PinnedGoogletest.ps1' -PinsPath 'C:\temp\googletest\tool-pins.env' -Destination 'C:\opt\googletest' -TempDir $env:TEMP_DIR; `
    $env:PUB_CACHE = 'C:\temp\flet-pub'; `
    & 'C:\temp\flet\scripts\build\Install-FletClient.ps1' -Arch amd64 -Python "$env:PYTHON_BUILD_BIN\python.exe" -Destination 'C:\opt\flet-client' -TrimScript 'C:\temp\flet\flet-client-trim.py' -LockFile 'C:\temp\flet\flet-client.pubspec.lock'
# googletest's pinned source for a consumer's offline FetchContent, as on Linux (CON335). It shares NSIS's RUN: the chain runs near the 125-layer cap.
ENV GOOGLETEST_SOURCE_DIR=C:\opt\googletest\src
# Flet's client trees, written by the RUN above (CON102).
ENV NSIS_VERSION=${NSIS_VERSION} `
    NSISDIR=C:\nsis `
    FLET_VIEW_PATH=C:\opt\flet-client\windows `
    FLET_WEB_PATH=C:\opt\flet-client\web `
    PATH=C:\nsis\Bin;$PATH

# One COPY (the chain runs near the 125-layer cap), in the last stage so script edits never invalidate earlier layers.
COPY windows\scripts\build\Test-Health.ps1 windows\scripts\build\Test-Container.ps1 windows\scripts\build\genai-guidance-smoke.py linux\scripts\lib\tiny-genai-model.py windows\scripts\entrypoint.cmd linux\scripts\03-media\runtime\ort-venv-census.py linux\scripts\02-toolchain\python\free-threaded-wheel.py linux\scripts\03-media\free-threaded-twins.txt C:\temp\scripts\
# Downstream Invoke-Ci* and rust build scripts import the modules from this path; WindowsPythonWheel.Common finds the helper and the twin table one level up.
COPY windows\scripts\modules C:\temp\scripts\modules

# No WORKDIR/VOLUME: binding over an image-held dir fails at hcs::CreateComputeSystem across OS builds.

# Dev image: a relaxed interval keeps the healthcheck from burning cycles every 30s.
HEALTHCHECK --interval=5m --timeout=15s --start-period=60s --retries=3 `
  CMD pwsh -NoProfile -ExecutionPolicy Bypass -File C:\temp\scripts\Test-Health.ps1

# One LABEL serves both lanes, so the description must be true on arm64 too.
LABEL org.opencontainers.image.title="kataglyphis_beschleuniger" `
      org.opencontainers.image.description="Windows developer image with ONNX Runtime, OpenCV, GStreamer, FFmpeg, LiteRT, LiteRT-LM and the TVM/IREE runtimes on both lanes; TVM/IREE compilers on amd64 only (named ABSENT inside the arm64 bundle -- see docs/windows-cross-builds.md)" `
      org.opencontainers.image.version="latest" `
      org.opencontainers.image.revision="${VCS_REF}" `
      org.opencontainers.image.created="${BUILD_DATE}" `
      org.opencontainers.image.authors="Jonas Heinle <jonasheinle@googlemail.com>" `
      org.opencontainers.image.url="https://github.com/Kataglyphis/ANTfrastructure" `
      org.opencontainers.image.source="https://github.com/Kataglyphis/ANTfrastructure" `
      org.opencontainers.image.licenses="MIT"

# A launcher script, because exec-form re-quoting mangles the quotes around the spaced VsDevCmd.bat path.
ENTRYPOINT ["cmd","/S","/C","C:\\temp\\scripts\\entrypoint.cmd"]
