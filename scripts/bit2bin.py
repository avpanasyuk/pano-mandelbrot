#!/usr/bin/env python3
"""Strip the header from a Xilinx .bit file, leaving the raw configuration stream (.bin) for SPI flash.

.bit layout: 2-byte length + 9-byte magic, 2-byte length + 'a', then tagged fields
'a' design, 'b' part, 'c' date, 'd' time (each: tag, 2-byte BE length, NUL-terminated string),
then 'e' + 4-byte BE length + the configuration data.
"""
import struct
import sys


def bit_to_bin(data: bytes) -> tuple[dict, bytes]:
    (n,) = struct.unpack_from(">H", data, 0)
    pos = 2 + n
    (n,) = struct.unpack_from(">H", data, pos)
    pos += 2  # the 'a' tag count field; the first tag byte follows
    fields = {}
    while True:
        tag = chr(data[pos])
        pos += 1
        if tag == "e":
            (length,) = struct.unpack_from(">I", data, pos)
            pos += 4
            payload = data[pos:pos + length]
            if len(payload) != length:
                raise ValueError(f"truncated: header says {length} bytes, file has {len(payload)}")
            return fields, payload
        (n,) = struct.unpack_from(">H", data, pos)
        pos += 2
        fields[tag] = data[pos:pos + n].rstrip(b"\0").decode("ascii", "replace")
        pos += n


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit("usage: bit2bin.py in.bit out.bin")
    with open(sys.argv[1], "rb") as f:
        fields, payload = bit_to_bin(f.read())
    with open(sys.argv[2], "wb") as f:
        f.write(payload)
    names = {"a": "design", "b": "part", "c": "date", "d": "time"}
    for k, v in fields.items():
        print(f"{names.get(k, k)}: {v}")
    print(f"bitstream bytes: {len(payload)}")


if __name__ == "__main__":
    main()
