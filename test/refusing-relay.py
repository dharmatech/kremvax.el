#!/usr/bin/env python3
"""A relay that holds nothing and refuses every post, for the walkthroughs.

Kremvax's own test relay, local-relay, takes everything.  This one needs
only Python 3, and prints a line for each post it is offered.

Usage: python3 refusing-relay.py PORT [REASON]
"""

import base64
import hashlib
import json
import socketserver
import struct
import sys

MAGIC = b"258EAFA5-E914-47DA-95CA-C5AB0DC85B11"  # From the WebSocket RFC.
REASON = "blocked: this relay takes posts from its members only"


class Client(socketserver.StreamRequestHandler):
    def handle(self):
        key = None
        while line := self.rfile.readline().strip():
            name, _, value = line.partition(b":")
            if name.lower() == b"sec-websocket-key":
                key = value.strip()
        if not key:
            return
        accept = base64.b64encode(hashlib.sha1(key + MAGIC).digest())
        self.wfile.write(
            b"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\n"
            b"Connection: Upgrade\r\nSec-WebSocket-Accept: " + accept + b"\r\n\r\n"
        )
        while len(head := self.rfile.read(2)) == 2:
            opcode, size = head[0] & 15, head[1] & 127
            if size == 126:
                size = struct.unpack(">H", self.rfile.read(2))[0]
            elif size == 127:
                size = struct.unpack(">Q", self.rfile.read(8))[0]
            mask = self.rfile.read(4)
            data = bytes(b ^ mask[i % 4] for i, b in enumerate(self.rfile.read(size)))
            if opcode == 8:  # Close.
                return
            if opcode == 9:  # Ping, answered with a pong.
                self.send(10, data)
            elif opcode == 1:
                self.answer(json.loads(data))

    def answer(self, message):
        if message[0] == "EVENT":
            event = message[1]
            print(f"refused {event['id'][:8]}, kind {event['kind']}", flush=True)
            self.send(1, json.dumps(["OK", event["id"], False, self.server.reason]).encode())
        elif message[0] == "REQ":
            self.send(1, json.dumps(["EOSE", message[1]]).encode())

    def send(self, opcode, data):
        size = len(data)
        length = bytes([size]) if size < 126 else b"\x7e" + struct.pack(">H", size)
        self.wfile.write(bytes([0x80 | opcode]) + length + data)


class Relay(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


if __name__ == "__main__":
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    port = int(sys.argv[1])
    with Relay(("127.0.0.1", port), Client) as relay:
        relay.reason = sys.argv[2] if len(sys.argv) == 3 else REASON
        print(f"Relay refusing every post at ws://127.0.0.1:{port}. Press Ctrl-C to stop.", flush=True)
        try:
            relay.serve_forever()
        except KeyboardInterrupt:
            pass
