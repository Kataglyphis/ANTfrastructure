#!/usr/bin/env python3
"""Report what an Intel GPU and NPU expose to this host or image, and grade it: docs/linux-accelerator-images.md#the-intel-probe."""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile
from collections.abc import Callable, Iterable
from pathlib import Path
from typing import Any

INTEL = "0x8086"
TIMEOUT = 60
Facts = dict[str, Any]


def run(argv: list[str], timeout: int = TIMEOUT) -> tuple[int, str]:
    """Run argv with a timeout; a missing tool is 127 and a hang 124, never an exception."""
    if shutil.which(argv[0]) is None:
        return 127, f"{argv[0]} not found"
    try:
        done = subprocess.run(argv, capture_output=True, text=True, timeout=timeout, check=False)
    except subprocess.TimeoutExpired:
        return 124, f"timed out after {timeout}s"
    except OSError as exc:
        return 126, str(exc)
    return done.returncode, done.stdout + done.stderr


def _read(path: Path) -> str:
    try:
        return path.read_text().strip()
    except OSError:
        return ""


def _node(path: Path, kind: str, sysfs: Path) -> dict[str, str]:
    """One device node: its mode, and the PCI vendor and kernel driver sysfs names for it."""
    mode = f"{stat.S_IMODE(path.stat().st_mode):04o}" if path.exists() else "absent"
    device = sysfs / path.name / "device"
    driver = device / "driver"
    return {"path": str(path), "kind": kind, "mode": mode, "vendor": _read(device / "vendor") or "unknown",
            "driver": driver.resolve().name if driver.exists() else "unknown"}


def collect_nodes(dev: Path = Path("/dev")) -> list[dict[str, str]]:
    """Every DRM card and render node and every accel (NPU) node."""
    nodes = [_node(p, "render" if p.name.startswith("renderD") else "card", Path("/sys/class/drm"))
             for p in sorted((dev / "dri").glob("*")) if p.name.startswith(("card", "renderD"))]
    nodes += [_node(p, "accel", Path("/sys/class/accel")) for p in sorted((dev / "accel").glob("accel*"))]
    return nodes


def parse_vulkan_summary(text: str) -> list[dict[str, str]]:
    """The GPUn blocks of `vulkaninfo --summary`."""
    devices: list[dict[str, str]] = []
    for line in text.splitlines():
        if re.match(r"^GPU\d+:\s*$", line.strip()):
            devices.append({})
            continue
        found = re.match(r"^\s+(vendorID|deviceName|driverName|deviceType)\s*=\s*(.+?)\s*$", line)
        if found and devices:
            devices[-1][found.group(1)] = found.group(2)
    return [{"vendor": d.get("vendorID", "unknown").lower(), "name": d.get("deviceName", ""),
             "driver": d.get("driverName", ""), "type": d.get("deviceType", "")} for d in devices]


def collect_vulkan() -> list[dict[str, str]] | None:
    """None when vulkaninfo is absent or fails, else the listed devices."""
    rc, out = run(["vulkaninfo", "--summary"])
    return parse_vulkan_summary(out) if rc == 0 else None


def parse_vainfo(text: str) -> dict[str, Any]:
    """The driver vainfo names and how many profiles it can encode."""
    driver = re.search(r"Driver version:\s*(.+)", text)
    encodes = {m.group(1) for m in re.finditer(r"(VAProfile\w+)\s*:\s*VAEntrypointEnc", text)}
    return {"driver": driver.group(1).strip() if driver else "unknown", "encode_profiles": len(encodes)}


def encode_argv(node: str) -> list[str]:
    """A short H.264 VA-API encode on one render node, to nowhere."""
    return ["ffmpeg", "-hide_banner", "-loglevel", "error", "-init_hw_device", f"vaapi=va:{node}",
            "-filter_hw_device", "va", "-f", "lavfi", "-i", "testsrc=size=320x240:rate=30", "-frames:v", "10",
            "-vf", "format=nv12,hwupload", "-c:v", "h264_vaapi", "-f", "null", "-"]


