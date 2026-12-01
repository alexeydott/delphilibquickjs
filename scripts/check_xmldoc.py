#!/usr/bin/env python3
"""Check public declarations in XML emitted by Delphi --doc -NX<directory>."""
from __future__ import annotations

import argparse
import re
from pathlib import Path
from xml.etree import ElementTree as ET


SOURCE = Path(__file__).resolve().parent.parent / "src"
BINDING_UNITS = tuple(sorted(path.stem for path in SOURCE.glob("*.pas")))


def declarations(root: ET.Element):
    yield root, root.get("name")
    for item in root:
        name = item.get("name")
        if not name:
            continue
        yield item, name
        if item.tag == "class":
            members = item.findall("members/*")
        elif item.tag in ("enum", "interface", "struct"):
            members = list(item)
        else:
            # Anonymous method parameters and Invoke describe one callback type.
            continue
        for member in members:
            member_name = member.get("name")
            if member_name and member.get("visibility", "public") in ("public", "published"):
                yield member, f"{name}.{member_name}"


def restore_rtl_alias_docs(tree: ET.ElementTree, path: Path, unit: str) -> None:
    """DCC attributes simple RTL aliases to System.pas and omits their comments."""
    aliases = [item for item in tree.getroot()
               if item.get("file") == "System.pas" and item.tag in ("pointer", "type")
               and item.find("devnotes") is None]
    if not aliases:
        return
    source = (SOURCE / f"{unit}.pas").read_text(encoding="utf-8-sig")
    interface = source.split("\nimplementation\n", 1)[0]
    for alias in aliases:
        name = re.escape(alias.attrib["name"])
        declaration = re.search(rf"^([ \t]*///[^\n]*\n)+[ \t]*{name}\s*=\s*[\w.]+\s*;",
                                interface, flags=re.MULTILINE | re.IGNORECASE)
        if declaration:
            comment = "\n".join(line.lstrip()[3:] for line in
                                declaration.group().splitlines()[:-1])
            alias.insert(0, ET.fromstring(f"<devnotes>{comment}</devnotes>"))
    tree.write(path, encoding="utf-8", xml_declaration=True)


def check(directory: Path, *, restore_rtl_aliases: bool = False) -> bool:
    missing = []
    count = 0
    if not BINDING_UNITS:
        raise FileNotFoundError(f"No Delphi units found in {SOURCE}")
    for unit in BINDING_UNITS:
        path = directory / f"{unit}.xml"
        try:
            tree = ET.parse(path)
            root = tree.getroot()
            if restore_rtl_aliases and root.get("name") == unit:
                restore_rtl_alias_docs(tree, path, unit)
        except (OSError, ET.ParseError) as error:
            print(f"{path}: {error}")
            return False
        if root.tag != "namespace" or root.get("name") != unit or not any(item.get("name") for item in root):
            print(f"{path}: expected public unit declarations")
            return False
        for decl, name in declarations(root):
            count += 1
            if not decl.findtext("devnotes/summary", "").strip():
                missing.append(f"{unit}: {name} (line {decl.get('line', '?')})")
    for name in missing:
        print(f"Missing XMLDoc summary: {name}")
    print(f"XMLDoc summaries: {count - len(missing)}/{count} declaration entries")
    return not missing


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    parser.add_argument("--restore-rtl-aliases", action="store_true",
                        help="include source comments omitted by Delphi for primitive RTL aliases")
    args = parser.parse_args()
    ok = check(args.directory, restore_rtl_aliases=args.restore_rtl_aliases)
    raise SystemExit(0 if ok else 1)
