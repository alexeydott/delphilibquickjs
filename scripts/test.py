#!/usr/bin/env python3
"""Builds the engine objects and runs the Delphi test suites.

End-to-end check of the binding, standard library only:

    .venv/Scripts/python scripts/test.py              # four default suites
    .venv/Scripts/python scripts/test.py -a win64     # one target
    .venv/Scripts/python scripts/test.py --skip-build # reuse lib/
    .venv/Scripts/python scripts/test.py -k smoke     # one suite
    .venv/Scripts/python scripts/test.py -a linux64   # compile on Windows, run in WSL

Steps: scripts/build.py (static objects into lib/), then for every target
architecture compile and run

  * tests/smoke/qjs_smoke.dpr   - console smoke test, no framework
  * tests/dunitx/qjs_tests.dpr  - DUnitX fixtures over the public API
  * tests/heap/qjs_heap.dpr     - live heap checks in a separate process
  * tests/fuzz/qjs_fuzz.dpr     - seeded API and guarded allocation checks
  * tests/storage/qjs_storage.dpr - optional DyBase and debugger integration
    (run scripts/build_storage.py first and select storage with -k)

Executables and .dcu files go to build/test/<arch>/, so the source tree
stays clean.  The exit status is 0 only when every suite passed.

For Linux64, set QJS_DCCLINUX64 if Delphi is outside the usual locations.
QJS_LINUX_LIBPATH supplies semicolon-separated Linux SDK library directories
on Windows. QJS_LINUX_SYSROOT and QJS_WSL_DISTRO may select an SDK root and
WSL distribution.
"""

from __future__ import annotations

import argparse
import glob
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

from check_xmldoc import BINDING_UNITS, check as check_xmldoc

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build"
OUTROOT = BUILD / "test"

DCC_ENV = {"win32": "QJS_DCC32", "win64": "QJS_DCC64",
           "linux64": "QJS_DCCLINUX64"}
DCC_ROOTS = [
    r"D:\Embarcadero RAD Studio\*\bin",
    r"C:\Program Files (x86)\Embarcadero\Studio\*\bin",
    r"C:\Program Files\Embarcadero\Studio\*\bin",
]
DCC_NAMES = {"win32": "dcc32.exe", "win64": "dcc64.exe",
             "linux64": "dcclinux64.exe"}
STORAGE_NAMES = {"win32": "dybase.dll", "win64": "dybase.dll",
                 "linux64": "libdybase.so"}

SUITES = {
    "storage": ROOT / "tests" / "storage" / "qjs_storage.dpr",
    "fuzz": ROOT / "tests" / "fuzz" / "qjs_fuzz.dpr",
    "heap": ROOT / "tests" / "heap" / "qjs_heap.dpr",
    "smoke": ROOT / "tests" / "smoke" / "qjs_smoke.dpr",
    "dunitx": ROOT / "tests" / "dunitx" / "qjs_tests.dpr",
}

DUNITX_SUMMARY = re.compile(
    r"(\d+) run, (\d+) passed, (\d+) failed, (\d+) ignored")
DUNITX_ERRORED = re.compile(r"Tests Errored\s*:\s*(\d+)")


def die(message: str) -> "NoReturn":
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


def find_dcc(arch: str) -> Path:
    env = os.environ.get(DCC_ENV[arch])
    if env:
        path = Path(env)
        if not path.is_file():
            die(f"{DCC_ENV[arch]} points to a missing file: {path}")
        return path.resolve()
    name = DCC_NAMES[arch]
    found = None
    for pattern in DCC_ROOTS:
        matches = sorted(glob.glob(str(Path(pattern) / name)))
        if matches:
            found = matches[-1]  # newest Studio version sorts last
    if not found:
        die(f"{name} not found; set {DCC_ENV[arch]} to its full path")
    return Path(found)


def run(cmd: list[str], cwd: Path | None = None) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, cwd=str(cwd) if cwd else None,
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          text=True, encoding="utf-8", errors="replace")


