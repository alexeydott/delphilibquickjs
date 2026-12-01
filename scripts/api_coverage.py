#!/usr/bin/env python3
"""Count public Delphi interface member names referenced by managed-API tests.

This lexical check includes property access and excludes native backend fixtures.
It does not identify the receiver type, individual overloads or executed lines.
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parent.parent
UNITS = ("QuickJS.pas", "QuickJS.Types.pas")
TESTS = ("QuickJS.InterfaceTests.pas", "QuickJS.ThreadTests.pas", "QuickJS.DebuggerTests.pas",
         "heap/qjs_heap.dpr", "fuzz/qjs_fuzz.dpr", "storage/qjs_storage.dpr")


def source(path: Path) -> str:
    text = path.read_text(encoding="utf-8-sig")
    return re.sub(r"//[^\n]*|\{[^}]*\}|\(\*.*?\*\)|'(?:[^']|'')*'", " ", text, flags=re.S)


def interfaces(path: Path):
    declarations = re.split(r"(?im)^implementation\b", source(path), maxsplit=1)[0]
    for name, body in re.findall(
        r"(?ims)^\s*(I\w+)\s*=\s*interface\(IUnknown\)(.*?)^\s*end;", declarations
    ):
        members = set(re.findall(r"(?im)^\s*(?:function|procedure|property)\s+(\w+)", body))
        # Calling a property exercises its declared getter or setter.
        members -= set(re.findall(r"\b(?:read|write)\s+(\w+)", body, re.I))
        yield name, sorted(members)


def main() -> int:
    corpus = "\n".join(source(ROOT / "tests" / name) for name in TESTS)
    used = {name.lower() for name in re.findall(r"\.\s*(\w+)", corpus)}
    total = hits = 0
    for unit in UNITS:
        for name, members in interfaces(ROOT / "src" / unit):
            missing = [m for m in members if m.lower() not in used]
            count = len(members) - len(missing)
            total += len(members)
            hits += count
            print(f"{name}: {count}/{len(members)}" +
                  ("  missing: " + ", ".join(missing) if missing else ""))
    print(f"Managed test references: {hits}/{total}" +
          (f" ({hits * 100 / total:.1f}%)" if total else ""))
    return 0 if total and hits * 100 >= total * 90 else 1


if __name__ == "__main__":
    raise SystemExit(main())
