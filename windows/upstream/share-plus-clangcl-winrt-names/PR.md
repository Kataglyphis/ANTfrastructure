# fix(share_plus): qualify the WinRT collection interfaces in vector.h

| | |
|---|---|
| Target | `fluttercommunity/plus_plugins` `main` — GitHub PR |
| Base | `907994b0e52c`, 2026-10-08 |
| Patch | [`0001-fix-share_plus-qualify-the-WinRT-collection-interfac.patch`](0001-fix-share_plus-qualify-the-WinRT-collection-interfac.patch) |
| Local twin | [WN53](../../../docs/upstream-windows-native.md#wn51), `windows/scripts/patches/flet-plugins/share_plus-13.3.1.patch` |

## PR text

Title: `fix(share_plus): qualify the WinRT collection interfaces in vector.h`

```markdown
## Description

`windows/vector.h` doesn't compile with clang-cl (VS ClangCL toolset):

    vector.h(284): error: no template named 'IVector'
    vector.h(290): error: use of undeclared identifier 'RuntimeClass'

`Vector`, `VectorView` and `VectorIterator` use `IVector`, `IVectorView`, `IIterator`
and `RuntimeClass` unqualified. They come from a dependent base class, which MSVC
looks into and clang doesn't. I added a namespace alias next to the existing
`using namespace` and qualified the four spots with it. Same types as before, and it
still builds with MSVC.

Tested with Flutter 3.50.2 and VS 2026: `flutter test` and `dart analyze` pass (only the
existing `material.dart` deprecation infos, same as on main), and the example builds for
Windows with both MSVC and ClangCL. For ClangCL I added `-Wno-error`, since the template's
`/W4 /WX` still trips over other clang warnings that are unrelated to this fix.

## Related Issues

None that I found.

## Checklist

- [ ] I read the Contributor Guide and followed the process outlined there for submitting PRs.
- [x] I titled the PR using Conventional Commits.
- [x] I did not modify the `CHANGELOG.md` nor the plugin version in `pubspec.yaml` files.
- [x] All existing and new tests are passing.
- [x] The analyzer (`flutter analyze`) does not report any problems on my PR.

## Breaking Change

- [ ] Yes, this is a breaking change.
- [x] No, this is *not* a breaking change.
```

## Checked

- Applies clean at `907994b0e52c` (`git am`); the same text, re-rooted, applies to the version Flet 1.1.4's lock pins.
- Built inside a Flet 1.1.4 desktop client (Flutter 3.50.2, VS 18, amd64) both ways, 2026-12-18:
  - ClangCL toolset (LLVM 23): compiles; unpatched it fails on the lines above.
  - MSVC `cl` with the template's `/W4 /WX`: compiles, no new warning.
- Ran upstream's CI steps on the PR branch in a Windows container, 2026-12-18: `melos bootstrap`,
  `dart analyze` (only the deprecation infos `main` has too), `flutter test`, the Windows example
  build with MSVC, and with ClangCL plus `-Wno-error` (on `main` that build fails on the lines above).
  Not run: the Windows integration test, which needs a desktop session; upstream's CI runs it.
- Filed as draft https://github.com/fluttercommunity/plus_plugins/pull/4058.
- No open PR for it (plus_plugins PRs searched for clang and EncodableValue, 2026-12-18).

## Submit

```sh
gh repo fork fluttercommunity/plus_plugins --clone
cd plus_plugins && git checkout -b fix-share-clang-cl
git am /path/to/0001-fix-share_plus-*.patch
```

Tick the Contributor Guide box only after reading it. Drop the `Claude-Session` trailer
line if you would rather not link the session.
