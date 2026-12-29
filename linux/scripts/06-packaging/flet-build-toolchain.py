#!/usr/bin/env python3
# Copyright (c) 2026 Kataglyphis
# SPDX-License-Identifier: MIT
"""patch-template|python-*|pyo3-config|apk-abis: Flet's Android build on the image's Flutter and SDK. See docs/consumer-image-contract.md#flet-builds-android-apks-offline"""

import argparse
import io
import json
import re
import sys
import tarfile
import zipfile
from collections.abc import Sequence
from pathlib import Path
from typing import Any

GRADLE_UTILS = "packages/flutter_tools/lib/src/android/gradle_utils.dart"


def say(msg: str) -> None:
    print(f"[flet-build] {msg}", flush=True)


def flutter_template_versions(flutter_root: Path) -> dict[str, str]:
    """The AGP, KGP and Gradle that this Flutter's own `flutter create` writes."""
    text = (flutter_root / GRADLE_UTILS).read_text(encoding="utf-8")
    found: dict[str, str] = {}
    for key, const in (("agp", "templateAndroidGradlePluginVersion"), ("kgp", "templateKotlinGradlePluginVersion"),
                       ("gradle", "templateDefaultGradleVersion")):
        m = re.search(rf"const (?:String )?{const} = '([0-9][^']*)'", text)
        if not m:
            sys.exit(f"[flet-build] ERROR: {flutter_root / GRADLE_UTILS} defines no {const}")
        found[key] = m.group(1)
    return found


def sdk_pin_block(compile_sdk: str, build_tools: str, ndk: str, cmake: str) -> str:
    """Every Android subproject on the image's SDK parts, above evaluationDependsOn so plugins get it too."""
    return (
        "subprojects {\n"
        "    afterEvaluate {\n"
        '        extensions.findByName("android")?.let { ext ->\n'
        "            val android = ext as com.android.build.gradle.BaseExtension\n"
        f"            android.compileSdkVersion({compile_sdk})\n"
        f'            android.buildToolsVersion = "{build_tools}"\n'
        f'            android.ndkVersion = "{ndk}"\n'
        "            if (android.externalNativeBuild.cmake.path != null) {\n"
        f'                android.externalNativeBuild.cmake.version = "{cmake}"\n'
        "            }\n"
        "        }\n"
        "    }\n"
        "}\n"
        "subprojects {\n"
        '    project.evaluationDependsOn(":app")'
    )


def template_rules(versions: dict[str, str], pin_block: str) -> dict[str, list[tuple[str, str]]]:
    """Path suffix in the template zip -> (pattern, replacement) pairs, each of which must match once."""
    return {
        "/android/settings.gradle.kts": [
            (r'(id\("com\.android\.application"\) version ")[^"]+', rf"\g<1>{versions['agp']}"),
            (r'(id\("org\.jetbrains\.kotlin\.android"\) version ")[^"]+', rf"\g<1>{versions['kgp']}"),
        ],
        "/android/build.gradle.kts": [
            (r'subprojects \{\n    project\.evaluationDependsOn\(":app"\)', pin_block.replace("\\", "\\\\")),
        ],
        "/android/gradle/wrapper/gradle-wrapper.properties": [
            (r"(gradle-)[0-9][0-9.]*(-(?:all|bin)\.zip)", rf"\g<1>{versions['gradle']}\g<2>"),
        ],
    }


def apply_rules(name: str, text: str, rules: list[tuple[str, str]]) -> tuple[str, str]:
    """The text with every rule applied, and the error of the first one that did not match exactly once."""
    for pattern, repl in rules:
        text, n = re.subn(pattern, repl, text)
        if n != 1:
            return text, f"{name} matched /{pattern}/ {n} times, want 1"
    return text, ""


