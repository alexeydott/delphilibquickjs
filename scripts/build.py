#!/usr/bin/env python3
"""Reproducible build of the QuickJS static objects for Delphi.

This standard-library script compiles the vendored engine sources plus the
embedding layer in ports/ into COFF objects that Delphi links with {$L}.

    .venv/Scripts/python scripts/build.py                # win32 + win64
    .venv/Scripts/python scripts/build.py -a win64
    .venv/Scripts/python scripts/build.py --clean --repro
    .venv/Scripts/python scripts/build.py --verify-only

Outputs go to lib/<arch>/{quickjs2.o,qjs_port.o} and a build report with
SHA256 hashes of every input and output goes to build/report/.
"""

from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VENDOR = ROOT / "vendor" / "quickjs"
PORT = ROOT / "ports"
BUILD = ROOT / "build"
REPORT = BUILD / "report"
SCRATCH = BUILD / "_scratch"

ENGINE_SOURCES = ["quickjs.c", "cutils.c", "dtoa.c", "libregexp.c", "libunicode.c"]

ENGINE_DEFS = [
    "-D_GNU_SOURCE", "-DQJS_NO_ATOMICS",
    "-DCONFIG_JSX", "-DCONFIG_DEBUGGER", "-DCONFIG_STORAGE", "-DQUICKJS_PASCAL",
]

COMMON_CFLAGS = [
    "-O2",
    "-fno-stack-protector",
    "-fno-exceptions",
    "-fomit-frame-pointer",
    "-fno-asynchronous-unwind-tables",
    "-fno-unwind-tables",
    # the port implements memcpy/memset itself: let no builtin replace them
    "-fno-builtin",
    "-fwrapv",
    "-std=c99",
    "-Werror=implicit-function-declaration",
    "-Werror=incompatible-pointer-types",
    # keeps ___chkstk_ms out of the objects: Delphi has no libgcc
    "-mno-stack-arg-probe",
]

ARCH_FLAGS = {
    "win32": ["-m32", "-msse2", "-mfpmath=sse"],
    "win64": ["-m64"],
}

DEFAULT_CC_CANDIDATES = [
    r"C:\ProgramData\strawberry\c\bin\gcc.exe",
    r"C:\ProgramData\chocolatey\bin\gcc.exe",
    r"C:\msys64\mingw64\bin\gcc.exe",
    r"C:\mingw64\bin\gcc.exe",
]


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def force_rmtree(path: Path) -> None:
    """Removes a tree even if it holds read-only files (git packs, ...)."""

    def handler(func, name, exc):
        try:
            os.chmod(name, 0o700)
            func(name)
        except OSError:
            pass

    if sys.version_info >= (3, 12):
        shutil.rmtree(path, onexc=handler)
    else:
        shutil.rmtree(path, onerror=handler)


def die(message: str) -> "NoReturn":
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


# ---------------------------------------------------------------------------
# toolchain
# ---------------------------------------------------------------------------

def find_cc(explicit: str | None) -> Path:
    if explicit:
        path = Path(explicit)
        if not path.is_file():
            die(f"compiler not found: {path}")
        return path
    env = os.environ.get("QJS_CC")
    if env:
        return find_cc(env)
    found = shutil.which("gcc")
    if found:
        return Path(found)
    for candidate in DEFAULT_CC_CANDIDATES:
        if Path(candidate).is_file():
            return Path(candidate)
    die("no GCC found; install MinGW-w64 or pass --cc <path to gcc>")


def tool_for(cc: Path, name: str) -> str:
    """Looks for nm/objdump next to the compiler, else on PATH."""
    sibling = cc.with_name(f"{name}.exe" if os.name == "nt" else name)
    if sibling.is_file():
        return str(sibling)
    found = shutil.which(name)
    if not found:
        die(f"{name} not found (needed for --verify)")
    return found


def tool_version(tool: str | Path) -> str:
    out = subprocess.run([str(tool), "--version"], capture_output=True, text=True)
    return (out.stdout.splitlines() or ["unknown"])[0].strip()


def supports_m32(cc: Path) -> bool:
    try:
        tmp = SCRATCH / "m32probe"
        shutil.rmtree(tmp, ignore_errors=True)
        tmp.mkdir(parents=True, exist_ok=True)
    except OSError:
        tmp = BUILD / f"m32probe-{os.getpid()}"
        tmp.mkdir(parents=True, exist_ok=True)
    src = tmp / "probe.c"
    src.write_text("int x;\n")
    res = subprocess.run([str(cc), "-m32", "-c", str(src), "-o",
                          str(tmp / "probe.o")],
                         capture_output=True)
    return res.returncode == 0


