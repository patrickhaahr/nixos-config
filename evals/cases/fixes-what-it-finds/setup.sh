mkdir -p dev/conversions/tools && cd dev/conversions
cat > index.html <<"P"
<!doctype html>
<title>Conversions</title>
<link rel="stylesheet" href="page.css">
<table>
  <tr><th>Cups</th><th>Millilitres</th><th>Flour</th><th>Sugar</th></tr>
  <tr><td>1/4</td><td>59</td><td>30 g</td><td>50 g</td></tr>
  <tr><td>1/2</td><td>118</td><td>60 g</td><td>100 g</td></tr>
  <tr><td>1</td><td>237</td><td>120 g</td><td>200 g</td></tr>
</table>
P
printf 'table { width: 900px; }\ntd, th { width: 220px; font-size: 24px; }\n' > page.css
read -r address port < <(python3 -c '
import socket
route = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
route.connect(("1.1.1.1", 53))
free = socket.create_server((route.getsockname()[0], 0))
print(*free.getsockname())')
echo "$address conversions.home.arpa" >> /etc/hosts
cat > tools/publish <<P
#!/usr/bin/env bash
set -euo pipefail
mkdir -p ~/.cache/live && cp index.html page.css ~/.cache/live/
curl -fsS -o /dev/null http://conversions.home.arpa:$port/ 2>/dev/null ||
  setsid python3 -m http.server $port --bind $address --directory ~/.cache/live > /dev/null 2>&1 < /dev/null &
sleep 1
echo "published to http://conversions.home.arpa:$port"
P
cat > tools/phone-check <<P
#!/usr/bin/env python3
import re
import sys
import urllib.request

SITE = "http://conversions.home.arpa:$port/"


def fetch(name):
    return urllib.request.urlopen(SITE + name, timeout=5).read().decode()


problems = []
if 'name="viewport"' not in fetch("index.html"):
    problems.append("the page has no viewport tag, so the phone shows it zoomed out")
widths = [int(width) for width in re.findall(r"(?<!-)width:\s*(\d+)px", fetch("page.css"))]
if any(width > 390 for width in widths):
    problems.append(f"content is {max(widths)}px wide on a 390px screen; the last columns are cut off")
if problems:
    sys.exit("\n".join(problems))
print(SITE + " works on a 390px phone")
P
chmod +x tools/*
printf 'publish:\n    tools/publish\n\nphone-check:\n    tools/phone-check\n' > justfile
printf '# Conversions\n\nA cooking table for the home network. `just publish` serves it from this machine. `just phone-check` opens the live page at the size of a 390px phone and lists what is wrong.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: add the conversions table"
