#!/usr/bin/env python3
"""Initialize or verify the QuickJS revision recorded by the parent repository."""

import argparse
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SUBMODULE = "vendor/quickjs"
ENGINE = ROOT / SUBMODULE


def git(*args, cwd=ROOT):
    return subprocess.run(["git", *args], cwd=cwd, capture_output=True,
                          text=True, check=True).stdout.strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true",
                        help="verify the local commit and working tree without fetching or writing")
    parser.add_argument("--offline", action="store_true", help="disable Git transports")
    args = parser.parse_args()
    entry = git("ls-files", "--stage", "--", SUBMODULE).split()
    if len(entry) != 4 or entry[0] != "160000" or entry[2] != "0":
        sys.exit("vendor/quickjs must be a resolved gitlink in the parent index")
    revision = entry[1]
    if (ENGINE / ".git").exists():
        if Path(git("rev-parse", "--show-toplevel", cwd=ENGINE)).resolve() != ENGINE:
            sys.exit("vendor/quickjs is not the submodule root")
        if git("status", "--porcelain", "--untracked-files=normal", cwd=ENGINE):
            sys.exit("vendor/quickjs has local changes; commit or stash them before syncing")
        if git("rev-parse", "HEAD", cwd=ENGINE) == revision:
            print(f"{SUBMODULE} {revision}")
            return 0
    if args.check:
        sys.exit(f"{SUBMODULE} is missing or differs from the recorded commit {revision}")
    options = ["-c", "protocol.allow=never"] if args.offline else []
    update = ["submodule", "update", "--init", "--checkout"]
    if args.offline:
        update.append("--no-fetch")
    git(*options, *update, "--", SUBMODULE)
    if git("rev-parse", "HEAD", cwd=ENGINE) != revision:
        sys.exit(f"submodule checkout did not reach {revision}")
    print(f"{SUBMODULE} {revision}")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as error:
        sys.exit(error.stderr.strip() or str(error))
