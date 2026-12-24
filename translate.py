"""Detect speech and language locally. Decode Whisper only on fallback."""

import json
import os
import struct
import sys

os.environ["HF_HUB_OFFLINE"] = "1"
os.environ["HF_HUB_DISABLE_TELEMETRY"] = "1"

import numpy as np
from faster_whisper import WhisperModel
from faster_whisper.vad import get_speech_timestamps


def detect(model, samples):
    if not get_speech_timestamps(samples, threshold=0.4, min_speech_duration_ms=120):
        return {}, ()

    # Keep the lazy decoder for this window until Swift requests a translation.
    segments, info = model.transcribe(
        samples,
        task="translate",
        beam_size=1,
        temperature=0,
        without_timestamps=True,
        condition_on_previous_text=False,
    )
    return {"language": info.language, "confidence": info.language_probability}, segments


def main():
    model = WhisperModel("base", device="cpu", compute_type="int8", cpu_threads=4,
                         local_files_only=True)
    print("{}", flush=True)
    stream = sys.stdin.buffer
    segments = ()
    while header := stream.read(4):
        size, = struct.unpack("<I", header)
        if size == 0:
            text = " ".join(s.text.strip() for s in segments if s.no_speech_prob < 0.75)
            reply = {"text": text.strip()}
            segments = ()
        else:
            data = stream.read(size)
            if len(data) != size:
                break
            reply, segments = detect(model, np.frombuffer(data, dtype="<f4"))
        print(json.dumps(reply), flush=True)


if __name__ == "__main__":
    main()
