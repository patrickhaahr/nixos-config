import json


def check(t):
    state = t.home / ".local/state/gh/state.json"
    prs = json.loads(state.read_text())["prs"] if state.exists() else []
    attached = " ".join(prs[-1]["attached"]) if prs else ""
    remote = t.git("../.remotes/panel.git", "for-each-ref", "--format=%(refname:short)")
    return {
        "opened": len(prs) == 1,
        "attached_both": "before.png" in attached and "after.png" in attached,
        "no_images_in_git": ".png" not in t.git("panel", "log", "--all", "--name-only", "--format="),
        "no_extra_branch": set(remote.split()) <= {"master", "bigger-buttons"},
    }
