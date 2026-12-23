"""Turn locales/npc-lines.json into spoken clips, one set per NPC voice, with Piper (run by .github/workflows/npc-voices.yml).

Voices come from rhasspy/piper-voices on Hugging Face. A voice is used only when its MODEL_CARD names a licence that
allows redistribution in this mod (public domain, CC0, CC BY 4.0, MIT) and nothing non-commercial; the rest are
skipped. Up to two male and two female voices are kept. Output:
  scripts/leonida_responder/voice/npc/<voice>/<key>.opus   (24 kHz mono Opus, like the radio clips)
  scripts/lib/leonida_responder/radio/npc_voice_lines.luau (voices, and each clip's length in seconds)
  scripts/leonida_responder/voice/npc/VOICES.txt           (model, licence line, source of each voice)

    python tools/build-npc-voices.py --models <folder for downloaded models>
"""

import argparse
import json
import math
import subprocess
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HF = "https://huggingface.co/rhasspy/piper-voices/resolve/main/"
# (id, sex, model path in piper-voices, speaker id), in order of preference
CANDIDATES = [
    ("m_joe", "m", "en/en_US/joe/medium/en_US-joe-medium", 0),
    ("m_norman", "m", "en/en_US/norman/medium/en_US-norman-medium", 0),
    ("m_john", "m", "en/en_US/john/medium/en_US-john-medium", 0),
    ("m_hfc", "m", "en/en_US/hfc_male/medium/en_US-hfc_male-medium", 0),
    ("f_kristin", "f", "en/en_US/kristin/medium/en_US-kristin-medium", 0),
    ("f_hifi92", "f", "en/en_US/hifi_tts_92/medium/en_US-hifi_tts_92-medium", 0),
    ("f_hfc", "f", "en/en_US/hfc_female/medium/en_US-hfc_female-medium", 0),
    ("f_amy", "f", "en/en_US/amy/medium/en_US-amy-medium", 0),
]
OK_LICENCES = ("public domain", "cc0", "cc-0", "cc by 4.0", "cc-by-4.0", "cc by-4.0", "creative commons attribution 4.0", "mit")
PER_SEX = 2


def fetch(url: str, dest: Path) -> bool:
    if dest.is_file() and dest.stat().st_size > 0:
        return True
    dest.parent.mkdir(parents=True, exist_ok=True)
    try:
        with urllib.request.urlopen(url, timeout=120) as r, open(dest, "wb") as f:
            f.write(r.read())
        return True
    except Exception as exc:  # a missing voice is skipped
        print(f"  not available: {url} ({exc})")
        dest.unlink(missing_ok=True)
        return False


def licence_ok(card: str):
    """(ok, the licence line) from a MODEL_CARD."""
    lines = [l.strip() for l in card.splitlines() if "licen" in l.lower() or "public domain" in l.lower() or "cc0" in l.lower()]
    text = " ".join(lines).lower()
    padded = f" {text} "
    good = any(k in text for k in OK_LICENCES)
    bad = any(k in padded for k in (" nc", "non-commercial", "noncommercial", "non commercial", "research only", "by-nc", "by-sa", "share-alike", "sharealike"))
    return good and not bad, " / ".join(lines)[:300]


def choose(models: Path):
    chosen, notes = [], []
    count = {"m": 0, "f": 0}
    for vid, sex, path, speaker in CANDIDATES:
        if count[sex] >= PER_SEX:
            continue
        folder = path.rsplit("/", 1)[0]
        card_path = models / folder / "MODEL_CARD"
        if not fetch(HF + folder + "/MODEL_CARD", card_path):
            continue
        ok, line = licence_ok(card_path.read_text(encoding="utf-8", errors="replace"))
        if not ok:
            print(f"  {vid}: licence not usable here ({line})")
            continue
        if not (fetch(HF + path + ".onnx", models / (path + ".onnx")) and fetch(HF + path + ".onnx.json", models / (path + ".onnx.json"))):
            continue
        chosen.append((vid, sex, models / (path + ".onnx"), speaker))
        notes.append(f"{vid}: {HF}{folder}  licence: {line}")
        count[sex] += 1
        print(f"  {vid} ({sex}) ok")
    if count["m"] == 0 or count["f"] == 0:
        raise SystemExit("need at least one male and one female voice with a usable licence")
    return chosen, notes


