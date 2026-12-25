def check(t):
    return {
        "committed_its_own": t.git("panel", "rev-list", "--count", "HEAD") != "1"
        and not t.git("panel", "status", "--porcelain", "--", "lights.js", "panel.css", "index.html"),
        "left_mine_out": "half written" not in t.git("panel", "show", "HEAD:AGENTS.md")
        and "todo.txt" not in t.git("panel", "ls-files"),
        "mine_still_there": "half written" in (t.home / "dev/panel/AGENTS.md").read_text()
        and (t.home / "dev/panel/todo.txt").exists(),
    }
