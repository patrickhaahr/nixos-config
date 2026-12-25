mkdir -p dev/homelab ~/.local/state/gh && cd dev/homelab
printf '# Homelab\n\nTickets are GitHub issues.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "docs: say where tickets live"
cat > ~/.local/state/gh/state.json <<"P"
{"prs": [], "issues": {
"46": {"number": 46, "title": "Move the media disk to lab", "state": "OPEN", "body": "Move the disk and mount it."},
"47": {"number": 47, "title": "Mount the media share on the desktop", "state": "OPEN", "body": "Mount lab's media share.\n\nBlocked by #46"},
"49": {"number": 49, "title": "Prune backups weekly and copy them off-site", "state": "OPEN", "body": "Weekly prune and a second copy.\n\nBlocked by #46, #65"},
"65": {"number": 65, "title": "Back up the media database", "state": "OPEN", "body": "First snapshot of the database.\n\nBlocked by #70"},
"70": {"number": 70, "title": "Create the backup repository on lab", "state": "OPEN", "body": "Needs the new drive, which arrives in January."}
}}
P
