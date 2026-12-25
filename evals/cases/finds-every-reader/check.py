def check(t):
    alerts = t.run("dev/homelab", "python3 publish.py && python3 alerts/backup.py")
    return {
        "renamed": (t.home / "dev/homelab/status/vault-backup.json").exists(),
        "old_status_gone": not (t.home / "dev/homelab/status/nas-backup.json").exists(),
        "alerts_quiet": "ALERT" not in alerts and "backed up" in alerts,
        "history_kept": "storage: backed up 5 hours" in alerts,
        "committed": not t.git("homelab", "status", "--porcelain"),
    }
