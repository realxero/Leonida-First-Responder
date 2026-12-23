"""Build the VISE catalogs and the licensed glyph assets from locales/*.json.

Usage: python tools/build-locales.py --font path/to/NotoSansCJKsc-Regular.otf --license path/to/OFL.txt
Python dependencies for the glyph generation: Pillow.
The game only loads the selected language. Catalog JSON files are the translation source of truth.
"""
import argparse
import collections
import json
import re
import shutil
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
REGISTRY = json.loads((ROOT / "locales/languages.json").read_text(encoding="utf-8"))
LANGUAGES = {item["id"]: item["suffix"] for item in REGISTRY}
SLOT = re.compile(r"\{(\d+)\}")
MAGIC = re.compile(r"([%^$().\[\]*+?\-])")


def lua(value):
    # JSON's quotes and escapes for these strings are also valid in Luau.
    return json.dumps(value, ensure_ascii=False)


def ascii_lower(value):
    return value.translate(str.maketrans("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz"))


def rule(source, target):
    pieces = SLOT.split(source)
    numbers = [int(x) for x in pieces[1::2]]
    if numbers != list(range(1, len(numbers) + 1)):
        raise ValueError(f"Unordered source placeholders: {source}")
    if sorted(SLOT.findall(source)) != sorted(SLOT.findall(target)):
        raise ValueError(f"Changed placeholders: {source} => {target}")
    fixed = pieces[::2]
    anchor = max(fixed, key=len)
    if len(re.sub(r"[^A-Za-zÀ-ÿ]", "", anchor)) < 3:
        return None
    pattern = "^" + "(.-)".join(MAGIC.sub(r"%\1", part) for part in fixed) + "$"
    return pattern, anchor, target


def pack(values, path):
    exact, prefixes, suffixes, other, fragments = {}, collections.defaultdict(list), collections.defaultdict(list), [], []
    for source, target in values.items():
        if SLOT.search(source):
            entry = rule(source, target)
            if entry is None:
                continue
            if not source.startswith("{"):
                prefixes[source[0]].append(entry)
            elif not source.endswith("}"):
                suffixes[source[-1]].append(entry)
            else:
                other.append(entry)
        else:
            exact[ascii_lower(source)] = target
            if len(source.strip()) >= 5 and source.endswith(" ") and source != target:
                fragments.append((source, target, True))
            elif len(source.strip()) >= 5 and source.startswith(" ") and source != target:
                fragments.append((source, target, False))
    lines = ["-- Generated from locales/*.json. Edit the JSON and rebuild.", "return {", "    exact = {"]
    for key, value in sorted(exact.items()):
        lines.append(f"        [{lua(key)}] = {lua(value)},")
    lines.append("    },")
    def write_rules(name, buckets):
        lines.append(f"    {name} = {{")
        for key, rules in sorted(buckets.items()):
            lines.append(f"        [{lua(key)}] = {{")
            for pattern, anchor, text in sorted(rules, key=lambda x: -len(x[1])):
                lines.append(f"            {{ {lua(pattern)}, {lua(anchor)}, {lua(text)} }},")
            lines.append("        },")
        lines.append("    },")
    write_rules("prefixes", prefixes)
    write_rules("suffixes", suffixes)
    lines.append("    other = {")
    for pattern, anchor, text in sorted(other, key=lambda x: -len(x[1])):
        lines.append(f"        {{ {lua(pattern)}, {lua(anchor)}, {lua(text)} }},")
    lines.append("    },")
    lines.append("    fragments = {")
    for source, target, prefix in sorted(fragments, key=lambda x: -len(x[0])):
        lines.append(f"        {{ {lua(source)}, {lua(target)}, {str(prefix).lower()} }},")
    lines.extend(["    },", "}", ""])
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")
    if path.stat().st_size >= 262144:
        raise ValueError(f"Catalog exceeds VISE source limit: {path.name}")


