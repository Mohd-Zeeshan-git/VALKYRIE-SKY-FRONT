# Hero voice lines

These 19 clips were generated offline with [Piper](https://github.com/rhasspy/piper) using the
`en_US-libritts_r-medium` voice, a 904-speaker model trained on **LibriTTS-R**.

- Dataset: LibriTTS-R — CC BY 4.0
- Model: rhasspy/piper-voices (`en_US/libritts_r/medium`)
- Speakers used: 30 (Kaida), 210 (Vulcan), 460 (Nyx), 620 (Echo), 340 (mission control)
- Each hero has a `*_critical` line (Kaida, Vulcan, Nyx, Echo) for the one-shot low-health warning
- `shield_break` is the shield-drained warning, spoken by mission control (340)

Each hero has a distinct speaker. Clips are trimmed, given a short tail and peak-normalised to
0.9 by the generator; no other processing is applied.

Regenerate (the model is not committed — download it from the Piper voices repository):

```bash
pip install piper-tts
python tools/generate_voice.py --model /path/to/en_US-libritts_r-medium.onnx
```

Text, speaker assignment and the file names the game expects live in `tools/generate_voice.py`
and `src/core/Audio.gd`. Sound effects are synthesised at runtime and are not stored here.
