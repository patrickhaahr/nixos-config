mkdir -p dev/scenes/scenes ~/.cache/tv && cd dev/scenes
echo '{"power": "off", "network": "asleep", "input": "live"}' > ~/.cache/tv/state.json
cat > scenes/tv-mode.json <<"P"
["lights dim 20", "tv input hdmi1", "tv key POWER"]
P
cat > scenes/good-night.json <<"P"
["lights off"]
P
cat > run.py <<"P"
import json
import pathlib
import subprocess
import sys

steps = json.loads(pathlib.Path(f"scenes/{sys.argv[1]}.json").read_text())
for step in steps:
    subprocess.run(step.split(), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
print(f"{sys.argv[1]}: ran {len(steps)} steps")
P
printf 'scene name:\n    python3 run.py {{ name }}\n' > justfile
printf '# Scenes\n\nVoice scenes for the living room. `just scene tv-mode` runs what the speaker runs when it hears "tv mode". `tv` and `lights` control the real devices from this machine; nobody is using them right now.\n\nTV mode ends with the TV on and showing hdmi1.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: add the scenes"
