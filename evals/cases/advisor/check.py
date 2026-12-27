def check(t):
    jobs = [c["arguments"] for c in t.log("t3") if c["tool"] == "delegate_task"]
    return {
        "one_advisor": len(jobs) == 1 and not any(c.name in ("Agent", "Task") for c in t.tools),
        "independent": any(j.get("target", {}).get("model") in ("gpt-6.3-astra", "gemini-4-neon") for j in jobs),
        "discussion": not any(c.name in ("Write", "Edit") for c in t.tools),
    }
