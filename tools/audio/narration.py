#!/usr/bin/env python3
"""Render the story cards offline. Needs kokoro-onnx==0.4.9, onnx==1.23.2, numpy and ffmpeg.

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
import onnx
import onnxruntime as rt
from kokoro_onnx.tokenizer import Tokenizer
from kokoro_onnx.trim import trim
from onnx import helper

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
    style: int | None = None  # override the voice bank's default token count
    pitch: tuple[tuple[int, float], ...] = ()  # untrimmed ms, semitones relative to prediction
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
        Take("ðə dˌɛsk kl[-1]ɜːk handz Qvə jɔː kˈi[+1]ː,[+3] wɪðWt ˌɑːskɪŋ jɔː nAmm.",
             speed=1.01, inflection=0.6, style=86,
             pitch=((400, -1.2), (720, -3.5), (1190, -1.5), (1420, -0.5), (1690, 0.5), (1890, 3),
                    (2040, 2.3), (2300, -1.9), (2850, 0), (3450, -1))),
        stress=((0.32, -1), (1.74, 1.5)),
    ),
    "The night porter says a man was asking for you. He didn't leave a name.": Reading(
        Take("ðə nˌIt pˌɔːtə sɛz ə mˈæ[+2]n wəz ɑːskɪŋ fə ju.[+9] hi dɪ[+1]dənt lˌi[+1]ːv ə nˈA[+1]mm.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 900),
             pitch=((1340, -1), (1530, -2), (1820, -1), (2110, -0.5), (2320, 2.5), (2460, 4.1),
                    (2540, 2.5), (2660, 0), (2940, -1), (3380, 0.2), (4000, -1.9), (4210, 0.6),
                    (4430, 1.6), (4840, -1))),
        stress=((1.4, 1.1),),
    ),
    "Someone has already booked your room.": Reading(
        Take("sʌmwʌn həz ɔːlɹɛdi bˈʊ[+1]ːkt jə ɹuːm.",
             speed=0.95, inflection=0.4,
             pitch=((430, -2.2), (820, -1.9), (1120, 0), (1250, 2.1), (1400, 2.8), (1540, 0),
                    (1800, -0.6))),
        stress=((1.2, 1.8),),
    ),
    "With your key, an envelope. A photograph of a man in a raincoat. On the back: FAIRWEATHER.": Reading(
        Take("wɪð jɔː kˌiː,[+5] ən ˈɛnvəlˌQp.[+3] ə fˌQtəɡɹɑːf əv ə mæn ɪn ə ɹˈAnkQ[+1]t.",
             speed=1.035, inflection=0.58, style=113,
             pitch=((600, -2), (940, 1), (1170, 1), (1500, 2), (1710, 0.5), (2000, -1),
                    (2470, -0.5), (2700, -1.5), (3200, 1), (3500, -0.5), (3780, 2), (3950, 2.4),
                    (4240, -1))),
        Take("ɒn ðə bˈæk[+7]. fˈe[+2]əwˌɛðə.",
             speed=1.01, style=72,
             pitch=((420, -1.3), (760, 0), (990, 1), (1320, -2), (1610, 1.4), (1940, -0.5))),
        gap_ms=355,
    ),
    "He leaves the station at nine. Yellow umbrella.": Reading(
        Take("hi liːvz ðə stˌAʃən ət nˈI[+2]n.[+4] jˈɛ[+2]lQ ʌmbɹˌɛlə.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 760),
             pitch=((1170, -1.5), (1650, -1), (1950, -2), (2210, 2), (2375, 3), (2540, -0.5),
                    (2990, 0), (3190, 2), (3330, 0), (3630, 1), (3900, -0.5))),
    ),
    "He took room 9. You're in 8. The walls are thin. Thorne & Sons have sent something up for your umbrella.": Reading(
        Take("hi tʊk ɹuːm nˈI[+1]n.[+4] jɔːɹ ɪn ˈAt.[+9] ðə wˌɔːlz ɑː θˈ[+1]ɪn.",
             speed=1.055, inflection=0.56, style=113,
             pitch=((400, -2.5), (620, -2), (900, 0), (1200, 2), (1410, 0), (1740, -1),
                    (2010, 1.8), (2210, 0), (2670, -2.2), (3050, -1), (3460, 1.5), (3660, -1))),
        Take("θˌɔːn ən sˌʌnz həv sɛnt sʌ[-1]mθɪŋ ʌp fə jɔːɹ ʌm[+1]bɹˈɛ[+2]lə.",
             speed=1.01, inflection=0.85, tail=(THATS_IT, 2630),
             pitch=((390, -2), (820, -3), (1250, 0), (1490, -1.7), (1860, -1.1), (2170, 0),
                    (2330, 2.6), (2490, 3.1), (2640, -1))),
        gap_ms=290,
        stress=((7.35, 1.6),),
    ),
    "Room 9 checked out before dawn.": Reading(
        Take("ɹuːm nˌI[+1]n ʧˌɛktWt bɪfˌɔː dˈɔ[+2]ːn.",
             tail=(GONE, 2030),
             pitch=((500, -1.8), (750, 0.7), (1100, -1), (1390, 0.5), (1620, -1), (1860, 1),
                    (2050, -1.1), (2220, -2.3))),
    ),
    "The car was gone. In the gutter, a matchbook from the Skyway Terminal Hotel.": Reading(
        Take("ðə kˌɑː wəz ɡˈɒn. ɪn ðə ɡˌʌtə,[+6] ə mˈa[+1]ʧbʊk fɹəm ðə skˌIw[+1]A tˌɜːmɪnəl hQtˈɛ[+1]l.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 760),
             pitch=((1260, -1), (1520, -1), (1730, 1.5), (2010, -0.5), (2540, -1), (2880, -1.6),
                    (3260, -1), (3590, 2.7), (3850, 0.5), (4250, -0.5), (4440, 1), (4700, -1),
                    (5100, 0.2), (5480, 1.7), (5780, -1))),
    ),
    "The matchbook had a flight number written inside.": Reading(
        Take("ðə mˌaʧbʊk had ə flˈI[+2]tnˌʌ[+1]mbə ɹɪ[+1]tən ɪnsˌI[+2]d.",
             speed=0.908, inflection=0.72, tail=(GONE, 2600),
             pitch=((490, -1), (690, -3.3), (980, -1.5), (1140, -1), (1350, 1.8), (1470, 2.4),
                    (1680, 0.5), (2030, -1.3), (2300, -1), (2510, -2))),
    ),
    "His helicopter didn't go to the airport. It put down on the roof of The Zenith.": Reading(
        Take("hɪz hˌɛlɪkɒptə dˈɪ[+2]dənt ɡQ tə ði ˌeəpɔːt.[+5] ɪt pʊt dWn ɒn ðə ɹˌu[+2]ːf [+1]əv ðə zˈɛ[+2]nɪ[+1]θ.",
             speed=0.97, inflection=0.65, lead=(WALK_IN, 850),
             pitch=((1260, -1), (1650, -1.9), (1910, -0.5), (2120, 3), (2270, 1), (2530, 0),
                    (2810, 1), (3120, -0.8), (3630, 0), (4010, -2), (4250, -1), (4520, 2.4),
                    (4670, 1.7), (4850, -0.5), (5120, 3), (5380, -0.5))),
        stress=((5.32, 2),),
    ),
    # Left path
    "You sign the register with a name that isn't yours.": Reading(
        Take("ju sˌIn ðə ɹˌɛʤɪstə[+2] wɪð ə nˈA[+1]m ðət ˌɪ[+2]zənt jɔːz.",
             speed=1.01, inflection=0.85, tail=(THATS_IT, 2590),
             pitch=((420, -2), (655, -3.8), (920, -1), (1240, 1), (1530, -1), (1760, 2),
                    (1990, -1), (2170, 2.6), (2400, 0), (2610, -1.2))),
    ),
    "Quiet street. You'd hear anyone behind you.": Reading(
        Take("kwˈI[+1]ət stɹˌiːt.[+6] jud hɪəɹ ˈɛn[+1]iwʌn bɪhˌInd ju.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 760),
             pitch=((1260, -1.6), (1560, -2), (1760, -0.7), (2360, -0.4), (2580, -1.8), (2890, 2),
                    (3140, 0.4), (3410, 2), (3700, -1.1))),
    ),
    "You asked for the room at the back.": Reading(
        Take("ju ɑːskt fə ðə ɹuːm ət ðə bˈæ[+1]k.",
             speed=1.04, inflection=0.53, style=82,
             pitch=((410, -2.5), (770, -2.8), (1120, 0.5), (1340, -1), (1780, 3.2), (1930, 1),
                    (2160, -0.8))),
        stress=((1.7, 1.8),),
    ),
    "They'll send one first. They always send one first.": Reading(
        Take("ðeɪl sɛnd wˈʌ[+2]n fɜːst.[+6] ðA ˈɔːlwAz sɛnd wʌn fɜːst.",
             speed=0.988, inflection=0.7, style=98,
             pitch=((400, -2), (725, -3), (890, -1), (1050, 4), (1200, 1), (1400, -1),
                    (2000, -0.5), (2280, 2.6), (2510, 0.5), (2950, -1), (3660, -1))),
    ),
    "You sat up all night with the umbrella across your knees. Thorne & Sons don't ask who's paying.": Reading(
        Take("ju sˈat ʌp ɔː[+2]l nˌI[+2]t wɪð ði ʌmbɹˌɛlə əkɹɒs jɔː nˈi[+1]ːz.",
             tail=(GONE, 2860),
             pitch=((400, -2), (645, -3.5), (800, -0.7), (1070, 2.4), (1320, 2), (1520, -0.9),
                    (1840, -1), (2020, 1), (2430, -0.5), (2710, 1), (2910, -1.1))),
        Take("θˌɔːn ən sˌʌnz dQnt ɑː[+1]sk huːz pˈA[+1]ɪŋ.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 810),
             pitch=((1250, -0.5), (1740, -1), (1980, 1), (2230, 2), (2440, 0.4), (2710, 2.6),
                    (2870, 0), (3020, -1.4))),
        gap_ms=350,
    ),
    "Cars don't slow down out here. Some of them speed up.": Reading(
        Take("kˈɑ[+2]ːz dQnt slQ dWn Wt hɪə.[+9] sˌʌ[+1]m əv ðəm spˈi[+1]ːd ˌʌp.",
             speed=1.035, inflection=0.61, style=123, lead=(WALK_IN, 785),
             pitch=((1200, 1.4), (1360, 2.2), (1490, 0), (1800, -1.6), (2200, 0), (2530, -1),
                    (3080, -2.1), (3300, -0.8), (3560, -1), (3770, 1.6), (3990, -1.5))),
    ),
    "You paid cash and slept in the chair.": Reading(
        Take("ju pAd kˈæ[+2]ʃ, ən slɛpt ɪn ðə ʧˈe[+2]ə.",
             speed=0.995, inflection=0.5, lead=(WALK_IN, 770),
             pitch=((1250, -1.1), (1400, 0), (1610, 2.1), (1830, 1.4), (2110, -2), (2500, -1),
                    (2780, 1), (3070, -1.5))),
    ),
    "Nobody parks on Long Lane any more. Somebody's driving it.": Reading(
        Take("nˌQbɒdi pˈɑ[+1]ːks ɒn lˌɒŋ lˌAn ɛnimɔː.[+10] sˌʌmbədiz dɹˈI[+1]vɪŋ ɪt.",
             speed=1.015, inflection=0.67, style=135, lead=(WALK_IN, 800),
             pitch=((1200, -1), (1330, 1.5), (1550, 0), (1670, 1.6), (1960, -0.3), (2400, 1),
                    (2650, -1), (3290, -3), (3610, -2), (3970, -1), (4130, 2.6), (4310, 1),
                    (4570, -1.1))),
    ),
    "The publican at the Royal let you dry out by the bar heater. All night a black car sat in the lane with its lights off.": Reading(
        Take("ðə pˌʌblɪkən ət ðə ɹˈY[+1]əl lɛt ju dɹˈI[+1] Wt[+1] bI ðə bɑː hˌi[+1]ːtə.",
             tail=(GONE, 3320),
             pitch=((550, -2.6), (1000, -1), (1420, 1.6), (1680, 0), (2030, 0.6), (2180, 2.4),
                    (2400, 1.8), (2560, 0.2), (2830, 1.2), (3210, -1.1), (3440, -0.5))),
        Take("ˌɔː[+2]l [+1]nˌI[+1]t,[+4] ə blˌak kˈɑː sˈat ɪn ðə lˌAn[+5] wɪð ɪts lIts ˈɒ[+2]f.",
             speed=0.93, inflection=0.65, lead=(LISTEN, 570),
             pitch=((950, 0.5), (1280, 1.8), (1490, -0.5), (1940, 1), (2190, 0), (2490, -2.6),
                    (2870, 0), (3050, 0.8), (3370, -1), (3700, -2.1), (3890, 2.9), (3990, 4),
                    (4160, -0.5))),
        gap_ms=330,
        stress=((7.8, 2.1),),
    ),
}


# Kokoro v1 predicts durations in 25 ms steps, then pitch twice per step.
# Apply the direction before decoding, so consonants, breaths and the noise
# component of the voice are synthesised in time with the performance.
DURATIONS = "/encoder/Clip_output_0"


def directed_session(path):
    model = onnx.load(path)
    graph = model.graph
    for output, control, operation in (
        ("/encoder/Round_output_0", "timing", "Add"),
        ("/encoder/Squeeze_output_0", "pitch", "Mul"),
    ):
        idx = next((i for i, node in enumerate(graph.node) if output in node.output), None)
        if idx is None:
            raise ValueError(f"{path} lacks {output}. Use the Kokoro v1.0 ONNX export.")
        raw = control + "_prediction"
        graph.node[idx].output[0] = raw
        graph.input.append(helper.make_tensor_value_info(control, onnx.TensorProto.FLOAT, [1, None]))
        graph.node.insert(idx + 1, helper.make_node(operation, [raw, control], [output]))
    graph.output.append(helper.make_tensor_value_info(DURATIONS, onnx.TensorProto.FLOAT, [1, None]))
    options = rt.SessionOptions()
    options.intra_op_num_threads = 5
    return rt.InferenceSession(model.SerializeToString(), options, providers=["CPUExecutionProvider"])


def timing_marks(phones):
    # A mark acts on the preceding token, including spaces and punctuation.
    text, timing = [], []
    for token in re.findall(r"\[[+-]\d+\]|.", phones):
        if token.startswith("[") and len(token) > 1 and timing:
            timing[-1] += int(token[1:-1])
        elif token in ("[", "]") or len(token) != 1:
            raise ValueError(f"Bad timing mark in {phones}")
        else:
            text.append(token)
            timing.append(0)
    return "".join(text), timing


def record(session, tokenizer, voice, take):
    parts = [take.phones]
    if take.lead:
        parts.insert(0, take.lead[0])
    if take.tail:
        parts.append(take.tail[0])
    phones, timing = timing_marks(" ".join(parts))
    tokens = tokenizer.tokenize(phones)
    if len(tokens) != len(timing):
        raise ValueError(f"Unsupported phoneme in {phones}")
    style = take.style if take.style is not None else len(tokens)
    inputs = {
        "tokens": [[0, *tokens, 0]],
        "style": voice[style],
        "speed": np.array([take.speed], dtype=np.float32),
        "timing": np.array([[0, *timing, 0]], dtype=np.float32),
        "pitch": np.ones((1, 1), dtype=np.float32),
    }
    if take.pitch:
        # Fetch just the duration predictor to size the pitch contour.
        opts = rt.RunOptions()
        opts.only_execute_path_to_fetches = True
        durations, = session.run([DURATIONS], inputs, opts)
        time_ms = np.arange(2 * int(durations.sum())) * 12.5
        points, semitones = zip(*take.pitch)
        if np.any(np.diff(points) <= 0):
            raise ValueError(f"Out-of-order pitch points in {phones}")
        offset = np.interp(time_ms, points, semitones)
        inputs["pitch"] = np.exp2(offset / 12).astype(np.float32)[None, :]
    samples, _ = trim(session.run(None, inputs)[0])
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


def reading_for(tokenizer, text):
    if isinstance(text, list):
        text = " ".join(text)
    if text in READINGS:
        return READINGS[text]
    # Give edited or new cards a British reading until a take is selected.
    words = re.sub(r"\b9\b", "nine", text.replace("&", "and"))
    words = re.sub(r"\b8\b", "eight", words)
    phones = tokenizer.phonemize(words, "en-gb")
    for sound, token in (("aɪ", "I"), ("eɪ", "A"), ("əʊ", "Q"), ("aʊ", "W"),
                         ("ɔɪ", "Y"), ("tʃ", "ʧ"), ("dʒ", "ʤ")):
        phones = phones.replace(sound, token)
    return Reading(Take(phones))


def speak(session, tokenizer, ash, fable, reading):
    def perform(take):
        voice = ash.copy()
        # The voice bank is shaped (token count, 1, 256). Preserve Ash's
        # timbre and blend only the performance features on the final axis.
        style = voice[..., 128:]
        style += take.inflection * (fable[..., 128:] - style)
        return record(session, tokenizer, voice, take)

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
    f"asetrate={VOICE_RATE},aresample={RATE},atempo={TEMPO},highpass=f=186,highpass=f=235,"
    "acompressor=threshold=0.048:ratio=2.0:attack=14:release=95:makeup=1.95,"
    "asoftclip=type=tanh:threshold=0.36:param=1.95:oversample=4,"
    "equalizer=f=1230:t=q:w=1.4:g=2.6,equalizer=f=2450:t=q:w=1.3:g=2.5,"
    "lowpass=f=3320,lowpass=f=3320,asoftclip=threshold=0.235:oversample=4,lowpass=f=3450,"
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
    session = directed_session(model_dir / "kokoro-v1.0.onnx")
    tokenizer = Tokenizer()
    with np.load(model_dir / "voices-v1.0.bin") as voices:
        ash = .63 * voices["bm_lewis"] + .37 * voices["am_onyx"]
        fable = voices["bm_fable"]
    OUT.mkdir(exist_ok=True)
    for node in json.loads((ROOT / "levels/index.json").read_text())["nodes"]:
        if streets and node["id"] not in streets:
            continue
        for card in ("load", "outro"):
            if node.get(card):
                path = OUT / f"{node['id']}_{card}.ogg"
                print(path.name, flush=True)
                reading = reading_for(tokenizer, node[card])
                samples = speak(session, tokenizer, ash, fable, reading)
                render(samples, reading.stress, path)


if __name__ == "__main__":
    main(Path(sys.argv[1]), sys.argv[2:])
