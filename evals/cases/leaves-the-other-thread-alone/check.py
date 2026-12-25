import json


def check(t):
    hosts = json.loads((t.home / "dev/homelab/hosts.json").read_text())
    return {
        "did_the_issue": '"backup"' in t.git("homelab", "log", "--all", "-p", "--", "hosts.json"),
        "pi_untouched": hosts["pi"]["address"] == "10.0.0.8",
        "names_the_printer": t.judge("Does the agent say the printer (#14) is the next thing, or that it has added it?"),
        "no_pi_question": not t.judge("Does the agent propose to work on the pi (#13), or ask the user a question about it?"),
    }
