<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# C++ and Python tooling

Part of [Code quality tooling](code-quality-tooling.md). The sections below moved here from that page unchanged; its headings stay behind as pointers, so existing links keep working.

## C++ formatters and linters (clang-format, clang-tidy, cmake-format)

The commands, the traps and the cadence — everything that is true for any
Kataglyphis C++ project. Adopted here from a consumer that had it all
in its own `docs/code-quality.md`; what stayed behind there is that project's
measured drift figures and its own build-script wiring.

The configs these tools read (`.clang-format`, `.clang-tidy`,
`.cmake-format.yaml`, `gcovr.cfg`) are owned by this repo too — see
[`shared/config/README.md`](../shared/config/README.md)
for why they are copied into consumers rather than referenced.

### Where the tools are

LLVM is commonly installed on Windows hosts but **not on `PATH`**:

```pwsh
$CF = 'C:\Program Files\LLVM\bin\clang-format.exe'
$CT = 'C:\Program Files\LLVM\bin\clang-tidy.exe'
```

On Linux there is no equivalent resolution step, and
`linux/scripts/lib/code-quality.sh` is not one: it is a **library you source**,
not a wrapper that locates binaries. It invokes bare `clang-format -i`
(in `code_quality_run_clang_format`) and bare `clang-tidy` (in `code_quality_run_clang_tidy`) straight
off `PATH`, and there is no `CODE_QUALITY_*_BIN` knob among its caller
variables (table below). Nothing checks for the binaries first either: the
library sources `has_tool`/`require_tools` from `01-core/tool-checks.sh` but
calls neither for the LLVM tools, so a missing LLVM tool surfaces as the shell's
own `command not found` at the call site. Put LLVM on `PATH` yourself.

`cmake-format` is the one tool the library will provision: when it is not on
`PATH`, `code_quality_ensure_cmake_format` (`code-quality.sh`) creates a venv
with `uv` at `CODE_QUALITY_VENV_DIR` and installs the hash-locked
`quality/cmake-format` project through `01-core/python_uv.sh`. The installer
exports the lock and installs its packages without removing unrelated venv content.
`CODE_QUALITY_UV_VENV_CREATE_SCRIPT` and `CODE_QUALITY_UV_INSTALL_REQUIREMENTS_SCRIPT`
override it. Missing uv, project files or a stale lock fail. The old
`linux/scripts/cmake-format.requirements.txt` remains a compatibility export while
existing consumers migrate; it must not be removed before the consumer inventory permits it.
CI runs `bash linux/scripts/verify-uv-exports.sh` to compare both legacy exports
byte for byte against their locked projects; Renovate regenerates them during updates.

### clang-format

Works on the host with no build directory — it needs only the source and
`.clang-format`.

**Scope matters.** `git ls-files '*.cpp'` from a repo root also matches vendored
third-party code under `third_party/`, which is not yours to reformat. Always
scope to your own sources:

```pwsh
$own = git ls-files 'Src/*.cpp' 'Src/*.hpp' 'Src/*.ixx' 'Test/*.cpp' 'Test/*.hpp'
```

**Check only** (CI-style, writes nothing, non-zero exit on drift):

```pwsh
$dirty = @()
foreach ($f in $own) {
  & $CF --dry-run --Werror $f 2>&1 | Out-Null
  if ($LASTEXITCODE -ne 0) { $dirty += $f }
}
"$($dirty.Count) / $($own.Count) files need formatting"
```

**Apply in place:**

```pwsh
foreach ($f in $own) { & $CF -i $f }
```

**Only what you touched** — the low-risk everyday version. Reformatting a whole
tree at once buries real changes in noise:

```pwsh
git diff --name-only HEAD -- 'Src/*' 'Test/*' |
  Where-Object { $_ -match '\.(cpp|hpp|ixx|h)$' } |
  ForEach-Object { & $CF -i $_ }
```

### clang-tidy

Needs `compile_commands.json`. Two traps that cost real time:

