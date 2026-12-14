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
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import onnxruntime as rt
from kokoro_onnx import Kokoro

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "assets/audio/narration"
RATE = 24000


# Kokoro changes the rhythm of a sentence depending on what surrounds it.
# Record a cue alongside the line, then cut it off at a quiet point in the
# unfiltered audio. Only the dialogue on the card reaches the telephone mix.
WALK_IN = "juː wɔːk ɪn."
LISTEN = "lˈɪsən."
GONE = "hi wəz ɡˈɒn."
THATS_IT = "ðats ɪt."


@dataclass(frozen=True)
class Take:
    phones: str
    speed: float = .965
    inflection: float = .55
    lead: tuple[str, int] | None = None  # cue before dialogue, keep from this ms
    tail: tuple[str, int] | None = None  # cue after dialogue, keep until this ms


@dataclass(frozen=True)
class Reading:
    first: Take
    second: Take | None = None
    gap_ms: int = 0
    # Vowel centres in the finished clip (seconds) and gain adjustments (dB).
    stress: tuple[tuple[float, float], ...] = ()


READINGS = {
    # Right path
    "The desk clerk hands over your key without asking your name.": Reading(
        Take("ðə dˌɛsk klɜːk handz Qvə jɔː kˈiː, wɪðWt ˌɑːskɪŋ jɔː nAmm.",
             speed=0.908, inflection=0.72, tail=(GONE, 3110)),
        stress=((0.27, -2.3), (0.68, -1.3), (1.74, 4.8)),
    ),
    "The night porter says a man was asking for you. He didn't leave a name.": Reading(
        Take("ðə nˌIt pˌɔːtə sɛz ə mˈæn wəz ɑːskɪŋ fə ju. hi dɪdənt lˌiːv ə nˈAmm.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 900)),
        stress=((1.4, 2.1),),
    ),
    "Someone has already booked your room.": Reading(
        Take("sʌmwʌn həz ɔːlɹɛdi bˈʊːkt jə ɹuːm.",
             speed=0.95, inflection=0.4),
        stress=((0.31, -2.7), (0.46, -1.6), (1.2, 3.6)),
    ),
    "With your key, an envelope. A photograph of a man in a raincoat. On the back: FAIRWEATHER.": Reading(
        Take("wɪð jɔː kˌiː, ən ˈɛnvəlˌəʊp. ə fˌQtəɡɹɑːf əv ə mæn ɪn ə ɹˈAnkQt.",
             speed=0.986, inflection=0.5),
        Take("ɒn ðə bˈak. fˈeə wˌɛðə.",
             speed=0.95, inflection=0.4),
        gap_ms=485,
    ),
    "He leaves the station at nine. Yellow umbrella.": Reading(
        Take("hi liːvz ðə stˌAʃən ət nˈIn. jˈɛlQ ʌmbɹˌɛlə.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 760)),
    ),
    "He took room 9. You're in 8. The walls are thin. Thorne & Sons have sent something up for your umbrella.": Reading(
        Take("hi tʊk ɹuːm nˈIn. jɔːɹ ɪn ˈAt. ðə wˌɔːlz ə θˈɪn.",
             speed=0.986, inflection=0.5),
        Take("θˌɔːn ən sˌʌnz həv sɛnt sʌmθɪŋ ʌp fə jɔːɹ ʌmbɹˈɛlə.",
             speed=1.01, inflection=0.85, tail=(THATS_IT, 2570)),
        gap_ms=360,
        stress=((6.9, 2.6),),
    ),
    "Room 9 checked out before dawn.": Reading(
        Take("ɹuːm nˌIn ʧˌɛktWt bɪfˌɔː dˈɔːn.",
             tail=(GONE, 1970)),
    ),
    "The car was gone. In the gutter, a matchbook from the Skyway Terminal Hotel.": Reading(
        Take("ðə kˌɑː wəz ɡˈɒn. ɪn ðə ɡˌʌtə, ə mˈaʧbʊk fɹəm ðə skˌIwA tˌɜːmɪnəl hQtˈɛl.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 760)),
    ),
    "The matchbook had a flight number written inside.": Reading(
        Take("ðə mˌaʧbʊk had ə flˈItnˌʌmbə ɹɪtən ɪnsˌId.",
             speed=0.908, inflection=0.72, tail=(GONE, 2450)),
    ),
    "His helicopter didn't go to the airport. It put down on the roof of The Zenith.": Reading(
        Take("hɪz hˌɛlɪkɒptə dˈɪdənt ɡQ tə ði ˌeəpɔːt. ɪt pʊt dWn ɒn ðə ɹˌuːf əv ðə zˈɛnɪθ.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 840)),
    ),
    # Left path
    "You sign the register with a name that isn't yours.": Reading(
        Take("ju sˌIn ðə ɹˌɛʤɪstə wɪð ə nˈAm ðət ˌɪzənt jɔːz.",
             speed=1.01, inflection=0.85, tail=(THATS_IT, 2470)),
        stress=((1.62, 1.5),),
    ),
    "Quiet street. You'd hear anyone behind you.": Reading(
        Take("kwˈIət stɹˌiːt. jud hɪəɹ ˈɛniwʌn bɪhˌInd ju.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 760)),
    ),
    "You asked for the room at the back.": Reading(
        Take("ju ɑːskt fə ðə ɹuːm ət ðə bˈæk!",
             speed=0.93, inflection=0.6),
        stress=((0.4, -3.4), (1.31, -1.5), (1.68, 4.0)),
    ),
    "They'll send one first. They always send one first.": Reading(
        Take("ðeɪl sɛnd wˈʌn fɜːst. ðA ˈɔːlwAz sɛnd wʌn fɜːst.",
             speed=0.95, inflection=0.4),
        stress=((0.84, 2.0),),
    ),
    "You sat up all night with the umbrella across your knees. Thorne & Sons don't ask who's paying.": Reading(
        Take("ju sˈat ʌp ɔːl nˌIt wɪð ði ʌmbɹˌɛlə əkɹɒs jɔː nˈiːz.",
             tail=(GONE, 2730)),
        Take("θˌɔːn ən sˌʌnz dQnt ɑːsk huːz pˈAɪŋ.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 810)),
        gap_ms=375,
    ),
    "Cars don't slow down out here. Some of them speed up.": Reading(
        Take("kˈɑːz dQnt slQ dWn Wt hɪə. sˌʌm əv ðəm spˈiːd ˌʌp.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 775)),
    ),
    "You paid cash and slept in the chair.": Reading(
        Take("ju pAd kˈæʃ ən slɛpt ɪn ðə ʧˈeə.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 800)),
    ),
    "Nobody parks on Long Lane any more. Somebody's driving it.": Reading(
        Take("nˌQbɒdi pˈɑːks ɒn lˌɒŋ lˌAn ɛnimɔː. sˌʌmbədiz dɹˈIvɪŋ ɪt.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 740)),
    ),
    "The publican at the Royal let you dry out by the bar heater. All night a black car sat in the lane with its lights off.": Reading(
        Take("ðə pˌʌblɪkən ət ðə ɹˈYəl lɛt ju dɹˈI Wt bI ðə bɑː hˌiːtə.",
             tail=(GONE, 3220)),
        Take("ˌɔːl nˌIt, ə blˌak kˈɑː sˈat ɪn ðə lˌAn wɪð ɪts lIts ˈɒf.",
             speed=0.93, inflection=0.65, lead=(LISTEN, 570)),
        gap_ms=360,
        stress=((7.33, 3.7),),
    ),
}


def record(model, voice, take):
    parts = [take.phones]
    if take.lead:
        parts.insert(0, take.lead[0])
    if take.tail:
        parts.append(take.tail[0])
    samples, rate = model.create(" ".join(parts), voice, speed=take.speed, is_phonemes=True)
    assert rate == RATE
    start = round(take.lead[1] * RATE / 1000) if take.lead else 0
    stop = round(take.tail[1] * RATE / 1000) if take.tail else len(samples)
    # If a different model moves the boundary, fail instead of clipping speech.
    margin = round(.01 * RATE)
    if start >= stop:
        raise ValueError(f"Empty take for {take.phones}")
    for cue, cut in ((take.lead, start), (take.tail, stop)):
        if cue and (not margin <= cut <= len(samples) - margin
                    or np.max(np.abs(samples[cut-margin:cut+margin])) > .012):
            raise ValueError(f"Recheck cue at {cut / RATE:.3f}s in {take.phones}")
    return samples[start:stop]


def reading_for(model, text):
    if isinstance(text, list):
        text = " ".join(text)
    if text in READINGS:
        return READINGS[text]
    # Give edited or new cards a British reading until a take is selected.
    words = re.sub(r"\b9\b", "nine", text.replace("&", "and"))
    words = re.sub(r"\b8\b", "eight", words)
    phones = model.tokenizer.phonemize(words, "en-gb")
    for sound, token in (("aɪ", "I"), ("eɪ", "A"), ("əʊ", "Q"), ("aʊ", "W"),
                         ("ɔɪ", "Y"), ("tʃ", "ʧ"), ("dʒ", "ʤ")):
        phones = phones.replace(sound, token)
    return Reading(Take(phones))


def speak(model, ash, reading):
    def perform(take):
        voice = ash.copy()
        # The voice bank is shaped (token count, 1, 256). Preserve Ash's
        # timbre and blend only the performance features on the final axis.
        style = voice[..., 128:]
        style += take.inflection * (model.get_voice_style("bm_fable")[..., 128:] - style)
        return record(model, voice, take)

    first = perform(reading.first)
    if not reading.second:
        return first
    gap = np.zeros(round(reading.gap_ms * RATE / 1000), dtype=np.float32)
    return np.concatenate((first, gap, perform(reading.second)))


# A slight pitch drop and a slower pace, then a driven carbon mic and a
# narrow earpiece. Leave enough low midrange to hear the grain in the voice.
VOICE_RATE = 23200
TEMPO = .89
TELEPHONE = (
    f"asetrate={VOICE_RATE},aresample={RATE},atempo={TEMPO},highpass=f=220,highpass=f=275,"
    "acompressor=threshold=0.048:ratio=2.5:attack=8:release=120:makeup=2.4,"
    "asoftclip=type=tanh:threshold=0.36:param=1.95:oversample=4,"
    "equalizer=f=1120:t=q:w=1.5:g=3.5,equalizer=f=2300:t=q:w=2:g=2,"
    "lowpass=f=3050,lowpass=f=3050,asoftclip=threshold=0.215:oversample=4,lowpass=f=3200,"
)


def render(samples, stress, path):
    # A little line noise stays audible during pauses and dies with the voice.
    audio = np.pad(samples, (int(.060 * RATE), int(.10 * RATE)))
    rng = np.random.default_rng(len(audio))
    audio += rng.normal(0, .032 * np.sqrt(np.mean(samples ** 2)), len(audio))
    fade = np.linspace(0, 1, int(.025 * RATE))
    audio[:len(fade)] *= fade
    audio[-len(fade):] *= fade[::-1]
    filters = TELEPHONE
    if stress:
        swells = "".join(f"{10**(db/20)-1:+.4f}*exp(-40*(t-{t})^2)" for t, db in stress)
        filters += f"asetnsamples=n=240:p=0,volume='1{swells}':eval=frame,"
    # For clips under three seconds loudnorm uses a single gain. Tame short
    # peaks so a plosive doesn't pull the whole line below the other cards.
    if len(audio) < 3 * VOICE_RATE * TEMPO:
        filters += "highpass=f=220,alimiter=limit=0.2:release=15:level=0:latency=1,"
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
    OUT.mkdir(exist_ok=True)
    for node in json.loads((ROOT / "levels/index.json").read_text())["nodes"]:
        if streets and node["id"] not in streets:
            continue
        for card in ("load", "outro"):
            if node.get(card):
                path = OUT / f"{node['id']}_{card}.ogg"
                print(path.name, flush=True)
                reading = reading_for(model, node[card])
                render(speak(model, voice, reading), reading.stress, path)


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2:])
