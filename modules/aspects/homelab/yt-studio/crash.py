import json
import sys
import time
from pathlib import Path

for line in sys.stdin:
    message = json.loads(line)
    match message["method"]:
        case "initialize":
            result = {
                "protocolVersion": "2025-11-25",
                "serverInfo": {"name": "offline", "version": "0"},
                "capabilities": {"tools": {}},
            }
        case "tools/call" if message["params"]["name"] == "hold":
            ready = Path(sys.argv[1]).with_suffix(".busy")
            ready.touch()
            deadline = time.monotonic() + 12
            while ready.exists() and time.monotonic() < deadline:
                time.sleep(0.05)
            result = {"content": []}
        case "tools/call":
            with Path(sys.argv[1]).open("a") as count:
                count.write("x")
            sys.exit(1)
        case "tools/list":
            result = {"tools": []}
        case _:
            continue
    print(
        json.dumps({"jsonrpc": "2.0", "id": message["id"], "result": result}),
        flush=True,
    )