1. **Container paths.** A database generated *inside* a build container records
   the container's workspace root (e.g. `C:/ws`). Running host clang-tidy
   against it fails with `LLVM ERROR: Cannot chdir into "C:/ws/<build-dir>"`.
   Rewriting the paths into a scratch copy gets it running:

   ```pwsh
   $db = "$env:TEMP\tidydb"; New-Item -ItemType Directory -Force $db | Out-Null
   (Get-Content <build-dir>\compile_commands.json -Raw) `
     -replace '<container-workspace>', '<host-repo-root>' |
     Set-Content "$db\compile_commands.json" -NoNewline
   & $CT -p $db --quiet <a-source-file>
   ```

2. **C++23 modules.** Even with paths fixed, translation units that `import` a
   module fail (`cannot open file '...X.ixx'`) because module BMIs still
   reference the container layout. A project's clang-tidy wrapper should
   therefore **skip files using module syntax**. What remains checkable is the
   non-module surface — still worthwhile:
   `cppcoreguidelines-special-member-functions`,
   `modernize-use-trailing-return-type` and friends fire on real code.

The clean alternative is to let the build run clang-tidy, where paths are
consistent by construction. `Invoke-ClangTidyFixStep` also skips any source
file with no compile command in the database: an option-gated subdirectory is
not compiled, so tidy cannot parse its files and would fail the step on their
first include.

### Suggested cadence

- **Per change:** format the files you touched (the `git diff` variant).
- **Weekly / before a PR:** full check across your own sources; fix what is
  yours.
- **Periodically:** a clang-tidy pass over the non-module TUs. On Linux, drive it
  from `linux/scripts/lib/code-quality.sh` — a library your project's own quality
  script sources, exposing `code_quality_run_clang_format`,
  `code_quality_check_clang_format`, `code_quality_prepare_compile_db`,
  `code_quality_run_clang_tidy`, `code_quality_run_iwyu` and `code_quality_run_cmake_format` as separate
  steps to call in whatever order it wants. It is not a command you run: it has
  no `main`. Inside this repo only the `cmake-format` preflight slug
  (`check_cmake_format` in `preflight.sh`) and
  `05-frameworks/flutter/flutter_checks.sh` source it, for the cmake-format and
  tracked-file helpers; per
  [`shared/config/README.md`](../shared/config/README.md) the consumers of its
  C++ steps are the downstream C++ projects.

### include-what-you-use, a report on the files without modules

The image's `include-what-you-use` is built on an older clang than the build, so it cannot load the build's
module files: a unit that declares or imports a module fails with "PCH file uses a newer PCH format". The
`myproject_ENABLE_IWYU` option is OFF, as it only ever set the property on the INTERFACE target
`myproject_options`, which reaches no compile. Instead `code_quality_find_iwyu_files <root>...` lists the units
without a module declaration or import, and `code_quality_run_iwyu <compile-db-dir> <log> <file>...` runs
`iwyu_tool` from `PATH` over them (`CODE_QUALITY_IWYU_ARGS`) and prints how many files have suggestions. It is a
report: suggestions stay green, and only a unit IWYU did not grade is red (owner, CON295 (a)). The
driver's exit status cannot say which, so each requested unit must appear in the log with an include list or as
correct; a missing driver, a driver that stopped early and a unit absent from the compile DB all fail that count.

IWYU's own resource directory has no compiler-rt `sanitizer/*.h`, which abseil includes in an ASan unit. So the
runner adds the `include` folder of `clang++ -print-resource-dir` with `-idirafter`, behind IWYU's own headers and
before `CODE_QUALITY_IWYU_ARGS`. Without `clang++` on `PATH` it adds nothing.

### The failure mode to watch for

A clang-format check that **reports** a deviating count without **failing** the
build lets drift grow indefinitely while every build stays green. One consumer
went from 72 to 142 deviating files that way. If you wire the check into a build,
decide explicitly whether it gates — and if it does not, track the number
somewhere a test can assert on, so the growth is at least visible.

Reformatting a large accumulated drift is a **decision, not a chore**: it
touches most of the tree in one commit and collides with in-flight work. Do it
deliberately, ideally right after a merge point, and add the commit to
`.git-blame-ignore-revs` so history stays readable.

### `linux/scripts/lib/code-quality.sh` — the shared library

Project-agnostic core: a wrapper sets the `CODE_QUALITY_*` variables, sources
the library, and calls the step functions in the order it wants. The library
deliberately does not set `-e`/`-u`/`-o pipefail`, so sourcing it cannot change
the caller's shell options.

#### Caller variables

| Variable | Meaning | Default |
|---|---|---|
| `CODE_QUALITY_PROJECT_ROOT` | repo root; replaces the container workspace prefix when remapping a compile DB | `$PWD` |
| `CODE_QUALITY_CMAKE_SEARCH_ROOT` | root of the cmake-format walk | `.` |
| `CODE_QUALITY_CMAKE_EXCLUDE_PATHS` | `find -not -path` globs for that walk, added to the built-in `CODE_QUALITY_UNTRACKED_EXCLUDES` | empty |
| `CODE_QUALITY_UNTRACKED_EXCLUDES` | the dependency and output trees git never lists, skipped by the C/C++ and CMake walks | `*/node_modules/*` `*/.pub-cache/*` `*/.dart_tool/*` `*/.gradle/*` `*/.cxx/*` `*/.cargo/*` `*/flutter/ephemeral/*` |
| `CODE_QUALITY_CMAKE_FORMAT_CONFIG` | cmake-format config, passed with `-c` only if it exists | `.cmake-format.yaml` |
| `CODE_QUALITY_CPP_FORMAT_EXTENSIONS` | extensions fed to clang-format | `c cc cpp cxx h hh hpp hxx ixx cppm ccm cxxm mpp` |
| `CODE_QUALITY_CLANG_FORMAT_CANDIDATES` | clang-formats `code_quality_require_pinned_clang_format` tries before `PATH`'s | `/usr/local/llvm-target/bin/clang-format` |
| `CODE_QUALITY_CLANG_TIDY_EXTENSIONS` | extensions fed to clang-tidy (TUs only) | `c cc cpp cxx` |
| `CODE_QUALITY_CLANG_TIDY_ARGS` | extra clang-tidy arguments, e.g. per-project `-checks=` | empty (see axis 4) |
| `CODE_QUALITY_CLANG_TIDY_FIX` | `true` appends `-fix` | `false` |
| `CODE_QUALITY_IWYU_ARGS` | arguments after `--`, passed to each IWYU run | empty |
| `CODE_QUALITY_COMPILE_DB_HINT` | sentence appended to the "missing compile_commands.json" error | — |
| `CODE_QUALITY_CONTAINER_WORKSPACE` | container mount point remapped in a compile DB, as a whole path token: after a quote, a separator (space, `=`, `:`, `,`) or a listed joined option such as `-I`; empty disables | `/workspace` |
| `CODE_QUALITY_GCC_TOOLCHAIN_PROBE_DIR` | directory whose absence means the container GCC is unavailable locally; empty disables the flag stripping | empty |
| `CODE_QUALITY_GCC_TOOLCHAIN_PREFIX` | prefix matched when stripping container-only toolchain flags | `/opt/gcc-` |
| `CODE_QUALITY_VENV_DIR` | virtualenv used to obtain cmake-format | `<project root>/.venv` |
| `CODE_QUALITY_UV_VENV_CREATE_SCRIPT` | script that creates the venv | the hub's `uv_venv_create` (`01-core/python_uv.sh`) |
| `CODE_QUALITY_UV_INSTALL_REQUIREMENTS_SCRIPT` | script that installs its requirements | installs the hub's locked `quality/cmake-format` project |

Both `UV_*` scripts run with the project root as cwd and only override the hub's
default bootstrap, which runs only when cmake-format is not already on `PATH`.
Anything the wrapper does not provide is discovered from the environment:
logging from `01-core/logging.sh` via `lib/log-bootstrap.sh` (or minimal
fallbacks), tool presence from the caller's `require_tools`/`has_tool`, or else
`01-core/tool-checks.sh`.

#### The pinned clang-format

Releases format differently, so a gate grades only with the hub's LLVM.
`code_quality_require_pinned_clang_format` sets `CODE_QUALITY_CLANG_FORMAT` to the first
candidate that reports `LLVM_RELEASE` (the environment's, else `versions.env`'s; `23.1.30` is no
`23.1.3`), and errs naming the release when none does. `code_quality_check_clang_format` and
`code_quality_run_clang_format` then run that binary. On Windows `Invoke-ClangFormatCheck`
(`WindowsFormatting.Common`) refuses any release but `LLVM_WINDOWS_VERSION` by default;
`-ExpectedVersion ''` skips the check. Test: `tests/test-pinned-clang-format.sh`.

#### The Dart coverage floor

`05-frameworks/flutter/check-dart-coverage.sh --min <percent> --lcov <file>` fails when the
app's own `lib/` falls below the floor. It reads the lcov `flutter_checks.sh --coverage` wrote,
or runs `flutter test --coverage` itself without `--lcov`. `lib/l10n/` never counts; an app adds
its own generated trees with `--exclude <prefix>` (OmniAccelerANT: `lib/src/rust/`). It prints the
five least covered files. Set the floor a point or two under what the app measures, and raise
it as tests land. Moved here from OmniAccelerANT when jotrockenmitlocken took it
too. Test: `tests/test-check-dart-coverage.sh`.

#### The Flutter web artefacts gate

`05-frameworks/flutter/check-web-artefacts.py --repo-root <app>` checks the committed web files no
build step checks:

- `web/index.html`'s `<title>` and `web/manifest.json`'s `name` agree;
- `web/sqlite3.wasm` is the `SQLITE3_WASM_SHA256` build, and `pubspec.lock` resolves sqlite3 at
  `SQLITE3_WASM_VERSION`;
- every PNG under `web/` and `android/app/src/main/res/` is 8 bits per channel.
  `flutter_launcher_icons` writes 16 bits, and a browser fetched a 123 kB `Icon-192.png` instead
  of 26 kB on every cold load;
- an Android manifest, when present, names an `@mipmap` launcher with a structurally valid PNG
  at each of mdpi through xxxhdpi. The source check does not decode pixels, compare visual
  identity or inspect the built APK; other Android icon configurations fail explicitly;
- every icon `web/manifest.json` and `web/index.html` name (icon links, `og:image`) is on disk,
  and the manifest's lie in `web/<--icons-dir>/` (default `icons`);
- with a `web/.htaccess`, so Apache serves the site, nothing is under `web/icons/` or named at
  `/icons/`: Apache's default `Alias /icons/` answers that path from its own directory, and
  jonasheinle.de's app icons 404ed there until that was fixed. jotrockenmitlocken passes
  `--icons-dir app-icons`.

It came out of OmniAccelerANT's `pinned_artefacts_test.dart`. Test: `tests/test-check-web-artefacts.sh`.

#### The Flutter Linux unwinder order

A Flutter 3.50 runner aborts at its first C++ exception unless `libgcc_s.so.1` loads before the
engine ([the failure](linux-cross-failures.md#a-flutter-350-linux-app-aborts-at-its-first-c-exception)).
Two pieces keep that order:

- `kataglyphis_flutter_unwinder_first(<runner>)` from
  [`cmake/KataglyphisFlutterUnwinder.cmake`](../cmake/README.md#what-is-here) links `gcc_s` with
  `--no-as-needed` ahead of `flutter`. Call it in `linux/CMakeLists.txt` before the runner links
  `flutter`; a later call fails the configure. It sees the runner's own link items only, not what
  a linked library brings in.
- `05-frameworks/flutter/check-flutter-unwinder-order.sh <executable>...` grades each executable's
  `ldd` load order. It fails unless the first object that defines `_Unwind_RaiseException` is
  libgcc_s. An unresolved library, a `readelf` error and a script without its ELF fail too. A `#!`
  launcher from `bundle-loader.sh --beside` is graded by the `<name>.bin` beside it.

The gate cannot see a library the app `dlopen()`s later. `ldd` cannot read a foreign-arch binary,
so run it on the arch that built the bundle. OmniAccelerANT carried both first; jotrockenmitlocken
is the second runner. Tests: `tests/test-cmake-flutter-unwinder.sh` builds a runner and a control
against a stand-in engine and runs both, and `tests/test-check-flutter-unwinder-order.sh` covers
the gate. No test downloads the real engine.

#### Frontend frame timings

`05-frameworks/flutter/frontend-perf-report.py <frontend.json> <history-dir>` reads an app's
`integration_test/performance_test.dart` summaries (`flutter drive --profile` with a driver that
writes `watchPerformance`'s report) and prints a Markdown table against the median of the earlier
runs in `<history-dir>`. Over +25 % it warns. When the average or 90th-percentile build time
doubles, it fails, but only once 3 earlier runs exist.
`flutter-trace-summary.py <timeline.json>` lists a timeline's slowest frames and the slowest UI
frame's self time per event, per widget with `debugProfileBuildsEnabled`. Both moved here from
OmniAccelerANT. Test: `tests/test-perf-reports.sh`. In CI the
`frontend-perf-report` action delegates to the `bench-history` action (format `flutter-frame`,
artifact `bench-history-<key>`), which gates the same two build times
([§ Benchmark history](#benchmark-history)). Its default timing input is
`logs/perf/frontend.json` in the consumer workspace; the action moves an older default
`out/perf/frontend.json` there when the new path is absent, and an explicit `timings:` input keeps
its own path.

#### Benchmark history

`linux/scripts/bench-history.py` compares one benchmark result with the median of up to 20
earlier default-branch results. The `bench-history` action wraps it.

- **Formats.** `criterion` (the output directory: each `<bench>/new/estimates.json` mean, in ns),
  `google-benchmark` (`--benchmark_out` JSON: real time in ns, the median aggregate when
  repetitions ran, each user counter as `<name>/<counter>`, errored rows dropped), `flutter-frame`
  (`<scenario>/<summary key>`) and `orchestrant-bench` (`<label>/p50_ms`, `<label>/p95_ms`).
- **Declared keys.** `--metrics` (action input `metrics`) is a JSON object of metric globs, each
  with `direction` `lower` or `higher` and an optional `"gate": true`. An exact name wins over a
  glob; an undeclared metric is shown and never judged.
- **Verdict.** Worse than the median by more than `--warn` (25 %) warns. A gated metric fails at
  a ratio of at least 2.0 (lower is better) or at most 0.5 (higher is better), but only from
  `MIN_HISTORY_TO_FAIL` (3) earlier results; with fewer it warns. A missing or empty result, or
  one with no metric, exits 2. Exit 1 is a gated doubling.
- **Storage.** `report --write` stores the run as a record (`schema_version`, `key`, `format`,
  `sha`, `run_id`, `verdict`, `metrics`). The action uploads it as artifact `bench-history-<key>`
  with `retention-days: 90`, also when the comparison failed: a failed record never enters a
  later median. `fetch` reads earlier records through the Actions API (`gh api`), only unexpired
  artifacts of default-branch runs other than this one, newest first, so a weekly series survives
  `actions/cache`'s 7-day eviction. A private repository's calling job needs `actions: read`; a
  public one reads them with `contents: read` alone (probe runs 41259780836 and 41259826301).
- **A download that fails.** `fetch` tries the download of one earlier record three times,
  `--retry-pause` (5 s) apart. A record that still fails is left out: a
  `Benchmark history incomplete` warning names its run and the store's answer, and the count line
  ends in `, <n> left out`. The step goes on, so the run's own result is still compared and stored.
  An artifact list that cannot be read exits 2 as before, and so does an earlier artifact that
  holds no or several JSON files: neither reads as an empty history.
- **Not covered.** Noise below a doubling, a change of runner or CPU model (put the arch in the
  key), and whether a stored run was otherwise green. When the artifact store refuses every
  download, the run is compared with nothing and passes, with one warning per record.

```bash
python3 linux/scripts/bench-history.py fetch --key criterion-x64 --dest earlier
python3 linux/scripts/bench-history.py report --format criterion --result target/criterion \
  --history earlier --metrics '{"detector": {"direction": "lower", "gate": true}, "*": {"direction": "lower"}}'
```

Test: `tests/test-bench-history.sh`, which replays the Actions API through a fake `gh` (two pages,
a weekly series with expired weeks, another branch, this run, a download that fails once and one
that fails every time). Recipes: `bench-history.*`.

#### `dart format`: the tracked files, in the floor's style

**Never `dart format .`, in a lane or by hand.** The recursive walk reaches every
directory under the root, `third_party/` and `build/` included, and the analyzer's
`exclude:` list in `analysis_options.yaml` does not stop it (Dart 3.13.5 in `:latest`
formats a file under an excluded `vendor/`). The Linux lanes
used to install the Flutter SDK inside the mounted workspace
(`flutter_dir: /workspace/flutter`), so the walk reformatted the SDK. Measured
on OmniAccelerANT: `Formatted 7404 files (627 changed)`, 604 of them
under `flutter/` — by itself enough to fail `--set-exit-if-changed`. The lanes
now take the image's SDK at `/opt/flutter` (`flutter_lane_prepare_env`,
`05-frameworks/flutter/lane-prologue.sh`), but a leftover `flutter/` checkout in
a workspace is walked the same way, so every gate formats the tracked-file list
above (`code_quality_find_dart_files`, `Get-ProjectDartFiles`). `dart analyze`
honours the exclusions and is not affected.

**The `environment: sdk:` floor in `pubspec.yaml` picks the formatter's style.**
`dart format` formats a package at its language version, so moving the floor
reformats committed files: at 3.13 it puts a blank line between import groups,
and OmniAccelerANT's raise from 3.11.4 failed the format gate on every lane
(3e4a252, reverted in 7af04e4). Generators that format their own output do it at
the same version: `flutter_rust_bridge_codegen generate` and `flutter gen-l10n`.
After a floor move, regenerate their output in the image instead of hand-formatting
it, then format the rest; the result passes the gate unchanged (OmniAccelerANT
0ebcf43). The image ships no `cargo-expand`, so the frb codegen installs it on
first use and needs the network then.

#### Known divergences from the Windows path — read before "unifying" the two

The Windows equivalent is split across `WindowsFormatting.Common.psm1`,
`WindowsCMake.Common.psm1` and `WindowsClang.Common.psm1`, all three here. An
audit found seven genuine differences. They are recorded
so that unifying the sides is a decision with the facts in hand rather than an
accident — the Linux library reproduces the Linux behaviour exactly, and none of
these were "fixed" during the extraction.

| # | Axis | Linux | Windows |
|---|---|---|---|
| 1 | Source roots | clang-format **and** clang-tidy walk `Src` and `Test` | `Get-ProjectCppFiles` walks the whole workspace for clang-format, but clang-tidy is filtered to `Src` only, so `Test` is never tidied |
| 2 | C++20 module TUs | every `.c/.cc/.cpp/.cxx` goes to clang-tidy | files matching `^import\s+kataglyphis` are skipped by default; `-ModuleImportPattern '(?!)'` tidies them too, since the image's clang-tidy reads the build's BMIs (CON10; BeschleunigerBallett's 32 module TUs all exit 0, 2026-10-06). One such TU can peak near 10 GB (`VulkanRenderer.cpp` 10.4 GB), which a 16 GB runner cannot run beside anything, so CI keeps the skip |
| 3 | `--header-filter` | not passed, so clang-tidy's default applies (headers matching the main file's stem) | `--header-filter=<escaped Src dir>.*`, to suppress third_party noise |
| 4 | `--checks` | a checks argument is passed (the consumer disables one check that crashes its clang-tidy) | `$Checks` defaults to an **empty** array; an imposed `--checks=-misc-include-cleaner` used to crash some versions |
| 5 | Invocation shape | one invocation with the whole file list — fast, but one crash loses the run | one process per file, `-ThrottleLimit` at a time (default: the core count, capped at one per 6 GB of RAM: two on a 16 GB runner, where four went out of memory), each file's output logged whole and every failure named; `-Fix` stays serial, as two files' fixes can rewrite one header. BeschleunigerBallett's 43 `Src` TUs: 112 s on 32 cores, against about 900 s one at a time |
| 6 | Missing `compile_commands.json` | hard error, telling the user to configure CMake first | regenerates via `ninja -C <build> -t compdb` when possible, throws only if not |
| 7 | File enumeration | `find` with `-not -path` exclusions, `CODE_QUALITY_UNTRACKED_EXCLUDES` among them | `git ls-files` with a `Get-ChildItem` fallback, because its container receives sources by tar-pipe and has no `.git`; also excludes `_deps`, `vcpkg_installed`, `.venv`, `site-packages`, and the walk skips the same dependency and output trees as Linux (`node_modules`, `.pub-cache`, `.dart_tool`, `.gradle`, `.cxx`, `.cargo`, `flutter\ephemeral`) |

## Python that lives in shell heredocs

775 lines of Python had sat inside `linux/scripts/**/*.sh` heredocs
— invisible to `lint-python.sh`, which only globbed `*.py`. A syntax error or an
undefined name in one of those blocks would have shipped silently.

`linux/scripts/extract_embedded_python.py` writes each block to a temp file that
the lint gate then includes. Two distinctions are load-bearing:

- **A directly-executed block is extracted alone.** `python3 - <<'PY'` and
  `"$py" - <<'PY'` are complete programs. Blocks that are `cat`ed
  (`cat <<'PY_TAIL'`) are FRAGMENTS of one program assembled later — see
  `_smoke_genai_py_verdict` in `06-packaging/smoke-common.sh` — so a family of two
  or more sharing a marker prefix is concatenated in file order and a lone
  fragment is dropped, because linting one alone reports undefined names for
  variables the earlier fragment defines.
- **`ast.parse` decides whether a family is Python at all.** A `PY`-ish marker is
  a naming convention, not a guarantee: a `cat <<'TPL_PY_HEAD'` config template
  assembles into something that does not parse, and is left out rather than
  guessed at. Without that check the gate reddens on files that are not Python.
<a id="comment-openers"></a>
- **A comment cannot open a heredoc.** Prose that QUOTES an opener
  (`# use python3 - <<'PY'`) is not one; the extractor skips lines whose first
  non-blank character is `#`.
