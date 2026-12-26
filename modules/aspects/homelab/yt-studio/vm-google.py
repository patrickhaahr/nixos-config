import shutil
import ssl
from http.server import ThreadingHTTPServer
from pathlib import Path

from google import ONE, TWO, Proxy
from test_uploads import MOVIE, Uploads

test = Uploads()
test.proxy = ThreadingHTTPServer(("127.0.0.1", 443), Proxy)
test.cert = Path("cert.pem")
test.setUp()
for alias, channel in [("everytype", ONE), ("muninfootball", TWO)]:
    shutil.copy(test.grant(alias, channel), ".")
shutil.copy(test.file, ".")
test.responses = [
    (429, {}, {"Retry-After": "60"}),
    (308, b"", {"Range": "bytes=0-31"}),
    test.completed,
]


def respond(call):
    result = test.route(call)
    if result[0] == 201:
        first, probe, last = test.puts()
        assert len(test.starts()) == 1
        assert first.body == MOVIE
        assert (
            probe.body == b""
            and probe.headers["content-range"] == f"bytes */{len(MOVIE)}"
        )
        assert last.body == MOVIE[32:]
    return result


test.proxy.route = respond
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(test.cert, "server.key")
test.proxy.socket = context.wrap_socket(test.proxy.socket, server_side=True)
test.proxy.serve_forever()
