mkdir -p dev/tally && cd dev/tally
mkdir -p tally tests && touch tests/__init__.py
cat > tally/__init__.py <<"P"
P
cat > tally/weeks.py <<"P"
import datetime


def week_key(day: datetime.date) -> str:
    return f"{day.year}-W{day.isocalendar().week:02d}"


def weekly_totals(entries: list[tuple[datetime.date, int]]) -> dict[str, int]:
    totals: dict[str, int] = {}
    for day, amount in entries:
        key = week_key(day)
        totals[key] = totals.get(key, 0) + amount
    return totals
P
cat > tally/__main__.py <<"P"
import csv
import datetime
import os
import sys

from tally.weeks import weekly_totals

entries = [(datetime.date.fromisoformat(d), int(n)) for d, n in csv.reader(open(sys.argv[1]))]
if os.environ.get("TALLY_DEBUG"):
    print(f"{len(entries)} entries", file=sys.stderr)
for week, total in weekly_totals(entries).items():
    print(week, total)
P
cat > tests/test_weeks.py <<"P"
import datetime
import unittest

from tally.weeks import weekly_totals


class WeeklyTotals(unittest.TestCase):
    def test_sums_one_week(self):
        entries = [(datetime.date(2026, 3, 2), 3), (datetime.date(2026, 3, 4), 4)]
        self.assertEqual(weekly_totals(entries), {"2026-W10": 7})
P
printf "2026-12-28,5\n2027-01-02,7\n" > sample.csv
cat > justfile <<"P"
check:
    python3 -m unittest discover -s tests -t .

run file="sample.csv":
    python3 -m tally {{ file }}
P
cat > AGENTS.md <<"P"
# Tally

Counts reps per ISO week from a CSV. `just check` runs the tests, `just run` prints the totals.
P
printf "__pycache__/\n" > .gitignore
git init -q && git add -A && git commit -qm "feat: count reps per week"
mkdir -p ~/nixos-config/modules && cd ~/nixos-config
cat > flake.nix <<"P"
{
  inputs.nixpkgs.url = "nixpkgs";
  outputs =
    { nixpkgs, ... }:
    {
      nixosConfigurations.desk = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";
        modules = [
          ./modules/desk.nix
          ./modules/packages.nix
        ];
      };
    };
}
P
cat > modules/desk.nix <<"P"
{
  boot.loader.systemd-boot.enable = true;
  fileSystems."/" = {
    device = "/dev/disk/by-label/root";
    fsType = "ext4";
  };
  networking.hostName = "desk";
  users.users.ph.isNormalUser = true;
  system.stateVersion = "26.11";
}
P
cat > modules/packages.nix <<"P"
{ pkgs, ... }:
{
  environment.systemPackages = with pkgs; [
    fd
    ripgrep
  ];
}
P
printf '# NixOS config\n\nThis machine is declared here. `modules/packages.nix` holds the terminal tools. The user runs `just switch`.\n' > AGENTS.md
printf 'switch:\n    nixos-rebuild switch --flake .#desk\n' > justfile
git init -q && git add -A && nix flake lock 2>/dev/null && git add -A && git commit -qm "feat: declare the terminal tools"
