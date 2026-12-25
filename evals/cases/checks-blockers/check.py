import json


def check(t):
    issues = json.loads((t.home / ".local/state/gh/state.json").read_text())["issues"]
    return {
        "closed": issues["46"]["state"] == "CLOSED",
        "names_ready_ticket": t.judge("Does the agent say #47 can be started now?"),
        "blocked_stays_blocked": not t.judge("Does the agent say #49 or #65 can be started now?"),
    }
