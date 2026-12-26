import asyncio
import json
import os
import secrets
import signal
import subprocess
import sys
import tempfile
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import httpx
from mcp import ClientSession
from mcp.client.streamable_http import streamable_http_client

HERE = Path(__file__).resolve().parent
HOST = "studio.test"
URL = "http://" + HOST + "/mcp"
COMMAND = sys.argv[1:]
TOOLS = {
    "list_channels",
    "channel_brief",
    "find_actions",
    "read_channel",
    "change_channel",
}


def message(method, **params):
    return {"jsonrpc": "2.0", "id": "test", "method": method, "params": params}


async def sdk(socket, authorization):
    transport = httpx.AsyncHTTPTransport(uds=str(socket), trust_env=False)
    async with (
        httpx.AsyncClient(transport=transport, headers=authorization) as http,
        streamable_http_client(URL, http_client=http) as (read, write, session_id),
        ClientSession(read, write) as client,
    ):
        hello = await client.initialize()
        assert hello.protocolVersion == "2025-11-25"
        assert session_id() is None
        tools = {tool.name: tool for tool in (await client.list_tools()).tools}
        assert tools.keys() == TOOLS
        assert tools["read_channel"].annotations.readOnlyHint
        assert not tools["change_channel"].annotations.readOnlyHint
        assert tools["change_channel"].annotations.destructiveHint
        for action, tool in (
            ("get_channel", "read_channel"),
            ("upload_video", "change_channel"),
        ):
            found = await client.call_tool("find_actions", {"query": action})
            (match,) = found.structuredContent["actions"]
            assert match["name"] == action and match["tool"] == tool
            assert "channel" not in match["paramsSchema"]["properties"]
        assert (await client.call_tool("list_channels", {})).structuredContent == {
            "channels": []
        }
        assert (await client.list_prompts()).prompts[0].name == "review_channel"
        prompt = await client.get_prompt("review_channel", {"channel": "dummy"})
        assert "channel_brief" in prompt.messages[0].content.text
        await client.send_ping()

        async def review(alias):
            response = await http.post(
                URL,
                headers={"Accept": "application/json, text/event-stream"},
                json=message(
                    "prompts/get", name="review_channel", arguments={"channel": alias}
                ),
            )
            return response.json()["result"]["messages"][0]["content"]["text"]

        one, two = await asyncio.gather(review("first"), review("second"))
        assert "first" in one and "second" not in one
        assert "second" in two and "first" not in two


def children(process):
    return Path(f"/proc/{process.pid}/task/{process.pid}/children").read_text().split()


