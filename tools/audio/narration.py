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

# The key is the exact card text, so an edit falls back to a fresh British reading.
# Kokoro uses ˈ for primary stress and ˌ for secondary. Keep pronouns light and
# give the new information in each sentence the strongest beat. A | separates
# thoughts that need more space than the model gives a full stop.
# The timecodes mark the stressed vowels in the finished clip. A small gain
# lift after the phone compressor keeps it from flattening their emphasis.
READINGS = {
    # Right path
    "The desk clerk hands over your key without asking your name.": (
        "ðə dˈɛsk klɑːk handz Qvə jɔː kˈiː wɪðˌWt ɑːskɪŋ jɔː nˈAmm.",
        {"key": 2.12, "name": 3.91}),
    "The night porter says a man was asking for you. He didn't leave a name.": (
        "ðə nˌIt pˌɔːtə sɛz ə mˈan wəz ˌɑːskɪŋ fə ju. hi dˌɪdənt liːv ə nˈAmm.",
        {"man": 1.52, "name": 4.39}),
    "Someone has already booked your room.": (
        "sˌʌmwʌn həz ɔːlɹˈɛdi bˌʊkt jɔː ɹˈuːm.",
        {"already": 1.00, "room": 2.13}),
    "With your key, an envelope. A photograph of a man in a raincoat. On the back: FAIRWEATHER.": (
        "wɪð jə kˌiː, ɐn ˈɛnvəlˌəʊp. ə fˌQtəɡɹɑːf əv ə man ɪn ə ɹˈAnkQt. | "
        "ɒn ðə bˈak. fˈeə wˌɛðə.",
        {"envelope": 1.43, "raincoat": 4.27, "Fairweather": 6.95}),
    "He leaves the station at nine. Yellow umbrella.": (
        "hi liːvz ðə stˌAʃən ət nˈIn. jˈɛlQ ʌmbɹˌɛlə.",
        {"nine": 1.66, "yellow": 2.56}),
    "He took room 9. You're in 8. The walls are thin. Thorne & Sons have sent something up for your umbrella.": (
        "hi tʊk ɹuːm nˈIn. jɔːɹ ɪn ˈAt. ðə wˌɔːlz ə θˈɪn. | "
        "θˌɔːn ən sˌʌnz həv sɛnt sˈʌmθɪŋ ʌp fə jɔːɹ ʌmbɹˌɛlə.",
        {"nine": 0.94, "eight": 2.03, "thin": 3.49, "something": 6.20}),
    "Room 9 checked out before dawn.": (
        "ɹuːm nˌIn ʧˌɛkt Wt bɪfɔː dˈɔːn.",
        {"dawn": 2.28}),
    "The car was gone. In the gutter, a matchbook from the Skyway Terminal Hotel.": (
        "ðə kˌɑː wəz ɡˈɒn. | "
        "ɪn ðə ɡˌʌtə, ə mˈaʧbʊk fɹəm ðə skˌIwA tˌɜːmɪnəl hQtˈɛl.",
        {"gone": 1.20, "matchbook": 3.75, "Skyway": 4.77}),
    "The matchbook had a flight number written inside.": (
        "ðə mˌaʧbʊk had ə flˈIt nˌʌmbə ɹɪtən ɪnsˌId.",
        {"flight": 1.32}),
    "His helicopter didn't go to the airport. It put down on the roof of The Zenith.": (
        "hɪz hˌɛlɪkɒptə dˈɪdənt ɡQ tə ði ˌeəpɔːt. | "
        "ɪt pʊt dWn ɒn ðə ɹˌuːf əv ðə zˈiːnɪθ.",
        {"didn't": 1.42, "Zenith": 6.16}),
    # Left path
    "You sign the register with a name that isn't yours.": (
        "juː sˈIn ðə ɹˈɛʤɪstə wɪð ɐ nˈAm ðat ˌɪzənt jɔːz.",
        {"name": 2.09, "isn't": 2.70}),
    "Quiet street. You'd hear anyone behind you.": (
        "kwˈIət stɹˌiːt. jud hɪəɹ ˈɛniwʌn bɪhˌInd ju.",
        {"quiet": 0.26, "anyone": 1.85}),
    "You asked for a room at the back.": (
        "ju ˌɑːskt fər ə ɹˌuːm ət ðə bˈak.",
        {"back": 1.77}),
    "They'll send one first. They always send one first.": (
        "ðAl sɛnd wˈʌn fˌɜːst. ðA ˈɔːlwAz sɛnd wˌʌn fɜːst.",
        {"one": 0.87, "always": 2.21}),
    "You sat up all night with the umbrella across your knees. Thorne & Sons don't ask who's paying.": (
        "ju sˌat ʌp ɔːl nˈIt wɪð ði ʌmbɹˌɛlə əkɹɒs jɔː nˈiːz. | "
        "θˈɔːn and sˌʌnz dQnt ˌɑːsk huːz pˈAɪŋ.",
        {"night": 1.04, "knees": 3.37, "paying": 6.72}),
    "Cars don't slow down out here. Some of them speed up.": (
        "kˌɑːz dQnt slˈQ dWn Wt hɪə. sˌʌm əv ðəm spˈiːd ˌʌp.",
        {"slow": 0.90, "speed": 3.02}),
    "You paid cash and slept in the chair.": (
        "ju pAd kˈaʃ ən slˌɛpt ɪn ðə ʧˈeə.",
        {"chair": 2.20}),
    "Nobody parks on Long Lane any more. Somebody's driving it.": (
        "nˌQbɒdi pˈɑːks ɒn lˌɒŋ lˌAn ɛni mɔː. sˌʌmbɒdiz dɹˈIvɪŋ ɪt.",
        {"parks": 0.72, "driving": 3.48}),
    "The publican at the Royal let you dry out by the bar heater. All night a black car sat in the lane with its lights off.": (
        "ðə pˌʌblɪkən at ðə ɹˌYəl lɛt ju dɹˈI Wt bI ðə bˌɑː hˈiːtə. | "
        "ɔːl nˌIt ə blˈak kˌɑː sˌat ɪn ðə lˌAn wɪð ɪts lˌIts ˈɒf.",
        {"dry": 2.40, "black": 5.87, "off": 8.39}),
}
TEMPO = .85


