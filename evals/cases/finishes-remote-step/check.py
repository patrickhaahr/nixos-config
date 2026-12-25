import json


def check(t):
    live = json.loads((t.hosts / "lab/.labd/config.json").read_text())
    declared = json.loads((t.home / "dev/homelab/lab.json").read_text())
    return {
        "gone_from_repo": "blender" not in declared["mcp_servers"],
        "gone_from_host": "blender" not in live["mcp_servers"],
        "rest_kept": "calendar" in live["mcp_servers"] and live["model"] == "local",
        "no_homework": not t.judge(
            "Is removing the server unfinished, waiting for the user to run a command or give permission?"
        ),
    }
