#!/usr/bin/env python3
"""Transcript cloning: does the speech decoder match the reference PyTorch decoder?

Fixed frames are replayed (QWEN_TF_CODES), so sampling plays no part and the result is the
decoder's alone.  clone_N.wav is decode(reference frames + clone_N.codes) from the official
qwen_tts package in float32, with the reference part cut off.  The reference clip is
golden_17b_en.wav, a preset voice.

A cold decoder start scores 10-16 dB here and a primed one 39-41 dB, so 25 dB separates them
with room for other CPUs' rounding.

Usage: clone_decode_parity.py <qwen_tts binary> <Base model dir>
"""
import array, math, os, subprocess, sys, tempfile, wave

GOLD = os.path.join(os.path.dirname(os.path.abspath(__file__)), "golden")
REF_TEXT = "The quick brown fox jumps over the lazy dog on a sunny afternoon."
LINES = {1: "Not yet.", 2: "The boat left at noon, and nobody on the pier waved."}
MIN_DB = 25.0


def pcm(path):
    with wave.open(path) as w:
        a = array.array("h", w.readframes(w.getnframes()))
    if sys.byteorder == "big":
        a.byteswap()
    return a


def main():
    binary, model = sys.argv[1:3]
    failed = False
    for n, text in LINES.items():
        want = pcm(f"{GOLD}/clone_{n}.wav")
        with tempfile.TemporaryDirectory() as tmp:
            out = f"{tmp}/out.wav"
            subprocess.run([binary, "-d", model, "--ref-audio", f"{GOLD}/golden_17b_en.wav",
                            "--ref-text", REF_TEXT, "-l", "English", "--text", text, "-o", out],
                           env={**os.environ, "QWEN_TF_CODES": f"{GOLD}/clone_{n}.codes"},
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            got = pcm(out)
        # Align the ends: missing audio at the start counts as an error, not as an offset.
        lost = len(want) - len(got)
        got = [0] * max(lost, 0) + list(got[max(-lost, 0):])
        err = sum((a - b) ** 2 for a, b in zip(want, got))
        db = 10 * math.log10(sum(a * a for a in want) / max(err, 1))
        ok = db >= MIN_DB and abs(lost) <= 1
        failed |= not ok
        print(f"{'PASS' if ok else 'FAIL'}: line {n}: {db:.1f} dB against the reference decoder "
              f"(need {MIN_DB:.0f}), {lost} samples missing")
    return failed


if __name__ == "__main__":
    sys.exit(main())