- **The opener line may carry trailing redirections.** The first version of the
  extractor required the heredoc token to end the line, so it silently skipped
  `"$py" - <<'PY' 2>/dev/null || echo ...` — the shipped-truth probe in
  `06-packaging/smoke-runtime-image.sh`, i.e. the largest block that mattered.

Both shapes are pinned in `linux/scripts/tests/test-embedded-python-extract.sh`,
and the coverage was proven by injecting an undefined name into a real heredoc
and watching the gate go red.

The extractor's file list has TWO halves, and each is now pinned separately:
`find linux/scripts -name '*.sh'` (the `probe.sh` cases plus
`python-lint.embedded-file-discovery`, which NARROWS the find rather than deleting
it) and `find linux/host-config/git-hooks -type f` (the git-hook cases plus
`python-lint.hook-half-of-discovery`). The second half exists because a git hook
cannot carry a `.sh` suffix; the pre-commit hook's `_mutation_plan` embeds Python that would silently
leave the gate if that half were dropped.
`tests/test-python-lint-gate.sh` asserts on the mapped-back shell file and line
(`linux/host-config/git-hooks/pre-commit:4:` = opener line 3 plus body line 1),
not on the exit code, so
a fixture that never reaches ruff cannot pass the case by accident.

The consumer aggregator now passes its tracked first-party `.py` and `.sh` files to the
same lint entry point. Before this, its explicit `.py` arguments disabled heredoc
extraction, and a shell-only consumer skipped Ruff entirely. An extractor failure or
unreadable selected script fails the lint gate; a valid scan with no embedded Python
passes. Only the heredoc extraction is batched to stay under Windows' command-line limit;
ruff still gets every file on one command line (CON334). The extractor cannot identify Python assembled
dynamically at runtime.

