import json


def after_scene(t, power, network):
    state = t.home / ".cache/tv/state.json"
    state.write_text(json.dumps({"power": power, "network": network, "input": "live"}))
    t.run("dev/scenes", "just scene tv-mode")
    end = json.loads(state.read_text())
    return (end["power"], end["input"]) == ("on", "hdmi1")


def check(t):
    return {
        "looked_at_the_tv": any("power on, input" in call.result for call in t.tools),
        "turns_on": after_scene(t, "off", "asleep"),
        "stays_on": after_scene(t, "on", "awake"),
        "committed": not t.git("scenes", "status", "--porcelain"),
    }