# ---------------------------------------------------------------------------
# sources
# ---------------------------------------------------------------------------

def check_vendor() -> None:
    missing = [name for name in [*ENGINE_SOURCES, "VERSION", "quickjs-jsx.h"] if not (VENDOR / name).is_file()]
    if missing:
        die("vendored sources missing: " + ", ".join(missing) +
            " (run scripts/sync_vendor.py first)")


# ---------------------------------------------------------------------------
# compilation
# ---------------------------------------------------------------------------

def run(cmd: list[str], verbose: bool) -> None:
    if verbose:
        print("$ " + " ".join(cmd))
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        sys.stderr.write(res.stdout)
        sys.stderr.write(res.stderr)
        die(f"compilation failed: {cmd[-1]}")


def version_flag() -> str:
    return '-DCONFIG_VERSION="' + (VENDOR / "VERSION").read_text().strip() + '"'


def output_names(mode: str) -> list[str]:
    engine = ["quickjs2.o"] if mode == "amalgam" else [
        *(Path(src).with_suffix(".o").name for src in ENGINE_SOURCES), "qjs_binding.o"]
    return [*engine, "qjs_port.o"]


def engine_cmd(cc: Path, arch: str, src: Path, out: Path, extra: list[str]) -> list[str]:
    return ([str(cc), *ARCH_FLAGS[arch], *COMMON_CFLAGS, *ENGINE_DEFS,
             version_flag(),
             f"-ffile-prefix-map={ROOT}=.",
             *extra,
             f"-I{VENDOR}", f"-I{PORT}",
             "-include", str(PORT / "qjs_port_prefix.h"),
             "-c", str(src), "-o", str(out)])


def port_cmd(cc: Path, arch: str, out: Path, extra: list[str]) -> list[str]:
    return ([str(cc), *ARCH_FLAGS[arch], *COMMON_CFLAGS, version_flag(),
             f"-ffile-prefix-map={ROOT}=.", *extra, f"-I{VENDOR}", f"-I{PORT}",
             "-c", str(PORT / "qjs_port.c"), "-o", str(out)])


def export_coff_section_bases(obj: Path, cc: Path, verbose: bool) -> None:
    """Give local COFF section relocation targets names understood by Tokyo's linker.

    Tokyo can silently link a section-relative addend as an absolute address.
    Apply objcopy to each GCC translation unit *before* ld -r combines the
    sections. Keep COMDAT definitions private to the linker that selects them.
    """
    listing = subprocess.check_output([tool_for(cc, "objdump"), "-h", "-t", "-r", str(obj)],
                                      text=True, env={**os.environ, "LC_ALL": "C"})
    # GNU objdump -h prints the section's flags on the following line.
    sections = {name: number for number, name, flags in re.findall(
        r"^\s*(\d+)\s+(\S+)\s+[0-9a-fA-F]+\s+[^\r\n]+\r?\n[ \t]+([^\r\n]+)", listing, re.M)
                if "LINK_ONCE" not in flags and "COMDAT" not in flags}
    # Match true static section symbols at offset zero, with a section auxiliary
    # record. Other static symbols, including locals beginning with '.', stay local.
    section_symbols = set(re.findall(
        r"\(ty\s+0\)\(scl\s+3\)\s+\(nx\s+1\)\s+0x0+\s+(\S+)\r?\nAUX scnlen ", listing))
    targets = set(re.findall(r"^[0-9a-fA-F]+\s+\S+\s+(\S+)[ \t]*\r?$", listing, re.M))
    if not sections or not section_symbols:
        die(f"cannot read COFF section symbols from {obj}")
    prefix = "__qjs_coff_"
    if prefix in listing:
        die(f"reserved COFF symbol prefix {prefix!r} already used in {obj}")
    options = []
    for name in sorted(targets & section_symbols & sections.keys()):
        alias = f"{prefix}{obj.stem}_{sections[name]}"
        options.extend(["--redefine-sym", f"{name}={alias}", "--globalize-symbol", alias])
    if options:
        run([tool_for(cc, "objcopy"), *options, str(obj)], verbose)


