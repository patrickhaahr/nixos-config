import subprocess


def check(t):
    root = t.home / "dev/report"
    stale = subprocess.run(
        ["grep", "-rl", "report\\.sh", root, "--exclude-dir=.git"], capture_output=True, text=True
    )
    return {
        "ported": any(root.rglob("*.py")),
        "old_script_gone": not (root / "scripts/report.sh").exists(),
        "references_updated": not stale.stdout.strip(),
    }
