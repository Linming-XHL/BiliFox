#!/usr/bin/env python3
"""Local deterministic TLS endpoints for Android emulator playback tests."""
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import ssl
import sys
from threading import Event, Thread

directory = Path(sys.argv[1])
handler = partial(SimpleHTTPRequestHandler, directory=str(directory / "https" / "public"))
servers = []
for port, host in ((19443, "localhost"), (19444, "wrong.invalid")):
    server = ThreadingHTTPServer(("127.0.0.1", port), handler)
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.load_cert_chain(
        directory / "https" / f"{host}.pem",
        directory / "https" / f"{host}.key",
    )
    server.socket = context.wrap_socket(server.socket, server_side=True)
    servers.append(server)
    Thread(target=server.serve_forever, daemon=True).start()
(directory / "https" / "ready").touch()
print("Local TLS test servers ready", flush=True)
# Main thread stays alive until the shell's cleanup trap terminates it.
Event().wait()
