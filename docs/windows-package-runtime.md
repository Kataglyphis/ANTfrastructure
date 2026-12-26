<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# GStreamer and the VC++ runtime in a Windows package

`Copy-PeImportClosure` fills a package with the DLLs that its binaries import
([how](windows-cross-builds.md#consumer-cross-lanes-container-ci-windowsyml)). It misses two kinds of files. GStreamer loads
its plugins by name, so no import shows them. The VC++ runtime is on every building machine, so nobody notices that a clean
PC lacks it.

## Plugins and scanner

`WindowsMediaRuntime.Common` finds them in the image:

| Function | What it does |
| --- | --- |
| `Copy-GStreamerPlugin -Name <names> -Destination <folder>` | copies the plugins and returns the copies |
| `Get-GStreamerPluginFile -Name <names>` | returns the plugins' paths in the image |
| `Get-GStreamerPluginScanner` | returns the path of `gst-plugin-scanner.exe`, or throws |
| `Get-GStreamerPluginDirectory` | returns the folder that the other three use |

- **A missing plugin stops the build.** The message names every missing one, and nothing is copied before that. Plugins that
  the program runs without go into `-OptionalName`. There a missing one only warns.
- **Each program keeps its own list**, beside the pipelines that need it. A name works with or without the `gst` prefix.
- **Give the plugins to the closure.** They import DLLs that the program itself does not. The closure checks only the DLLs it
  adds, so `-Arch arm64` makes these functions refuse an x64 plugin.
- **A program with `webrtcsink` ships the scanner.** Without it the stream can have no codec
  ([why](linux-build-basics.md#gstreamer-loads-from-the-package-alone)).

**One variable.** `GSTREAMER_BIN` names GStreamer's `bin` folder. The image sets it to `C:\runtime\bin`, and plugins and
scanner lie beside it. `GSTREAMER_PLUGIN_DIR` is an older name for the plugin folder alone, from OxidANT and OmniAccelerANT.
It wins when it is set, until both have dropped it.

## The VC++ runtime

`Copy-MsvcRuntime -Root <folder>` (`WindowsCrossBundle.Common`) copies the runtime DLLs that the folder's binaries import.
They land beside the program. `-Arch arm64` takes the arm64 ones.

The source is Visual Studio's redistributable for that target, never `System32`. Those files belong to the building machine.
In a developer shell `VCToolsRedistDir` names it, and the copy throws when that folder lacks the target. Elsewhere the newest
installed toolset's is taken. `-RedistDirectory` wins over both.
An imported runtime DLL that is neither in the redistributable nor in the folder throws. Afterwards `Copy-MsvcRuntimeNotice`
adds [Microsoft's notice](third-party-licenses.md#the-msvc-runtime-notice).
