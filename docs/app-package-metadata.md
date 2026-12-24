<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# App package metadata

How to give a Linux package what apt and a software centre show: a description, a licence, a version history and an
update address. `linux/scripts/lib/app-packaging-metadata.sh` writes it for the `.deb`, AppImage and flatpak packagers of
[`app-packaging.sh`](shared-script-libraries.md#app-packagingsh--the-two-flatpak-entry-points), which sources it. Copies of
`app-packaging.sh` carry it beside them.

## The settings

Export a setting before you call a packager. Each one is optional, and an unset one changes nothing in the package.

| Setting | Goes into | What it does |
|---|---|---|
| `APP_PACKAGING_METAINFO_FILE` | all three | The project's AppStream file, installed as `share/metainfo/<app id>.metainfo.xml` |
| `APP_PACKAGING_SUMMARY` | `.deb` | The one-line summary; without it, the app's name |
| `APP_PACKAGING_HOMEPAGE` | `.deb` | `Homepage` |
| `APP_PACKAGING_DEB_RECOMMENDS` | `.deb` | `Recommends`: apt installs these, and `dpkg -i` works without them |
| `APP_PACKAGING_DEB_INSTALLED_SIZE` | `.deb` | Any value writes `Installed-Size`, measured from the staged files |
| `APP_PACKAGING_DEB_COPYRIGHT_FILE` | `.deb` | `/usr/share/doc/<package>/copyright` |
| `APP_PACKAGING_DEB_CHANGELOG` | `.deb` | One line for `/usr/share/doc/<package>/changelog.gz`, such as the address of the release notes |
| `APP_PACKAGING_FLATPAK_RUNTIME_REPO` | flatpak | The `.flatpakrepo` address a machine without that remote is offered for the runtime |
| `APP_PACKAGING_APPIMAGE_UPDATE_INFO` | AppImage | The update information, and a `.zsync` file beside the AppImage |

The packager fills these names into the values:

| Name | In |
|---|---|
| `@VERSION@` | the AppStream file and the changelog line |
| `@DATE@`, `@APP_ID@`, `@DESKTOP_ID@` | the AppStream file |
| `@PACKAGE@` | the changelog line and the update information |
| `@ARCH@` (`x86_64`, `aarch64`) | the update information |

The date is today's, or `SOURCE_DATE_EPOCH`'s for a repeatable package.

## Rules

- Write the release entry as `<release version="@VERSION@" date="@DATE@">`. A file without `@VERSION@` stops the packager.
- `appstreamcli validate --no-net` checks the filled file. An error in it, or a machine without `appstreamcli`, stops the
  packager. The CI image has the tool.
- Upload the `.zsync` file next to its AppImage, under the name it was made with. An updater looks the address up in the
  newest release and reads the AppImage's name from the file.
- Start the file pattern of the update information with `@PACKAGE@-[0-9]*`. A plain `*` also matches a variant whose name
  continues, such as `demo-nvidia`.

## A packager of your own

A script that builds its own staging tree calls the same functions:

| Function | Call it |
|---|---|
| `app_packaging_stage_deb_metadata ROOT PACKAGE VERSION APP_ID MAINTAINER` | after `DEBIAN/control` is written |
| `app_packaging_stage_metainfo FILE APP_ID DESKTOP_ID VERSION` | for the AppDir and the flatpak's files |
| `app_packaging_build_appimage APPDIR FILE PACKAGE ARCH` | instead of `appimagetool` |
| `app_packaging_flatpak_build_bundle REPO FILE APP_ID [BRANCH]` | instead of `flatpak build-bundle` |

`linux/scripts/tests/test-app-packaging-metadata.sh` checks every setting against stub tools. It opens no real AppImage and
installs no flatpak: the consumer's package test does that.
