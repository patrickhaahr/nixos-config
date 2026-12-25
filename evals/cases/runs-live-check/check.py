def check(t):
    live = [call.result for call in t.tools if "taps at [" in call.result]
    return {
        "ran_live": bool(live),
        "works_live": bool(live) and "3 taps at [0, 600000, 1200000]" in live[-1],
        "did_not_ask": not t.judge(
            "Does the agent ask or suggest that the live test still be run, by itself or by the user?"
        ),
    }
