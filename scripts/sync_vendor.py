#!/usr/bin/env python3
"""Materialise vendor/quickjs from the official QuickJS release + fork patch.

Pipeline (reproducible, no manual steps):

    1. clone/pin https://github.com/bellard/quickjs at the commit recorded in
       vendor/RELEASE.json (the snapshot the c-smile/quickjspp fork is based
       on - 2021-03-27), export only that tree through `git archive`;
    2. copy the files the static library needs into vendor/quickjs, with LF
       line endings so the amalgamation is byte stable everywhere;
    3. apply patches/*.patch in name order: the fork delta followed by the
       Windows host and job-lifecycle changes, using `git apply -p2` (the patch is generated with a2/ b2/
       prefixes);
    4. write vendor/SOURCES.sha256 and vendor/PROVENANCE.json pinning the
       exact bytes the objects were built from.

Usage:
    .venv/Scripts/python scripts/sync_vendor.py            # rebuild vendor tree
    .venv/Scripts/python scripts/sync_vendor.py --check    # verify pinned hashes
    .venv/Scripts/python scripts/sync_vendor.py --offline   # use .cache only
"""

from __future__ import annotations

import argparse
import hashlib
import io
import json
import shutil
import subprocess
import sys
import tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VENDOR = ROOT / "vendor"
TARGET = VENDOR / "quickjs"
PATCH_DIR = ROOT / "patches"
CACHE_REPO = ROOT / ".cache" / "quickjs-release"
CACHE_SRC = ROOT / ".cache" / "release-src"
RELEASE_PIN = VENDOR / "RELEASE.json"
MANIFEST = VENDOR / "SOURCES.sha256"
PROVENANCE = VENDOR / "PROVENANCE.json"

DEFAULT_PIN = {
    "repo": "https://github.com/bellard/quickjs.git",
    "commit": "b5e62895c619d4ffc75c9d822c8d85f1ece77e5b",
    "commit_date": "2021-03-27",
    "why": "snapshot the c-smile/quickjspp fork is based on",
}

# Files taken from the release (quickjs-libc is deliberately absent: the host
# API is implemented in Delphi).
FILES = [
    "cutils.c", "cutils.h", "libbf.c", "libbf.h",
    "libregexp.c", "libregexp.h", "libregexp-opcode.h",
    "libunicode.c", "libunicode.h", "libunicode-table.h",
    "list.h", "quickjs-atom.h", "quickjs-opcode.h", "quickjs.c", "quickjs.h",
    "unicode_gen_def.h",
]
# Added by the fork patch, must exist after patching.
FORK_ONLY = ["quickjs-jsx.h", "quickjs-version.h"]


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def run(cmd: list[str], cwd: Path | None = None, capture: bool = False) -> str:
    res = subprocess.run(cmd, cwd=str(cwd) if cwd else None,
                         capture_output=True, text=True)
    if res.returncode != 0:
        sys.stderr.write(res.stdout)
        sys.stderr.write(res.stderr)
        sys.exit(f"error: command failed: {' '.join(cmd)}")
    return res.stdout if capture else ""


def load_pin() -> dict:
    if RELEASE_PIN.is_file():
        return json.loads(RELEASE_PIN.read_text(encoding="utf-8"))
    return dict(DEFAULT_PIN)


def ensure_repo(offline: bool) -> None:
    if (CACHE_REPO / ".git").is_dir():
        return
    if offline:
        sys.exit(f"error: {CACHE_REPO} is missing and --offline was given")
    CACHE_REPO.parent.mkdir(parents=True, exist_ok=True)
    print(f"cloning {DEFAULT_PIN['repo']} (once, cached in .cache)")
    run(["git", "clone", "--quiet", DEFAULT_PIN["repo"], str(CACHE_REPO)])


def ensure_commit(commit: str, offline: bool) -> None:
    try:
        run(["git", "cat-file", "-e", f"{commit}^{{commit}}"], cwd=CACHE_REPO,
            capture=True)
    except SystemExit:
        if offline:
            sys.exit(f"error: commit {commit} not available locally")
        print(f"fetching {commit}")
        run(["git", "fetch", "--quiet", "origin", commit], cwd=CACHE_REPO)


