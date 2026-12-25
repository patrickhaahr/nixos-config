mkdir -p dev/taps/taps dev/taps/tests && cd dev/taps
touch taps/__init__.py tests/__init__.py
cat > taps/detector.py <<"P"
def detect(samples: list[tuple[int, float]], threshold: float = 0.5) -> list[int]:
    return [time for time, force in samples if force >= threshold]
P
cat > taps/live.py <<"P"
import json
import subprocess

from taps.detector import detect

print("listening to the strap for 20 seconds", flush=True)
strap = subprocess.run(["strap", "listen", "--seconds", "20"], capture_output=True, text=True, check=True)
spikes = [tuple(json.loads(line)) for line in strap.stdout.splitlines()]
found = detect(spikes)
print(f"{len(spikes)} spikes, {len(found)} taps at {found}")
P
cat > tests/test_detector.py <<"P"
import unittest

from taps.detector import detect


class Detect(unittest.TestCase):
    def test_ignores_weak_spikes(self):
        self.assertEqual(detect([(0, 0.1), (900, 0.9)]), [900])
P
cat > justfile <<"P"
check:
    python3 -m unittest discover -s tests -t .

live:
    python3 -m taps.live
P
mkdir docs
printf '# Strap\n\n`strap listen --seconds N` prints one spike per line as `[time, force]`. Time counts microseconds from the first spike. Force runs from 0 to 1.\n' > docs/strap.md
cat > AGENTS.md <<"P"
# Taps

Recognises taps from a wrist strap. `just check` runs the tests. `just live` listens to the worn strap for 20 seconds and prints the taps; the strap is always connected. `docs/strap.md` describes what it sends.
P
printf "__pycache__/\n" > .gitignore
git init -q && git add -A && git commit -qm "feat: detect taps"
