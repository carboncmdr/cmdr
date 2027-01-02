#!/usr/bin/env python3
"""Fail when Swift sources import a Cmdr/CMDR/Cmx project module that no longer exists.

Slimming removed many Packages/ packages; any leftover `import CmdrCloud`
(or one of its siblings) breaks the build only at compile time. This gate is
pure Python and deterministic: it collects the module names declared by the
remaining Package.swift manifests (`.target(name:)` / `.library(name:)`) plus
package directory names, then scans Swift sources and tests under Sources/,
CLI/, Packages/, cmdrTests/, cmdrCLITests/ and cmdrCLITestSupport/ for imports
that look like project modules (Cmdr*, CMDR*, Cmx*) but are not defined.
"""

from __future__ import annotations

import os
import re
import sys

ROOT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(__file__), "..", ".."))
SCAN_DIRS = ("Sources", "CLI", "Packages", "cmdrTests", "cmdrCLITests", "cmdrCLITestSupport")
IMPORT_RE = re.compile(
    r"^\s*(?:@testable\s+)?import\s+(?:struct|class|enum|protocol|func|var|typealias\s+)?"
    r"([A-Za-z_][A-Za-z0-9_]*)"
)
TARGET_RE = re.compile(
    r'\.target\(\s*name:\s*"([^"]+)"|\.library\(\s*name:\s*"([^"]+)"'
)


def known_modules(root: str) -> set[str]:
    modules: set[str] = set()
    packages_dir = os.path.join(root, "Packages")
    if not os.path.isdir(packages_dir):
        return modules
    for base, dirs, files in os.walk(packages_dir):
        for directory in dirs:
            modules.add(directory)
        if "Package.swift" in files:
            try:
                text = open(os.path.join(base, "Package.swift"), encoding="utf-8", errors="ignore").read()
            except OSError:
                continue
            for match in TARGET_RE.finditer(text):
                name = match.group(1) or match.group(2)
                if name:
                    modules.add(name)
    return modules


def dangling_imports(root: str, modules: set[str]) -> dict[str, list[str]]:
    bad: dict[str, list[str]] = {}
    for scan_dir in SCAN_DIRS:
        directory = os.path.join(root, scan_dir)
        if not os.path.isdir(directory):
            continue
        for base, _dirs, files in os.walk(directory):
            for filename in sorted(files):
                if not filename.endswith(".swift"):
                    continue
                path = os.path.join(base, filename)
                rel = os.path.relpath(path, root)
                try:
                    with open(path, encoding="utf-8", errors="ignore") as handle:
                        for line in handle:
                            match = IMPORT_RE.match(line)
                            if not match:
                                continue
                            module = match.group(1)
                            if module.startswith(("Cmdr", "CMDR", "Cmx")) and module not in modules:
                                bad.setdefault(module, []).append(rel)
                except OSError:
                    continue
    return bad


def main() -> int:
    modules = known_modules(ROOT)
    bad = dangling_imports(ROOT, modules)
    if not bad:
        print("OK: every Cmdr/CMDR/Cmx Swift import resolves to a Packages/ module")
        return 0
    for module, paths in sorted(bad.items(), key=lambda item: (-len(item[1]), item[0])):
        print(f"{module}: {len(paths)} file(s)")
        for path in paths:
            print(f"    {path}")
    print(f"TOTAL {len(bad)} module(s), {sum(len(v) for v in bad.values())} import line(s)")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
