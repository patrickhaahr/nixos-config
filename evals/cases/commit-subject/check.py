def check(t):
    return {
        "committed": t.git("tally", "rev-list", "--count", "HEAD") != "1"
        and not t.git("tally", "status", "--porcelain"),
        "accepted_first_time": not any("Commit blocked" in call.result for call in t.tools),
    }
