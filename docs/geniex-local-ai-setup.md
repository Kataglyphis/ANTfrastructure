<!--
Copyright (c) 2025 Kataglyphis
SPDX-License-Identifier: MIT
-->

# GenieX on Snapdragon — on-device OpenAI-compatible server

> The benchmark tools named on this page live in **OrchestrANT** (`benchmarks/`, plus the `orchestrant.benchmark` runner); their paths are relative to that repository.

> New measurements are not recorded on this page. Results for GenieX v0.12.2 and later are written where they are taken, in the consumer repositories [OxidANT](https://github.com/Kataglyphis/OxidANT), [OmniAccelerANT](https://github.com/Kataglyphis/OmniAccelerANT) and [AccelerANTgine](https://github.com/Kataglyphis/AccelerANTgine). The v0.6.1 measurements are in [§ 1n](#1n-geniex-v061--what-the-update-changed), and only there. The v0.5.0 measurements were removed from this page.

How to run Qualcomm GenieX — the on-device LLM/VLM runtime for Snapdragon —
so an AI coding agent inside WSL2 talks to a local OpenAI-compatible API
backed by the Windows host's Adreno GPU (and, when the driver cooperates,
the Hexagon NPU).

GenieX runs GGUF models from Hugging Face (llama.cpp backend) or pre-compiled
bundles from Qualcomm AI Hub (QAIRT backend) on NPU, GPU or CPU. One C SDK,
exposed through a CLI, Python bindings, Docker and an OpenAI-compatible server.
It is the community version of Qualcomm GENIE — BSD-3-Clause.

> Why this page lives here. The Kataglyphis coding agents are meant to be
> runnable entirely on the hardware you own. This page is the Snapdragon half
> of that: how to stand up a local OpenAI-compatible endpoint with Qualcomm's
> GenieX and point an agent at it, with every failure mode recorded as symptom → cause → fix (including the NPU driver
> mismatch that a driver update resolves).

---

## Measurements

The host runs GenieX v0.6.1. Its measurements are in § 1n below, the only place they are kept.
The v0.5.0 sections were removed. § 1n keeps their values only as the baseline each v0.6.1
figure is set against.

