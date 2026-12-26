import asyncio
import hmac
import logging
import os
import re
import socket
import sys
from pathlib import Path

import anyio
import uvicorn
from mcp import ClientSession, McpError, StdioServerParameters, stdio_client, types
from mcp.server import Server
from mcp.server.streamable_http_manager import StreamableHTTPSessionManager
from mcp.server.transport_security import TransportSecuritySettings
from starlette.responses import Response

RESULTS = {
    types.ListToolsRequest: types.ListToolsResult,
    types.CallToolRequest: types.CallToolResult,
    types.ListPromptsRequest: types.ListPromptsResult,
    types.GetPromptRequest: types.GetPromptResult,
}


class Blood(ClientSession):
    async def __aenter__(self):
        self.closed = asyncio.Event()
        self.lock = asyncio.Lock()
        return await super().__aenter__()

    async def _receive_loop(self):
        try:
            await super()._receive_loop()
        finally:
            self.closed.set()

    async def forward(self, request):
        try:
            async with asyncio.timeout(5):
                await self.lock.acquire()
        except TimeoutError:
            raise McpError(
                types.ErrorData(
                    code=-32001, message="Server busy. Request was not sent."
                )
            ) from None
        try:
            if self.closed.is_set():
                raise McpError(
                    types.ErrorData(
                        code=types.CONNECTION_CLOSED, message="Backend unavailable"
                    )
                )
            try:
                async with asyncio.timeout(240):
                    call = types.ClientRequest(type(request)(params=request.params))
                    return types.ServerResult(
                        await self.send_request(call, RESULTS[type(request)])
                    )
            except asyncio.CancelledError:
                self.closed.set()
                raise
            except (
                McpError,
                OSError,
                ValueError,
                anyio.BrokenResourceError,
                anyio.ClosedResourceError,
            ) as error:
                if (
                    isinstance(error, McpError)
                    and error.error.code != types.CONNECTION_CLOSED
                ):
                    raise
                self.closed.set()
                raise McpError(
                    types.ErrorData(
                        code=types.CONNECTION_CLOSED,
                        message="Lost backend. Check the outcome before retrying.",
                    )
                ) from None
        finally:
            self.lock.release()


async def serve(listener, params, security, token, errors):
    server = None

    async def backend():
        nonlocal server
        while True:
            try:
                async with (
                    stdio_client(params, errlog=errors) as io,
                    Blood(*io) as session,
                ):
                    async with asyncio.timeout(10):
                        hello = await session.initialize()
                    server = Server(
                        hello.serverInfo.name,
                        version=hello.serverInfo.version,
                        instructions=hello.instructions,
                    )
                    server.request_handlers.update(
                        dict.fromkeys(RESULTS, session.forward)
                    )
                    await session.closed.wait()
            except (ExceptionGroup, OSError, McpError, RuntimeError, ValueError):
                print("Backend unavailable", file=sys.stderr)
            finally:
                server = None
            await asyncio.sleep(1)

    async def http(scope, receive, send):
        headers = [value for key, value in scope["headers"] if key == b"authorization"]
        if scope["raw_path"] != b"/mcp" or scope["query_string"]:
            error = Response(status_code=404)
        elif scope["method"] != "POST":
            error = Response(status_code=405, headers={"Allow": "POST"})
        elif len(headers) != 1 or not hmac.compare_digest(
            headers[0], b"Bearer " + token
        ):
            error = Response(status_code=401, headers={"WWW-Authenticate": "Bearer"})
        elif server is None:
            error = Response(status_code=503)
        else:
            manager = StreamableHTTPSessionManager(
                server, stateless=True, json_response=True, security_settings=security
            )
            try:
                async with asyncio.timeout(260), manager.run():
                    return await manager.handle_request(scope, receive, send)
            except TimeoutError:
                error = Response(status_code=504)
        await error(scope, receive, send)

    logging.disable(logging.CRITICAL)
    config = uvicorn.Config(
        http,
        lifespan="off",
        access_log=False,
        proxy_headers=False,
        ws="none",
        limit_concurrency=8,
        backlog=16,
        timeout_graceful_shutdown=5,
    )
    async with asyncio.TaskGroup() as tasks:
        child = tasks.create_task(backend())
        try:
            await uvicorn.Server(config).serve(sockets=[listener])
        finally:
            child.cancel()


def main(host, path, credential, command, *args):
    with open(credential, "rb") as file:
        if os.fstat(file.fileno()).st_mode & 0o077:
            raise SystemExit("Credential must be private")
        raw = file.read(4097)
    token = raw.strip()
    if len(raw) > 4096 or not re.fullmatch(rb"[A-Za-z0-9._~+/-]+=*", token):
        raise SystemExit("Invalid credential")
    security = TransportSecuritySettings(
        allowed_hosts=[host], allowed_origins=["https://" + host]
    )
    env = {
        k: os.environ[k]
        for k in ("XDG_CONFIG_HOME", "SSL_CERT_FILE")
        if k in os.environ
    }
    params = StdioServerParameters(command=command, args=args, env=env)
    os.umask(0o077)
    if Path(path).is_socket():
        Path(path).unlink()
    with socket.socket(socket.AF_UNIX) as listener, open(os.devnull, "w") as errors:
        listener.bind(path)
        os.chmod(path, 0o660)
        asyncio.run(serve(listener, params, security, token, errors))


if __name__ == "__main__":
    main(*sys.argv[1:])
