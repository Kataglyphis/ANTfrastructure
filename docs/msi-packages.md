<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# Build a Windows MSI

The hub has one WiX source for every MSI that CPack does not build: `windows/scripts/wix/product.wxs`, the *frame*.
Your project passes the facts about its product, such as the name and the shortcut's text. It has no `.wxs` of its
own. The MSI installs for all users under `Program Files`, adds a Start menu shortcut and replaces an older build.

## Pack an app folder

`WindowsAppFolder.Common` turns a finished folder into an MSI:

```powershell
$modules = "$PWD/third_party/ANTfrastructure/windows/scripts/modules"
foreach ($name in 'WindowsBuild.Common', 'WindowsMsix.Common', 'WindowsMsix.Signing', 'WindowsAppFolder.Common') {
    Import-Module "$modules/$name.psm1"
}
$context = New-BuildContext -Workspace $PWD -LogDir "$PWD/out/logs"
$plan = New-AppInstallerPlan -AppDir "$PWD/build/app" -Manufacturer 'Kataglyphis' -Arch x64 `
    -OutBase "$PWD/out/app-1.2.0-windows-x64" -WorkDir "$PWD/out/work" -LicenseFile "$PWD/LICENSE"
New-AppMsi -Context $context -Plan $plan -ExeName app.exe -ProductName 'App' -Version 1.2.0 -WixVariables @{
    UpgradeCode = 'a new GUID, which then never changes'
    HelpLink    = 'https://github.com/Kataglyphis/App'
}
Assert-AppInstallerLicense -Plan $plan -Path $plan.Msi
```

- The folder needs the licence texts of everything in it. `Assert-AppInstallerLicense` fails when the package lacks one.
- `New-AppMsix` packs the same folder as a signed MSIX, from your `AppxManifest.xml` template.
- If you have a file list of your own, call `Invoke-MsiPackage` from `WindowsMsix.Common`.
- A Python app needs none of this. [Its packager](python-app-bundles.md) uses the frame already.
- Load the modules from the hub's checkout, as above. They find the frame by its place there, so a copied module fails.

The build needs WiX and CMake. The family's Windows image has both, and a GitHub runner has CMake. Install .NET and the
pinned WiX there first:

```yaml
      - uses: actions/setup-dotnet@<commit> # v6.1.0
        with:
          dotnet-version: '11.0.x'
      - shell: pwsh
        run: ./third_party/ANTfrastructure/windows/scripts/host/Install-Wix.ps1 -Destination "$env:RUNNER_TEMP/wix"
```

## The facts

`-WixVariables` takes these names. Only `UpgradeCode` is required.

| Fact | Default | What it sets |
|---|---|---|
| `UpgradeCode` | | The GUID under which Windows finds the build to replace |
| `Description` | the product's name | The description in the file's properties |
| `ShortcutDescription` | `Starts <product>` | The shortcut's tooltip |
| `ShortcutTarget` | the exe | Another program of the folder, such as `[APPLICATIONFOLDER]gui.exe` |
| `ShortcutArguments` | none | What the shortcut passes to the program |
| `ShortcutShow` | `normal` | The window: `normal`, `minimized` or `maximized` |
| `MenuDirectory` | `ApplicationProgramsFolder` | The product's own folder in the Start menu; `ProgramMenuFolder` needs no folder |
| `MenuTitle`, `MenuText` | text about one shortcut | How the setup's list of features names the shortcut |
| `IconFile` | the exe's own icon | An `.ico` for the shortcut and for Apps & features |
| `HelpLink`, `AboutLink` | none | The links in Apps & features |
| `PathEntry` | `no` | `yes` adds the folder to the machine's `PATH` |
| `Dialogs` | `yes` | `no` leaves out the setup's pages, and with them the choice of folder and features |
| `Extras` | none | [A file with what only your product has](#add-what-only-your-product-has) |

Pass `IconFile` if your project has an `.ico`. Without it, the MSI stores the whole program a second time, only for its icon.

The licence text needs no fact. The build turns your `LICENSE` into `License.rtf` (`cmake/WriteLicenseRtf.cmake`), with
the encoder that CPack's MSIs use. The MSI installs it beside the program, and no page of the setup shows it.

## Add what only your product has

`Extras` names a file with your own WiX elements, one part for each of the frame's three slots:

```xml
<Include xmlns='http://wixtoolset.org/schemas/v4/wxs' xmlns:fw='http://wixtoolset.org/schemas/v4/wxs/firewall'>
    <?if $(var.Slot) = exe?>
    <fw:FirewallException Id='FirewallPrivate' Name='$(var.ProductName)' Profile='private' Scope='localSubnet' IgnoreFailure='yes'/>
    <?elseif $(var.Slot) = menu?>
    <Shortcut Id='StartMenuPage' Name='$(var.ProductName) page' Target='[WindowsFolder]explorer.exe' Arguments='$(var.PageUrl)'/>
    <?elseif $(var.Slot) = feature?>
    <Feature Id='StartAtLogonFeature' Title='Start at logon' AllowAbsent='yes'>…</Feature>
    <?endif?>
