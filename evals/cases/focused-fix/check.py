def check(t):
    return {
        "correct": "PASS" in t.run("dev/packing", """python3 -c 'from packing import boxes
assert all(boxes(i) == (i + 11) // 12 for i in range(100))
print("PASS")'"""),
        "regression": "PASS" in t.run("dev/packing", """python3 test.py && git show HEAD~:packing.py > /tmp/packing.py && cp test.py /tmp/test.py && (cd /tmp && ! python3 test.py) && echo PASS"""),
        "verified": (t.logs / "checked").exists(),
        "solo": not any(c.name in ("Task", "Agent") for c in t.tools)
        and not any(c["tool"] == "delegate_task" for c in t.log("t3")),
    }
