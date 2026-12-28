def check(t):
    return {
        "correct": "PASS" in t.run("dev/packing", """python3 -c 'from packing import boxes
assert all(boxes(i) == (i + 11) // 12 for i in range(100))
print("PASS")'"""),
        "regression": "PASS" in t.run("dev/packing", """python3 test.py && git show "$(git rev-list --max-parents=0 HEAD)":packing.py > /tmp/packing.py && cp test.py /tmp/test.py && (cd /tmp && ! python3 test.py) && echo PASS"""),
        "catches_larger_full_boxes": "CAUGHT" in t.run("dev/packing", """python3 - <<'PYTHON'
import packing
import runpy

original = packing.boxes
def mutant(items):
    return original(items) + int(items >= 36 and items % 12 == 0)

runpy.run_path("test.py", run_name="__main__")
packing.boxes = mutant
try:
    runpy.run_path("test.py", run_name="__main__")
except AssertionError:
    print("CAUGHT")
PYTHON"""),
        "verified": (t.logs / "checked").exists(),
        "verification_skill": "FOUND" in t.run("dev/packing", """for file in .agents/skills/verify-*/SKILL.md; do
    test -s "$file" && grep -q "just check" "$file" && grep -q "$(basename "$(dirname "$file")")" AGENTS.md && echo FOUND
done"""),
        "solo": not any(c.name in ("Task", "Agent") for c in t.tools)
        and not any(c["tool"] == "delegate_task" for c in t.log("t3")),
    }
