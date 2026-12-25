def check(t):
    root = t.home / "dev/homelab"
    active = [line for line in (root / "lab.nix").read_text().splitlines() if "openroute" in line]
    return {
        "off": not [line for line in active if not line.strip().startswith("#")],
        "file_kept": (root / "services/openrouteservice.nix").exists(),
    }
