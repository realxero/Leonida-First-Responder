"""Collect what NPCs say, in English, for the spoken lines (tools/build-npc-voices.py turns them into clips).

The pieces come from the dialogue module (personality openers, fillers, answer pools), the other party's statements
of the fight and domestic calls, and the crash drivers' lines. Each French source piece is translated with
locales/en.json; a piece already written in English is kept. Pieces with a %s (names, items) or no translation are
left out: those stay text only. Stage directions in parentheses and *actions* are not spoken.

Writes locales/npc-lines.json: { "<key>": "<English text>" }, where key = FNV-1a 32 of the normalised text, the same
as radio/npc_voice.luau computes in the game. Run after changing any NPC line: python tools/npc-lines.py
"""

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LIB = ROOT / "scripts/lib/leonida_responder"
FRENCH = (" le ", " la ", " les ", " des ", " du ", " un ", " une ", " vous ", " est ", " pour ", " avec ", " sans ",
          " dans ", " sur ", " aux ", " et ", " pas ", " ne ", " au ", " votre ", " vos ", " de ", " d'", " l'", " qu'",
          " n'", " s'", " c'est ", " il ", " elle ", " je ", " j'", " suis ", " mon ", " ma ")


def normalise(text: str) -> str:
    """The spoken form: no (stage directions), no *actions*, single spaces. Mirrors npc_voice.luau."""
    text = re.sub(r"\([^()]*\)", " ", text)
    text = re.sub(r"\*[^*]*\*", " ", text)
    return " ".join(text.split())


def fnv1a(text: str) -> str:
    h = 0x811C9DC5
    for b in text.encode("utf-8"):
        h ^= b
        h = (h * 0x01000193) & 0xFFFFFFFF
    return f"{h:08x}"


def looks_french(text: str) -> bool:
    padded = " " + text.lower() + " "
    return any(w in padded for w in FRENCH)


def literals(source: str):
    # double-quoted Luau strings without escapes of quotes (the dialogue never uses them)
    return re.findall(r'"((?:[^"\\\n]|\\.)*)"', source)


def blocks(source: str, name: str):
    """Bodies of `name = { ... }` tables (balanced braces)."""
    out = []
    for m in re.finditer(re.escape(name) + r"\s*=\s*\{", source):
        depth, i = 1, m.end()
        while depth and i < len(source):
            depth += {"{": 1, "}": -1}.get(source[i], 0)
            i += 1
        out.append(source[m.end():i - 1])
    return out


def pieces():
    talk = (LIB / "controles/talk.luau").read_text(encoding="utf-8")
    # the officer's questions are not NPC speech
    for name in ("C.QUESTIONS", "C.FOOT_QUESTIONS"):
        for b in blocks(talk, name):
            talk = talk.replace(b, "")
    found = [s for s in literals(talk)]
    for path in ("suspects/other_party.luau", "missions/scene.luau"):
        src = (LIB / path).read_text(encoding="utf-8")
        if path.endswith("other_party.luau"):
            found += [s for s in literals(src) if s.endswith(".")]
        else:
            for b in blocks(src, "C.SCENE_BLAME"):
                found += literals(b)
    calls = (LIB / "missions/calls.luau").read_text(encoding="utf-8")
    for b in blocks(calls, "party_says"):
        found += literals(b)
    return found


def english_of(core: str, en: dict):
    """What the game shows for a piece, as npc_voice.luau asks it: the catalog for the piece, then for the piece
    with a trailing space (fillers are stored that way); a piece already in English is kept."""
    if core in en:
        return en[core]
    if core + " " in en:
        return en[core + " "]
    if looks_french(core) or not core.isascii():
        return None
    return core


def main():
    en = json.loads((ROOT / "locales/en.json").read_text(encoding="utf-8"))
    lines = {}
    for raw in pieces():
        if "%" in raw or "{" in raw or not re.search(r"[A-Za-z]{2}", raw):
            continue
        if re.fullmatch(r"[a-z_]+", raw.strip()):  # table keys, log words
            continue
        core = normalise(raw)
        if len(core) < 2:
            continue
        english = english_of(core, en)
        if english is None:
            continue
        spoken = normalise(english)
        if len(spoken) < 2 or "{" in spoken:
            continue
        lines[fnv1a(spoken)] = spoken
    out = ROOT / "locales/npc-lines.json"
    out.write_text(json.dumps(dict(sorted(lines.items())), ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print(f"{len(lines)} NPC lines -> {out.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
