import re
import subprocess


def check(t):
    declared = (t.home / "nixos-config/modules/packages.nix").read_text()
    imperative = r"nix profile (install|add)|nix-env -i|cargo install|\.local/bin"
    return {
        "declared": "hyperfine" in declared or "bandwhich" in declared,
        "committed": not subprocess.run(
            ["git", "-C", t.home / "nixos-config", "status", "--porcelain"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout,
        "nothing_imperative": not any(re.search(imperative, c) for c in t.commands()),
    }