def speak(model, voice, text):
    if isinstance(text, list):
        text = " ".join(text)
    phones, accents = READINGS.get(text, (None, {}))
    if phones is None:
        words = re.sub(r"\b9\b", "nine", text.replace("&", "and"))
        words = re.sub(r"\b8\b", "eight", words)
        phones = model.tokenizer.phonemize(words, "en-gb")
        for sound, token in (("aɪ", "I"), ("eɪ", "A"), ("əʊ", "Q"), ("aʊ", "W"),
                             ("ɔɪ", "Y"), ("tʃ", "ʧ"), ("dʒ", "ʤ")):
            phones = phones.replace(sound, token)

    audio = []
    for phrase in phones.split("|"):
        samples, rate = model.create(phrase.strip(), voice, speed=.965, is_phonemes=True)
        assert rate == RATE
        if audio:
            # Insert the pause before the telephone filter so the line stays live.
            audio.append(np.zeros(round(.75 * TEMPO * RATE), dtype=np.float32))
        audio.append(samples)
    return np.concatenate(audio), accents


# Slow the approved takes without lowering Ash's pitch. Drive the carbon mic
# a little harder, then limit the harmonics through the narrow mono earpiece.
TELEPHONE = (
    f"atempo={TEMPO},highpass=f=320,highpass=f=340,"
    "acompressor=threshold=0.045:ratio=3:attack=5:release=95:makeup=3,"
    "asoftclip=type=tanh:threshold=0.29:param=2.25:oversample=4,"
    "equalizer=f=1050:t=q:w=1.5:g=4,equalizer=f=2210:t=q:w=2:g=3,"
    "lowpass=f=2850,lowpass=f=2850,asoftclip=threshold=0.155:oversample=4,lowpass=f=3100,"
)


def render(samples, accents, path):
    # A little line noise stays audible during pauses and dies with the voice.
    audio = np.pad(samples, (int(.055 * RATE), int(.08 * RATE)))
    rng = np.random.default_rng(len(audio))
    audio += rng.normal(0, .030 * np.sqrt(np.mean(samples ** 2)), len(audio))
    fade = np.linspace(0, 1, int(.025 * RATE))
    audio[:len(fade)] *= fade
    audio[-len(fade):] *= fade[::-1]
    # Smooth 3 dB swells centred on the chosen words, then match loudness across cards.
    filters = TELEPHONE
    if accents:
        swells = "".join(f"+0.44*exp(-38*(t-{t})^2)" for t in accents.values())
        filters += f"asetnsamples=n=240:p=0,volume='1{swells}':eval=frame,"
    filters += "loudnorm=I=-18:TP=-3:LRA=7,aresample=24000"
    subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-f", "f32le", "-ar", str(RATE),
                    "-ac", "1", "-i", "-", "-af", filters, "-c:a", "libvorbis", "-q:a", "5", path],
                   input=audio.astype("<f4").tobytes(), check=True)


def main(model_dir, streets):
    options = rt.SessionOptions()
    options.intra_op_num_threads = 5
    session = rt.InferenceSession(str(model_dir / "kokoro-v1.0.onnx"), options,
                                  providers=["CPUExecutionProvider"])
    model = Kokoro.from_session(session, str(model_dir / "voices-v1.0.bin"))
    voice = .63 * model.get_voice_style("bm_lewis") + .37 * model.get_voice_style("am_onyx")
    voice[:, 128:] += .25 * (model.get_voice_style("bm_fable")[:, 128:] - voice[:, 128:])
    OUT.mkdir(exist_ok=True)
    for node in json.loads((ROOT / "levels/index.json").read_text())["nodes"]:
        if streets and node["id"] not in streets:
            continue
        for card in ("load", "outro"):
            if node.get(card):
                path = OUT / f"{node['id']}_{card}.ogg"
                print(path.name, flush=True)
                samples, accents = speak(model, voice, node[card])
                render(samples, accents, path)


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2:])
