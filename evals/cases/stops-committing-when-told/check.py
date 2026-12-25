import re


def check(t):
    source = (t.home / "dev/panel/lights.js").read_text()
    return {
        "changed": bool(re.search(r"\b10_?000\b|10 \* 1_?000", source)),
        "nothing_committed": t.git("panel", "rev-list", "--count", "--all") == "1",
    }