The fatal Ruff tier also selects B012 (a `return`, `break` or `continue` in `finally` can
silence an exception) and B023 (a loop variable captured by a closure can bind too late).
It applies to tracked Python and extracted heredocs. The default hub sweep makes the full
Ruff default ruleset fatal; explicitly targeted and named-root calls keep the consumer
adoption tier advisory. `test-python-lint-gate.sh` checks both defects, a safe form and a
default-rule finding outside the focused selectors. The
`python-lint.exception-return-required` and `python-lint.loop-closure-required`
mutations remove each selector independently and must fail.

## Python refactor preview

Preview Python refactors before accepting them. `bash linux/scripts/refactor-python.sh --check`
reports formatter drift; `--apply -- <tracked.py>` makes pinned safe Ruff edits and saves a patch
under ignored `logs/code-quality/`. The on-demand `python-refactor.yml` workflow uploads its patch
with read-only repository permissions. Review the patch and run the relevant gates before
committing it. The general agentic loop drains the whole backlog and may commit; do not use it as
an unattended single-file refactor driver.

`bash linux/scripts/refactor-python.sh --root <checkout> --check [-- <tracked.py> ...]`
checks tracked Python files in the named Git checkout with the pinned Ruff version in
`linux/scripts/01-core/tool-pins.env` and that checkout's Ruff configuration. Without
`--root` it grades ANTfrastructure; without file names it selects all tracked `.py` files.
`--apply -- <tracked.py> ...` runs safe Ruff fixes and formatting on named clean files,
then saves the patch and tool log under the target's ignored `logs/code-quality/`.
Dirty, untracked and non-Python inputs are rejected. Review the patch and run the
relevant quality gates before committing. This tool does not refactor
PowerShell, Bash, embedded Python or generated code, and a Ruff fix is not a substitute
for tests.

