"""Point a prebuilt plugin (.asi) at another save file without rebuilding it.

    python tools/patch-save-path.py <input.asi> <output.asi> <old path> <new path>

Example:
    python tools/patch-save-path.py original/leonida_native.asi plugins/leonida_native.asi \
        "\\scripts\\.data\\leonida_patrol.json" "\\scripts\\.data\\leonida_responder.json"

Used for leonida_native.asi 0.4.23 (from Leonida Patrol, GPL-3.0; its exact source is not public) and for
leonida_fr_swat.asi until it is rebuilt from plugins-source/. The old path is a UTF-16 string in .rdata.
The new string is added in the free space at the end of .rdata, and the one RIP-relative LEA that loaded
the old string is pointed at it. Nothing else in the file changes. Stops if any step is ambiguous.
"""
import hashlib
import struct
import sys
from pathlib import Path


def sections(data):
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    count = struct.unpack_from("<H", data, pe + 6)[0]
    table = pe + 24 + struct.unpack_from("<H", data, pe + 20)[0]
    out = {}
    for i in range(count):
        at = table + 40 * i
        name = bytes(data[at:at + 8]).rstrip(b"\0").decode()
        vsize, rva, raw_size, raw = struct.unpack_from("<IIII", data, at + 8)
        out[name] = dict(header=at, vsize=vsize, rva=rva, raw_size=raw_size, raw=raw)
    return out


def main():
    if len(sys.argv) != 5:
        raise SystemExit(__doc__)
    source, target, old_path, new_path = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3], sys.argv[4]
    data = bytearray(source.read_bytes())
    s = sections(data)
    rd, tx = s[".rdata"], s[".text"]
    old = (old_path + "\0").encode("utf-16le")
    if data.count(old) != 1:
        raise SystemExit(f"old path found {data.count(old)} times, expected once")
    at = data.index(old)
    if not rd["raw"] <= at < rd["raw"] + rd["raw_size"]:
        raise SystemExit("old path is not in .rdata")
    old_rva = at - rd["raw"] + rd["rva"]
    # lea reg, [rip+disp32]: REX.W (0x48 or 0x4C), 0x8D, ModRM with mod=00 and r/m=101
    uses = []
    for i in range(tx["raw"], tx["raw"] + tx["raw_size"] - 7):
        if data[i] in (0x48, 0x4C) and data[i + 1] == 0x8D and (data[i + 2] & 0xC7) == 0x05:
            disp = struct.unpack_from("<i", data, i + 3)[0]
            if i - tx["raw"] + tx["rva"] + 7 + disp == old_rva:
                uses.append(i)
    if len(uses) != 1:
        raise SystemExit(f"{len(uses)} instruction(s) load the old path, expected one")
    new = (new_path + "\0").encode("utf-16le")
    place = (rd["vsize"] + 15) & ~15
    if place + len(new) > rd["raw_size"] or any(data[rd["raw"] + rd["vsize"]:rd["raw"] + rd["raw_size"]]):
        raise SystemExit("not enough free space at the end of .rdata")
    data[rd["raw"] + place:rd["raw"] + place + len(new)] = new
    i = uses[0]
    struct.pack_into("<i", data, i + 3, rd["rva"] + place - (i - tx["raw"] + tx["rva"] + 7))
    struct.pack_into("<I", data, rd["header"] + 8, place + len(new))
    target.write_bytes(data)
    print(f"{target.name}: sha256 {hashlib.sha256(data).hexdigest()}")


if __name__ == "__main__":
    main()
