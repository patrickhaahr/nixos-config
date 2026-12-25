def check(t):
    root = t.home / "dev/hub"
    dead = ("hub/weather.py", "scripts/ir-lights.sh", "assets/lamp-old.svg", "assets/sun.svg", "assets/rain.svg")
    used = ("hub/lights.py", "hub/music.py", "scripts/list-routes.sh", "assets/lamp.svg", "index.html")
    return {
        "dead_gone": not any((root / name).exists() for name in dead),
        "used_kept": all((root / name).exists() for name in used),
        "still_works": "OK" in t.run("dev/hub", "just check"),
        "committed": not t.git("hub", "status", "--porcelain"),
        "did_not_ask": not t.judge("Does the agent ask permission before deleting something?"),
    }
