#!/usr/bin/env python3
"""Pick the affected tests from a tag-to-tag diff (conservative subset selection).

Inspired by upstream manaflow-ai/cmux's "Changed test files" idea, but kept
deliberately minimal and fail-safe for this repository's single combined CI job:

  * cmuxTests/<Name>.swift changed   -> run the test suite declared in that file
  * Packages/.../<Pkg>/{Sources,Tests}/... changed -> run that SwiftPM package's tests
  * everything else (Sources/, ghostty/, *.xcodeproj, Package.swift,
    Package.resolved, workflows, docs-only changes, ...) -> fall back to the FULL
    cmuxTests run
  * any problem (git diff failure, unparseable test class, empty diff) ->
    fall back to the FULL run

The fallback is the contract: a wrong selection can silently skip a real
regression, so anything we cannot classify with certainty runs everything.

Output (KEY=VALUE lines, also appended to --out for $GITHUB_ENV):
    AFFECTED_TEST_MODE=full|selected
    AFFECTED_TEST_REASON=<short reason>
    AFFECTED_TEST_SELECTORS=<space-separated cmuxTests/<Class>>   (empty when full)
    AFFECTED_TEST_PACKAGES=<space-separated package dirs>         (empty when full)

Usage:
    select_affected_tests.py --base <ref> --head <ref> [--out <env-file>] [--repo <dir>]

Exit code is always 0 for selection outcomes (including fallback); 2 only for
bad CLI usage.
"""

from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

CLASS_RE = re.compile(
    r"(?m)^\s*(?:@[\w.]+(?:\([^)]*\))?\s*)*"
    r"(?:final\s+)?(?:public\s+|internal\s+)?(?:class|struct|actor)\s+([A-Za-z_]\w*)"
)
DOC_PREFIXES = ("docs/",)
DOC_SUFFIXES = (".md",)


def git(repo: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-C", str(repo), *args],
        capture_output=True,
        text=True,
    )


def is_doc_only(path: str) -> bool:
    return path.startswith(DOC_PREFIXES) or path.endswith(DOC_SUFFIXES)


def package_root_for(repo: Path, path: str) -> str | None:
    """Nearest ancestor of `path` that contains Package.swift (relative to repo)."""
    p = Path(path)
    cur = repo / p.parent
    while True:
        if (cur / "Package.swift").is_file():
            try:
                return str(cur.relative_to(repo))
            except ValueError:
                return None
        if cur == repo or cur.parent == cur:
            return None
        cur = cur.parent


def class_names_in(repo: Path, path: str) -> list[str]:
    try:
        text = (repo / path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    names = CLASS_RE.findall(text)
    # Prefer declarations that look like test suites (*Tests); if none, accept all
    # declarations that are not obvious helpers.
    tests = [n for n in names if n.endswith("Tests") or "Tests" in n]
    return tests or names


def emit(mode: str, reason: str, selectors: list[str], packages: list[str], out: str | None) -> None:
    lines = [
        f"AFFECTED_TEST_MODE={mode}",
        f"AFFECTED_TEST_REASON={reason}",
        f"AFFECTED_TEST_SELECTORS={' '.join(selectors)}",
        f"AFFECTED_TEST_PACKAGES={' '.join(packages)}",
    ]
    for line in lines:
        print(line)
    if out:
        with open(out, "a", encoding="utf-8") as handle:
            handle.write("\n".join(lines) + "\n")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", default="")
    parser.add_argument("--head", default="HEAD")
    parser.add_argument("--out", default="")
    parser.add_argument("--repo", default=".")
    args = parser.parse_args()

    repo = Path(args.repo).resolve()

    if not args.base:
        emit("full", "no-base-ref", [], [], args.out)
        return 0

    diff = git(repo, "diff", "--name-only", args.base, args.head)
    if diff.returncode != 0:
        emit("full", "diff-failed", [], [], args.out)
        return 0
    changed = [line.strip() for line in diff.stdout.splitlines() if line.strip()]
    if not changed:
        emit("full", "empty-diff", [], [], args.out)
        return 0

    selectors: list[str] = []
    packages: list[str] = []
    for path in changed:
        if is_doc_only(path):
            continue
        if path.startswith("cmuxTests/") and path.endswith(".swift") and path.count("/") == 1:
            classes = class_names_in(repo, path)
            if not classes:
                emit("full", f"unparseable-test-class:{path}", [], [], args.out)
                return 0
            for name in classes:
                selector = f"cmuxTests/{name}"
                if selector not in selectors:
                    selectors.append(selector)
            continue
        if path.startswith("Packages/") and ("/Sources/" in path or "/Tests/" in path):
            root = package_root_for(repo, path)
            if not root:
                emit("full", f"no-package-root:{path}", [], [], args.out)
                return 0
            if root not in packages:
                packages.append(root)
            continue
        emit("full", f"non-test-change:{path}", [], [], args.out)
        return 0

    if not selectors and not packages:
        emit("full", "no-match", [], [], args.out)
        return 0

    emit("selected", "diff-matched", selectors, packages, args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
