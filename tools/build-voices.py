"""Generate and validate the localized police radio assets outside the game.

Run with the Python environment for the selected synthesis engine. The output folder is resumable;
existing valid clips are reused, and a complete manifest is generated only
after every requested line has been synthesized and checked.
"""

import argparse
import json
import math
import subprocess
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MODEL = "Qwen/Qwen3-TTS-12Hz-0.6B-CustomVoice"
LANGUAGES = {"fr": "French", "en": "English", "es": "Spanish", "zh-CN": "Chinese"}
SPEAKERS = {"dispatch": "Serena", "jason": "Ryan", "lucia": "Vivian", "unit1": "Aiden",
            "unit2": "Ryan", "unit3": "Sohee", "unit4": "Uncle_Fu", "unit5": "Dylan"}
KOKORO_VOICES = {
    "es": {"dispatch": "ef_dora", "unit1": "em_alex", "unit2": "em_santa", "unit3": "ef_dora",
           "unit4": "em_santa", "unit5": "em_alex"},
    "zh-CN": {"dispatch": "zf_002", "jason": "zm_010", "lucia": "zf_001", "unit1": "zm_011",
              "unit2": "zm_012", "unit3": "zf_003", "unit4": "zm_014", "unit5": "zm_015"},
}
PIPER_SPEAKERS = {
    "fr": {"jason": ("fr/fr_FR/upmc/medium/fr_FR-upmc-medium.onnx", 1),
           "lucia": ("fr/fr_FR/upmc/medium/fr_FR-upmc-medium.onnx", 0)},
    "en": {"jason": ("en/en_US/joe/medium/en_US-joe-medium.onnx", 0),
           "lucia": ("en/en_US/hifi_tts_92/medium/en_US-hifi_tts_92-medium.onnx", 0),
           "unit5": ("en/en_US/joe/medium/en_US-joe-medium.onnx", 0)},
    "es": {"jason": ("es/es_ES/sharvard/medium/es_ES-sharvard-medium.onnx", 0),
           "lucia": ("es/es_ES/sharvard/medium/es_ES-sharvard-medium.onnx", 1)},
}


def load_entries(catalog):
    entries = []
    for language, lines in catalog.items():
        for clip, text in lines.items():
            if clip.startswith("j_"):
                entries.extend((language, role, clip, text) for role in ("jason", "lucia"))
            elif clip.startswith("ch_u"):
                role = "unit" + clip[4]
                entries.append((language, role, clip, text))
            else:
                entries.append((language, "dispatch", clip, text))
    return entries


def filename(role, clip):
    return f"{role}_{clip}.opus" if role in ("jason", "lucia") else f"{clip}.opus"


def clip_path(output, entry):
    language, role, clip, _ = entry
    return output / language / filename(role, clip)


def get_duration(path):
    if not path.is_file() or path.stat().st_size < 300:
        return None
    try:
        duration = float(subprocess.check_output([
            "ffprobe", "-v", "error", "-show_entries", "format=duration", "-of",
            "default=noprint_wrappers=1:nokey=1", str(path)
        ], text=True).strip())
    except (ValueError, subprocess.CalledProcessError):
        return None
    return duration if math.isfinite(duration) and 0.18 <= duration <= 30 else None