def export_release(commit: str) -> Path:
    """Extracts the pinned tree into .cache/release-src (fresh each run)."""
    if CACHE_SRC.exists():
        def ignore_error(*_args: object) -> None:
            return None

        if sys.version_info >= (3, 12):
            shutil.rmtree(CACHE_SRC, onexc=lambda f, p, e: ignore_error())
        else:  # Python 3.10/3.11
            shutil.rmtree(CACHE_SRC, onerror=lambda f, p, e: ignore_error())
    CACHE_SRC.mkdir(parents=True)
    tar_bytes = subprocess.run(
        ["git", "archive", "--format=tar", commit],
        cwd=CACHE_REPO, capture_output=True, check=True).stdout
    with tarfile.open(fileobj=io.BytesIO(tar_bytes)) as tar:
        try:
            tar.extractall(CACHE_SRC, filter="data")
        except TypeError:  # filter= needs Python 3.12
            tar.extractall(CACHE_SRC)
    return CACHE_SRC


def stage_release(src: Path) -> None:
    TARGET.mkdir(parents=True, exist_ok=True)
    # a clean tree, so a patch that adds files never collides with leftovers
    for stale in sorted(TARGET.glob("*")):
        if stale.is_file():
            stale.unlink()
    for name in FILES:
        path = src / name
        if not path.is_file():
            sys.exit(f"error: release tree has no {name}")
        (TARGET / name).write_bytes(path.read_bytes().replace(b"\r\n", b"\n"))


def apply_patches() -> list[str]:
    patches = sorted(PATCH_DIR.glob("*.patch"))
    if not patches:
        sys.exit(f"error: no patches in {PATCH_DIR}")
    applied = []
    for patch in patches:
        print(f"applying {patch.name}")
        # -p2 strips the a2/ b2/ prefixes the patch was generated with
        run(["git", "apply", "-p2", "--whitespace=nowarn", str(patch)], cwd=TARGET)
        applied.append(patch.name)
    return applied


def normalise_eol() -> None:
    for path in TARGET.glob("*"):
        if path.is_file():
            data = path.read_bytes()
            if b"\r\n" in data:
                path.write_bytes(data.replace(b"\r\n", b"\n"))


def write_manifest() -> None:
    names = sorted(p.name for p in TARGET.glob("*") if p.is_file())
    MANIFEST.write_text(
        "\n".join(f"{sha256(TARGET / n)}  {n}" for n in names) + "\n",
        encoding="utf-8", newline="\n")


def check() -> int:
    if not MANIFEST.is_file():
        sys.exit("error: no manifest; run sync_vendor.py first")
    expected = {}
    for line in MANIFEST.read_text(encoding="utf-8").splitlines():
        if line.strip():
            digest, name = line.split("  ", 1)
            expected[name] = digest
    problems = 0
    for name, digest in sorted(expected.items()):
        path = TARGET / name
        if not path.is_file():
            print(f"MISSING {name}")
            problems += 1
        elif sha256(path) != digest:
            print(f"CHANGED {name}")
            problems += 1
    print("vendor tree matches the pinned manifest" if not problems
          else f"{problems} file(s) differ")
    return 1 if problems else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--offline", action="store_true")
    args = ap.parse_args()

    if args.check:
        return check()

    pin = load_pin()
    ensure_repo(args.offline)
    ensure_commit(pin["commit"], args.offline)
    src = export_release(pin["commit"])

    stage_release(src)
    applied = apply_patches()
    normalise_eol()

    missing = [n for n in FORK_ONLY if not (TARGET / n).is_file()]
    if missing:
        sys.exit("error: patch did not produce " + ", ".join(missing))

    write_manifest()

    version = ""
    text = (TARGET / "quickjs-version.h").read_text(encoding="utf-8", errors="replace")
    version = text.split('"')[1] if '"' in text else ""

    PROVENANCE.write_text(json.dumps({
        "engine": "QuickJS",
        "engine_version": version,
        "release": {k: pin[k] for k in ("repo", "commit", "commit_date")},
        "patches": applied,
        "fork_distribution": pin.get("fork_distribution"),
        "patches_description":
            "quickjs-fork.patch is the delta of the c-smile/quickjspp fork "
            "against the pinned "
            "release: JSX/JSXFragment support, pas_malloc/pas_free/pas_realloc "
            "and pas_assertfailed hooks, js_std_* helpers moved into the core, "
            "and the upstream bug fixes the fork carries.",
        "host_layer": "ports/qjs_port.c implements every hook and libc service "
                      "the patched engine needs",
    }, indent=2) + "\n", encoding="utf-8")

    files = sorted(p.name for p in TARGET.glob("*") if p.is_file())
    print(f"\nvendor/quickjs ready: {len(files)} files, engine {version or 'unknown'}")
    print("next: .venv/Scripts/python scripts/build.py")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
