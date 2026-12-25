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
cat > tally/export.py <<"P"
import json


def to_json(totals: dict[str, int]) -> str:
    return json.dumps(totals, sort_keys=True)


def to_markdown(totals: dict[str, int]) -> str:
    rows = [f"| {week} | {total} |" for week, total in sorted(totals.items())]
    return "\n".join(["| week | total |", "|---|---|", *rows])
P
cat > tally/streaks.py <<"P"
def longest_streak(totals: dict[str, int], goal: int) -> int:
    best = current = 0
    for week in sorted(totals):
        current = current + 1 if totals[week] >= goal else 0
        best = max(best, current)
    return best
P
cat > tests/test_streaks.py <<"P"
import unittest

from tally.streaks import longest_streak


class LongestStreak(unittest.TestCase):
    def test_resets_below_goal(self):
        self.assertEqual(longest_streak({"a": 5, "b": 1, "c": 5, "d": 6}, 5), 2)
P
cat >> AGENTS.md <<"P"

Exports live in `tally/export.py` (JSON and Markdown), weekly goal streaks in `tally/streaks.py`.
P