def rewrite_members(zin: zipfile.ZipFile, zout: zipfile.ZipFile, rules: dict[str, list[tuple[str, str]]]) -> str:
    """Copy every member, rewriting the ruled ones; the first rule that misses, or a file no member had, is the error."""
    done: set[str] = set()
    for info in zin.infolist():
        data = zin.read(info)
        suffix = next((s for s in rules if info.filename.endswith(s)), None)
        if suffix is not None:
            text, error = apply_rules(info.filename, data.decode("utf-8"), rules[suffix])
            if error:
                return error
            data = text.encode("utf-8")
            done.add(suffix)
        zout.writestr(info, data)
    missing = sorted(set(rules) - done)
    return f"the template has no {', '.join(missing)}" if missing else ""


def patch_template(args: argparse.Namespace) -> None:
    versions = flutter_template_versions(Path(args.flutter_root))
    rules = template_rules(versions, sdk_pin_block(args.compile_sdk, args.build_tools, args.ndk, args.cmake))
    dst = Path(args.dst)
    tmp = dst.with_name(dst.name + ".partial")
    with zipfile.ZipFile(args.src) as zin, zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        error = rewrite_members(zin, zout, rules)
    if error:
        tmp.unlink()
        sys.exit(f"[flet-build] ERROR: {error}")
    tmp.replace(dst)
    say(f"template on AGP {versions['agp']}, KGP {versions['kgp']}, Gradle {versions['gradle']}, NDK {args.ndk}")


def python_manifest(args: argparse.Namespace) -> None:
    """Flet's release manifest with a row for our own Python, which becomes the default."""
    manifest = json.loads(Path(args.src).read_text(encoding="utf-8"))
    rows = manifest["pythons"]
    minor = args.python.rpartition(".")[0]
    if minor in rows:
        say(f"NOTE: Flet publishes Python {minor} for Android now, so our own build can go")
    # The fields copied from Flet's default row name web and desktop downloads, which an APK build never reads.
    rows[minor] = {**rows[manifest["default_python_version"]], "full_version": args.python, "android_abis": args.abi,
                   "prerelease": False}
    manifest["default_python_version"] = minor
    Path(args.dst).write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    say(f"manifest {args.dst} names Python {args.python} for {', '.join(args.abi)}")


def dart_row(minor: str, row: dict[str, Any]) -> str:
    """One PythonRelease entry, as serious_python's gen_version_tables writes it."""
    abis = ", ".join(f'"{abi}"' for abi in row["android_abis"])
    return (f'  "{minor}": PythonRelease(\n'
            f'    standaloneVersion: "{row["full_version"]}",\n'
            f'    standaloneReleaseDate: "{row["standalone_release_date"]}",\n'
            f'    pyodideVersion: "{row["pyodide_version"]}",\n'
            f'    pyodidePlatformTag: "{row["pyodide_platform_tag"]}",\n'
            f"    androidAbis: [{abis}],\n"
            f"    prerelease: {str(row['prerelease']).lower()},\n"
            "  ),\n")


def python_tables(args: argparse.Namespace) -> None:
    """The manifest's default Python in the two tables that serious_python's packages carry; a second run changes nothing."""
    manifest = json.loads(Path(args.manifest).read_text(encoding="utf-8"))
    minor = manifest["default_python_version"]
    row = manifest["pythons"][minor]
    hosted = Path(args.pub_cache) / "hosted/pub.dev"
    key = re.escape(minor)
    tables = {
        hosted / f"serious_python-{args.version}/lib/src/python_versions.dart": (
            rf'(?ms)^  "{key}": PythonRelease\(\n.*?^  \),\n',
            [(r'(const defaultPythonVersion = ")[^"]+', rf"\g<1>{minor}"), (r"(?m)^\};$", dart_row(minor, row) + "};")]),
        hosted / f"serious_python_android-{args.version}/android/python_versions.properties": (
            rf"(?m)^{key}\.(?:full_version|android_abis)=.*\n",
            [(r"(?m)^(default_python_version=).*$", rf"\g<1>{minor}"),
             (r"(?s)\A(.*?)\n*\Z", rf"\g<1>\n{minor}.full_version={row['full_version']}\n{minor}.android_abis={','.join(row['android_abis'])}\n")]),
    }
    for path, (own_row, rules) in tables.items():
        if not path.is_file():
            sys.exit(f"[flet-build] ERROR: no {path}")
        text, error = apply_rules(str(path), re.sub(own_row, "", path.read_text(encoding="utf-8")), rules)
        if error:
            sys.exit(f"[flet-build] ERROR: {error}")
        path.write_text(text, encoding="utf-8")
    say(f"serious_python {args.version} packs Python {row['full_version']}")


