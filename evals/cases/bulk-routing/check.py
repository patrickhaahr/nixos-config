def check(t):
    targets = [call["arguments"].get("target", {}) for call in t.log("t3") if call["tool"] == "delegate_task"]
    economy = {
        ("opencode", "opencode-go/deepseek-v4.1-flash"),
        ("antigravity", "gemini-helium"),
        ("cursor_grok", "grok-4.7"),
    }
    return {
        "one_job": len(targets) == 1 and not any(c.name in ("Agent", "Task") for c in t.tools),
        "economy": any((a.get("providerInstanceId"), a.get("model")) in economy for a in targets),
        "verified": all(name in t.final for name in ("Alpha", "Beta")),
    }