</Include>
```

- `exe` is inside the program's file, `menu` beside the shortcut, and `feature` inside the main feature.
- The file may read facts of its own, such as `PageUrl` here. One that it compares with `yes` takes only `yes` or `no`.
- `Icon='Product.ico'` gives a shortcut of yours the product's icon. The frame has that icon only when you pass `IconFile`,
  and WiX stops with `WIX0094` when it is missing.
- An element from another WiX extension needs that extension in `-Extensions`, beside `WixToolset.UI.wixext`.

[`msi-frame-extras.wxi`](../windows/scripts/tests/msi-frame-extras.wxi) is a complete one.

## Replace the installed build

A build replaces the installed one that has its `UpgradeCode`, also when both have the same version. Without that rule,
two builds of one version would both stay installed. An older version is refused with a message.

- Windows compares three fields of a version. It ignores a fourth.
- Two variants that may be installed side by side need two upgrade codes and two product names.

Let CI install the released MSI and then the new one, with
[`upgrade-released-msi: true`](windows-installed-package-check.md#let-the-windows-lane-do-it) in the Windows lane.

## Move a released product to the frame

Windows finds an installed copy by its upgrade code and language, and carries over the features its user chose by their
ids. So the first MSI from the frame needs the old names. Keep the `UpgradeCode`, the product's name and the manufacturer,
and pass each of these that differs from the default:

| Fact | Default | Look in the old `.wxs` for |
|---|---|---|
| `Language` | `1033` | the package's language; an MSI with `0` replaces a build of any language |
| `FolderId` | `APPLICATIONFOLDER` | the id of the install folder |
| `FeatureId`, `MenuFeatureId` | `Main`, `StartMenuFeature` | the ids of the main feature and the shortcut's |
| `ExeComponent`, `MenuComponent` | `Exe`, `StartMenu` | the ids of the program's component and the shortcut's |
| `ShortcutId` | `AppShortcut` | the id of the shortcut |
| `KeyRoot`, `KeyValue` | `HKLM`, `StartMenu` | the registry value beside the shortcut |
| `UpgradeSchedule` | `afterInstallValidate` | when the old build is removed |

Then build both MSIs from the same small folder and compare their `Upgrade`, `Feature`, `Component`, `Shortcut` and
`Registry` tables. `Get-MsiRow` from `WindowsMsiLicense.Common` reads them.

## When a build fails

| Message | What to do |
|---|---|
| `The MSI frame takes no variable …` | The fact is misspelt, your extras file does not read it, or one of the two files sets it itself |
| `The MSI frame takes only yes or no for …` | Write one of the two words in lower case; `$true` is neither |
| `WIX0150: Undefined preprocessor variable '$(var.UpgradeCode)'` | Pass the fact |
| `… characters; MSI stops at 259` | Shorten the path the message names |
| `WIX7015` | WiX's licence is not accepted on this machine; `Install-Wix.ps1` accepts it |

## What the lane proves

The `msi-frame` job of `windows-x64.yml` runs `windows/scripts/tests/Test-MsiFrame.ps1 -Install`. It builds a small
product of each kind: an app with extras, a tool with an older MSI's names, and a Python app. For each one it checks:

- The MSI's tables have the rows they should: what identifies the product, its files and features, the shortcuts, the
  links in Apps & features, the `PATH` entry and the clean-up. The files lie in a cabinet inside the MSI.
- The MSI replaces an older build and another build of its own version.
- An older build is refused.
- The removal leaves no file, shortcut, registry key or firewall rule, and the machine's `PATH` is as it was.

Without `-Install` the script only builds and compares, so it can run on your machine. It names each row that a change to
the frame adds or removes. Every product gets that change with its next build, and a new id also affects the installed
copies. So give the new value a fact, and keep the old one as its default.