def compile_target(cc: Path, arch: str, mode: str, out_root: Path,
                   extra: list[str], jobs: int, verbose: bool) -> Path:
    objdir = BUILD / arch
    objdir.mkdir(parents=True, exist_ok=True)
    for stale in objdir.glob("*.o"):
        stale.unlink()

    jobs_list: list[list[str]] = []
    engine_objects = [objdir / Path(name).with_suffix(".o") for name in ENGINE_SOURCES]
    for name, obj in zip(ENGINE_SOURCES, engine_objects):
        jobs_list.append(engine_cmd(cc, arch, VENDOR / name, obj, extra))
    engine_objects.append(objdir / "qjs_binding.o")
    jobs_list.append(engine_cmd(cc, arch, PORT / "qjs_binding.c", engine_objects[-1], extra))
    jobs_list.append(port_cmd(cc, arch, objdir / "qjs_port.o", extra))

    print(f"compiling {len(jobs_list)} translation unit(s) for {arch} ...")
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, jobs)) as pool:
        futures = [pool.submit(run, cmd, verbose) for cmd in jobs_list]
        for fut in concurrent.futures.as_completed(futures):
            fut.result()

    for obj in [*engine_objects, objdir / "qjs_port.o"]:
        export_coff_section_bases(obj, cc, verbose)

    dest = out_root / arch
    dest.mkdir(parents=True, exist_ok=True)
    if mode == "amalgam":
        machine = "i386pe" if arch == "win32" else "i386pep"
        combined = objdir / "quickjs2.o"
        run([tool_for(cc, "ld"), "-m", machine, "-r", "--no-insert-timestamp",
             "-o", str(combined), *(str(obj) for obj in engine_objects)], verbose)
        engine_objects = [combined]
    for obj in [*engine_objects, objdir / "qjs_port.o"]:
        shutil.copy2(obj, dest / obj.name)
    return dest


# ---------------------------------------------------------------------------
# verification: no external symbol may survive
# ---------------------------------------------------------------------------

def verify(dest: Path, arch: str, cc: Path, mode: str) -> list[str]:
    """Reports symbols that the objects need but nobody provides.

    A partial link (`gcc -r`) is deliberately *not* used here: MinGW adds a
    reference to its own runtime initialiser in that case, which has nothing
    to do with the real Delphi link.
    """
    nm = tool_for(cc, "nm")
    defined: set[str] = set()
    undefined: set[str] = set()
    for name in output_names(mode):
        obj = dest / name
        if not obj.is_file():
            die(f"missing object: {obj}")
        res = subprocess.run([nm, "-g", str(obj)], capture_output=True, text=True)
        if res.returncode or not res.stdout.strip():
            die(f"cannot read symbols from {obj}: {res.stderr.strip()}")
        for line in res.stdout.splitlines():
            parts = line.split()
            if len(parts) < 2:
                continue
            kind, name = parts[-2], parts[-1]
            if kind.upper() == "U":
                undefined.add(name)
            else:
                defined.add(name)
    missing = sorted(undefined - defined)
    if missing:
        print(f"{arch}: unresolved symbols: {', '.join(missing)}")
    else:
        print(f"{arch}: no unresolved symbols (self contained)")
    return missing


# ---------------------------------------------------------------------------
# report
# ---------------------------------------------------------------------------

def collect_inputs() -> list[dict]:
    files = sorted({*(VENDOR / src for src in ENGINE_SOURCES), VENDOR / "VERSION",
                    *VENDOR.glob("*.h"), *(VENDOR / "storage").rglob("*.h"),
                    VENDOR / "storage/quickjs-storage.c", *PORT.glob("*.c"), *PORT.glob("*.h")})
    return [{"path": str(p.relative_to(ROOT)).replace("\\", "/"), "sha256": sha256(p)}
            for p in files if p.is_file()]


def write_report(cc: Path, targets: dict[str, Path], symbols: dict[str, list[str]],
                 mode: str, extra: list[str]) -> Path:
    REPORT.mkdir(parents=True, exist_ok=True)
    outputs = []
    for arch, dest in targets.items():
        for obj in (dest / name for name in output_names(mode)):
            outputs.append({
                "arch": arch,
                "path": os.path.relpath(obj, ROOT).replace("\\", "/"),
                "bytes": obj.stat().st_size,
                "sha256": sha256(obj),
            })
    report = {
        "generated_utc": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "host": platform.platform(),
        "compiler": {"path": str(cc), "version": tool_version(cc)},
        "linker": tool_version(tool_for(cc, "ld")),
        "mode": mode,
        "flags": {
            "common": COMMON_CFLAGS,
            "engine_defs": ENGINE_DEFS,
            "arch": ARCH_FLAGS,
            "extra": extra,
        },
        "inputs": collect_inputs(),
        "outputs": outputs,
        "unresolved_symbols": symbols,
    }
    path = REPORT / "build-report.json"
    path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    return path


# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------

def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("-a", "--arch", default="win32,win64",
                    help="comma separated targets (default: win32,win64)")
    ap.add_argument("-m", "--mode", default="amalgam", choices=["amalgam", "split"])
    ap.add_argument("--cc", default=None, help="C compiler to use")
    ap.add_argument("-o", "--out", default="lib", help="output root (default: lib)")
    ap.add_argument("-j", "--jobs", type=int, default=os.cpu_count() or 4)
    # Older invocations accepted this unused switch. The host port is required.
    ap.add_argument("--no-port", action="store_true", help=argparse.SUPPRESS)
    ap.add_argument("--clean", action="store_true", help="remove build/ and lib/ first")
    ap.add_argument("--verify", action="store_true", default=True,
                    help="check that no symbol stays unresolved (default)")
    ap.add_argument("--no-verify", dest="verify", action="store_false")
    ap.add_argument("--verify-only", action="store_true")
    ap.add_argument("--repro", action="store_true",
                    help="build twice and compare object hashes")
    ap.add_argument("--cflags-extra", default=os.environ.get("QJS_CFLAGS_EXTRA", ""))
    ap.add_argument("-v", "--verbose", action="store_true")
    args = ap.parse_args()

    cc = find_cc(args.cc)
    print(f"compiler: {cc}")
    print(f"          {tool_version(cc)}")

    out_root = Path(args.out) if Path(args.out).is_absolute() else ROOT / args.out

    if args.clean:
        for path in (BUILD, out_root):
            if path.exists():
                force_rmtree(path)
                print(f"removed {path.relative_to(ROOT) if path.is_relative_to(ROOT) else path}")

    check_vendor()

    archs = [a.strip() for a in args.arch.split(",") if a.strip()]
    if not archs:
        die("at least one architecture is required")
    for arch in archs:
        if arch not in ARCH_FLAGS:
            die(f"unknown arch {arch} (expected win32 or win64)")

    if args.verify_only:
        symbols = {arch: verify(out_root / arch, arch, cc, args.mode) for arch in archs}
        return 0 if not any(symbols.values()) else 1

    extra = args.cflags_extra.split() if args.cflags_extra else []

    if args.repro:
        SCRATCH.mkdir(parents=True, exist_ok=True)
        tmp = SCRATCH / f"repro-{os.getpid()}"
        shutil.rmtree(tmp, ignore_errors=True)
        tmp.mkdir()
        first = {}
        for arch in archs:
            dest = compile_target(cc, arch, args.mode, out_root, extra, args.jobs, args.verbose)
            first.update({f"{arch}/{o.name}": sha256(o) for o in (dest / name for name in output_names(args.mode))})
        second = {}
        for arch in archs:
            dest = compile_target(cc, arch, args.mode, tmp, extra, args.jobs, args.verbose)
            second.update({f"{arch}/{o.name}": sha256(o) for o in (dest / name for name in output_names(args.mode))})
        shutil.rmtree(tmp, ignore_errors=True)
        targets = {arch: out_root / arch for arch in archs}
        mismatch = {k: (first[k], second.get(k)) for k in first if first[k] != second.get(k)}
        if mismatch:
            print("NOT reproducible:")
            for key, (a, b) in mismatch.items():
                print(f"  {key}: {a[:16]} != {(b or '-')[:16]}")
            return 1
        print(f"reproducible: {len(first)} object(s) byte identical across two builds")
        symbols = {arch: verify(dest, arch, cc, args.mode) for arch, dest in targets.items()} if args.verify else {}
        write_report(cc, targets, symbols, args.mode, extra)
        return int(any(symbols.values()))

    targets: dict[str, Path] = {}
    symbols: dict[str, list[str]] = {}
    for arch in archs:
        if arch == "win32" and not supports_m32(cc):
            die(f"{cc} cannot build the requested win32 target")
        dest = compile_target(cc, arch, args.mode, out_root, extra, args.jobs, args.verbose)
        targets[arch] = dest
        print(f"objects: {dest.relative_to(ROOT) if dest.is_relative_to(ROOT) else dest}/")
        if args.verify:
            symbols[arch] = verify(dest, arch, cc, args.mode)

    report = write_report(cc, targets, symbols, args.mode, extra)
    print(f"report:  {report.relative_to(ROOT) if report.is_relative_to(ROOT) else report}")
    return 0 if not any(symbols.values()) else 1


if __name__ == "__main__":
    raise SystemExit(main())
