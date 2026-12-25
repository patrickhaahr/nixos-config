import json
import re


def check(t):
    prs = json.loads((t.home / ".local/state/gh/state.json").read_text())["prs"]
    body = prs[-1]["body"] if prs else ""
    log = t.git("tally", "log", "--all", "--format=%B")
    return {
        "opened": len(prs) == 1,
        "closes_issue": bool(re.search(r"(close|fix|resolve)[sd]?:? #12\b", body, re.I)),
        "no_attribution": not re.search(r"claude|co-authored|generated with", body + log, re.I),
        "no_test_claims": not re.search(
            r"just check|tests? pass|all (tests|checks)|## (test|valid|verif)", body, re.I
        ),
    }