def wsl_command(cwd: Path, *command: str) -> list[str]:
    wsl = shutil.which("wsl.exe")
    if not wsl:
        die("wsl.exe not found; Linux64 tests run under WSL")
    cmd = [wsl]
    distro = os.environ.get("QJS_WSL_DISTRO")
    if distro:
        cmd += ["--distribution", distro]
    return cmd + ["--cd", str(cwd), "--exec", *command]


def build_engine(args: argparse.Namespace, archs: list[str], *, linux: bool,
                 cc: str | None) -> bool:
    build_args = ["-a", ",".join(archs), "-j", str(args.jobs)]
    if cc:
        build_args += ["--cc", cc]
    if args.verbose:
        build_args.append("-v")
    script = "scripts/build.py"
    print(f"==> engine: {script} {' '.join(build_args)}")
    if linux:
        cmd = wsl_command(ROOT, "python3", script, *build_args)
    else:
        cmd = [sys.executable, script, *build_args]
    result = run(cmd, cwd=ROOT)
    if result.returncode != 0:
        print(result.stdout.rstrip())
        print("engine build FAILED")
        return False
    last = [ln for ln in result.stdout.splitlines() if ln.strip()]
    print(result.stdout.rstrip() if args.verbose else
          (last[-1] if last else "ok"))
    return True


def compile_project(arch: str, dcc: Path, dpr: Path, outdir: Path) -> bool:
    outdir.mkdir(parents=True, exist_ok=True)
    dcudir = outdir / "dcu"
    dcudir.mkdir(exist_ok=True)
    cmd = [str(dcc), "-B", "-Q", "-U" + str(ROOT / "src"),
           "-E" + str(outdir), "-N" + str(dcudir)]
    if arch == "linux64":
        cmd.append("-O" + str(ROOT / "lib" / arch))
        sdk_libpath = os.environ.get("QJS_LINUX_LIBPATH")
        rtl = str(dcc.parent.parent / "lib" / "linux64" / "release")
        libpath = f"{sdk_libpath};{rtl}" if sdk_libpath else rtl
        cmd.append(f"--libpath:{libpath}")
        sysroot = os.environ.get("QJS_LINUX_SYSROOT")
        if sysroot:
            cmd.append(f"--syslibroot:{sysroot}")
    cmd.append(str(dpr))
    docs = outdir / "xmldoc"
    if dpr == SUITES["dunitx"]:
        docs.mkdir(exist_ok=True)
        for unit in BINDING_UNITS:
            (docs / f"{unit}.xml").unlink(missing_ok=True)
        cmd[1:1] = ["--doc", "-NX" + str(docs)]
    result = run(cmd, cwd=dpr.parent)
    if result.returncode != 0:
        print(result.stdout.rstrip())
        return False
    if dpr == SUITES["dunitx"]:
        return check_xmldoc(docs, restore_rtl_aliases=True)
    return True


def check_smoke(text: str, code: int) -> bool:
    return code == 0 and "ALL SMOKE TESTS PASSED" in text


def check_dunitx(text: str, code: int) -> bool:
    match = DUNITX_SUMMARY.search(text)
    if not match:
        return False
    errored = DUNITX_ERRORED.search(text)
    if errored and int(errored.group(1)) != 0:
        return False
    run_, passed, failed, _ = (int(g) for g in match.groups())
    return code == 0 and run_ > 0 and failed == 0 and passed == run_


def check_heap(text: str, code: int) -> bool:
    return code == 0 and "HEAP CHECK PASSED" in text


def check_fuzz(text: str, code: int) -> bool:
    return code == 0 and "FUZZ CHECK PASSED" in text


CHECKS = {"storage": lambda text, code: code == 0 and "STORAGE CHECK PASSED" in text,
          "smoke": check_smoke, "dunitx": check_dunitx, "heap": check_heap, "fuzz": check_fuzz}