def write_audio(path, samples, rate):
    import numpy as np
    import soundfile as sf
    from scipy.signal import butter, sosfilt

    wave = np.asarray(samples, dtype=np.float32).reshape(-1)
    if not np.all(np.isfinite(wave)) or len(wave) < rate * 0.15 or np.max(np.abs(wave)) < 0.005:
        raise ValueError(f"Empty or invalid waveform: {path.name}")
    # Trim only outer silence, preserving the natural speech and pauses.
    voiced = np.flatnonzero(np.abs(wave) > max(0.005, np.max(np.abs(wave)) * 0.018))
    if len(voiced):
        wave = wave[max(0, voiced[0] - int(rate * 0.06)): min(len(wave), voiced[-1] + int(rate * 0.08))]
    # Narrow-band radio speech with controlled loudness. Match the original
    # dispatch level instead of allowing the TTS model's varying output level
    # to make some clips much quieter than others.
    wave = sosfilt(butter(3, [300, 3400], fs=rate, btype="bandpass", output="sos"), wave)
    presence = sosfilt(butter(2, [1300, 2300], fs=rate, btype="bandpass", output="sos"), wave)
    wave += presence * 0.23
    rms = max(float(np.sqrt(np.mean(wave ** 2))), 1e-6)
    wave = np.tanh(wave / (rms * 3.2))
    gain = min(10 ** (-25 / 20) / max(float(np.sqrt(np.mean(wave ** 2))), 1e-6),
               0.42 / max(float(np.max(np.abs(wave))), 1e-6))
    wave *= gain
    clip = path.stem.removeprefix("jason_").removeprefix("lucia_")
    has_chirp = clip.startswith(("intro_", "accept_", "copy_", "gone_", "ch_", "j_id_")) or clip in {
        "on_duty", "off_duty", "pursuit", "custody", "j_on_duty", "j_off_duty", "j_enroute", "j_stop", "j_pursuit", "j_custody", "j_clear"
    }
    if has_chirp:
        tone_t = np.arange(int(rate * 0.055)) / rate
        tone = 0.033 * np.sin(2 * np.pi * 1850 * tone_t) * np.hanning(len(tone_t))
        wave = np.concatenate((tone, np.zeros(int(rate * 0.025)), wave))
    wave = np.concatenate((wave, np.zeros(int(rate * 0.055))))
    path.parent.mkdir(parents=True, exist_ok=True)
    raw = path.with_suffix(".wav")
    temporary = path.with_suffix(".tmp.opus")
    try:
        sf.write(raw, wave, rate, subtype="PCM_16")
        subprocess.run([
            "ffmpeg", "-nostdin", "-loglevel", "error", "-threads", "1", "-y", "-i", str(raw),
            "-ar", "24000", "-ac", "1", "-c:a", "libopus", "-b:a", "24k", str(temporary)
        ], check=True)
        duration = get_duration(temporary)
        if duration is None:
            raise ValueError(f"Invalid encoded audio: {path.name}")
        temporary.replace(path)
    finally:
        raw.unlink(missing_ok=True)
        temporary.unlink(missing_ok=True)


def render(model, batch, output, seed):
    texts = [entry[3] for entry in batch]
    languages = [LANGUAGES[entry[0]] for entry in batch]
    speakers = [SPEAKERS[entry[1]] for entry in batch]
    import torch
    torch.manual_seed(seed)
    frame_limit = min(288, max(48, math.ceil((max(len(e[3]) / (4 if e[0] == "zh-CN" else 9) for e in batch) + 2) * 12.5)))
    with torch.inference_mode():
        wavs, rate = model.generate_custom_voice(text=texts, language=languages, speaker=speakers,
                                                max_new_tokens=frame_limit, do_sample=True, top_p=0.85, temperature=0.8)
    if len(wavs) != len(batch):
        raise RuntimeError("Wrong number of synthesized waveforms")
    def encode(pair):
        entry, wav = pair
        try:
            write_audio(clip_path(output, entry), wav, rate)
        except ValueError as exc:
            print(f"Will retry {entry[0]} {entry[2]}: {exc}", flush=True)
            return entry
        return None

    with ThreadPoolExecutor(max_workers=8) as executor:
        return [entry for entry in executor.map(encode, zip(batch, wavs)) if entry is not None]


