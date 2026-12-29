## Which source do I need?

Use the [v{version} source tree](https://github.com/Kataglyphis/ANTfrastructure/tree/v{version}) from [this release](https://github.com/Kataglyphis/ANTfrastructure/releases/tag/v{version}). It provides the scripts, workflows, actions, and image definitions that consumers select by tag or submodule pin. This source-only release has no prebuilt app packages and no `SHA256SUMS` file.

- Add or update the shared tooling: [Add the submodule](https://github.com/Kataglyphis/ANTfrastructure/blob/v{version}/docs/adopting-in-a-new-project.md#0-add-the-submodule) covers the recursive checkout and commit pin.
- Build or choose an image: [Published images and tag hints](https://github.com/Kataglyphis/ANTfrastructure/blob/v{version}/docs/overview.md#published-images-and-tag-hints) covers the separate GHCR image tags. This GitHub release carries the image definitions, not image packages.
- Need sccache? Separate `sccache-v<SCCACHE_BUILD_ID>` releases have binary assets and their own `SHA256SUMS`; [the sccache build guide](https://github.com/Kataglyphis/ANTfrastructure/blob/v{version}/shared/upstream/sccache/README.md#building) explains them. They are not assets of this `v{version}` release.