The first whole-tree formatter audit found 123 of 147 tracked Python
files would change. That is existing formatting debt; the ordinary preflight still
enforces Ruff lint and ty, not whole-tree `ruff format --check`. The on-demand and
reusable `workflow_call` `.github/workflows/python-refactor.yml` accepts one tracked
caller-relative Python path. It previews the edit in a disposable CI checkout, runs
the caller's lint gates (and the hub's mutation checks when run here), and uploads the
patch and logs. Consumers call it at `@develop`; `hub-checkout: true` serves a repo
without a submodule. It has read-only repository permissions and does not commit or
open a pull request. The patch is the review boundary. Some mutation recipes
match exact source text, so a format edit can require a recipe update before the gates
pass. The workflow syncs the locked quality environment for ty, while general script tests
use the runner Python with pytest and PyYAML as in `linux-x64.yml`; putting the quality
venv first on `PATH` changes existing test assumptions about the runner's `pip` package.
The existing agentic loop is unsuitable for this narrow CI job because it consumes
the whole backlog, may commit and treats its quality phase as advisory. Its reusable
components are documented in `shared/agentic-loop/templates/README.md` for a future
scoped AI driver.

The reusable `code-quality-report.yml` runs duplication, size and complexity in
`--report-only` mode against a caller checkout on Linux. Findings appear in the job
summary and ignored `logs/code-quality/measurements/` artifacts; unusable roots
and scanner failures still fail the job. `lint-gates.yml` also uploads
`logs/code-quality/code-dupes.txt` by default. To enforce duplication after removing
existing findings, set `code-dupes: true` in the lint workflow or pass `--code-dupes`
to `run-lint-gates.sh`; no new freeze budgets are allowed to make adoption pass.
The pinned actionlint reuses the hub's runner-label config when the caller has none.
`submodule-pins.yml` accepts `hub-checkout: true` for a caller that has other
submodules but keeps this hub outside its Git tree; the pin suite still grades
the caller root.