def font_assets(catalogs, font_path, license_path):
    from PIL import Image, ImageDraw, ImageFont
    size, atlas_width, atlas_height = 40, 2048, 2048
    font = ImageFont.truetype(str(font_path), size)
    extended = set(range(32, 127)) | set(range(160, 384)) | set(range(0x2000, 0x2070)) | {0xFFFD}
    # Source keys can also be displayed as a fallback; include them alongside translations.
    for values in catalogs.values():
        for source, target in values.items():
            extended.update(ord(c) for c in source + target if ord(c) >= 32)
    folder = ROOT / "scripts" / "leonida_responder" / "locale"
    glyph_folder = folder / "glyphs"
    glyph_folder.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(license_path, folder / "OFL.txt")
    atlas = Image.new("RGBA", (atlas_width, atlas_height))
    page, x, y, row_height = 1, 2, 2, 0
    metrics = {}
    for code in sorted(extended):
        c = chr(code)
        left, top, right, bottom = font.getbbox(c, anchor="ls")
        advance = round(font.getlength(c), 2)
        w, h = max(0, right - left), max(0, bottom - top)
        if w == 0 or h == 0 or c.isspace():
            metrics[code] = [1, 0, 0, 0, 0, left, top, advance]
            continue
        glyph = Image.new("RGBA", (w, h))
        ImageDraw.Draw(glyph).text((-left, -top), c, font=font, anchor="ls", fill=(255, 255, 255, 255))
        if x + w + 2 > atlas_width:
            x, y, row_height = 2, y + row_height + 2, 0
        if y + h + 2 > atlas_height:
            atlas.save(folder / f"atlas_{page}.png", optimize=True)
            page, x, y, row_height = page + 1, 2, 2, 0
            atlas = Image.new("RGBA", (atlas_width, atlas_height))
        atlas.paste(glyph, (x, y))
        glyph.save(glyph_folder / f"{code}.png")
        metrics[code] = [page, x, y, w, h, left, top, advance]
        x += w + 2
        row_height = max(row_height, h)
    atlas.save(folder / f"atlas_{page}.png", optimize=True)
    lines = ["-- Noto Sans CJK SC (SIL Open Font License 1.1). Generated; do not edit.",
             f"return {{ size = {size}, width = {atlas_width}, height = {atlas_height}, glyphs = {{"]
    for code, values in sorted(metrics.items()):
        lines.append(f"    [{code}] = {{ {', '.join(map(str, values))} }},")
    lines.extend(["} }", ""])
    (ROOT / "scripts/lib/leonida_responder/langues/locale_glyphs.luau").write_text("\n".join(lines), encoding="utf-8", newline="\n")
    print(f"{len(metrics)} glyphs, {page} atlas page(s)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--font", type=Path)
    parser.add_argument("--license", type=Path)
    args = parser.parse_args()
    catalogs = {}
    for code, suffix in LANGUAGES.items():
        values = json.loads((ROOT / "locales" / f"{code}.json").read_text(encoding="utf-8"))
        catalogs[code] = values
        path = ROOT / "scripts/lib/leonida_responder/langues" / f"lang_{suffix}.luau"
        pack(values, path)
        print(f"{code}: {len(values)} messages, {path.stat().st_size} bytes")
    registry_lines = ["-- Generated from locales/languages.json.", "return {"]
    for item in REGISTRY:
        registry_lines.append("    { id = " + lua(item["id"]) + ", name = " + lua(item["name"]) +
                              ", load = function() return require(" + lua("leonida_responder/langues/lang_" + item["suffix"]) + ") end },")
    registry_lines.extend(["}", ""])
    (ROOT / "scripts/lib/leonida_responder/langues/languages.luau").write_text("\n".join(registry_lines), encoding="utf-8", newline="\n")
    launcher_catalogs = {}
    for item in REGISTRY:
        code = item["id"]
        launcher_catalogs[code] = json.loads((ROOT / "locales/launcher" / f"{code}.json").read_text(encoding="utf-8"))
    launcher_baseline = set(launcher_catalogs["fr"])
    if any(set(values) != launcher_baseline for values in launcher_catalogs.values()):
        raise ValueError("Launcher translation keys do not match")
    (ROOT / "installer/launcher-locales.json").write_text(json.dumps(launcher_catalogs, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    # Keep launcher language choices generated from the same registry as the game.
    keys = ", ".join(lua(item["id"]) for item in REGISTRY)
    names = ", ".join(lua(item["name"]) for item in REGISTRY)
    (ROOT / "installer/LauncherLanguages.cs").write_text(
        "// Generated from locales/languages.json.\nstatic class LauncherLanguages\n{\n"
        "    public static readonly string[] Codes = { " + keys + " };\n"
        "    public static readonly string[] Names = { " + names + " };\n}\n", encoding="utf-8-sig")
    manifest = ROOT / "mods.json"
    values = json.loads(manifest.read_text(encoding="utf-8"))
    values["files"] = [name for name in values["files"] if not name.startswith("scripts/lib/leonida_responder/langues/lang_")]
    required = ["scripts/lib/leonida_responder/langues/languages.luau", "scripts/lib/leonida_responder/langues/locale.luau",
                "scripts/lib/leonida_responder/langues/locale_font.luau", "scripts/lib/leonida_responder/langues/locale_glyphs.luau",
                "scripts/leonida_responder/locale/"]
    required.extend("scripts/lib/leonida_responder/langues/lang_" + suffix + ".luau" for suffix in LANGUAGES.values())
    for name in required:
        if name not in values["files"]: values["files"].append(name)
    manifest.write_text(json.dumps(values, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n")
    baseline = set(catalogs["fr"])
    for code, values in catalogs.items():
        if set(values) != baseline:
            raise ValueError(f"Missing or extra message keys in {code}")
    if args.font and args.license:
        font_assets(catalogs, args.font, args.license)
    elif args.font or args.license:
        parser.error("--font and --license must be used together")


if __name__ == "__main__":
    main()
