# fix(connectivity_plus): pass EncodableValue explicitly in the Windows plugin

| | |
|---|---|
| Target | `fluttercommunity/plus_plugins` `main` — GitHub PR |
| Base | `907994b0e52c`, 2026-10-08 |
| Patch | [`0001-fix-connectivity_plus-pass-EncodableValue-explicitly.patch`](0001-fix-connectivity_plus-pass-EncodableValue-explicitly.patch) |
| Local twin | [WN52](../../../docs/upstream-windows-native.md#wn51), `windows/scripts/patches/flet-plugins/connectivity_plus-7.3.1.patch` |

## PR text

Title: `fix(connectivity_plus): pass EncodableValue explicitly in the Windows plugin`

```markdown
## Description

The Windows plugin doesn't compile with clang-cl (VS ClangCL toolset). Three calls
rely on MSVC converting to `EncodableValue` implicitly, but its converting constructor
is explicit:

- `result->Success(...)` and `sink->Success(...)` get an `EncodableList`. Now wrapped
  in `flutter::EncodableValue(...)`.
- `sink->Error(code, message, nullptr)` passes `nullptr` as the details. I switched it to
  the two-argument `Error(code, message)`, which sends no details, which is what the
  `nullptr` was meant to say.

Still builds with MSVC.

## Related Issues

None that I found.

## Checklist

- [ ] I read the Contributor Guide and followed the process outlined there for submitting PRs.
- [x] I titled the PR using Conventional Commits.
- [x] I did not modify the `CHANGELOG.md` nor the plugin version in `pubspec.yaml` files.
- [ ] All existing and new tests are passing.
- [ ] The analyzer (`flutter analyze`) does not report any problems on my PR.

## Breaking Change

- [ ] Yes, this is a breaking change.
- [x] No, this is *not* a breaking change.
```

## Checked

- Applies clean at `907994b0e52c` (`git am`); the same text, re-rooted, applies to the version Flet 1.1.4's lock pins.
- Built inside a Flet 1.1.4 desktop client (Flutter 3.50.2, VS 18, amd64) both ways, 2026-12-18:
  - ClangCL toolset (LLVM 23): compiles; unpatched it fails on the lines above.
  - MSVC `cl` with the template's `/W4 /WX`: compiles, no new warning.
- Not run: upstream's Dart tests and `flutter analyze` (no Dart changes), the plugin's example app.
- No open PR for it (plus_plugins PRs searched for clang and EncodableValue, 2026-12-18).

The error path cannot be told apart from Dart: `Error(code, message)` passes null
details (`event_sink.h`), and a `nullptr` taken through MSVC's conversion could only
have produced a value no handler expects.

## Submit

```sh
gh repo fork fluttercommunity/plus_plugins --clone
cd plus_plugins && git checkout -b fix-connectivity-clang-cl
git am /path/to/0001-fix-connectivity_plus-*.patch
```

Tick the Contributor Guide box only after reading it. Drop the `Claude-Session` trailer
line if you would rather not link the session.