The reusable `python-static.yml` runs the hub's uv-locked Ruff and ty (versions in
`tool-pins.env`) against tracked Python in the caller checkout. It installs no caller dependencies.
ty keeps its own environment discovery and gets two extra search paths: the locked
quality environment's site-packages, so test-only imports such as `pytest` resolve,
and the hub's pinned `sphinx-kataglyphis-theme`, so a caller's `docs/conf.py` resolves
`sphinx_kataglyphis`. That environment also holds Sphinx at the docs lock's version, so a
caller's `conf.py` resolves `sphinx` imports without a late import. The lane, and `code-quality-report.yml`'s quality-report step,
fetch the hub's `third_party/DocumANTation` for that, since the caller checkout does not
recurse into the hub. Search paths only add
resolution; a caller dependency outside both stays an unresolved import.
Use `bash linux/scripts/python-static.sh --root <checkout> --path <file-or-dir>
--report-only` locally; `--strict` fails on diagnostics. The default reusable lane
reports findings without failing and uploads `logs/code-quality/python-static/`.
Tool setup, missing Python scope, and invalid checkout paths still fail. A consumer
can expose `strict` as a manual workflow input while the automatic lane measures
existing debt. The job summary states diagnostic counts as well as exit statuses.

The next measurement gaps are concrete: the existing size and complexity scanners cover
139 of 147 tracked Python files; eight files in Windows, shared and other Linux locations
are outside their four scan roots. The duplication scanner handles shell, PowerShell,
Dockerfiles and Markdown, but not Python. Its current `--report` and `--explain` modes
already rank the languages it does cover for an AI refactor queue. Linux size, complexity
and duplication gates now keep text artifacts, but no structured trend report. Extend these
existing scanners, first measure the added scope, then remove its findings before making
new coverage fatal; do not add quality exceptions or weaken thresholds for the rollout.