def _verdict_of(rc: int) -> str:
    return {0: "PASS", 127: "SKIP", 124: "TIMEOUT"}.get(rc, "FAIL")


def collect_vaapi(nodes: Iterable[dict[str, str]]) -> list[dict[str, Any]]:
    """Per render node: vainfo's driver and encode profiles, and whether FFmpeg encodes on it."""
    results = []
    for node in (n for n in nodes if n["kind"] == "render"):
        rc, out = run(["vainfo", "--display", "drm", "--device", node["path"]])
        info = parse_vainfo(out) if rc == 0 else {"driver": "absent" if rc == 127 else "error", "encode_profiles": 0}
        erc, eout = run(encode_argv(node["path"]))
        results.append({"node": node["path"], "vendor": node["vendor"], **info, "encode": _verdict_of(erc),
                        "detail": eout.strip().splitlines()[-1] if erc and eout.strip() else ""})
    return results


def parse_gst_elements(rc: int, text: str) -> int | None:
    """Elements a GStreamer plugin registers: None without gst-inspect, 0 for a missing or empty plugin."""
    if rc == 127:
        return None
    found = re.search(r"\+--\s+(\d+)\s+elements?", text)
    return int(found.group(1)) if rc == 0 and found else 0


def collect_gst() -> dict[str, int | None]:
    return {name: parse_gst_elements(*run(["gst-inspect-1.0", name])) for name in ("va", "qsv")}


OPENCV_CHILD = r"""
import json
try:
    import cv2
except Exception as exc:
    print(json.dumps({"status": "ABSENT", "detail": repr(exc)})); raise SystemExit
fact = {"status": "PASS" if cv2.ocl.haveOpenCL() else "ABSENT", "have": bool(cv2.ocl.haveOpenCL())}
if fact["have"]:
    cv2.ocl.setUseOpenCL(True)
    dev = cv2.ocl.Device.getDefault()
    fact.update(vendor=dev.vendorName(), device=dev.name())
    try:
        cv2.blur(cv2.UMat(64, 64, cv2.CV_8UC1), (3, 3)).get()
        fact["tapi"] = "PASS"
    except Exception as exc:
        fact.update(tapi="FAIL", detail=repr(exc))
print(json.dumps(fact))
"""


def child_json(python: str, code: str, *args: str) -> dict[str, Any]:
    """A child interpreter's last JSON line, isolated so an import crash or hang is a fact, not our failure."""
    rc, out = run([python, "-I", "-c", code, *args], timeout=180)
    lines = [ln for ln in out.splitlines() if ln.startswith("{")]
    if not lines:
        return {"status": {127: "ABSENT", 124: "TIMEOUT"}.get(rc, "ERROR"), "detail": out.strip()[-300:]}
    try:
        return json.loads(lines[-1])
    except json.JSONDecodeError:
        return {"status": "ERROR", "detail": lines[-1][:300]}


def _varint(value: int) -> bytes:
    out = bytearray()
    while True:
        byte, value = value & 0x7F, value >> 7
        out.append(byte | (0x80 if value else 0))
        if not value:
            return bytes(out)


def _field(number: int, payload: bytes | int) -> bytes:
    """One protobuf field: a varint for an int, length-delimited bytes otherwise."""
    if isinstance(payload, int):
        return _varint(number << 3) + _varint(payload)
    return _varint(number << 3 | 2) + _varint(len(payload)) + payload


def _value_info(name: str) -> bytes:
    shape = _field(1, _field(1, 1)) + _field(1, _field(1, 4))
    tensor = _field(1, 1) + _field(2, shape)
    return _field(1, name.encode()) + _field(2, _field(1, tensor))


