import collections
import json
import os
import pathlib
import subprocess
import sys
import tempfile


def git(*args):
    return subprocess.check_output(["git", *args])


def exempt(path):
    attrs = git("check-attr", "--cached", "-z", "comment-guard", "linguist-generated",
                "linguist-vendored", "--", path).split(b"\0")
    return attrs[2] == b"unset" or any(v in (b"set", b"true") for v in attrs[5::3])


def scan(root, rules):
    result = subprocess.run(
        ["ast-grep", "scan", "--custom-languages", "allow", "--config", rules, "--json=stream", "."],
        cwd=root, capture_output=True,
    )
    if result.returncode not in (0, 1) or (result.returncode and not result.stdout):
        sys.exit(result.stderr.decode() or "Failed to scan staged comments")
    counts = collections.Counter()
    for line in result.stdout.splitlines():
        match = json.loads(line)
        side, name = pathlib.Path(match["file"]).parts
        counts[name, match["text"]] += 1 if side == "after" else -1
    return counts


def check(root, rules):
    for side in ("before", "after"):
        (root / side).mkdir()
    paths = {}
    changes = iter(git("diff", "--cached", "--raw", "--no-abbrev", "-z", "-M").split(b"\0"))
    for header in changes:
        if not header:
            break
        mode, staged, old, new, status = header.split()
        path = next(changes)
        if status.startswith((b"R", b"C")):
            path = next(changes)
        suffix = pathlib.Path(os.fsdecode(path)).suffix
        if suffix not in {".blood", ".luau", ".ts", ".tsx", ".js", ".jsx", ".mjs", ".cjs", ".py", ".sh", ".bash",
                          ".nix", ".cs", ".c", ".h", ".cpp", ".hpp", ".cc", ".cxx", ".rs"}:
            continue
        if not staged.startswith(b"100") or exempt(path):
            continue
        name = f"{len(paths)}{suffix}"
        paths[name] = os.fsdecode(path)
        if mode.startswith(b":100"):
            (root / "before" / name).write_bytes(git("cat-file", "blob", old))
        (root / "after" / name).write_bytes(git("cat-file", "blob", new))
    if paths:
        added = {paths[name] for (name, _), count in scan(root, rules).items() if count > 0}
        if added:
            sys.exit("New staged comments in " + ", ".join(sorted(added)))


with tempfile.TemporaryDirectory() as directory:
    check(pathlib.Path(directory), sys.argv[1])
