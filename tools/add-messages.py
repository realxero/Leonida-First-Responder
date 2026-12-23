#!/usr/bin/env python3
"""Add new player-facing messages to every catalog in locales/ at once.

    python tools/add-messages.py new-messages.json

The JSON maps each French source text (the key the code uses) to its translations:

    { "Le coroner est sur place.": { "en": "The coroner is on scene.", "es": "El forense esta en el lugar.",
                                     "zh-CN": "法医已到现场。" } }

French gets the key itself. A language left out gets the English text, so every catalog keeps the same keys
(tools/build-locales.py refuses catalogs that differ). Placeholders {1}, {2}... must match the key.
Chinese text may only use characters the font atlas already has (scripts/lib/leonida_responder/langues/
locale_glyphs.luau, built by build-locales.py --font): a missing one is reported and the English text is used.
Existing keys are left as they are unless --replace is given. Run tools/build-locales.py afterwards.
"""
import collections
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SLOT = re.compile(r"\{(\d+)\}")


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    replace = "--replace" in sys.argv
    if len(args) != 1:
        raise SystemExit(__doc__)
    new = json.loads(Path(args[0]).read_text(encoding="utf-8"))
    registry = json.loads((ROOT / "locales/languages.json").read_text(encoding="utf-8"))
    codes = [item["id"] for item in registry]
    glyphs = set(int(x) for x in re.findall(r"\[(\d+)\] =", (ROOT / "scripts/lib/leonida_responder/langues/locale_glyphs.luau").read_text(encoding="utf-8")))
    catalogs = {c: json.loads((ROOT / "locales" / f"{c}.json").read_text(encoding="utf-8"), object_pairs_hook=collections.OrderedDict) for c in codes}
    added = 0
    for key, values in new.items():
        if "en" not in values:
            raise SystemExit(f"no English text for: {key}")
        for code in codes:
            text = key if code == "fr" else values.get(code, values["en"])
            if sorted(SLOT.findall(text)) != sorted(SLOT.findall(key)):
                raise SystemExit(f"placeholders differ in {code}: {key!r} -> {text!r}")
            if code == "zh-CN":
                missing = sorted({ch for ch in text if ord(ch) >= 0x2E80 and ord(ch) not in glyphs})
                if missing:
                    print(f"zh-CN: no glyph for {''.join(missing)} in {text!r}; using the English text")
                    text = values["en"]
            if key in catalogs[code] and not replace:
                continue
            catalogs[code][key] = text
            added += 1
    for code, data in catalogs.items():
        (ROOT / "locales" / f"{code}.json").write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(f"{added} catalog line(s) written; now run: python tools/build-locales.py")


if __name__ == "__main__":
    main()