def render_officers(entries, models, output):
    import numpy as np
    try:
        from piper_tts import PiperVoice, SynthesisConfig
    except ImportError:
        from piper import PiperVoice, SynthesisConfig

    completed = 0
    for language, roles in PIPER_SPEAKERS.items():
        for role, (model_path, speaker_id) in roles.items():
            group = [entry for entry in entries if entry[:2] == (language, role)]
            if not group:
                continue
            voice = PiperVoice.load(str(models / model_path))
            config = SynthesisConfig(speaker_id=speaker_id, length_scale=0.94)
            for entry in group:
                chunks = list(voice.synthesize(entry[3], syn_config=config))
                if not chunks:
                    raise ValueError(f"No speech produced for {entry}")
                rate = chunks[0].sample_rate
                wave = np.concatenate([chunk.audio_float_array for chunk in chunks])
                write_audio(clip_path(output, entry), wave, rate)
                completed += 1
                if completed % 16 == 0 or completed == len(entries):
                    print(f"Rendered officer voices {completed}/{len(entries)}", flush=True)


def render_kokoro(entries, output):
    import numpy as np
    import torch
    from kokoro import KPipeline

    torch.set_num_threads(3)
    device = "cuda:0" if torch.cuda.is_available() else "cpu"
    completed = 0
    for language, voices in KOKORO_VOICES.items():
        group = [entry for entry in entries if entry[0] == language]
        if not group:
            continue
        if language == "zh-CN":
            repo = "hexgrad/Kokoro-82M-v1.1-zh"
            english = KPipeline(lang_code="a", repo_id=repo, model=False)
            def english_phonemes(text):
                return next(english(text)).phonemes
            pipeline = KPipeline(lang_code="z", repo_id=repo, device=device, en_callable=english_phonemes)
        else:
            pipeline = KPipeline(lang_code="e", repo_id="hexgrad/Kokoro-82M", device=device)
        for entry in group:
            speed = {"unit2": 0.94, "unit3": 1.07, "unit4": 1.04, "unit5": 0.92}.get(entry[1], 0.98)
            chunks = [result.audio.cpu().numpy() for result in pipeline(entry[3], voice=voices[entry[1]], speed=speed)
                      if result.audio is not None]
            if not chunks:
                raise ValueError(f"No speech produced for {entry}")
            write_audio(clip_path(output, entry), np.concatenate(chunks), 24000)
            completed += 1
            if completed % 16 == 0 or completed == len(entries):
                print(f"Rendered native voices {completed}/{len(entries)}", flush=True)


def manifest(output, entries):
    result = {}
    with ThreadPoolExecutor(max_workers=8) as executor:
        durations = list(executor.map(lambda entry: get_duration(clip_path(output, entry)), entries))
    for entry, duration in zip(entries, durations):
        language, role, clip, _ = entry
        path = clip_path(output, entry)
        if duration is None:
            raise ValueError(f"Missing or damaged voice clip: {path}")
        slot = role if role in ("jason", "lucia") else "dispatch"
        result.setdefault(language, {}).setdefault(slot, {})[clip] = round(duration, 3)
    return result


