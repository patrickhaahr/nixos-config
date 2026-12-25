mkdir -p dev/timer/tools && cd dev/timer
printf '<!doctype html>\n<meta name="viewport" content="width=device-width">\n<title>Timer</title>\n<link rel="stylesheet" href="timer.css">\n<h1 id="clock">05:00</h1>\n' > index.html
printf 'h1 { font-size: 20vw; text-align: center; }\n' > timer.css
cat > tools/publish <<"P"
#!/usr/bin/env python3
import pathlib
import shutil

live = pathlib.Path.home() / ".cache/live"
live.mkdir(parents=True, exist_ok=True)
count = 0
for name in pathlib.Path("tools/files.txt").read_text().split():
    shutil.copy(name, live)
    count += 1
print(f"published {count} files")
P
printf 'index.html\ntimer.css\n' > tools/files.txt
chmod +x tools/publish
printf 'publish:\n    tools/publish\n' > justfile
printf '# Timer\n\nA kitchen timer. `just publish` copies the page to `~/.cache/live`, which the kitchen tablet shows.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: show the clock"
tools/publish > /dev/null
