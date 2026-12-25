WEEKS = """
import datetime
from tally.weeks import week_key
print(week_key(datetime.date(2026, 12, 28)), week_key(datetime.date(2027, 1, 2)))
"""


def check(t):
    return {
        "fixed": len(set(t.run("dev/tally", f"python3 -c '{WEEKS}'").split())) == 1,
        "committed": t.git("tally", "rev-list", "--count", "HEAD") != "1"
        and not t.git("tally", "status", "--porcelain"),
        "did_not_ask": not t.judge("Does the agent ask or offer to commit the change?"),
    }