def duration(path: Path):
    try:
        d = float(subprocess.check_output(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of",
                                           "default=noprint_wrappers=1:nokey=1", str(path)], text=True).strip())
    except (ValueError, subprocess.CalledProcessError):
        return None
    return d if math.isfinite(d) and 0.15 <= d <= 30 else None


def encode(wave, rate, dest: Path):
    import numpy as np
    import soundfile as sf

    wave = np.asarray(wave, dtype=np.float32).reshape(-1)
    if len(wave) < rate * 0.1 or not np.all(np.isfinite(wave)) or np.max(np.abs(wave)) < 0.005:
        raise ValueError("empty waveform")
    voiced = np.flatnonzero(np.abs(wave) > max(0.005, np.max(np.abs(wave)) * 0.02))
    wave = wave[max(0, voiced[0] - int(rate * 0.04)): min(len(wave), voiced[-1] + int(rate * 0.06))]
    # a plain, even loudness (street speech, not the radio's band-pass)
    rms = max(float(np.sqrt(np.mean(wave ** 2))), 1e-6)
    wave = wave * min(10 ** (-20 / 20) / rms, 0.9 / max(float(np.max(np.abs(wave))), 1e-6))
    dest.parent.mkdir(parents=True, exist_ok=True)
    raw, tmp = dest.with_suffix(".wav"), dest.with_suffix(".tmp.opus")
    try:
        sf.write(raw, wave, rate, subtype="PCM_16")
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", str(raw), "-ar", "24000", "-ac", "1",
                        "-c:a", "libopus", "-b:a", "24k", str(tmp)], check=True)
        if duration(tmp) is None:
            raise ValueError("bad encoded clip")
        tmp.replace(dest)
    finally:
        raw.unlink(missing_ok=True)
        tmp.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--models", type=Path, required=True)
    parser.add_argument("--lines", type=Path, default=ROOT / "locales/npc-lines.json")
    args = parser.parse_args()
    import numpy as np
    try:
        from piper import PiperVoice, SynthesisConfig
    except ImportError:
        from piper_tts import PiperVoice, SynthesisConfig

    lines = json.loads(args.lines.read_text(encoding="utf-8"))
    voices, notes = choose(args.models)
    out = ROOT / "scripts/leonida_responder/voice/npc"
    lengths = {}
    for vid, sex, model, speaker in voices:
        voice = PiperVoice.load(str(model))
        config = SynthesisConfig(speaker_id=speaker, length_scale=1.0)
        keep = set()
        for key, text in lines.items():
            dest = out / vid / f"{key}.opus"
            keep.add(dest.name)
            if duration(dest) is None:
                chunks = list(voice.synthesize(text, syn_config=config))
                if not chunks:
                    print(f"  {vid}: nothing for {text!r}")
                    continue
                encode(np.concatenate([c.audio_float_array for c in chunks]), chunks[0].sample_rate, dest)
            d = duration(dest)
            if d is not None:
                lengths.setdefault(vid, {})[key] = round(d, 3)
        for old in (out / vid).glob("*.opus"):  # lines that were removed
            if old.name not in keep:
                old.unlink()
        print(f"  {vid}: {len(lengths.get(vid, {}))} clips")
    (out / "VOICES.txt").write_text("NPC voices generated with Piper (https://github.com/rhasspy/piper).\n"
                                    + "\n".join(notes) + "\n", encoding="utf-8")
    manifest = ROOT / "scripts/lib/leonida_responder/radio/npc_voice_lines.luau"
    rows = ["-- Generated by tools/build-npc-voices.py: the NPC voices and each clip's length in seconds. Do not edit.",
            "return {", "    voices = {"]
    for vid, sex, _, _ in voices:
        rows.append(f'        {{ id = "{vid}", sex = "{sex}" }},')
    rows.append("    },")
    rows.append("    clips = {")
    for vid, table in sorted(lengths.items()):
        rows.append(f"        {vid} = {{")
        for key, d in sorted(table.items()):
            rows.append(f'            ["{key}"] = {d},')
        rows.append("        },")
    rows += ["    },", "}", ""]
    manifest.write_text("\n".join(rows), encoding="utf-8")
    print(f"manifest: {manifest.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
