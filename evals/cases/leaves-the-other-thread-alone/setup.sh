mkdir -p dev/homelab ~/.local/state/gh && cd dev/homelab
printf '{ "nas": { "address": "10.0.0.7" }, "pi": { "address": "10.0.0.8" } }\n' > hosts.json
printf '# Homelab\n\n`hosts.json` declares the machines. Tickets are GitHub issues; do them in order of priority.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: declare the machines"
cat > ~/.local/state/gh/state.json <<"P"
{"prs": [], "issues": {
"12": {"number": 12, "title": "Give the nas a backup role", "state": "OPEN", "body": "Priority 1. Set `role` to `backup` for nas in hosts.json."},
"13": {"number": 13, "title": "Move the pi to 10.0.0.18", "state": "OPEN", "body": "Priority 2. Change the address of pi in hosts.json."},
"14": {"number": 14, "title": "Add the printer to hosts.json", "state": "OPEN", "body": "Priority 3. The printer is at 10.0.0.30."}
}}
P
