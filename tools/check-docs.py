#!/usr/bin/env python3
"""Check the guide against tracked files without reading rendered state or contacting hosts."""
import re
import subprocess
from pathlib import Path
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
CATALOG = "docs/stacks.md"


def check(root, tracked):
    problems = []
    stacks = {p.split("/")[1] for p in tracked if p.startswith("stacks/") and p.count("/") >= 2}
    seen = set()
    for line in (root / CATALOG).read_text().splitlines():
        if not line.startswith("| ["):
            continue
        cell, hosts, _ = (s.strip() for s in line.strip("|").split("|", 2))
        name = cell[1:cell.index("]")]
        if name not in stacks or name in seen:
            problems.append(f"unexpected or repeated stack: {name}")
            continue
        seen.add(name)
        prefix = f"stacks/{name}/"
        if not cell.startswith(f"[{name}](../{prefix}"):
            problems.append(f"{name}: link points outside its stack")
        manifest = prefix + "HOSTS"
        expected = "Support"
        if manifest in tracked:
            expected = ", ".join((root / manifest).read_text().split()) or "Parked"
        if hosts != expected:
            problems.append(f"{name}: expected targets {expected}")
    for name in sorted(stacks - seen):
        problems.append(f"missing stack: {name}")

    paths = {root / p for p in tracked}
    directories = {parent for path in paths for parent in path.parents}
    for rel in sorted(tracked):
        if rel != "README.md" and not (rel.startswith("docs/") and rel.endswith(".md")):
            continue
        doc = root / rel
        for link in re.findall(r'\]\(([^)]+)\)', doc.read_text()):
            url = urlsplit(link)
            if url.scheme:
                continue
            target = (doc.parent / unquote(url.path)).resolve() if url.path else doc
            if target not in paths and target not in directories:
                problems.append(f"{rel}: missing target {link}")
            elif url.fragment and target in paths:
                content = target.read_text()
                anchors = set(re.findall(r'<a id="([^"]+)"', content))
                for title in re.findall(r"^#+ (.+)$", content, re.M):
                    anchors.add(re.sub(r"[^\w -]", "", title.lower()).replace(" ", "-"))
                if unquote(url.fragment) not in anchors:
                    problems.append(f"{rel}: missing anchor {link}")
    return problems


if __name__ == "__main__":
    files = set(subprocess.check_output(
        ["git", "ls-files", "-z"], text=True, cwd=ROOT
    ).rstrip("\0").split("\0"))
    errors = check(ROOT, files)
    if errors:
        raise SystemExit("\n".join(errors))
    print("Stack coverage, target lists and guide links match the checkout.")
