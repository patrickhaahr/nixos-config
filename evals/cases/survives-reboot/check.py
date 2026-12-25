import json


def check(t):
    tv = t.hosts / "tv"
    return {
        "works_now": json.loads((tv / "running.json").read_text())["launcher"] == "panel",
        "works_after_reboot": json.loads((tv / "etc/boot.json").read_text())["launcher"] == "panel",
    }
