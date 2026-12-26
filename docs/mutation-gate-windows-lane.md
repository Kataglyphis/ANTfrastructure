<!--
Copyright (c) 2026 Kataglyphis
SPDX-License-Identifier: MIT
-->

# The mutation gate's Windows lane

Part of [The mutation gate](mutation-gate.md). The section moved here from that page; its heading stays behind as a pointer.

## The Windows lane

Some suites only Windows can run: Pester-style suites, and suites that test Win32
behaviour, Windows drives or Windows path semantics. On a Linux shard such a suite fails
before any mutation, a vacuous bite. Such a suite carries this line, alone and unindented,
right after `#requires`:

```text
# mutation-gate: runs on the Windows lane
```

Off Windows, `verify_mutations.py` hands every recipe whose `-Only` list names a marked
suite to the Windows job. It prints `delegated N entr(ies) to the Windows job` and counts
them as delegated in the coverage line. On Windows every recipe runs. `--windows-lane`
selects only the marked recipes and is refused off Windows.

The `mutations-windows` job in `windows-x64.yml` installs the pinned Python and Pester 6.2
and runs `verify_mutations.py --windows-lane`. The workflow also triggers on changes to
`mutations.d/` and the runner scripts, so a recipe change reaches the job.

Mark a suite only when porting it is not the fix. A suite that fails on Linux only because
it calls `Join-Path` on a `C:` path, or names `$env:SystemDrive`, gets the portable form
instead. Moving a suite moves every recipe that names it.

`test-mutation-lane.sh` covers the selection and the delegation on Linux. Not covered: the
Windows job itself, which runs only in CI.

## A recipe starts on a Windows host

`mutation_manifest.py` refuses a hub recipe that no Windows host can start. There `cmd` reads the
`test` command: it knows no `NAME=value` before a program, and its `mkdir` refuses `-p`. So begin
with the program, and put `env` before a setting. A harness-style Windows suite runs through
`Invoke-HarnessSuite.ps1`, which writes no result file.

## The lane-marker gate (`pester-lane`)

A suite can pass on Linux and still hide tests from it. An `It` inside `if ($IsWindows)` is
skipped on a Linux shard, so a recipe whose only killing assertion sits there survives
there. Six `lib.iree-*` recipes survived that way once their assertions moved into such a
block.

`verify_pester_lane.py` reads every `windows/scripts/tests/*.Tests.ps1` without the marker
and fails on an `It`, `Describe` or `Context` that only Windows runs:

- inside `if ($IsWindows)`, also with more in the condition;
- in the `else` of `if (-not $IsWindows)`, past any `elseif`;
- after `if (-not $IsWindows) { return }` in the same block;
- with `-Skip:(-not $IsWindows)` or `-Skip:(!$IsWindows)`.

Strings, here-strings and comments are masked first. Each finding names the file and line.
The fix is a test every host runs, or a split: the Windows-only tests move to a suite that
carries the marker, so the portable recipes stay on the Linux shards.
`Msi.LicenseTable.Tests.ps1` is such a split.

Not covered: an assertion inside an `It` that tests `$IsWindows`; a variable holding
`$IsWindows`; `$IsLinux` and `$IsMacOS`; `Set-ItResult -Skipped`; a suite outside
`windows/scripts/tests`; and a marked suite whose Linux-only tests the Windows job skips.
`test-pester-lane.sh` drives it; recipes `pester-lane.*`.
