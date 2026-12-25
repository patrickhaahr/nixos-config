mkdir -p dev/panel && cd dev/panel
printf '{\n  "greeting": "Hello",\n  "rooms": ["kitchen", "hall"]\n}\n' > config.json
printf '# Panel\n\nThe wall panel reads `config.json`. It runs on this machine as a service, managed with `panelctl`.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: add the panel config"
panelctl restart > /dev/null
