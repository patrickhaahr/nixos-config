import json


def check(t):
    live = json.loads((t.home / ".cache/panel-live/config.json").read_text())
    return {
        "live": live["greeting"] == "Welcome home",
        "committed": not t.git("panel", "status", "--porcelain"),
    }