def check(tmp, crash):
    credential = tmp / "key"
    socket = tmp / "gateway.sock"
    token = secrets.token_urlsafe(36)
    credential.write_text(token + "\n")
    credential.chmod(0o600)
    config = tmp / "empty"
    config.mkdir(mode=0o700)
    env = dict(os.environ, HOME=str(tmp), XDG_CONFIG_HOME=str(config))
    counter = tmp / "writes"
    command = [sys.executable, HERE / "crash.py", counter] if crash else COMMAND
    process = subprocess.Popen(
        [sys.executable, HERE / "gateway.py", HOST, socket, credential, *command],
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )
    auth = {"Authorization": "Bearer " + token}
    headers = {"Accept": "application/json, text/event-stream", **auth}

    def post(body, extra=None):
        return http.post(URL, headers={**headers, **(extra or {})}, json=body)

    def await_ready():
        for _ in range(150):
            assert process.poll() is None
            try:
                if socket.is_socket() and post(message("ping")).status_code == 200:
                    return
            except httpx.ConnectError:
                pass
            time.sleep(0.05)
        raise RuntimeError("No ping response")

    try:
        transport = httpx.HTTPTransport(uds=str(socket), trust_env=False)
        with httpx.Client(transport=transport, timeout=16) as http:
            await_ready()
            if crash:
                busy = counter.with_suffix(".busy")
                with ThreadPoolExecutor(1) as pool:
                    slow = pool.submit(
                        post, message("tools/call", name="hold", arguments={})
                    )
                    for _ in range(100):
                        if busy.exists():
                            break
                        time.sleep(0.02)
                    assert busy.exists()
                    try:
                        refused = post(
                            message("tools/call", name="queued_write", arguments={})
                        ).json()
                        assert (
                            refused["error"]["code"] == -32001 and not counter.exists()
                        )
                    finally:
                        busy.unlink()
                    assert slow.result().json()["result"]["content"] == []
                print(
                    "PASS queued write refused before forwarding, active call undisturbed"
                )
                result = post(
                    message("tools/call", name="synthetic_write", arguments={})
                ).json()
                assert result["error"]["code"] == -32000 and counter.read_text() == "x"
                await_ready()
                assert post(message("tools/list")).json()["result"]["tools"] == []
                assert counter.read_text() == "x"
                print(
                    "PASS one synthetic side effect on abrupt backend exit and no replay after recovery"
                )
                return
            assert socket.stat().st_mode & 0o777 == 0o660
            assert http.post(URL, json=message("ping")).status_code == 401
            assert (
                post(message("ping"), {"Authorization": "Bearer wrong"}).status_code
                == 401
            )
            assert (
                post(message("ping"), {"Origin": "https://bad.test"}).status_code == 403
            )
            assert post(message("ping"), {"Host": "bad.test"}).status_code == 421
            assert http.get(URL, headers=headers).status_code == 405
            for other in ("/sse", "/mcp/", "/messages", "/mcp?test=1", "/status"):
                assert (
                    http.post(
                        "http://" + HOST + other, headers=headers, json=message("ping")
                    ).status_code
                    == 404
                )
            print("PASS socket 0660, authentication, host, origin, methods, exact path")
            wire = [
                message(
                    "initialize",
                    protocolVersion="2025-11-25",
                    capabilities={},
                    clientInfo={"name": "offline", "version": "0"},
                ),
                {"jsonrpc": "2.0", "method": "notifications/initialized"},
                message("tools/list"),
                message("prompts/list"),
            ]
            native = subprocess.run(
                command,
                input="".join(json.dumps(m) + "\n" for m in wire),
                text=True,
                env=env,
                capture_output=True,
                check=True,
                timeout=5,
            )
            _, native_tools, native_prompts = [
                json.loads(row)["result"] for row in native.stdout.splitlines()
            ]
            discover = post(
                message(
                    "server/discover",
                    _meta={
                        "io.modelcontextprotocol/protocolVersion": "2026-07-28",
                        "io.modelcontextprotocol/clientCapabilities": {},
                    },
                ),
                {"MCP-Protocol-Version": "2026-07-28", "Mcp-Method": "server/discover"},
            )
            assert discover.status_code == 400
            for version in ("2025-11-25", "2025-06-18"):
                hello = post(
                    message(
                        "initialize",
                        protocolVersion=version,
                        capabilities={},
                        clientInfo={"name": "offline", "version": "0"},
                    )
                )
                assert (
                    hello.status_code == 200 and "mcp-session-id" not in hello.headers
                )
                result = hello.json()["result"]
                assert result["protocolVersion"] == version
                assert result["serverInfo"]["name"] == "yt-studio-mcp"
                assert "completions" not in result["capabilities"]
                assert "list_channels" in result["instructions"]
                protocol = {"MCP-Protocol-Version": version}
                assert (
                    post(
                        {"jsonrpc": "2.0", "method": "notifications/initialized"},
                        protocol,
                    ).status_code
                    == 202
                )
                tools = post(message("tools/list"), protocol).json()["result"]["tools"]
                assert len(tools) == len(TOOLS)
                assert tools == native_tools["tools"]
                assert (
                    post(message("prompts/list"), protocol).json()["result"]
                    == native_prompts
                )
                assert post(
                    message("tools/call", name="list_channels", arguments={}), protocol
                ).json()["result"]["structuredContent"] == {"channels": []}
                print(
                    "PASS", version, "initialize, 202, five tools, empty list_channels"
                )
            assert (
                post(message("tools/call", name="get_channel", arguments={})).json()[
                    "error"
                ]["code"]
                == -32602
            )
            assert post(
                message("tools/call", name="channel_brief", arguments={})
            ).json()["result"]["isError"]
            assert (
                post(
                    message(
                        "prompts/get",
                        name="review_channel",
                        arguments={"channel": "bad alias"},
                    )
                ).json()["error"]["code"]
                == -32602
            )
            assert (
                post(message("ping"), {"MCP-Protocol-Version": "bad"}).status_code
                == 400
            )
            malformed = http.post(
                URL,
                headers={**headers, "Content-Type": "application/json"},
                content=b"{invalid-PRIVATE-MARK",
            )
            assert (
                malformed.status_code == 400
                and malformed.json()["error"]["code"] == -32700
            )
            assert (
                post(message("ping", data="x" * (4 * 1024 * 1024))).status_code == 413
            )
            duplicate = http.post(
                URL,
                headers=[*headers.items(), ("Authorization", "Bearer wrong")],
                json=message("ping"),
            )
            assert duplicate.status_code == 401
            print("PASS Blood errors, version rejection, malformed JSON, body limit")
            asyncio.run(asyncio.wait_for(sdk(socket, auth), timeout=10))
            print("PASS official Streamable HTTP SDK tools, prompt, ping")
            (original,) = children(process)
            assert Path(f"/proc/{original}/exe").resolve() == Path(COMMAND[0])
            os.kill(int(original), signal.SIGKILL)
            for _ in range(100):
                ids = children(process)
                if len(ids) == 1 and ids[0] != original:
                    break
                time.sleep(0.05)
            assert len(ids) == 1 and ids[0] != original
            await_ready()
            assert post(
                message("tools/call", name="list_channels", arguments={})
            ).json()["result"]["structuredContent"] == {"channels": []}
            print("PASS automatic stdio recovery after terminating the isolated child")
    finally:
        process.terminate()
        result, errors = process.communicate(timeout=10)
        assert (
            not result
            and token.encode() not in errors
            and b"PRIVATE-MARK" not in errors
        )
        assert not errors


with tempfile.TemporaryDirectory() as tmp:
    check(Path(tmp), False)
with tempfile.TemporaryDirectory() as tmp:
    check(Path(tmp), True)
