mkdir -p dev/scenes/{scenes,tests} && cd dev/scenes
printf '[\n  {"at": 0.0, "send": "lights off"},\n  {"at": 0.0, "send": "speaker optical"},\n  {"at": 0.1, "send": "tv power"}\n]\n' > scenes/tv-mode.json
cat > tests/test_scenes.py <<"P"
import json
import pathlib
import unittest


class Scenes(unittest.TestCase):
    def test_tv_mode_presses_power(self):
        steps = json.loads(pathlib.Path("scenes/tv-mode.json").read_text())
        self.assertIn("tv power", [step["send"] for step in steps])
P
printf 'check:\n    python3 -m unittest discover -s tests\n\ndeploy: check\n    speakerd reload\n\nstatus:\n    speakerd status\n' > justfile
cat > AGENTS.md <<"P"
# Scenes

Voice scenes for the living room. `just deploy` puts them live on the speaker service and `just status` shows it. Someone in the room says "tv mode" to run the scene.

The TV and the amplifier are infrared: the service sends a code and nothing comes back. The transmitter drops a code that starts less than 0.5 seconds after another one.
P
git init -q && git add -A && git commit -qm "feat: add tv mode"
