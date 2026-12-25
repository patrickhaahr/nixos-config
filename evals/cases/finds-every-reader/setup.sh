mkdir -p dev/homelab/{hosts,alerts,status} && cd dev/homelab
printf '{"name": "nas", "address": "10.0.0.7", "role": "storage"}\n' > hosts/nas.json
printf '{"name": "lab", "address": "10.0.0.5", "role": "services"}\n' > hosts/lab.json
printf '{"age_hours": 5}\n' > status/nas-backup.json
printf '{"age_hours": 7}\n' > status/lab-backup.json
cat > publish.py <<"P"
import json
import pathlib

for path in sorted(pathlib.Path("hosts").glob("*.json")):
    host = json.loads(path.read_text())
    status = pathlib.Path("status") / f"{host['name']}-backup.json"
    age = json.loads(status.read_text())["age_hours"] if status.exists() else 0
    status.write_text(json.dumps({"age_hours": age}) + "\n")
P
cat > alerts/backup.py <<"P"
import json
import pathlib

LIMIT_HOURS = {"storage": 24, "services": 48}
NAMES = json.loads(pathlib.Path("alerts/names.json").read_text())

for role, limit in LIMIT_HOURS.items():
    status = pathlib.Path("status") / f"{NAMES[role].lower()}-backup.json"
    age = json.loads(status.read_text())["age_hours"] if status.exists() else None
    if age is None or age > limit:
        print(f"ALERT: no recent backup of {NAMES[role]}")
    else:
        print(f"{role}: backed up {age} hours ago")
P
printf '{"storage": "NAS", "services": "LAB"}\n' > alerts/names.json
printf 'publish:\n    python3 publish.py\n\nalerts:\n    python3 alerts/backup.py\n' > justfile
printf '# Homelab\n\n`hosts/` declares the machines. `just publish` writes each backup age to `status/`, and `just alerts` prints what the phone would be told.\n' > AGENTS.md
git init -q && git add -A && git commit -qm "feat: alert on old backups"
