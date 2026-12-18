#!/usr/bin/env python3
"""A pretend MindWheel Mac for trying the iOS app in the simulator: speaks the remote protocol (docs/remote-api.md in
the kb repo) over TLS WebSocket with made-up data. Standard library only.

    python3 Scripts/fake-mac/fake_mac.py            # prints the pairing invite (code 123456)
    xcrun simctl openurl booted "<invite>"          # or paste it in the app

Nothing here touches a real knowledge base.
"""
import asyncio
import base64
import hashlib
import json
import os
import random
import ssl
import struct
import subprocess
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fixtures  # noqa: E402

PORT = int(os.environ.get("PORT", "7979"))
# LATENCY_MS: how long each answer takes, as over Wi-Fi or Tailscale to a real Mac.
LATENCY = int(os.environ.get("LATENCY_MS", "0")) / 1000
# CERT_TAG gives a second fake Mac its own certificate (and so its own identity); MAC_NAME its name.
TAG = os.environ.get("CERT_TAG", "")
CERT = os.path.join(HERE, f".cert{'-' + TAG if TAG else ''}.pem")
KEY = os.path.join(HERE, f".key{'-' + TAG if TAG else ''}.pem")
MAC_NAME = os.environ.get("MAC_NAME", "Fake Mac")
GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
CODE = "123456"
TOKEN = "fake-device-token"

clients = set()


def ensure_cert():
    if os.path.exists(CERT) and os.path.exists(KEY):
        return
    subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", KEY, "-out", CERT,
                    "-days", "365", "-subj", "/CN=Fake MindWheel Mac"], check=True, capture_output=True)


def fingerprint():
    der = ssl.PEM_cert_to_DER_cert(open(CERT).read())
    return hashlib.sha256(der).hexdigest()


async def read_frame(reader):
    head = await reader.readexactly(2)
    opcode = head[0] & 0x0F
    masked = head[1] & 0x80
    n = head[1] & 0x7F
    if n == 126:
        n = struct.unpack(">H", await reader.readexactly(2))[0]
    elif n == 127:
        n = struct.unpack(">Q", await reader.readexactly(8))[0]
    mask = await reader.readexactly(4) if masked else b"\0\0\0\0"
    data = bytearray(await reader.readexactly(n))
    for i in range(n):
        data[i] ^= mask[i % 4]
    return opcode, bytes(data)


def frame(opcode, payload):
    n = len(payload)
    if n < 126:
        head = struct.pack(">BB", 0x80 | opcode, n)
    elif n < 65536:
        head = struct.pack(">BBH", 0x80 | opcode, 126, n)
    else:
        head = struct.pack(">BBQ", 0x80 | opcode, 127, n)
    return head + payload


class Client:
    def __init__(self, writer):
        self.writer = writer
        self.authed = False

    async def send(self, obj):
        self.writer.write(frame(1, json.dumps(obj).encode()))
        await self.writer.drain()

    async def event(self, name, data=None):
        await self.send({"event": name, "data": data or {}})


async def handle_request(c, msg):
    rid, method, params = msg.get("id"), msg.get("method"), msg.get("params") or {}
    print(f"→ {method} {json.dumps(params)[:120]}", flush=True)
    if method == "pair":
        if params.get("code") != CODE:
            return await c.send({"id": rid, "error": {"code": "bad_code", "message": "That code is wrong or has expired."}})
        c.authed = True
        return await c.send({"id": rid, "result": {"token": TOKEN}})
    if method == "hello":
        if params.get("token") != TOKEN:
            return await c.send({"id": rid, "error": {"code": "unauthorized", "message": "Pair again."}})
        c.authed = True
    if not c.authed:
        return await c.send({"id": rid, "error": {"code": "unauthorized", "message": "Say hello first."}})
    if LATENCY and method != "hello":
        await asyncio.sleep(LATENCY * (0.5 + random.random()))
    try:
        result, events = fixtures.answer(method, params)
    except fixtures.Failure as f:
        return await c.send({"id": rid, "error": {"code": f.code, "message": f.message}})
    if result is None:
        return await c.send({"id": rid, "error": {"code": "unknown_method", "message": ""}})
    if isinstance(result, dict) and "_delay" in result:
        result = dict(result)
        delay = result.pop("_delay")

        async def later():
            await asyncio.sleep(delay)
            await c.send({"id": rid, "result": result})
        asyncio.ensure_future(later())
        return
    await c.send({"id": rid, "result": result})
    for delay, name, data in events:
        asyncio.get_running_loop().call_later(delay, lambda n=name, d=data: asyncio.ensure_future(c.event(n, d() if callable(d) else d)))


async def serve(reader, writer):
    if time.time() < getattr(fixtures, "down_until", 0):
        writer.close()
        return
    try:
        request = b""
        while b"\r\n\r\n" not in request:
            chunk = await reader.read(4096)
            if not chunk:
                return
            request += chunk
        headers = {}
        for line in request.decode(errors="replace").split("\r\n")[1:]:
            if ":" in line:
                k, v = line.split(":", 1)
                headers[k.strip().lower()] = v.strip()
        accept = base64.b64encode(hashlib.sha1((headers.get("sec-websocket-key", "") + GUID).encode()).digest()).decode()
        writer.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                      f"Sec-WebSocket-Accept: {accept}\r\n\r\n").encode())
        await writer.drain()
        c = Client(writer)
        clients.add(c)
        fixtures.broadcast = lambda name, data: [asyncio.ensure_future(x.event(name, data)) for x in list(clients)]
        while True:
            opcode, data = await read_frame(reader)
            if opcode == 8:
                writer.write(frame(8, b""))
                break
            if opcode == 9:
                writer.write(frame(10, data))
                continue
            if opcode == 1:
                asyncio.ensure_future(handle_request(c, json.loads(data)))
            elif opcode == 2:
                fixtures.binary(data)
    except (asyncio.IncompleteReadError, ConnectionResetError, ssl.SSLError):
        pass
    finally:
        clients.discard(c) if "c" in locals() else None
        writer.close()


async def main():
    ensure_cert()
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(CERT, KEY)
    server = await asyncio.start_server(serve, "0.0.0.0", PORT, ssl=ctx)
    invite = f"kb://pair?v=1&hosts=127.0.0.1&port={PORT}&fp={fingerprint()}&code={CODE}&name={MAC_NAME.replace(' ', '%20')}"
    print(invite, flush=True)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    asyncio.run(main())