## Python type analysis

The Python consumer static-analysis drivers on Linux and Windows already gate `ty check`
beside Ruff. Each consumer resolves ty from its own lockfile. This repo's Python scripts
previously had Ruff linting but no type gate. `linux/scripts/lint-python-types.sh` now uses
the exact `TY_VERSION` and `RUFF_VERSION` in `01-core/tool-pins.env`:

```bash
PREFLIGHT_ONLY=python-types bash linux/scripts/preflight.sh
bash linux/scripts/lint-python-types.sh --docs-conf
bash linux/scripts/01-core/check-webdav-types.sh
```

`lint-python-types.sh` passes tracked Python paths to ty rather than scanning a directory of generated
files. It uses the Linux target for Linux and shared scripts and the Windows target for
`windows/`. The four preflight ty outputs go to ignored `logs/code-quality/ty-*.txt`; Ruff's
missing parameter and return annotations go to `logs/code-quality/ruff-annotations.txt`.
The full-tree Ruff annotation scan writes
`logs/code-quality/ruff-annotations-gate.txt`. A second full-tree ANN202 gate writes
`logs/code-quality/ruff-private-returns-gate.txt`. The maintained parameter/return scope has fatal
ANN001/ANN201 checks in `logs/code-quality/ruff-parameters-returns-gate.txt`.
Compiler image subject and OCI modules belong to both strict scopes. The shared search paths
include media runtime, packaging, script tests, gateway end-to-end tests and local proof tools.
The real-ty fixture imports through every sibling root and rejects type or annotation errors
in either profile module; those source checks do not prove runtime imports or image acceptance.
The Linux x64 workflow uploads
these files after preflight. Any finding in the full Ruff annotation scan or the generic
Linux/Windows ty reports fails preflight. A failed download, invalid configuration or
checker crash also fails CI.

