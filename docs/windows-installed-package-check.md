<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Check an installed Windows package

An MSI, a setup or an MSIX can build without an error and still be broken. A file is missing, a DLL came from the build
image, or the program finds its data only from its own folder. So CI installs each package, starts its program
and removes it again.

## Let the Windows lane do it

`container-ci-windows.yml` installs every `*.msi`, setup `*.exe` and `*.msix` in the product's `packages/` and
`msix/` folders. Name the command to run there:

```yaml
      installed-run-command: |
        Assert-InstalledProgram . bin/app.exe '--version'
```

- An x64 product installs on the runner, outside the container, and only with an `installed-run-command`.
- An arm64 product installs on `windows-11-arm`, with or without one.
- Every installed binary must be built for the target. Then the command runs in the install folder.
- The uninstall must leave nothing, not even an empty folder. Only a setup's `Uninstall.exe` may stay, in its
  folder.
- `upgrade-released-msi: true` installs the MSI of your latest release first. The new one must replace it.

Outside that workflow, `windows/scripts/build/Test-InstalledPackages.ps1 -Path FOLDER -Arch amd64 -Command '…'`
does the same, with `-UpgradeFrom OWNER/NAME` for the released MSI.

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

- `Assert-MsiInstall -Msi`, `Assert-NsisInstall -Setup` and `Assert-MsixInstall -Msix` take a pattern for exactly one
  package. They install it and pass its folder to `-Check`. For an MSI and a setup, that is a new folder with a
  space in its name; Windows chooses the folder of an MSIX.
- A failed check still uninstalls. The error then names every problem.
- `-Upgrade` runs the setup and the check again over the first install.
- `-PreviousMsi` names another build of the MSI's product, such as the released one from `Get-ReleasedMsi`. The check
  installs it first, and fails unless `-Msi` replaces it.
- An MSI must have one public folder directly under Program Files, such as `INSTALL_ROOT`.
- `Invoke-Msiexec` runs one silent `msiexec` with a log. `Get-MsiRow` reads an MSI's tables.

These functions change the machine. They refuse to run unless the process is elevated, and either in a Windows
container or on a GitHub-hosted runner.

## What an MSIX shows and what it does not

Windows installs only an MSIX whose signer it trusts. So the check trusts the package's own signer while it runs.
It installs an unsigned package as a copy, signed with a throwaway certificate.

- Not checked: whether a user's Windows trusts the signer.
- The program starts straight from the install folder, not through its Start menu entry.
- Windows starts only a program that an `<Application>` of the manifest names. Any other fails with "Access is
  denied", for a user too.
- A Windows container cannot install an MSIX. `New-PythonAppPackage.ps1` only unpacks one there.