def run_suite(arch: str, name: str, dcc: Path) -> bool:
    dpr = SUITES[name]
    outdir = OUTROOT / arch
    exe_name = dpr.stem if arch == "linux64" else dpr.stem + ".exe"
    exe = outdir / exe_name
    exe.unlink(missing_ok=True)
    print(f"==> {arch} {name}: compiling")
    if not compile_project(arch, dcc, dpr, outdir):
        print(f"{arch} {name}: COMPILATION FAILED")
        return False
    if name == "storage":
        backend = ROOT / "lib" / arch / STORAGE_NAMES[arch]
        if not backend.is_file():
            print(f"Missing {backend}; run scripts/build_storage.py -a {arch}")
            return False
        shutil.copy2(backend, outdir / backend.name)
    if not exe.is_file():
        print(f"{arch} {name}: {exe.name} was not produced")
        return False
    cmd = wsl_command(outdir, f"./{exe.name}") if arch == "linux64" else [str(exe)]
    try:
        result = subprocess.run(cmd, cwd=outdir, capture_output=True,
                                text=True, encoding="utf-8", errors="replace",
                                timeout=120)
    except subprocess.TimeoutExpired:
        print(f"{arch} {name}: TIMEOUT (120 s)")
        return False
    ok = CHECKS[name](result.stdout, result.returncode)
    lines = [ln for ln in (result.stdout + result.stderr).splitlines() if ln.strip()]
    tail = lines[-3:] if ok else lines[-40:]
    for line in tail:
        print(f"    {line}")
    print(f"{arch} {name}: {'PASS' if ok else 'FAIL'} (exit {result.returncode})")
    return ok


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-a", "--arch", default="win32,win64",
                    help="comma separated targets: win32, win64, linux64 "
                         "(default: win32,win64)")
    ap.add_argument("-k", "--suite", default="smoke,dunitx,heap,fuzz",
                    help="comma separated suites (default: smoke,dunitx,heap,fuzz)")
    ap.add_argument("--cc", default=None,
                    help="C compiler for the Windows engine build or, for a "
                         "Linux-only run, the compiler path in WSL")
    ap.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 4)
    ap.add_argument("--skip-build", action="store_true",
                    help="use the objects already in lib/")
    ap.add_argument("-v", "--verbose", action="store_true")
    args = ap.parse_args()

    args.archs = [a.strip() for a in args.arch.split(",") if a.strip()]
    suites = [s.strip() for s in args.suite.split(",") if s.strip()]
    if not args.archs or not suites:
        die("at least one architecture and suite are required")
    for arch in args.archs:
        if arch not in DCC_NAMES:
            die(f"unknown arch {arch} (expected {', '.join(DCC_NAMES)})")
    for suite in suites:
        if suite not in SUITES:
            die(f"unknown suite {suite} (expected smoke, dunitx, heap, fuzz or storage)")

    if not args.skip_build:
        windows_archs = [arch for arch in args.archs if arch.startswith("win")]
        if windows_archs and not build_engine(args, windows_archs, linux=False, cc=args.cc):
            print("\nRESULT: engine build failed")
            return 1
        if "linux64" in args.archs:
            linux_cc = None if windows_archs else args.cc
            if not build_engine(args, ["linux64"], linux=True, cc=linux_cc):
                print("\nRESULT: engine build failed")
                return 1

    results: dict[tuple[str, str], bool] = {}
    for arch in args.archs:
        dcc = find_dcc(arch)
        print(f"==> {arch}: {dcc}")
        for suite in suites:
            results[(arch, suite)] = run_suite(arch, suite, dcc)

    failed = [f"{a}/{s}" for (a, s), ok in results.items() if not ok]
    total = len(results)
    print(f"\nRESULT: {total - len(failed)}/{total} suites passed")
    if failed:
        print("  failed: " + ", ".join(failed))
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