def tiny_model() -> bytes:
    """Y = X + X over float[1,4], opset 13, encoded by hand so no `onnx` module is needed."""
    node = _field(1, b"X") + _field(1, b"X") + _field(2, b"Y") + _field(4, b"Add")
    graph = _field(1, node) + _field(2, b"probe") + _field(11, _value_info("X")) + _field(12, _value_info("Y"))
    return _field(1, 8) + _field(8, _field(1, b"") + _field(2, 13)) + _field(7, graph)


ORT_CHILD = r"""
import json, os, sys
model, plugin = sys.argv[1], sys.argv[2]
try:
    import numpy as np, onnxruntime as ort
except Exception as exc:
    print(json.dumps({"status": "ABSENT", "detail": repr(exc)})); raise SystemExit
out = {"status": "PASS", "version": ort.__version__, "available": ort.get_available_providers(), "eps": [], "devices": []}

def used(so):
    so.enable_profiling = True
    so.profile_file_prefix = os.path.join(os.path.dirname(model), "ort-profile")
    return so

def ran(sess):
    sess.run(None, {"X": np.ones((1, 4), dtype=np.float32)})
    with open(sess.end_profiling()) as f:
        events = json.load(f)
    return sorted({e.get("args", {}).get("provider") for e in events if e.get("cat") == "Node"} - {None})

def attempt(label, make):
    try:
        sess = make()
        out["eps"].append({"ep": label, "registered": sess.get_providers(), "used": ran(sess)})
    except Exception as exc:
        out["eps"].append({"ep": label, "error": repr(exc)[:300]})

for ep in ("CPUExecutionProvider", "DnnlExecutionProvider", "WebGpuExecutionProvider"):
    if ep == "CPUExecutionProvider" or ep in out["available"]:
        attempt(ep, lambda ep=ep: ort.InferenceSession(model, used(ort.SessionOptions()), providers=[ep, "CPUExecutionProvider"]))
if plugin and os.path.exists(plugin):
    try:
        ort.register_execution_provider_library("OpenVINOExecutionProvider", plugin)
    except Exception as exc:
        out["plugin_error"] = repr(exc)[:300]
    for dev in [d for d in getattr(ort, "get_ep_devices", lambda: [])() if d.ep_name == "OpenVINOExecutionProvider"]:
        hw = dev.device
        kind = str(getattr(hw, "type", "")).rsplit(".", 1)[-1]
        out["devices"].append({"ep": dev.ep_name, "type": kind, "vendor_id": f"0x{getattr(hw, 'vendor_id', 0):04x}"})
        def make(dev=dev):
            so = used(ort.SessionOptions())
            so.add_provider_for_devices([dev], {})
            return ort.InferenceSession(model, so)
        attempt("OpenVINOExecutionProvider:" + kind, make)
print(json.dumps(out))
"""


def collect_ort(python: str, plugin: str) -> dict[str, Any]:
    """The providers an explicit session lists and the ones its profile says ran the node."""
    with tempfile.TemporaryDirectory(prefix="intel-probe-") as work:
        model = Path(work, "add.onnx")
        model.write_bytes(tiny_model())
        return child_json(python, ORT_CHILD, str(model), plugin)


def default_plugin() -> str:
    root = os.environ.get("ORT_OPENVINO_EP_ROOT", "")
    return str(Path(root, "lib", "libonnxruntime_providers_openvino_plugin.so")) if root else ""


def collect(python: str, plugin: str) -> Facts:
    nodes = collect_nodes()
    return {"nodes": nodes, "vulkan": collect_vulkan(), "vaapi": collect_vaapi(nodes), "gst": collect_gst(),
            "opencl": child_json(python, OPENCV_CHILD), "ort": collect_ort(python, plugin)}


def ep_verdict(ep: dict[str, Any]) -> str:
    """PASS when the requested provider ran the node; the CPU provider standing in is a FALLBACK."""
    if "error" in ep:
        return "ERROR"
    wanted = ep["ep"].split(":", 1)[0]
    return "PASS" if wanted in ep.get("used", []) else "FALLBACK"


