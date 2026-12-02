"""Build the optional DyBase backend for Windows or Linux x86-64."""
import argparse
import hashlib
import os
from pathlib import Path
import shlex
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "vendor" / "quickjs" / "storage" / "dybase"


REFERENCE_SHA256 = "06c0e601b7629b11fd3dfa728dc5a015d0918ecf79ece1f222c0bd765d544fdd"
UNITS = ["btree", "database", "dybase", "file", "pagepool"]


def extract_reference(archive):
    if hashlib.sha256(archive.read_bytes()).hexdigest() != REFERENCE_SHA256:
        raise SystemExit("Unexpected DyBase 0.21 archive SHA-256")
    dest = ROOT / "build" / "dybase-021" / "source"
    with zipfile.ZipFile(archive) as z:
        for name in z.namelist():
            path = Path(name)
            if (len(path.parts) == 3 and path.parts[:2] in
                [("dybase", "inc"), ("dybase", "src")] and path.suffix in [".cpp", ".h"]):
                z.extract(name, dest)
    return dest / "dybase"


def build(arch, reference=None):
    locator = Path(os.environ["ProgramFiles(x86)"]) / "Microsoft Visual Studio/Installer/vswhere.exe"
    installation = subprocess.check_output([
        str(locator), "-latest", "-products", "*", "-requires",
        "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"
    ], text=True).strip()
    vcvars = Path(installation) / "VC/Auxiliary/Build/vcvarsall.bat"
    if not vcvars.is_file():
        raise SystemExit("Install the Visual Studio C++ x86/x64 build tools and Windows SDK")
    work = ROOT / "build" / ("dybase-021" if reference else "dybase") / arch
    work.mkdir(parents=True, exist_ok=True)
    if reference:
        destination = work / "dybasedll.dll"
        source = reference
        includes = source / "inc"
        defines = []
    else:
        destination = ROOT / "lib" / arch / "dybase.dll"
        source = SOURCE
        includes = source / "include"
        defines = ["/DUNICODE", "/D_UNICODE"]
    destination.parent.mkdir(parents=True, exist_ok=True)
    args = ["cl", "/nologo", "/LD", "/MT", "/EHsc", "/O2", "/DNDEBUG",
            *defines, "/DDYBASE_DLL", "/I" + str(includes),
            *[str(source / "src" / (unit + ".cpp")) for unit in UNITS],
            "/link", "/INCREMENTAL:NO", "/Brepro", "/IMPLIB:" + str(work / "backend.lib"),
            "/OUT:" + str(destination)]
    batch = work / "compile.cmd"
    batch.write_text('@echo off\ncall "' + str(vcvars) + '" ' +
                     ("x86" if arch == "win32" else "amd64") +
                     ' >nul || exit /b 1\n' + subprocess.list2cmdline(args) + '\n')
    if reference:
        with batch.open("a") as script:
            script.write("if errorlevel 1 exit /b 1\n")
            script.write(subprocess.list2cmdline([
                "cl", "/nologo", "/MT", "/O2", "/DDYBASE_DLL", "/I" + str(includes),
                str(ROOT / "tests" / "dybase" / "reference.c"), str(work / "backend.lib"),
                "/Fe:reference.exe"]) + "\n")
    subprocess.run(["cmd.exe", "/d", "/c", str(batch)], cwd=work, check=True)
    if reference:
        with tempfile.TemporaryDirectory(dir=work) as tmp:
            for action in ["write", "read"]:
                subprocess.run([work / "reference.exe", action, str(Path(tmp) / "sample.dbs")],
                               cwd=work, check=True, timeout=30)
    print(destination)


def build_linux64():
    if sys.platform != "linux" or os.uname().machine != "x86_64":
        raise SystemExit("Build the linux64 backend on Linux x86-64, including WSL")
    destination = ROOT / "lib" / "linux64" / "libdybase.so"
    destination.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=destination.parent) as tmp:
        work = Path(tmp)
        exports = work / "dybase.exports"
        exports.write_text("{ global: dybase_*; hashtable_*; local: *; };\n", encoding="ascii")
        library = work / destination.name
        subprocess.run([
            *shlex.split(os.environ.get("CXX") or "g++"),
            "-std=c++11", "-m64", "-O2", "-DNDEBUG", "-fPIC", "-shared", "-pthread",
            # Use the POSIX scanf ABI and retain the lseek64 declaration.
            "-U_GNU_SOURCE", "-D_DEFAULT_SOURCE", "-D_LARGEFILE64_SOURCE",
            "-I" + str(SOURCE / "include"),
            *[str(SOURCE / "src" / (unit + ".cpp")) for unit in UNITS],
            "-Wl,-z,defs", "-Wl,-soname," + destination.name,
            "-Xlinker", "--version-script=" + str(exports), "-o", str(library),
        ], check=True)
        library.replace(destination)
    print(destination)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("-a", "--arch", choices=["win32", "win64", "linux64"])
    parser.add_argument("--reference-archive", type=Path,
                        help="build and test original DyBase 0.21 from this ZIP")
    options = parser.parse_args()
    default_targets = ["linux64"] if sys.platform == "linux" else ["win32", "win64"]
    targets = [options.arch] if options.arch else default_targets
    if options.reference_archive and "linux64" in targets:
        parser.error("--reference-archive is available only for Windows targets")
    reference = extract_reference(options.reference_archive) if options.reference_archive else None
    for target in targets:
        if target == "linux64":
            build_linux64()
        else:
            build(target, reference)
