#!/usr/bin/env python3
"""Drive Skip Hansen's panog2_ldr over its telnet port.

  pano_ldr.py <host> cmd "<loader command>"         run one command, print its output
  pano_ldr.py <host> dump <adr> <len> <out.bin>      read flash into a binary file (via the hex `dump` command)

The loader prints "ldr> " when it is ready for the next command. No telnet option negotiation is needed.
Every session ends with the loader's `exit` command; see the note in main().
The prebuilt stock loader has no `exit`: there each session leaks one of its five PCBs, so do a long job in one session.
"""
import re
import socket
import sys
import time

PROMPT = b"ldr> "
LINE = re.compile(rb"^([0-9a-f]{8})  ((?:[0-9a-f]{2} ?){1,16})\s*$")


def connect(host: str) -> socket.socket:
    s = socket.create_connection((host, 23), timeout=10)
    read_until_prompt(s, 10)  # banner + first prompt
    return s


def read_until_prompt(s: socket.socket, idle: float) -> bytes:
    """Read until the output ends in the prompt, or nothing arrives for `idle` seconds."""
    buf = bytearray()
    s.settimeout(idle)
    while not buf.endswith(PROMPT):
        try:
            chunk = s.recv(65536)
        except socket.timeout:
            raise TimeoutError(f"no prompt after {idle}s idle; last output: {bytes(buf[-200:])!r}")
        if not chunk:
            raise ConnectionError(f"loader closed the connection; last output: {bytes(buf[-200:])!r}")
        buf += chunk
    return bytes(buf[: -len(PROMPT)])


def run(s: socket.socket, command: str, idle: float = 120) -> str:
    s.sendall(command.encode() + b"\r\n")
    return read_until_prompt(s, idle).decode("ascii", "replace").replace("\r", "")


def dump(s: socket.socket, adr: int, length: int, out_path: str) -> None:
    t0 = time.time()
    s.sendall(f"dump 0x{adr:x} {length}\r\n".encode())
    text = read_until_prompt(s, 30)
    data = bytearray()
    expect = adr
    for raw in text.splitlines():
        m = LINE.match(raw.strip().removeprefix(PROMPT))
        if not m:
            continue
        a = int(m.group(1), 16)
        if a != expect:
            raise ValueError(f"dump line address 0x{a:08x}, expected 0x{expect:08x}")
        row = bytes.fromhex(m.group(2).decode().replace(" ", ""))
        data += row
        expect += len(row)
    if len(data) != length:
        raise ValueError(f"dump returned {len(data)} bytes, asked for {length}")
    with open(out_path, "wb") as f:
        f.write(data)
    print(f"dumped {length} bytes from 0x{adr:x} to {out_path} in {time.time() - t0:.0f}s")


def main() -> None:
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    host, op = sys.argv[1], sys.argv[2]
    s = connect(host)
    try:
        if op == "cmd":
            print(run(s, sys.argv[3]))
        elif op == "dump":
            dump(s, int(sys.argv[3], 0), int(sys.argv[4], 0), sys.argv[5])
        else:
            sys.exit(f"unknown op {op}")
    finally:
        # The loader frees its TCP PCB only on its own `exit`; a client-side close leaks one of its
        # five PCBs, and after five such closes it stops accepting connections until power-cycled.
        try:
            s.sendall(b"exit\r\n")
            s.settimeout(5)
            while s.recv(4096):
                pass
        except OSError:
            pass
        s.close()


if __name__ == "__main__":
    main()
