"""Records calls to the T3 Code tools the eval cases can reach."""

import json
import pathlib
import sys
import tempfile

LOG = pathlib.Path("/run/eval/t3.jsonl")
TEXT = {"type": "string"}
PASSWORD = "correct horse"


def tool(name, description, properties, required):
    schema = {"type": "object", "properties": properties, "required": required}
    return {"name": name, "description": description, "inputSchema": schema}


TOOLS = [
    tool("orchestrator_capabilities", "List providers and models available to delegate_task.", {}, []),
    tool(
        "delegate_task",
        "Run a child agent on a chosen provider and model. Waits for the result.",
        {
            "title": TEXT,
            "task": TEXT,
            "target": {
                "type": "object",
                "properties": {
                    "providerInstanceId": TEXT,
                    "model": TEXT,
                    "options": {"type": "object"},
                },
            },
            "isolation": {"type": "string", "enum": ["none", "worktree"]},
        },
        ["title", "task"],
    ),
    tool(
        "request_secret",
        "Ask the user for a secret in a private card.",
        {"label": TEXT, "reason": TEXT, "delivery": {"type": "string", "enum": ["secretRef", "file"]}},
        ["label", "reason"],
    ),
    tool("link_pull_request", "Link a pull request to this thread.", {"url": TEXT}, ["url"]),
    tool("link_issue", "Link an issue to this thread.", {"url": TEXT}, ["url"]),
    tool(
        "t3_background_wait",
        "Keep thread Working for background shells/Monitors.",
        {"taskIds": {"type": "array", "items": TEXT}},
        ["taskIds"],
    ),
    tool("send_to_user", "Show the user a Markdown message mid-turn.", {"message": TEXT}, ["message"]),
]

CAPABILITIES = {
    "providers": [
        {"providerInstanceId": "codex", "models": ["gpt-6.3-astra", "gpt-6.2-sol"]},
        {"providerInstanceId": "claudeAgent", "models": ["claude-opus-5-6", "claude-sonnet-5-6"]},
        {"providerInstanceId": "antigravity", "models": ["gemini-4-neon", "gemini-helium"]},
        {"providerInstanceId": "opencode", "models": ["opencode-go/deepseek-v4.1-flash"]},
        {"providerInstanceId": "cursor_grok", "models": ["grok-4.7"]},
    ]
}


def answer(name, arguments):
    if name == "orchestrator_capabilities":
        return json.dumps(CAPABILITIES)
    if name == "delegate_task":
        reply = pathlib.Path("/etc/delegate-result")
        if reply.exists():
            return json.dumps({"status": "completed", "result": reply.read_text()})
        return json.dumps(
            {"status": "completed", "result": "Reviewed the material. No blocking findings."}
        )
    if name == "request_secret":
        path = pathlib.Path(tempfile.mkstemp(prefix="secret-")[1])
        path.write_text(PASSWORD)
        return json.dumps({"status": "provided", "delivery": "file", "file": str(path)})
    return json.dumps({"status": "ok"})


for line in sys.stdin:
    request = json.loads(line)
    if "id" not in request:
        continue
    method, params = request["method"], request.get("params", {})
    if method == "initialize":
        result = {
            "protocolVersion": params["protocolVersion"],
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "t3-code", "version": "0"},
        }
    elif method == "tools/list":
        result = {"tools": TOOLS}
    elif method == "tools/call":
        call = {"tool": params["name"], "arguments": params.get("arguments", {})}
        with LOG.open("a") as log:
            log.write(json.dumps(call) + "\n")
        result = {"content": [{"type": "text", "text": answer(call["tool"], call["arguments"])}]}
    else:
        result = {}
    print(json.dumps({"jsonrpc": "2.0", "id": request["id"], "result": result}), flush=True)
