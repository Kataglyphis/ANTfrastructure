<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Check an installed Windows package

An MSI or a setup can build without an error and still be broken. A file is missing, a DLL came from the build
image, or the program finds its data only from its own folder. So CI installs each package, starts its program
and removes it again.

## Let the Windows lane do it

`container-ci-windows.yml` installs every `*.msi` and every setup `*.exe` in the product's `packages/` folder.
Name the command to run there:

```yaml
      installed-run-command: |
        Assert-InstalledProgram . bin/app.exe '--version'
```

- An x64 product installs on the runner, outside the container, and only with an `installed-run-command`.
- An arm64 product installs on `windows-11-arm`, with or without one.
- Every installed binary must be built for the target. Then the command runs in the install folder.
- The uninstall must leave nothing, not even an empty folder. Only a setup's `Uninstall.exe` may stay, in its
  folder.

Outside that workflow, `windows/scripts/build/Test-InstalledPackages.ps1 -Path FOLDER -Arch amd64 -Command '…'`
does the same.

## Start a program as a user does

`Assert-InstalledProgram ROOT PROGRAM ARGUMENTS` starts the program from another folder, as a shortcut may do.
`PATH` holds only Windows' own folders, so the build machine cannot provide a missing DLL. The check waits for a
graphical program too. It fails unless the program exits 0 within five minutes (`-TimeoutSeconds`).

Pass `-KeepPath` when the machine has to provide something. BeschleunigerBallett's arm64 check needs it for the
Vulkan loader, which a GPU driver installs on a real device.

## Check more than the program

`WindowsPackageInstall.Common` holds the parts for a check of your own:

```powershell
Import-Module ./third_party/ANTfrastructure/windows/scripts/modules/WindowsPackageInstall.Common.psm1
Assert-NsisInstall -Setup ./dist/windows-x64/packages/*-setup.exe -Upgrade -Check {
    param($root)
    Assert-InstalledProgram $root app.exe '--version'
    if (-not (Test-Path -LiteralPath $shortcut)) { throw 'the setup made no shortcut' }
}
```

- `Assert-MsiInstall -Msi` and `Assert-NsisInstall -Setup` take a pattern for exactly one package. They install it
  into a new folder with a space in its name and pass that folder to `-Check`.
- A failed check still uninstalls. The error then names every problem.
- `-Upgrade` runs the setup and the check again over the first install.
- An MSI must have one public folder directly under Program Files, such as `INSTALL_ROOT`.
- `Invoke-Msiexec` runs one silent `msiexec` with a log. `Get-MsiRow` reads an MSI's tables.

These functions change the machine. They refuse to run unless the process is elevated, and either in a Windows
container or on a GitHub-hosted runner.

An MSIX is not installed here, and no signature is checked.
