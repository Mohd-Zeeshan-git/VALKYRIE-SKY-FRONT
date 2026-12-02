#!/usr/bin/env python3
"""Generate VALKYRIE SKY-FRONT hero voice lines with Piper TTS.

The generated WAVs are committed, so the game needs no TTS at runtime. Only
re-run this if you change the lines or want different speakers.

    pip install piper-tts
    python tools/generate_voice.py --model /path/to/en_US-libritts_r-medium.onnx

Model: en_US-libritts_r-medium (LibriTTS-R, CC BY 4.0), 904 speakers.
"""

import argparse
import os
import struct
import subprocess
import sys
import wave

# (file id, spoken text, speaker id)
LINES = [
    ("kaida_switch", "Kaida on point.", 30),
    ("kaida_ability", "Frost nova!", 30),
    ("vulcan_switch", "Vulcan, locked and loaded.", 210),
    ("vulcan_ability", "Plasma wall up!", 210),
    ("nyx_switch", "Nyx, in the shadows.", 460),
    ("nyx_ability", "Blade dash!", 460),
    ("echo_switch", "Echo, sighted in.", 620),
    ("echo_ability", "Gravity lance!", 620),
    ("anchor_down", "Rift anchor destroyed.", 340),
    ("squad_down", "Squad down. Redeploying.", 340),
    ("shield_break", "Shields are down!", 340),
    ("kaida_critical", "Kaida's hit hard!", 30),
    ("vulcan_critical", "Vulcan's armour is failing!", 210),
    ("nyx_critical", "Nyx is bleeding out!", 460),
    ("echo_critical", "Echo is critical!", 620),
    ("vault_open", "Rune vault opened.", 340),
    ("raid_incoming", "Pirate raid inbound.", 340),
    ("citadel_held", "Citadel secured.", 340),
    ("rift_complete", "Rift run complete.", 340),
]


def synthesise(piper: str, model: str, text: str, speaker: int, out_path: str) -> None:
    result = subprocess.run(
        [
            piper,
            "-m", model,
            "-f", out_path,
            "--speaker", str(speaker),
            "--length-scale", "0.92",
            "--sentence-silence", "0.04",
        ],
        input=text.encode("utf-8"),
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
    )
    if result.returncode != 0:
        sys.exit(f"piper failed for {out_path}: {result.stderr.decode('utf-8', 'ignore')}")


def tighten(path: str, peak: float = 0.9, threshold: int = 180) -> None:
    """Trim leading/trailing silence, keep a short tail, and normalise."""
    with wave.open(path, "rb") as source:
        params = source.getparams()
        frames = source.readframes(source.getnframes())
    samples = list(struct.unpack(f"<{len(frames) // 2}h", frames))
    if not samples:
        return
    start = 0
    while start < len(samples) and abs(samples[start]) < threshold:
        start += 1
    end = len(samples) - 1
    while end > start and abs(samples[end]) < threshold:
        end -= 1
    pad_start = max(0, start - int(params.framerate * 0.01))
    pad_end = min(len(samples), end + int(params.framerate * 0.06))
    samples = samples[pad_start:pad_end]
    highest = max(1, max(abs(sample) for sample in samples))
    gain = min(8.0, (peak * 32767.0) / highest)
    samples = [max(-32768, min(32767, int(sample * gain))) for sample in samples]
    with wave.open(path, "wb") as target:
        target.setnchannels(1)
        target.setsampwidth(2)
        target.setframerate(params.framerate)
        target.writeframes(struct.pack(f"<{len(samples)}h", *samples))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--model", required=True, help="path to the Piper .onnx voice")
    parser.add_argument("--piper", default="piper", help="piper executable")
    parser.add_argument("--out", default="assets/voice", help="output directory")
    args = parser.parse_args()

    if not os.path.isfile(args.model):
        sys.exit(f"model not found: {args.model}")
    os.makedirs(args.out, exist_ok=True)

    for name, text, speaker in LINES:
        path = os.path.join(args.out, f"{name}.wav")
        synthesise(args.piper, args.model, text, speaker, path)
        tighten(path)
        size = os.path.getsize(path)
        print(f"{name:16s} speaker={speaker:<4d} {size / 1024.0:6.1f} KB  {text}")

    print(f"\nWrote {len(LINES)} lines to {args.out}")


if __name__ == "__main__":
    main()
