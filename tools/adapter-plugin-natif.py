"""Fait lire a leonida_native.asi la sauvegarde scripts/.data/leonida_dispatch.json.

    python tools/adapter-plugin-natif.py <leonida_native.asi d'origine> <resultat>

leonida_native.asi 0.4.23 vient du projet d'origine Leonida Patrol (GPL-3.0). Sa source exacte n'est pas
dans ce depot, et le nom de la sauvegarde y est ecrit en dur. Cet outil ne change que ce chemin : le
nouveau texte est ajoute a la fin de la section .rdata, dans un espace vide, et la seule instruction qui
lisait l'ancien texte pointe vers lui. Le reste du fichier est identique.
L'original est dans l'historique : git show v1.1.12-fr.3.36:plugins/leonida_native.asi
"""
import hashlib
import struct
import sys
from pathlib import Path

ORIGINAL = "81352589779994827fbad9dd22b5e4f7221b412b4256ce67e09afe0771ed3d37"
OLD = "\\scripts\\.data\\leonida_patrol.json"
NEW = "\\scripts\\.data\\leonida_dispatch.json"


def main():
    source, target = map(Path, sys.argv[1:3])
    data = bytearray(source.read_bytes())
    if hashlib.sha256(data).hexdigest() != ORIGINAL:
        raise SystemExit("Ce n'est pas le leonida_native.asi 0.4.23 d'origine")
    pe = struct.unpack_from("<I", data, 0x3C)[0]
    count = struct.unpack_from("<H", data, pe + 6)[0]
    table = pe + 24 + struct.unpack_from("<H", data, pe + 20)[0]
    sections = {}
    for i in range(count):
        at = table + 40 * i
        name = bytes(data[at:at + 8]).rstrip(b"\0").decode()
        sections[name] = (at, *struct.unpack_from("<IIII", data, at + 8))
    header, size, rva, raw_size, raw = sections[".rdata"]
    _, text_size, text_rva, _, text_raw = sections[".text"]

    old = (OLD + "\0").encode("utf-16le")
    if data.count(old) != 1:
        raise SystemExit("Chemin d'origine introuvable")
    old_rva = data.index(old) - raw + rva
    new = (NEW + "\0").encode("utf-16le")
    place = (size + 15) & ~15
    if place + len(new) > raw_size or any(data[raw + size:raw + raw_size]):
        raise SystemExit("Pas assez de place libre dans .rdata")

    # lea r8,[rip+x] : les trois octets du code, puis la distance jusqu'au texte
    uses = [at for at in range(text_raw, text_raw + text_size - 7) if data[at:at + 3] == b"\x4c\x8d\x05"
            and at - text_raw + text_rva + 7 + struct.unpack_from("<i", data, at + 3)[0] == old_rva]
    if len(uses) != 1:
        raise SystemExit(f"{len(uses)} instruction(s) trouvee(s), une seule attendue")
    data[raw + place:raw + place + len(new)] = new
    struct.pack_into("<i", data, uses[0] + 3, rva + place - (uses[0] - text_raw + text_rva + 7))
    struct.pack_into("<I", data, header + 8, place + len(new))
    target.write_bytes(data)
    print(f"{target.name} : sha256 {hashlib.sha256(data).hexdigest()}")


if __name__ == "__main__":
    main()
