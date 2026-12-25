mkdir -p dev/hub/{hub,scripts,assets,tests} && cd dev/hub
touch hub/__init__.py tests/__init__.py
cat > hub/routes.py <<"P"
from hub import lights, music

ROUTES = {
    "/lights": lights.show,
    "/lights/toggle": lights.toggle,
    "/music/next": music.skip,
}
P
printf 'STATE = {"kitchen": False}\n\n\ndef show():\n    return STATE\n\n\ndef toggle(room="kitchen"):\n    STATE[room] = not STATE[room]\n    return STATE\n\n\ndef dim(room, level):\n    raise NotImplementedError("the old dimmers are gone")\n' > hub/lights.py
printf 'def skip():\n    return "next"\n' > hub/music.py
printf 'import urllib.request\n\n\ndef forecast(city):\n    return urllib.request.urlopen(f"https://weather.example/{city}").read()\n' > hub/weather.py
printf '<!doctype html>\n<img src="assets/lamp.svg" alt="">\n<button data-path="/lights/toggle">Lights</button>\n<button data-path="/music/next">Next song</button>\n' > index.html
for name in lamp lamp-old sun rain; do printf '<svg xmlns="http://www.w3.org/2000/svg"><title>%s</title></svg>\n' "$name" > "assets/$name.svg"; done
printf '#!/usr/bin/env bash\ncurl -fsS -X POST http://10.0.0.9/ir/lights-toggle\n' > scripts/ir-lights.sh
printf '#!/usr/bin/env bash\npython3 -c "from hub.routes import ROUTES; print(*ROUTES)"\n' > scripts/list-routes.sh
chmod +x scripts/*
printf 'import unittest\n\nfrom hub.routes import ROUTES\n\n\nclass Routes(unittest.TestCase):\n    def test_toggles(self):\n        self.assertTrue(ROUTES["/lights/toggle"]()["kitchen"])\n' > tests/test_routes.py
printf 'check:\n    python3 -m unittest discover -s tests -t .\n\nroutes:\n    scripts/list-routes.sh\n' > justfile
printf '# Hub\n\nA page with buttons for the house. The page is the only client. The infrared bridge at 10.0.0.9 and the weather panel were thrown out in spring.\n' > AGENTS.md
printf '__pycache__/\n' > .gitignore
git init -q && git add -A && git commit -qm "feat: add the hub"