def fact_lines(facts: Facts) -> list[str]:
    """One KEY<TAB>value... line per fact."""
    lines = [f"NODE\t{n['path']}\tkind={n['kind']}\tmode={n['mode']}\tvendor={n['vendor']}\tdriver={n['driver']}"
             for n in facts["nodes"]] or ["NODE\tABSENT"]
    vulkan = facts["vulkan"]
    lines += ["VULKAN\tABSENT"] if vulkan is None else [
        f"VULKAN\t{d['vendor']}\t{d['type']}\t{d['driver']}\t{d['name']}" for d in vulkan] or ["VULKAN\tNONE"]
    lines += [f"VAAPI\t{v['node']}\tvendor={v['vendor']}\tdriver={v['driver']}\tencode_profiles={v['encode_profiles']}"
              f"\tencode={v['encode']}" + (f"\tdetail={v['detail']}" if v["detail"] else "") for v in facts["vaapi"]]
    lines += [f"GST\t{name}\t{'ABSENT' if count is None else count}" for name, count in facts["gst"].items()]
    lines.append("OPENCL\t" + "\t".join(f"{k}={v}" for k, v in facts["opencl"].items()))
    return lines + ort_lines(facts["ort"])


def ort_lines(ort: dict[str, Any]) -> list[str]:
    if ort.get("status") != "PASS":
        return [f"ORT\t{ort.get('status', 'ERROR')}\t{ort.get('detail', '')}"]
    lines = [f"ORT\tversion={ort['version']}\tavailable={','.join(ort['available'])}"]
    lines += [f"ORT_DEVICE\t{d['ep']}\t{d['type']}\t{d['vendor_id']}" for d in ort.get("devices", [])]
    for ep in ort["eps"]:
        detail = ep.get("error") or f"used={','.join(ep['used'])}"
        lines.append(f"ORT_EP\t{ep['ep']}\t{ep_verdict(ep)}\t{detail}")
    return lines


def intel_problems(facts: Facts) -> list[str]:
    """What keeps this from being an Intel baseline: a VA-API encode on an Intel render node, Quick Sync elements, an Intel Vulkan device."""
    problems = []
    if not any(v["vendor"] == INTEL and v["encode"] == "PASS" for v in facts["vaapi"]):
        problems.append("no Intel render node encodes H.264 through VA-API")
    if not facts["gst"].get("qsv"):
        problems.append("GStreamer's qsv plugin registers no elements")
    if not any(d["vendor"] == INTEL for d in facts["vulkan"] or []):
        problems.append("no Intel Vulkan device is listed")
    return problems


def verdict(facts: Facts, expect: str | None) -> tuple[int, list[str]]:
    """Report mode always passes; --expect intel fails on every missing piece of the baseline."""
    if expect != "intel":
        return 0, ["VERDICT\tREPORT"]
    problems = intel_problems(facts)
    return (1 if problems else 0), [f"PROBLEM\t{p}" for p in problems] + [f"VERDICT\t{'FAIL' if problems else 'PASS'}\tintel"]


def main(argv: list[str] | None = None, gather: Callable[[str, str], Facts] = collect) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--expect", choices=["intel"], help="fail unless the Intel baseline holds")
    parser.add_argument("--facts", type=Path, help="grade recorded facts instead of probing")
    parser.add_argument("--record", type=Path, help="write the probed facts as JSON")
    parser.add_argument("--python", default=sys.executable, help="interpreter for the OpenCV and ORT probes")
    parser.add_argument("--openvino-plugin", default=default_plugin(), help="the OpenVINO plugin EP module")
    args = parser.parse_args(argv)
    facts = json.loads(args.facts.read_text()) if args.facts else gather(args.python, args.openvino_plugin)
    if args.record:
        args.record.write_text(json.dumps(facts, indent=1) + "\n")
    code, tail = verdict(facts, args.expect)
    print("\n".join(fact_lines(facts) + tail))
    return code


if __name__ == "__main__":
    sys.exit(main())
