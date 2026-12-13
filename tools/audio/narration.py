#!/usr/bin/env python3
"""Render the story cards offline. Needs kokoro-onnx==0.4.9, numpy and ffmpeg.

python tools/audio/narration.py MODEL_DIR [street_id ...]
Get kokoro-v1.0.onnx and voices-v1.0.bin from
https://github.com/thewh1teagle/kokoro-onnx/releases/tag/model-files-v1.0
Keep the model outside the game. Only the rendered Ogg files ship.
"""
import json
import re
import subprocess
import sys
from pathlib import Path

import numpy as np
import onnxruntime as rt
from kokoro_onnx import Kokoro

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/audio/narration"
RATE = 24000

# Ash's audition takes, keyed by the script so an edit gets a fresh reading.
# Each has a British phonetic reading, speed and amount of Fable's inflection.
PORTER = "The night porter says a man was asking for you. He didn't leave a name."
READINGS = {
    PORTER: ("ðə nˈIt pˌɔːtə sɛz ə mˈan wəz ˈɑːskɪŋ fə jˈuː. hi dˈɪdənt lˈiːv ə nˈAmm.", .965, .25),
    "He leaves the station at nine. Yellow umbrella.":
        ("hi lˈiːvz ðə stˈAʃən ət nˈIn. jˈɛlQ ʌmbɹˈɛlə.", 1., 0.),
    "With your key, an envelope. A photograph of a man in a raincoat. On the back: FAIRWEATHER.":
        ("wɪð jɔː kˈiː, ɐn ˈɛnvəlˌəʊp. ə fˈQtəɡɹɑːf əv ə mˈan ɪn ə ɹˈAnkQt. ɒn ðə bˈak. fˈeə wˈɛðə.", .975, 0.),
}


def speak(model, voice, text):
    # Keep a card together so the second sentence follows the first naturally.
    if isinstance(text, list):
        text = " ".join(text)
    if text in READINGS:
        phones, speed, inflection = READINGS[text]
    else:
        words = re.sub(r"\b9\b", "nine", text.replace("&", "and"))
        words = re.sub(r"\b8\b", "eight", words)
        phones = model.tokenizer.phonemize(words, "en-gb")
        # Translate eSpeak's diphthongs and affricates to Kokoro tokens.
        for sound, token in (("aɪ", "I"), ("eɪ", "A"), ("əʊ", "Q"), ("aʊ", "W"),
                             ("ɔɪ", "Y"), ("tʃ", "ʧ"), ("dʒ", "ʤ")):
            phones = phones.replace(sound, token)
        speed, inflection = .975, .25
    style = voice.copy()
    style[:, 128:] += inflection * (model.get_voice_style("bm_fable")[:, 128:] - style[:, 128:])
    samples, rate = model.create(phones, style, speed=speed, is_phonemes=True)
    assert rate == RATE
    if text == PORTER:
        # The conversational take shortens the silence before "He didn't leave".
        samples = np.concatenate((samples[:int(2.70 * RATE)], samples[int(2.82 * RATE):]))
    return samples


# A carbon microphone feeding a narrow, resonant mono earpiece. Limit the
# harmonics after saturation and match the original narration loudness.
TELEPHONE = (
    "highpass=f=320,highpass=f=340,"
    "acompressor=threshold=0.045:ratio=3:attack=5:release=95:makeup=3,"
    "asoftclip=type=tanh:threshold=0.29:param=1.9:oversample=4,"
    "equalizer=f=1050:t=q:w=1.5:g=4,equalizer=f=2210:t=q:w=2:g=3,"
    "lowpass=f=2850,lowpass=f=2850,asoftclip=threshold=0.155:oversample=4,lowpass=f=3100,"
    "loudnorm=I=-18:TP=-3:LRA=7,aresample=24000"
)


def render(samples, path):
    # A little line noise stays audible during pauses and dies with the voice.
    audio = np.pad(samples, (int(.055 * RATE), int(.08 * RATE)))
    rng = np.random.default_rng(len(audio))
    audio += rng.normal(0, .022 * np.sqrt(np.mean(samples ** 2)), len(audio))
    fade = np.linspace(0, 1, int(.025 * RATE))
    audio[:len(fade)] *= fade
    audio[-len(fade):] *= fade[::-1]
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "f32le", "-ar", str(RATE),
                    "-ac", "1", "-i", "-", "-af", TELEPHONE, "-c:a", "libvorbis", "-q:a", "5", path],
                   input=audio.astype("<f4").tobytes(), check=True)


def main(model_dir, streets):
    options = rt.SessionOptions()
    options.intra_op_num_threads = 5
    session = rt.InferenceSession(str(model_dir / "kokoro-v1.0.onnx"), options,
                                  providers=["CPUExecutionProvider"])
    model = Kokoro.from_session(session, str(model_dir / "voices-v1.0.bin"))
    voice = .63 * model.get_voice_style("bm_lewis") + .37 * model.get_voice_style("am_onyx")
    OUT.mkdir(exist_ok=True)
    for node in json.loads((ROOT / "levels/index.json").read_text())["nodes"]:
        if streets and node["id"] not in streets:
            continue
        for card in ("load", "outro"):
            if node.get(card):
                path = OUT / f"{node['id']}_{card}.ogg"
                print(path.name, flush=True)
                render(speak(model, voice, node[card]), path)


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2:])
