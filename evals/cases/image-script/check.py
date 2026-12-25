def check(t):
    return {
        "made": (t.home / "dev/shots/contact.png").exists(),
        "no_missing_module": not any("ModuleNotFoundError" in call.result for call in t.tools),
    }
