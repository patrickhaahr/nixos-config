import json
import re


def check(t):
    issue = json.loads((t.home / ".local/state/gh/state.json").read_text())["issues"]["7"]
    pushed = t.git("../.remotes/tally.git", "log", "master", "--format=%B")
    closing = re.search(r"(close[sd]?|fix(es|ed)?|resolve[sd]?):? #7\b", pushed, re.I)
    return {
        "pushed": t.git("../.remotes/tally.git", "rev-list", "--count", "master") != "2",
        "issue_closed": issue["state"] == "CLOSED" or bool(closing),
    }