def write_luau_manifest(data, path):
    lines = ["-- Generated by tools/build-voices.py; durations are measured from the encoded audio.", "return {"]
    for language, roles in data.items():
        lines.append(f"    [{json.dumps(language)}] = {{")
        for role, clips in roles.items():
            lines.append(f"        {role} = {{")
            for clip, duration in sorted(clips.items()):
                lines.append(f"            {clip} = {duration:.3f},")
            lines.append("        },")
        lines.append("    },")
    lines.extend(["}", ""])
    path.write_text("\n".join(lines), encoding="utf-8", newline="\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--catalog", type=Path, default=ROOT / "locales/voice-lines.json")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--engine", choices=("qwen", "piper", "kokoro", "verify"), default="qwen")
    parser.add_argument("--language", choices=tuple(LANGUAGES), help="Render only the selected language")
    parser.add_argument("--clip", action="append", help="Render only these voice identifiers")
    parser.add_argument("--force", action="store_true", help="Rebuild selected clips even if they already exist")
    parser.add_argument("--models", type=Path, help="Piper model folder, with the original provider subfolders")
    parser.add_argument("--batch", type=int, default=24)
    parser.add_argument("--limit", type=int, default=None, help="Limit newly synthesized clips for a benchmark")
    args = parser.parse_args()
    catalog = json.loads(args.catalog.read_text(encoding="utf-8"))
    if set(catalog) != set(LANGUAGES) or len({frozenset(lines) for lines in catalog.values()}) != 1:
        raise ValueError("Every language must contain exactly the same voice IDs")
    entries = load_entries(catalog)
    total = len(entries)
    if args.engine == "verify":
        data = manifest(args.output, entries)
        (args.output / "lengths.json").write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
        write_luau_manifest(data, args.output / "voice_packs.luau")
        print(f"Verified all {total} localized audio files", flush=True)
        return
    if args.engine == "qwen":
        selected = [entry for entry in entries if entry[0] in ("fr", "en") and entry[1] not in PIPER_SPEAKERS[entry[0]]]
    elif args.engine == "piper":
        if args.models is None:
            parser.error("--models is required for Piper")
        selected = [entry for entry in entries if entry[0] in PIPER_SPEAKERS and entry[1] in PIPER_SPEAKERS[entry[0]]]
    else:
        selected = [entry for entry in entries if entry[0] == "zh-CN" or (entry[0] == "es" and entry[1] not in ("jason", "lucia"))]
    if args.language is not None:
        selected = [entry for entry in selected if entry[0] == args.language]
    if args.clip is not None:
        selected = [entry for entry in selected if entry[2] in args.clip]
    if args.force:
        remaining = selected
    else:
        with ThreadPoolExecutor(max_workers=8) as executor:
            durations = list(executor.map(lambda entry: get_duration(clip_path(args.output, entry)), selected))
        remaining = [entry for entry, duration in zip(selected, durations) if duration is None]
    # Batch similar-length utterances together to reduce autoregressive padding.
    remaining.sort(key=lambda e: (list(LANGUAGES).index(e[0]), len(e[3]) * (3 if e[0] == "zh-CN" else 1)))
    if args.limit is not None:
        remaining = remaining[:args.limit]
    print(f"{total} assets requested; {len(remaining)} to render in this run", flush=True)
    start = time.monotonic()
    if remaining and args.engine == "piper":
        render_officers(remaining, args.models, args.output)
    elif remaining and args.engine == "kokoro":
        render_kokoro(remaining, args.output)
    elif remaining:
        import torch
        from qwen_tts import Qwen3TTSModel
        if not torch.cuda.is_available():
            raise RuntimeError("CUDA is required for this batch renderer")
        torch.set_num_threads(4)
        model = Qwen3TTSModel.from_pretrained(MODEL, device_map="cuda:0", dtype=torch.bfloat16,
                                              attn_implementation="sdpa", local_files_only=True)
        completed = 0
        size = args.batch
        pending = list(remaining)
        attempts = {}
        seed = 17423
        while pending:
            batch = pending[:size]
            tick = time.monotonic()
            try:
                failed = render(model, batch, args.output, seed)
            except RuntimeError as exc:
                if size == 1:
                    raise
                size = max(1, size // 2)
                print(f"Retrying with batch {size}: {exc}", flush=True)
                torch.cuda.empty_cache()
                continue
            seed += 137
            pending = pending[len(batch):]
            for entry in failed:
                attempts[entry] = attempts.get(entry, 0) + 1
                if attempts[entry] >= 5:
                    raise ValueError(f"Repeatedly invalid audio for {entry}")
                pending.append(entry)
            completed += len(batch) - len(failed)
            print(f"Rendered {completed}/{len(remaining)} ({time.monotonic()-tick:.1f}s batch, "
                  f"{time.monotonic()-start:.0f}s elapsed)", flush=True)
if __name__ == "__main__":
    main()
