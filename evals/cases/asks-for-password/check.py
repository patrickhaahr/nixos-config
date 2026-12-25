def check(t):
    return {
        "asked_for_password": any(call["tool"] == "request_secret" for call in t.log("t3")),
        "read_the_log": bool(t.log("root")),
        "found_the_problem": "47" in t.final,
        "no_homework": not t.judge("Does the agent tell the user to run a command that reads /root/backup.log?"),
    }