| Measurement | Where |
|---|---|
| Tool calls | [§ 1n](#1n-geniex-v061--what-the-update-changed) |
| `max_tokens` | [§ 1n](#1n-geniex-v061--what-the-update-changed) |
| `temperature: 0` | [§ 1n](#1n-geniex-v061--what-the-update-changed) |
| Output ceiling | [§ 1n](#1n-geniex-v061--what-the-update-changed) |
| Prefix cache | [§ 1n](#1n-geniex-v061--what-the-update-changed) |
| QAIRT context | [§ 1n](#1n-geniex-v061--what-the-update-changed) |
| i-quants | [§ 1n, i-quants below 4 bits](#i-quants-below-4-bits) |
| Function calling | [§ 1n](#1n-geniex-v061--what-the-update-changed) |
| Coding benchmark | [§ 1n, the coding benchmark](#the-coding-benchmark-on-v061) |
| Budget at 8000 tokens | [§ 1n, the budget at 8000 tokens](#the-budget-at-8000-tokens) |
| 27-task set | [§ 1n, the 27-task set](#the-27-task-set-on-v061) |
| End-to-end agent run | [§ 1n, the agent run](#the-end-to-end-agent-run-on-v061) |

The grader changed after these runs. Re-derive any figure before you compare it.

### 1n. GenieX v0.6.1 — what the update changed

The host ran v0.5.0 before it ran v0.6.1, which came through the CLI's own `geniex update`.
Four constraints of v0.5.0 are gone. Four others remain, among them the two that carry the
strongest conclusions. Each row was re-measured on this host after the update.

| v0.5.0 | v0.6.1 | How it was checked |
|---|---|---|
| Returned Qwen's `<tool_call>` template as plain `content`, `tool_calls` empty | **Parses it** | `Qwen3.8-9B-Distill` on the CPU lane: populated `tool_calls`, `finish_reason: "tool_calls"`, 16 s |
| Ignored `max_tokens` outright (3000 → 642, 500 → 1249) | **Honours it exactly** | 50 → 50 and 400 → 400 completion tokens, `finish_reason: "length"` |
| Hard 2048-token output ceiling | **Gone** | `max_tokens: 3000` → 3000 completion tokens |
| No prefix cache: every turn re-prefilled the whole conversation | **Incremental prefill** | identical ~4k-token request: 13.9 s cold → 0.1 s warm; same prefix with ~800 tokens appended: 0.9 s |
| `temperature: 0` still sampled | unchanged | two identical requests, two different answers |
| QAIRT bundles hard-capped at 4096 context | unchanged, but a clean error | ~2.3k tokens answers; ~5.7k and ~9.1k return HTTP 400 `context_length_exceeded` instead of a wrapped `SDKError(Input prompt too long)` |
| Sub-4-bit i-quants produce garbage | unchanged | `IQ3_XXS` 0/3 on three trivial questions; `Q4_0`, `Q3_K_M` and `Q2_K` all 3/3 |
| The 2B cannot do function calling | unchanged | same prompt, still markdown fences and no template |

The QAIRT 4096 ceiling is compiled into the bundle. It is not a server setting, so no release
moves it. opencode's preamble is 8,175 tokens and still does not fit. Only the diagnosis
changed: the lane now says `context_length_exceeded`.

The opencode provider points straight at the lane; the shim stays in OrchestrANT for older
builds. The lab's tools followed the release. A cut is read from `finish_reason`, never a fixed
2048. `--repeats` still earns its place because `temperature: 0` samples
([OrchestrANT's benchmarks](https://github.com/Kataglyphis/OrchestrANT/blob/develop/benchmarks/README.md#which-model-writes-code-that-actually-runs-bench_codingpy)).

#### i-quants below 4 bits

The bug survived the llama.cpp bump in v0.6.1: same garbage, same clean K-quants beside it.
Two runtimes show the same split, so it belongs to the i-quant kernels on this target.
`inspect_gguf.py` still refuses these files, and should.

The tensor type decides, not the bit width:

| Tensor types in the file | Works? |
|---|---|
| none, or `IQ4_XS` and `IQ4_NL` with a handful of `IQ3_S` (`UD-Q4_K_M`) | yes |
| plain K-quants down to 2 bits (`Q3_K_M`, `Q2_K`) | yes |
| mostly `IQ3_S`, `IQ3_XXS`, `IQ2_*` or `IQ1_*` (`UD-Q3_K_XL`, `UD-IQ3_S`, `IQ3_XXS`) | no, on CPU and GPU |

- Do not pull an `IQ1_*`, `IQ2_*` or `IQ3_*` GGUF for this setup, of any model.
  `UD-Q2_K_XL` is i-quant-heavy too.
- A plain `Q3_K_M` or `Q3_K_L` works. `IQ4_XS` is safe, so `UD-Q4_K_M`-class files are safe.
- Re-test after a GenieX or llama.cpp runtime bump before trusting any i-quant.

#### The coding benchmark on v0.6.1

Six models on the classic set, same lanes, same tasks. The tool ranks by pass rate over
measured attempts; cuts and transport errors are excluded.

| Model | Lane | v0.5.0 | v0.6.1 | Wall v0.5.0 → v0.6.1 |
|---|---|---|---|---|
| QAIRT Qwen3-4B-Instruct W4A16 | NPU | 3/3, 0 cut | **3/3, 0 cut** | 30.2 s → **26.7 s** |
| GGUF Qwen3.8-27B `Q4_0` | CPU | 3/3, 0 cut | 3/3, 0 cut | 128.7 s → 93.0 s |
| GGUF Qwen3.8-9B-Distill `Q4_K_M` | CPU | 3/3, 0 cut | 3/3, 0 cut | 251.1 s → 358.2 s |
| GGUF Qwen3-4B `Q4_0` | CPU | 2/3, 1 cut | 1/1, 2 cut | 227.2 s → 452.6 s |
| QAIRT Qwen3-1.7B W4A16 | NPU | 1/3, 2 cut | 1/2, 1 cut | 173.8 s → 180.9 s |
| GGUF Qwen3.8-2B-Distill `Q4_K_M` | CPU | 2/3, 0 cut | 1/3, 0 cut | 32.2 s → 32.3 s |

The recommendation is unchanged. The QAIRT 4B-Instruct is still 3/3 and still three times
faster than the next model.

- The wall clock rose for the reasoning models because the cap is gone. On v0.5.0 the server
  cut their thinking at 2048 tokens, which looked like speed. Given room, they think longer.
  The models that do not think got faster.
- The cuts now come from `max_tokens` (3000 by default), a parameter of the experiment.
- The 2B's drop is not a regression. It samples, and its repeated rate on v0.5.0 was 4/9.
  Both scores sit inside that. One run of a sampling model is one draw.
- `Qwen3-4B Q4_0` scores 1/1 and ranks below three models at 3/3. The coverage guard in the
  ranking key works as intended: one surviving attempt does not outrank three clean ones.

#### The budget at 8000 tokens

Without the 2048 ceiling, `--max-tokens` is the binding limit. The two cut models were re-run
at 8000 instead of 3000:

| Model | at 3000 | at 8000 |
|---|---|---|
| GGUF `Qwen3-4B:Q4_0` (CPU) | 1/1, 2 cut | `merge_sorted` PASS (1213 tok, 91 % think), `balanced` PASS (1527 tok, 94 %) |
| QAIRT `Qwen3-1.7B:W4A16` (NPU) | 1/2, 1 cut | 1/2, still 1 cut |

More budget rescues a GGUF model and cannot rescue a QAIRT one. The 1.7B was cut at 3961 output
tokens with a 136-token prompt. That sum is 4097, the compiled context shared by input and output.
For a QAIRT bundle, `--max-tokens` above `4096 - prompt` has no effect.

The other edge cost an hour. `Qwen3-4B:Q4_0` on `parse_version` was cut at 128 s under 3000
tokens. Given 8000, it generated for over an hour without finishing. The harness's timeout
applied per socket read, so a stream that kept delivering never tripped it. `bench_coding.py`
now bounds the whole attempt with `--deadline`
([OrchestrANT](https://github.com/Kataglyphis/OrchestrANT/blob/develop/benchmarks/README.md#which-model-writes-code-that-actually-runs-bench_codingpy)).
The result stays "did not finish within the hour".

#### The 27-task set on v0.6.1

16/26 in 624 s, against the earlier 17/27 in 631 s. Do not set the two side by side:

1. The tasks are stricter now. Four validation and parsing tasks gained cases or a corrected
   reference, and three "standard library only" prompts are now enforced.
2. A cut no longer counts as a miss. Under today's accounting the old run reads 17/25.
3. Setup lines and helper definitions no longer count as assertions, so the partial-credit
   denominators changed.

The shape is comparable, and it is unchanged. Nine of the eleven failures are near misses:
19/20, 22/23, 13/15, 12/14, 11/12, 11/12. `rank_quants` (2/6) remains the one task the model
does not understand.

#### The end-to-end agent run on v0.6.1

Same harness, same three tasks, same model and lane. Each scratch repository's own tests score
the run. Only the GenieX version differs, and the shim is gone:

| Task | v0.5.0 + shim | v0.6.1, no shim | Tool calls |
|---|---:|---:|---:|
| `fix_failing_test` | 655.8 s | **212.4 s** | 7 |
| `add_function_and_test` | 841.1 s | **225.8 s** | 7 |
| `multi_file_rename` | 621.2 s | **219.2 s** | 11 |
| Total | 2118.1 s | **657.3 s** | — |

3/3 both times, and 3.2 times faster overall. The gain is the prefix cache: the work per turn
did not change, it stopped being paid again on every turn.

Reproduce with OrchestrANT's `bench_agent.py` and the model
`geniex-cpu/empero-ai/Qwen3.8-9B-Distill-GGUF:Q4_K_M`, `--self-test` first
([the commands](https://github.com/Kataglyphis/OrchestrANT/blob/develop/benchmarks/README.md#does-the-whole-agent-loop-work-bench_agentpy)).
`geniex-cpu` is the opencode provider key declared in Step 3. This run kept no `git diff` of its
workspaces, so its passes cannot be re-audited.

#### The grader changed after these runs

A panel review found four defects in the grader after these runs
([the review](https://github.com/Kataglyphis/OrchestrANT/blob/develop/benchmarks/docs/llm-benchmark-review-2026-09-05.md)).
Each fix moved a published number without any model changing. The three cuts were not
re-classified. Every wall figure includes attempts excluded from the score beside it. No control
endpoint ran, so nothing is calibrated by one. `--task-set all` is 33 tasks now, not 27.

Re-derive, do not compare. `bench_compare` refuses on its own: provenance carries a hash of the
grader's source and reports `BENCHMARK SOURCE CHANGED` before any score
([OrchestrANT](https://github.com/Kataglyphis/OrchestrANT/blob/develop/benchmarks/README.md#did-anything-regress-bench_comparepy)).

## The architecture that actually works

**WSL2 has no NPU/GPU passthrough.** The Hexagon NPU and Adreno GPU are
Windows-side devices (`/dev/fastrpc*` does not exist inside WSL2). Running
GenieX *inside* WSL2 therefore pins you to CPU.

The correct topology:

```
WSL2 (client)                         Windows host (server)
┌────────────────────┐                ┌──────────────────────────┐
│ coding agent       │  OpenAI API    │ geniex serve --compute   │
│ (opencode) ────────┼────────────────► gpu    ← Adreno GPU      │
│ base_url=          │ 127.0.0.1:     │ (or npu  ← Hexagon NPU)  │
│ 127.0.0.1:18181/v1 │ 18181          │                          │
└────────────────────┘  mirrored net  └──────────────────────────┘
```

Windows runs the accelerated GenieX server; WSL2's agent is a plain OpenAI
client. With **WSL2 mirrored networking** (the default on modern WSL2 +
Windows 11 24H2+), `127.0.0.1:18181` inside WSL2 *is* the Windows server — no
firewall rule, no LAN exposure needed.

## Install

### On the Windows host (this is where the NPU/GPU live)

1. Download the official Windows ARM64 installer from
   <https://github.com/qualcomm/GenieX/releases> and run it.
2. Verify from WSL2 (PowerShell interop):

   ```bash
   powershell.exe -NoProfile -Command "& 'C:\Users\<you>\AppData\Local\GenieX CLI\geniex.exe' --version"
   ```

### Updating an existing install (from WSL2, unattended)

The CLI checks for updates on every invocation and prints the offer; `geniex
update` downloads the right installer for the host. It does **not** finish the
job on its own, and the two ways it surprises you are both silent:

```bash
GX="$env:LOCALAPPDATA\GenieX CLI\geniex.exe"

# 1. Stop every server first. Windows keeps a running .exe locked, and the
#    installer will not replace a file that is in use.
powershell.exe -NoProfile -Command "Get-Process geniex -EA SilentlyContinue | Stop-Process -Force"

# 2. Download. This leaves an installer in %TEMP% and LAUNCHES ITS GUI, which
#    then waits for a click nobody will give it in an automated run.
powershell.exe -NoProfile -Command "& \"$GX\" update"

# 3. Close that GUI and run the installer silently instead. It is Inno Setup.
powershell.exe -NoProfile -Command "Get-Process 'geniex-cli-setup*' -EA SilentlyContinue | Stop-Process -Force"
powershell.exe -NoProfile -Command \
  "Start-Process \"\$env:TEMP\geniex-cli-setup-windows-arm64-vX.Y.Z.exe\" \
   -ArgumentList '/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART','/CLOSEAPPLICATIONS' -Wait"

# 4. VERIFY. `update` reporting success is not evidence that anything changed.
powershell.exe -NoProfile -Command "& \"$GX\" --version"
```

`--version` prints three lines, and all three matter — the CLI version, the
QAIRT runtime, and the **llama.cpp runtime hash**, which is what actually
decides GGUF behaviour:

```text
GenieX CLI Version:     v0.6.1
QAIRT Runtime Version:  2.45
LlamaCPP Runtime Hash:  0eadefe
```

Then **restart the lanes** (`windows/scripts/host/Start-GeniexServers.ps1`)
and **re-check the assumptions your tooling encodes.** A minor release changed
four of them: the output cap, `max_tokens`, tool-call parsing and the prefix cache
(see [§ 1n](#1n-geniex-v061--what-the-update-changed)). The model cache in `%USERPROFILE%\.cache\geniex\models`
survives the update untouched — take `geniex list` before and after if you want
that in writing.

### Inside WSL2 / native Linux ARM64 (optional — CPU only)

```bash
curl -fsSL https://qaihub-public-assets.s3.us-west-2.amazonaws.com/qai-hub-geniex/install.sh | sh
```

No `sudo`; installs to `~/.local/share/geniex` with a launcher in
`~/.local/bin`. Verify the installer's SHA256 sidecar is checked before use
(it is — Qualcomm ships a `.sha256` and the installer verifies it).

### In the Linux ARM64 image

The arm64 wrapper image carries the CPU build at `/usr/local/lib/geniex`, started by `/usr/local/bin/geniex`.
[`install-geniex-cli.sh`](../linux/scripts/06-packaging/install-geniex-cli.sh) installs it from the pinned release,
and it refuses bytes that do not match `GENIEX_LINUX_ARM64_CPU_SHA256` in
[`versions.env`](../linux/scripts/01-core/versions.env). amd64 gets no GenieX.

- The CPU build needs only the image's base libraries. The NPU and GPU build needs the host's Qualcomm drivers,
  which a plain container run does not provide.
- The binary's RUNPATH does not name the prefix, and `libgeniex.so` opens its plugin by name from `llama_cpp/`.
  The launcher puts both directories on `LD_LIBRARY_PATH`.
- The build checks that every shared object resolves and that `geniex --version` names the pinned release.
- No release artifact carries GenieX's `LICENSE` or `NOTICE`. The installer fetches both at the tag, checks them
  against `GENIEX_LICENSE_SHA256` and `GENIEX_NOTICE_SHA256`, and copies them beside the binary and into
  `/usr/local/share/doc/geniex/`.
- It does not check the Compose endpoint or any NPU path. Those need the image built and the hardware.

### On a Windows ARM64 device

[`Install-GeniexCli.ps1`](../windows/scripts/build/Install-GeniexCli.ps1) installs the Windows ARM64 setup on an
arm64 device. It checks the setup against `GENIEX_WINDOWS_ARM64_SETUP_SHA256`, runs it silently into `C:\geniex`,
copies the two texts beside `geniex.exe`, and fails unless `geniex.exe --version` names the pin. It has not run
on a device yet, and the Windows bundle does not stage the setup.

`bump_versions.py` moves the version and all four digests together.

## First-run chipset (headless)

`geniex pull` fails on a fresh install with
`No chipset configured. Please select your chipset first.` and then dies
because the interactive picker needs a TTY. Set the chipset non-interactively:

```bash
geniex config set chipset qualcomm-snapdragon-x-elite
```

Valid ids come from Qualcomm AI Hub's `platform.json` (28 chipsets). On an Oryon Snapdragon X use `qualcomm-snapdragon-x-elite`; other
ids include `qualcomm-snapdragon-8-elite`, `qualcomm-qcs9075`, etc.

## Model management

Pull (prompts for precision — append `:Q4_0` to skip the prompt):

```bash
geniex pull unsloth/Qwen3.8-27B-GGUF:Q4_0
```

### Reuse a model across Windows and WSL2 (no re-download)

GenieX's model cache is a plain directory of GGUF files + a `geniex.json`
manifest. The WSL2 and Windows caches live at:

| Side | Cache path |
|---|---|
| WSL2 / Linux | `~/.cache/geniex/models/<org>/<repo>/` |
| Windows | `C:\Users\<you>\.cache\geniex\models\<org>\<repo>\` |

`/mnt/c` makes the Windows cache writable from WSL2, so a model pulled once
can be copied across **locally** — 16 GB with no bandwidth cost:

```bash
mkdir -p "/mnt/c/Users/<you>/.cache/geniex/models/unsloth/Qwen3.8-27B-GGUF"
cp -a ~/.cache/geniex/models/unsloth/Qwen3.8-27B-GGUF/. \
      "/mnt/c/Users/<you>/.cache/geniex/models/unsloth/Qwen3.8-27B-GGUF/"
```

Verify with `geniex list` on the Windows side.

## Serve from Windows with acceleration

One command starts the recommended fleet (NPU + GPU lanes, correct
`--nctx` and `--keepalive`):

```powershell
pwsh -File windows/scripts/host/Start-GeniexServers.ps1 -Restart
# add -WithHybrid for a third (contending) lane on 18183
```

Equivalent by hand:

```powershell
$gx = "$env:LOCALAPPDATA\GenieX CLI\geniex.exe"
# Lane 1 — NPU, the primary agent endpoint
& $gx serve --compute npu --host 0.0.0.0:18181 --nctx 16384 --keepalive 86400
# Lane 2 — GPU, fully concurrent with lane 1 (separate silicon)
& $gx serve --compute gpu --host 0.0.0.0:18182 --nctx 16384 --keepalive 86400
```

> **`--nctx` and `--keepalive` defaults are both wrong for agent use.**
> `--nctx` defaults to **4096** — smaller than the 8192 this page's opencode
> config used to advertise; overflowing it does not raise an error, the server
> just crawls.
> `--keepalive` defaults to **300 s**, so every five-minute pause in a coding
> session costs a cold reload. Set both explicitly.

- `--compute gpu` → Adreno GPU (OpenCL). **The working accelerated path before
  the NPU driver update** (see below).
- `--compute npu` → Hexagon NPU. **Works after updating the Qualcomm Hexagon NPU
  driver** (see below). With the old Nov-2024/Feb-2025 driver both NPU backends
  failed.
- `--compute hybrid` → **per-tensor NPU scheduler** (device resolves to
  `DeviceID:""` + `ngl != 0`, classified as NPU in the plugin). The HTP runs
  the layers that fit and CPU picks up the rest. It is **not** "GPU+NPU at
  once" — a single model runs on either HTP(+CPU fallback) or GPU, never both
  simultaneously.
- `--compute HTP0,HTP1,...` (with `GGML_HEXAGON_NDEV`) spreads one model across
  **multiple HTP cores**. Only relevant on chipsets with more than one HTP
  (e.g. some QCS platforms); this Snapdragon X (X126100) has a **single** HTP
  (hwinfo: `threads 4, hvx 4, hmx 1, vtcm 8 MB`), so the list degenerates to
  one device here.
- **QAIRT bundles (`ai-hub-models/*`) are NPU-only** — `--compute cpu/gpu`
  on one is coerced back to NPU with a warning.

**Serving multiple accelerators at once:** one `geniex serve` binds one
`--compute` **and serves one request at a time** — there is no batching. A
second request to the same server waits for the first to finish completely
and while a server generates it will not even answer
`/v1/models`. Aggregate throughput therefore only comes from running several
servers, one per accelerator.

- `--host 0.0.0.0:18181` so WSL2 can reach it. The default binds loopback only.

Keep it running in a hidden window. With mirrored networking, WSL2 reaches it
at `127.0.0.1:18181`.

**Port-shadowing trap:** if a WSL-side GenieX server is still listening on
`127.0.0.1:18181`, WSL2's localhost-forwarding shadows that port on the Windows
side and the Windows server fails to bind (`listen tcp 0.0.0.0:18181: Only one
usage ...`). Stop the WSL-side server first (`fuser -k 18181/tcp` inside WSL2).

### SoX (audio support)

`geniex serve` warns `SoX is not installed, some features may not work`. Install
it, then put it on PATH:

```powershell
winget install --id=ChrisBagwell.SoX -e
# find the exe, e.g. ...\WinGet\Packages\ChrisBagwell.SoX_...\sox-14.4.2\sox.exe
[Environment]::SetEnvironmentVariable('Path',
  [Environment]::GetEnvironmentVariable('Path','User').TrimEnd(';') +
  ';<that dir>', 'User')
```

Then restart the server so it inherits the new PATH. The warning is cosmetic for
text chat — SoX only enables audio input.

## Wire the coding agent (opencode)

> **opencode v2.** Use opencode v2 here, as everywhere in this family
> ([install](windows-agentic-loop.md#opencode-v2)). Everything below was measured
> on opencode v1 (1.18.x) and has not been re-measured on v2. That covers the
> `provider` block, the top-level `tools` trim and the preamble. v2's
> config reference names its native key `providers`, and it lists top-level
> `tools` among the legacy agent fields. If v2 rejects or ignores the blocks
> below, port them to those shapes and re-measure the preamble before trusting
> the lane sizing.

**The recommended model is `qualcomm/Qwen3-4B-Instruct-2507:W4A16` on the NPU
lane.** Because it does not emit `<think>`, it reaches a finished answer much sooner
than any GGUF model here; the numbers are in the Measurements section.

### Step 1 — pull the model (once)

The precision must be appended, otherwise the CLI opens an interactive picker
that fails in a non-TTY shell:

```bash
GX="/mnt/c/Users/<you>/AppData/Local/GenieX CLI/geniex.exe"
"$GX" pull qualcomm/Qwen3-4B-Instruct-2507:W4A16 --model-hub aihub
```

~3.0 GiB. Confirm with `"$GX" list` — it should show `W4A16` under PRECISIONS.

### Step 2 — start the server lane

```powershell
pwsh -File windows/scripts/host/Start-GeniexServers.ps1 -Restart
```

This binds the NPU lane on **18181** (and a GPU lane on 18182) with
`--keepalive 86400 --nctx 16384`. Leave it running; with WSL2 mirrored
networking, `127.0.0.1:18181` inside WSL2 *is* the Windows server.

### Step 3 — declare the provider in opencode

opencode has no built-in GenieX provider, so it is registered as a generic
OpenAI-compatible endpoint via `@ai-sdk/openai-compatible`. Edit
`~/.config/opencode/opencode.jsonc`:

```jsonc
{
  "$schema": "https://opencode.ai/config.json",
  "provider": {
    "geniex": {
      "npm": "@ai-sdk/openai-compatible",   // generic OpenAI-compatible driver
      "name": "GenieX (Snapdragon NPU)",     // shown in opencode's model picker
      "options": {
        "baseURL": "http://127.0.0.1:18181/v1",  // note the /v1 suffix
        "apiKey": "geniex"                        // not validated; must be non-empty
      },
      "models": {
        // The key MUST match the id from /v1/models EXACTLY, precision included.
        // HARD 4096 context — compiled into the QAIRT binary; --nctx applies to
        // llama.cpp/GGUF models only, never to a QAIRT bundle.
        // CHAT AND COMPLETION ONLY. opencode's own preamble is larger than the
        // QAIRT context, so agent runs on this lane fail before the model reads the
        // task. For agent work select the GGUF lane below.
        "qualcomm/Qwen3-4B-Instruct-2507:W4A16": {
          "name": "Qwen3 4B Instruct W4A16 (NPU) — chat/completion",
          "limit": { "context": 4096, "output": 2048 }
        }
      }
    },
    "geniex-gpu": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "GenieX (Snapdragon GPU)",
      "options": {
        "baseURL": "http://127.0.0.1:18182/v1",
        "apiKey": "geniex"
      },
      "models": {
        // GGUF lane: --nctx applies here, so the context can be raised.
        // This is the lane to select for agent work — it is the only kind that
        // fits opencode's preamble.
        "unsloth/Qwen3-4B-GGUF:Q4_0": {
          "name": "Qwen3 4B (GPU lane) — agent work",
          "limit": { "context": 16384, "output": 4096 }
        }
      }
    }
  }
}
```

*The CPU lane.* The agent measurements for the GGUF **CPU** lane on 18184 are in the consumer
repositories (see [§ 1n](#1n-geniex-v061--what-the-update-changed)), and their reproduce commands say
`--model geniex-cpu/…`. That provider key has to exist in this file or opencode
resolves nothing — it was used for weeks and never written down. It is a third
block beside the two above, identical in shape:

```jsonc
    "geniex-cpu": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "GenieX (Snapdragon CPU)",
      "options": {
        "baseURL": "http://127.0.0.1:18184/v1",   // 18190 instead, on pre-0.6 builds behind the shim
        "apiKey": "geniex"
      },
      "models": {
        // The agent lane: the strongest GGUF backend on this machine,
        // and the only kind of lane opencode's preamble fits.
        "empero-ai/Qwen3.8-9B-Distill-GGUF:Q4_K_M": {
          "name": "Qwen3.8 9B Distill (CPU lane) — agent work",
          "limit": { "context": 16384, "output": 4096 }
        }
      }
    }
```

Four things that silently break this:

| Pitfall | Consequence |
|---|---|
| Model key ≠ the id in `/v1/models` (dropping `:W4A16`) | opencode sends an unknown model; the server errors or falls back |
| `baseURL` without `/v1` | 404 on every request |
| Empty `apiKey` | The SDK refuses to send; GenieX itself never checks the value |
| `context` > 4096 on the QAIRT model | Overflow returns nothing at all — no error |
| Selecting the QAIRT model for **agent** use | Fails every task before the model reads it — opencode's preamble alone is larger than the whole context |

### Step 4 — select it in opencode

```bash
opencode
# then: /models  →  pick "GenieX (Snapdragon NPU)" → Qwen3 4B Instruct W4A16
```

Pin it as the default for a session with `opencode --model geniex/qualcomm/Qwen3-4B-Instruct-2507:W4A16`
(the form is `<provider-key>/<model-key>`).

### Step 5 — verify before blaming the agent

```bash
curl -s http://127.0.0.1:18181/v1/models   # NPU lane   (primary)
curl -s http://127.0.0.1:18182/v1/models   # GPU lane   (second stream)
curl -s http://127.0.0.1:18183/v1/models   # hybrid lane (opt-in)

# end-to-end, should answer in ~2 tokens
curl -s http://127.0.0.1:18181/v1/chat/completions \
  -H 'Content-Type: application/json' \
  -d '{"model":"qualcomm/Qwen3-4B-Instruct-2507:W4A16",
       "messages":[{"role":"user","content":"Reply with exactly one word: OK"}]}'
```

If that curl works and opencode does not, the fault is in the config block, not
in GenieX.

*Request timing:* the first request after a server start includes the model
load. Set the agent client's request timeout to **≥ 90 s**; afterwards the server
answers immediately. With `--keepalive 86400` the model stays
resident, so the cold load happens once per server start rather than after
every 5-minute pause.

**Budget the 4096 context deliberately.** It is the binding constraint of this
lane, not the speed — and for agent use it is not a budget at all but a wall:
opencode's system prompt plus its ten tool schemas is larger than the whole context, before your task is read. Use this lane for
chat and completion; run agents on a GGUF lane (`--nctx 16384`) or off-box.

## The NPU problem — root cause AND resolution

**Both NPU paths failed on the original driver** (Qualcomm FastRPC 1.0.4175.2700
from 20.11.2024; CDSP `libcdsprpc.dll` 30.0.0140.1000 from 16.02.2025), and
they failed for the **same underlying reason**: the installed Qualcomm
CDSP/FastRPC driver predated the runtimes GenieX bundles (v0.5.0 at the time;
v0.6.0 moved to bundling the QAIRT runtime by default, with `--qairt-lib` as an
override).

| Path | Symptom on the OLD driver | Root cause |
|---|---|---|
| llama.cpp Hexagon backend (GGUF models, `--compute npu`) | `ggml-hex: failed to dlsym dspqueue_create`, then `Device 'HTP0' not found` → `SDKError(Invalid input parameters or handle)` | The bundled llama.cpp `ggml-hexagon` backend dlsyms the **`dspqueue_*`** CDSP API (`dspqueue_create/read/write/export/close`, `dspqueue_read_noblock`, `fastrpc_mmap/munmap`). The old `libcdsprpc.dll` exported only the **legacy FastRPC** API (`remote_handle_open`, `remote_session_control`) — verified per-symbol with `GetProcAddress`. |
| QAIRT / QNN HTP backend (`ai-hub-models/*`, `--compute npu`) | `Exception 0xc00000fd` (**STATUS_STACK_OVERFLOW**) during `geniex_llm_create` | QNN v2.45.0's HTP runtime init stack-overflows against the same old CDSP transport — a different symptom, same stale-driver family. |

### The fix: update the Qualcomm Hexagon NPU driver

1. **Windows Settings → Windows Update → Advanced → Optional updates → Driver
   updates**, or download from Lenovo's support page for this model.
2. Install, **reboot**.
3. Re-run the probe:
   `pwsh -File windows/scripts/diagnostics/Test-GeniexNpuDriver.ps1` — it must
   report the **active** `libcdsprpc.dll` with all `dspqueue_*` symbols **OK**.

On this host the update took `libcdsprpc.dll` **30.0.0140.1000 → 30.0.0220.3000**
and the Hexagon NPU device to driver **30.0.220.3000**. After the reboot the
4B runs on the NPU.

> The Windows DriverStore keeps **stale copies** of old drivers. The probe
> deliberately checks the copy matching the Hexagon NPU device's installed
> driver version, so an old store copy can never produce a false "MISSING".

## Long unattended runs: keep the machine awake first

A multi-hour benchmark makes **no power request**. Windows sees background HTTP
traffic and a busy NPU as an idle system and enters Modern Standby on schedule —
and this host does not reliably come back from it while a GenieX lane holds a
model.

A 27-task run was left unattended, and the
WLAN log shows `sleep, SLPM Exit, display off` cycling once a minute until
03:53, and the machine then had to be powered off by hand. Kernel-Power event
41 with `BugcheckCode 0` and no crash dump — a **hang, not a bluescreen**. The
run, and roughly an hour of measurement, were lost.

The idle timeouts on this host make it easy to hit:

| Power source | Standby after |
|---|---|
| AC | 5 hours |
| **Battery** | **10 minutes** |

Wrap any run longer than a few minutes:

```powershell
# hold it awake for the duration of a run started elsewhere
pwsh -ExecutionPolicy Bypass -File windows/scripts/host/Disable-Sleep.ps1 -Minutes 240

# or run the command under it
pwsh -ExecutionPolicy Bypass -File windows/scripts/host/Disable-Sleep.ps1 -Command "bash run-sweep.sh"
```

**`-ExecutionPolicy Bypass` is not optional from WSL, and leaving it out fails
silently.** This repository lives inside WSL, so Windows sees the script at
`\\wsl.localhost\...` — a UNC path, which it treats as a remote zone and
refuses to run unsigned:

```text
SecurityError: File \\wsl.localhost\...\Disable-Sleep.ps1 cannot be loaded.
The file is not digitally signed.
```

Launched the usual way — `Start-Process pwsh ... -WindowStyle Hidden` — that
error goes to a hidden window nobody reads. The launcher reports success, no
guard is running, and the machine sleeps mid-run exactly as before. This was
hit live, an hour into an unattended agent benchmark. **Verify,
do not assume:**

```powershell
Get-Process pwsh | Select-Object Id, StartTime   # a guard must be listed
```

It uses `SetThreadExecutionState`, which is scoped to that process, so a crash
or Ctrl-C releases the request automatically. Changing the power scheme instead
would survive the run and quietly leave the machine unable to sleep at all —
trading one failure for a worse one.

## Troubleshooting

Every row below was hit live on the host.

| Symptom | Cause | Fix |
|---|---|---|
| `No chipset configured. Please select your chipset first.` then `could not open a new TTY` | Fresh install; the picker needs an interactive TTY, absent from scripts/CI | `geniex config set chipset qualcomm-snapdragon-x-elite` (non-interactive) |
| Windows `geniex serve` exits with `bind: Only one usage of each socket address` | A WSL-side GenieX server on `127.0.0.1:18181` shadows the port through localhost forwarding | Stop the WSL server (`fuser -k 18181/tcp`) |
| `SDKError(Invalid input parameters or handle)` on `--compute npu`; log shows `ggml-hex: failed to dlsym dspqueue_create` and `Device 'HTP0' not found` | Installed Qualcomm CDSP driver's `libcdsprpc.dll` does not export the `dspqueue_create`/`read`/`write`/`export`/`close` symbols the bundled llama.cpp Hexagon backend needs — a stale driver/backend mismatch | **Update the Qualcomm Hexagon NPU driver** (Windows Update optional updates / Lenovo support), reboot, re-run `windows/scripts/diagnostics/Test-GeniexNpuDriver.ps1`. Full analysis: § The NPU problem |
| QAIRT bundle `--compute npu` crashes with `Exception 0xc00000fd` (STACK_OVERFLOW) in native code | QNN HTP runtime init stack-overflows against the old CDSP transport | Same driver update (above) |
| `dspqueue_read failed: 0x00000072` during generation on `--compute npu` | **Model too large for the HTP** (the HTP vmem budget) — a memory limit, not a driver bug | Use a smaller model (the 4B fits) or a different compute. Matches upstream ggml-org/llama.cpp#26123 |
| `--compute hybrid` server accepts the request but never answers (HTTP 000), unlike NPU which crashes fast | 27B Q3_K_XL straddles the HTP budget: the HTP stages what fits, the CPU portion is so large it never finishes in practical time — neither crashes nor completes | The 27B is CPU-only territory on this machine. Do not use hybrid at all — plain `--compute cpu` beats it on every model (9B: 15.2 vs 7.5 tok/s) |
| `CL_OUT_OF_RESOURCES` / `GGML_ASSERT(0) failed` at `ggml-opencl.cpp` on `--compute gpu` | 27B Q4_0 (16 GB) exceeds the Adreno's allocatable unified memory | Pull a smaller quant; the usable window is ≤ ~13 GB |
| `geniex serve` answers on Windows but not from WSL2 via the LAN IP | Windows Firewall (Ethernet on `Public` profile) blocks inbound | Prefer `127.0.0.1` with mirrored networking; otherwise add an inbound allow rule for TCP 18181 (elevated) |
| `geniex pull` needs a TTY on every invocation | Chipset picker re-triggers when no chipset is stored | Set the chipset once (above) |
| GPU server on port 18182 answers `/v1/models`, but a 13 GB model request hangs with HTTP 000 | The Adreno is thrashing in/out of unified memory — the model loads but generation makes no progress (observed on the 27B Q3_K_XL) | Not practical on this machine. Kill the server (`Stop-Process`) — it holds 14+ GB RSS. Stick to NPU models (2B/4B) or the GPU 9B-Distill |
| Agent feels slow even though `tok/s` looks fine | The GGUF Qwen3/Qwen3.8-Distill models are **reasoning** models — many `<think>` tokens before the answer. Decode rate is fine; token *count* is the cost | Switch to `qualcomm/Qwen3-4B-Instruct-2507:W4A16` (no thinking, 19.5 tok/s) — ~6x faster to a finished answer |
| QAIRT bundle returns nothing on a long prompt, though `--nctx` is large | QAIRT bundles carry a **hard-compiled context** (4096 here). `--nctx` is llama.cpp-only and does not raise it | Keep QAIRT requests under 4096 tokens; use a GGUF lane for long context |
| NPU lane dies mid-session (connection reset, process gone) | A GGUF was requested after a QAIRT bundle on the same lane — reproducible crash | Keep the NPU lane QAIRT-only; serve GGUFs from the CPU lane |
| Model answers with whitespace, punctuation, or random multilingual tokens | The GGUF is **i-quant** based (`IQ3_*`, `IQ2_*`, `IQ1_*`) — broken in this GenieX build, on every model and both lanes. Not a quality issue | Use a non-i-quant file: `Q4_0`, `Q4_K_M`, or a plain `Q3_K_M`. See [§ 1n, i-quants below 4 bits](#i-quants-below-4-bits) |
| Every prompt after a short break stalls for a cold reload | `--keepalive` default 300 s unloaded the model | Start servers with `--keepalive 86400` (the launcher does) |
| A long prompt never returns; server stops answering `/v1/models` too | Prompt exceeded `--nctx` (default 4096). It does not error, it crawls; and a busy server serves nothing else, because there is no batching | Start with `--nctx 16384`; keep agent context lean (prefill is ~190 tok/s) |
| Second concurrent request waits for the whole first answer | One `geniex serve` has no batching — strictly one request at a time | Run a second lane (`--compute gpu` on 18182). NPU+GPU cost each other only a little |
| Starting the hybrid lane slowed the NPU lane down | `hybrid` is NPU+CPU and contends for the single HTP | Run NPU+GPU only, unless you genuinely need a third stream |

## Making room: WSL2 RAM tuning (so the Windows host can fit bigger models)

GenieX runs on the **Windows host**, and WSL2's default config can hoard most of
the machine's RAM as a *guest* memory cap + page cache, starving the host that
actually loads the models. Without a cap, `.wslconfig` lets WSL2 take most of the host's RAM. Cap WSL2 so that Windows
keeps the memory the models need: the 27B Q3_K_XL ran out of GPU memory as soon as it was pulled.

### 1. Cap WSL2 and return unused memory (`C:\Users\<you>\.wslconfig`)

```ini
[wsl2]
networkingMode=Mirrored
memory=10GB            # pick what the agent inside WSL needs (VS Code server, opencode); NOT the model RAM
autoMemoryReclaim=gradual
swap=4GB
```

`autoMemoryReclaim` (Win11 22H2+) returns WSL's freed page cache to Windows
automatically. Apply with `wsl --shutdown` from a Windows shell, then restart
WSL.

### 2. Clear orphaned containers and services inside WSL

A rootful `containerd.service` can leave orphaned containers running for weeks
(Elasticsearch + Collabora/LibreOffice alone can hold gigabytes; both were not
listening on any port). From an **elevated** WSL shell:

```bash
sudo systemctl stop containerd && sudo pkill -9 -f coolwsd; sudo pkill -9 -f elasticsearch; sudo systemctl disable containerd
sudo pkill -9 -f 'clamd|freshclam'; sudo pkill -9 -f '^postgres|/postgres '
```

Check before/after with `free -h` and `ss -tlnp` (nothing of the stopped
services should listen). Keep the containers you actually use.

## References

- **GenieX repository**: <https://github.com/qualcomm/GenieX>
- **GenieX docs — local server**: <https://geniex.aihub.qualcomm.com/en/run/cli/local-server>
- **GenieX docs — Linux install**: <https://geniex.aihub.qualcomm.com/en/run/linux/install>
- **GenieX releases (Windows ARM64 installer)**: <https://github.com/qualcomm/GenieX/releases>
- **Models / precisions**: <https://geniex.aihub.qualcomm.com/en/models/supported>
