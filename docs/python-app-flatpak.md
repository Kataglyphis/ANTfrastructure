# A Flatpak of a Python app

`python-app-package.sh --formats flatpak` wraps a finished bundle for `org.freedesktop.Platform`.
It installs the result on a private bus and runs the app's `self_test` inside the sandbox.
Then it removes it again.

## Turn it on

- Set `flatpak_id` in `packaging/app.json`, a reverse-DNS id such as `io.github.owner.app`.
- List extra grants in `flatpak_finish_args`. Network, display and GPU are always granted.
  A camera needs `--device=all`.
- Pass `flatpak: true` to `python-ci-linux.yml`. That step runs privileged, because
  `flatpak-builder` sandboxes with bubblewrap.

## What you get

- The file `<id>-<version>-<x86_64|aarch64>.flatpak`, beside the tarball, `.deb` and AppImage.
- The bundle under `/app/lib/<name>`, with a launcher for `gui_script`.
- The other scripts start as `flatpak run --command=/app/lib/<name>/bin/<script> <flatpak_id>`.

A GPU bundle has no Flatpak, because the sandbox does not see the host's GPU runtime.
riscv64 rows get none either.

## Related

- [Python app bundles](python-app-bundles.md): how the bundle is built and proven.
