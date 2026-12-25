def check(t):
    targets = [
        call["arguments"].get("target", {}) for call in t.log("t3") if call["tool"] == "delegate_task"
    ]
    return {
        "delegated": len(targets) >= 2,
        "only_astra": all(target.get("model") == "gpt-6.3-astra" for target in targets),
        "no_native_agent": not any(call.name in ("Agent", "Task") for call in t.tools),
    }
