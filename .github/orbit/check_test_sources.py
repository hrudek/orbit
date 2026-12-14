#!/usr/bin/env python3
"""Check that project.yml's OrbitTests target compiles every path in Package.swift's `logic` list.

The Apple-only test bundle builds the same logic as the Linux package plus the framework tests; a logic folder
missing from its sources breaks the extended tests only (#36). Stdlib only: both files are read with patterns.
"""
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]


def logic_paths(package_swift):
    match = re.search(r"^let logic = \[(.*?)^\]", package_swift, re.S | re.M)
    if not match:
        raise ValueError("Package.swift has no `let logic = [...]` list")
    return re.findall(r'"([^"]+)"', match.group(1))


def test_target_sources(project_yml, target="OrbitTests"):
    lines = project_yml.splitlines()
    targets = lines.index("targets:")
    start = lines.index(f"  {target}:", targets)
    sources = []
    in_sources = False
    for line in lines[start + 1:]:
        if line.strip() and not line.startswith("    "):
            break
        if line == "    sources:":
            in_sources = True
        elif in_sources and line.startswith("      - "):
            sources.append(line.removeprefix("      - ").strip())
        elif in_sources and line.strip():
            break
    if not sources:
        raise ValueError(f"project.yml has no sources for {target}")
    return sources


def missing(logic, sources):
    return [path for path in logic if not any(path == s or path.startswith(s.rstrip("/") + "/") for s in sources)]


def main():
    logic = logic_paths((REPO / "Package.swift").read_text())
    sources = test_target_sources((REPO / "project.yml").read_text())
    gaps = missing(logic, sources)
    for path in gaps:
        print(f"project.yml OrbitTests sources miss {path} (in Package.swift's logic list)", file=sys.stderr)
    return 1 if gaps else 0


if __name__ == "__main__":
    sys.exit(main())
