# An app's own Flet client

An app that opens a Flet window sets `flet_client` in `packaging/app.json` ([the bundles](python-app-bundles.md)).
Its packages then carry a desktop client. Without more, that is the image's.
The language models beside it have [their own key](python-app-genai.md).

An app with ANThology's widgets builds its own. `flet_anthology` names its ANThology checkout:

```json
  "flet_client": ["linux", "windows-x64"],
  "flet_anthology": "third_party/ANThology",
```

A change in ANThology then reaches the packages with the app's own submodule pin. No image is rebuilt for it.

## What the builder does

`python-app-bundle.sh` calls `install-flet-client.sh app`, and `New-PythonAppBundle.ps1` calls
`Install-FletClient.ps1 -AnthologyTree`. Both build Flet's `client/` at the hub's `FLET_BUILD_VERSION` on the image's
Flutter. They take the widgets from the checkout and build no web client. The client's `BUILD` file names the
commit of the checkout. On ten cores of a Ryzen 9 9950X the Linux client takes about three minutes.

## The app's name and icon

An app's own client is called what the app is called. `flet-client-trim.py --app` reads three keys of `app.json` before
the build:

| Key | Where it shows |
| --- | --- |
| `name` | The window's title until the app sets one; on Windows also what the taskbar calls `flet.exe` |
| `gui_script`, else the first of `scripts` | On Linux the window's class, by which a dock finds the desktop entry |
| `icon`, a square PNG of at most 256 pixels | The window, the dock and `flet.exe` |

The packages write the same command as `StartupWMClass` into the desktop entry, for the AppImage and the Flatpak too.
The file stays `flet` or `flet.exe`, because Flet's Python package starts it by that name. The image's client keeps
Flet's name and icon, since it serves every app.

## Which packages it may use

ANThology's own version may move freely. Every package from pub.dev must be a row of the committed lock
`flet-client.pubspec.lock`, with the same sha256. A checkout that needs another one fails before the long build. The
message names the package. To add it, move `ANTHOLOGY_COMMIT` to a commit that needs it and
[relock](consumer-image-contract.md#flets-desktop-and-web-client).