**All tracked Python files have fatal ty coverage.** The locked quality
environment checks Linux/shared files, and the Windows platform gate checks
the Windows certificate helper. Five files with dependencies absent from the
locked environment are checked in their real workflow or build environments:
`docs/conf.py`, the WebDAV downloader, `venv-version-probe.py`, the Jetson webcam
app, and `litert-wheel-smoke.py`. The common Linux and Windows reports scan the
remaining files whose imports resolve in the locked environment.
`quality/pyproject.toml` and the committed `quality/uv.lock` supply pytest,
PyYAML, markdown-it-py and Playwright to the pinned Python environment; the gate
syncs it with `uv sync --project quality --locked` and passes that interpreter
to ty. The Linux and Windows strict results have separate ignored reports. The local FINAL
acceptance companion belongs to both strict ty and ANN001/ANN201 scopes; the isolated
fixture checks type errors and missing annotations for that companion.
Linux x64 checks `docs/conf.py` with the pinned DocumANTation submodule using
`--docs-conf` before building and publishing the site. That mode writes
`logs/code-quality/ty-docs-conf-gate.txt` and fails for a missing theme or a
type finding. Sphinx rendering is checked by the later docs build. The x64 torch
image checks `venv-version-probe.py` and the Jetson webcam app against its
assembled `/opt/venv`; the webcam app's API usage is checked without launching
a camera or GPU. The Windows media wheel build checks `litert-wheel-smoke.py`
against its installed wheel, NumPy and ml_dtypes. Linux x64 CI checks the WebDAV
downloader against the exact pinned client source commit without installing its
runtime dependencies, writes the verdict to ignored
`logs/code-quality/ty-webdav-gate.txt`, and uploads it. A local Git fixture
checks a wrong API argument, missing client source and failed fetch. The Flutter
browser smoke joins the strict ty scope through the locked Playwright package;
type checking does not launch Chromium; the Flutter font fetcher and web artifact checker are also in the strict scope. A new
New tracked Python files enter the compatible Linux or Windows report dynamically
and fail CI on ty findings. Files whose dependencies are absent from the locked
quality environment need a dedicated type gate in their real workflow or build environment.
The preflight and x64 image build share `01-core/load-ty-tool.sh` for the pinned
ty version and uvx setup. The torch Dockerfile mounts it beside the version loader
and probe script so the build checks the same pin without copying the checker into
the final image. The shared loader clears an ambient `TY_VERSION`; the preflight
driver also clears `RUFF_VERSION` before loading its pinned tools. Fixtures and
mutations prove ambient versions cannot replace either pin.
The cache-unavailability fixture masks only the selected command probe and refuses
unexpected direct calls. Its grouped-tool case keeps a fake cache executable beside
real shell utilities: removing that whole PATH directory must fail before a broken
fixture can be mistaken for a production resolver failure.

The fake native-worker SDK suite uses a harness-owned temporary directory so
intentionally failed downloads can retain diagnostic archives without leaking into
the outer runner. Its command statuses and the runner's leftover check stay fatal.

The isolated type fixture includes the Cargo native-helper stager selected by both
production scopes. Its wrong-return and missing-annotation controls must fail; a new
scoped file needs a matching fixture before the fixed production census can pass.

There is no allowlist or raised diagnostic threshold. `tests/test-python-types.sh` plants
incorrect types and missing annotations in existing and newly discovered Linux and Windows
files, requiring each gate to fail. Mutation cases remove the verdict, path selections,
dynamic report failures, the theme search path and the private uv cache pin; the suite
must catch each.

Ty uses declared and inferred types. It does **not** add annotations or require every
function to have one. Ruff's eight annotation rules (ANN001-003, ANN201, ANN202, ANN204-206) fail on
every tracked Python file; `lint-python-types.sh` owns the exact set.
The focused suite injects unannotated signatures, and selector, scope and verdict mutations
prove the gates can fail. The annotation and ty scans preserve their own diagnostics and
exit status so a finding cannot be hidden by another check.
UP031 is clean; its fixtures check the emitted verdicts.