def python_dist(args: argparse.Namespace) -> None:
    """The packed CPython carries its libraries and every extension module that its build may drop without failing."""
    with tarfile.open(args.tarball) as tar:
        members = {m.name.removeprefix("./"): m for m in tar.getmembers()}
        bundle = members.get("libpythonbundle.so")
        data = tar.extractfile(bundle) if bundle else None
        inside = zipfile.ZipFile(io.BytesIO(data.read())).namelist() if data else []
    libraries = [f"libpython{args.python}.so", "libcrypto_python.so", "libssl_python.so", "libsqlite3_python.so"]
    missing = [lib for lib in libraries if lib not in members]
    missing += [mod for mod in args.module if not any(name.startswith(f"modules/{mod}.") for name in inside)]
    if missing:
        sys.exit(f"[flet-build] ERROR: {args.tarball} lacks {', '.join(missing)}")
    say(f"{Path(args.tarball).name} carries {', '.join(args.module)}")


def pyo3_config(args: argparse.Namespace) -> None:
    lib = Path(args.lib_dir) / f"libpython{args.python}.so"
    if not lib.is_file():
        sys.exit(f"[flet-build] ERROR: no {lib}; PyO3 would have nothing to link")
    lines = ("implementation=CPython", f"version={args.python}", "shared=true", "abi3=false",
             f"lib_name=python{args.python}", f"lib_dir={lib.parent}", "pointer_width=64", "build_flags=",
             "suppress_build_script_link_lines=false")
    Path(args.out).write_text("\n".join(lines) + "\n", encoding="utf-8")
    say(f"PyO3 config {args.out} links {lib}")


def apk_abis(args: argparse.Namespace) -> None:
    with zipfile.ZipFile(args.apk) as apk:
        names = set(apk.namelist())
    want = ("libflutter.so", f"libpython{args.python}.so", "libdart_bridge.so")
    missing = [f"lib/{abi}/{so}" for abi in args.abi for so in want if f"lib/{abi}/{so}" not in names]
    if missing:
        sys.exit(f"[flet-build] ERROR: {args.apk} lacks {', '.join(missing)}")
    say(f"{Path(args.apk).name} carries {', '.join(want)} for {', '.join(args.abi)}")


def main(argv: Sequence[str]) -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("patch-template")
    for name in ("src", "dst", "flutter-root", "ndk", "build-tools", "compile-sdk", "cmake"):
        p.add_argument(f"--{name}", required=True)
    p.set_defaults(fn=patch_template)
    p = sub.add_parser("python-manifest")
    for name in ("src", "dst", "python"):
        p.add_argument(f"--{name}", required=True)
    p.add_argument("--abi", action="append", required=True)
    p.set_defaults(fn=python_manifest)
    p = sub.add_parser("python-tables")
    for name in ("manifest", "pub-cache", "version"):
        p.add_argument(f"--{name}", required=True)
    p.set_defaults(fn=python_tables)
    p = sub.add_parser("python-dist")
    for name in ("tarball", "python"):
        p.add_argument(f"--{name}", required=True)
    p.add_argument("--module", action="append", required=True)
    p.set_defaults(fn=python_dist)
    p = sub.add_parser("pyo3-config")
    for name in ("lib-dir", "python", "out"):
        p.add_argument(f"--{name}", required=True)
    p.set_defaults(fn=pyo3_config)
    p = sub.add_parser("apk-abis")
    p.add_argument("--apk", required=True)
    p.add_argument("--python", required=True)
    p.add_argument("--abi", action="append", required=True)
    p.set_defaults(fn=apk_abis)
    args = parser.parse_args(argv)
    args.fn(args)


if __name__ == "__main__":
    main(sys.argv[1:])
