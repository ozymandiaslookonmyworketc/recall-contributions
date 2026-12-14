"""Whisper large-v3-turbo writes "Thank you." over stretches of room noise with a no-speech
probability of 0 (seen on a real call, 7 Dec 2026: 36 of them on a muted mic, every ~30 s).
transcribe.unheard() drops lines whose audio is too quiet to hold speech."""
import numpy as np

import transcribe

SR = 16000
rng = np.random.default_rng(7)


def noise(seconds, db):
    return (rng.standard_normal(int(seconds * SR)) * 10 ** (db / 20)).astype(np.float32)


def speech(seconds, db=-18):
    t = np.arange(int(seconds * SR)) / SR
    return (np.sin(2 * np.pi * 220 * t) * np.sqrt(2) * 10 ** (db / 20)).astype(np.float32)


def muted_mic_track():
    """60 s: the owner talks 0-10 s, then 50 s of room noise at -60 dB."""
    return np.concatenate([speech(10) + noise(10, -60), noise(50, -60)])


def whisper_result(*lines):
    return {"segments": [{"text": " " + text, "start": st, "end": en, "no_speech_prob": 0.0, "avg_logprob": -0.3,
                          "words": [{"word": " " + w, "start": st, "end": en} for w in text.split()]}
                         for st, en, text in lines]}


def cleaned(audio, *lines, levels=None):
    lv = levels if levels is not None else transcribe.track_levels(audio)
    return [s["text"] for s in transcribe.clean_segments(whisper_result(*lines), 0.0, audio, lv)]


def test_thank_you_over_room_noise_is_dropped_but_speech_stays():
    a = muted_mic_track()
    assert cleaned(a, (2.0, 5.0, "Shall we start?"), (30.0, 31.5, "Thank you."), (45.0, 47.0, "So, let's go.")) \
        == ["Shall we start?"]


def test_a_real_thank_you_stays():
    a = np.concatenate([speech(10) + noise(10, -60), noise(10, -60), speech(1.5, -24) + noise(1.5, -60), noise(10, -60)])
    assert cleaned(a, (20.0, 21.5, "Thank you.")) == ["Thank you."]


def test_quiet_real_speech_stays():
    # a soft-spoken voice 20 dB under the loudest speech, over a noisy room
    a = np.concatenate([speech(10, -20) + noise(10, -55), noise(5, -55), speech(3, -40) + noise(3, -55), noise(5, -55)])
    assert cleaned(a, (15.0, 18.0, "I don't know who")) == ["I don't know who"]


def test_a_track_of_only_noise_keeps_nothing():
    a = noise(60, -58)
    assert cleaned(a, (10.0, 11.0, "Thank you."), (30.0, 33.0, "Something long enough to look real.")) == []


def test_a_chunk_is_judged_against_the_whole_track():
    a = muted_mic_track()
    chunk = a[20 * SR:]           # only noise in this chunk; the speech was earlier in the track
    lv = transcribe.track_levels(a)
    assert cleaned(chunk, (10.0, 11.5, "Thank you."), levels=lv) == []


def test_without_audio_nothing_changes():
    r = whisper_result((30.0, 31.5, "Thank you."))
    assert [s["text"] for s in transcribe.clean_segments(r)] == ["Thank you."]


def test_stock_line_gate_is_stricter_than_for_other_lines():
    # 22 dB under the speech: a stock line goes, a real sentence stays
    a = np.concatenate([speech(10, -18) + noise(10, -70), noise(5, -70), speech(2, -40) + noise(2, -70), noise(5, -70)])
    assert cleaned(a, (15.0, 17.0, "Thank you.")) == []
    assert cleaned(a, (15.0, 17.0, "Go on then.")) == ["Go on then."]


# --- the voice-activity detector (vad.py) ---

import importlib  # noqa: E402
import os  # noqa: E402
import shutil  # noqa: E402
import subprocess  # noqa: E402
import wave  # noqa: E402

import pytest  # noqa: E402

import vad  # noqa: E402


def test_heard_needs_a_region_near_the_line():
    regions = [(10.0, 12.0)]
    assert vad.heard(11.0, 11.5, regions)
    assert vad.heard(12.1, 13.0, regions)          # within TOUCH of the end
    assert not vad.heard(20.0, 21.0, regions)
    assert not vad.heard(1.0, 2.0, [])             # the VAD heard nobody at all
    assert vad.heard(1.0, 2.0, None)               # no VAD: keep everything


def test_lines_where_the_vad_heard_no_voice_are_dropped():
    a = np.concatenate([speech(10) + noise(10, -60), noise(50, -60)])
    r = whisper_result((2.0, 5.0, "Shall we start?"), (30.0, 33.0, "Something long enough to look real."))
    # loud enough for the loudness check, so only the VAD can drop it
    a[30 * SR:33 * SR] += speech(3, -20)
    lv = transcribe.track_levels(a)
    kept = transcribe.clean_segments(r, 0.0, a, lv, [(1.5, 6.0)])
    assert [s["text"] for s in kept] == ["Shall we start?"]


def test_transcribe_audio_uses_the_vad(monkeypatch):
    a = muted_mic_track()
    monkeypatch.setattr(transcribe, "run_whisper", lambda audio, lang: whisper_result(
        (2.0, 5.0, "Shall we start?"), (6.0, 8.0, "Not really said.")))
    monkeypatch.setattr(vad, "speech_regions", lambda audio: [(1.8, 5.2)])
    segs, _ = transcribe.transcribe_audio(a, "en")
    assert [s["text"] for s in segs] == ["Shall we start?"]


def _say(text, tmp):
    aiff, wav = os.path.join(tmp, "s.aiff"), os.path.join(tmp, "s.wav")
    subprocess.run(["say", "-o", aiff, text], check=True)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", aiff, wav], check=True)
    with wave.open(wav) as w:
        return np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768.0


@pytest.mark.skipif(shutil.which("say") is None, reason="needs macOS say")
def test_silero_hears_a_voice_and_not_room_noise(tmp_path):
    pytest.importorskip("silero_vad")
    real = importlib.reload(vad)     # conftest turns the VAD off; this test wants the real one
    voice = _say("Okay, thank you. Let's talk about the budget next week.", str(tmp_path))
    a = np.concatenate([noise(20, -55), voice + noise(voice.size / SR, -55), noise(20, -55)])
    regions = real.speech_regions(a)
    assert regions, "no speech found"
    end = 20 + voice.size / SR
    assert real.heard(20.5, end - 0.5, regions)
    assert not real.heard(3.0, 4.5, regions) and not real.heard(end + 8, end + 10, regions)


def test_a_line_of_one_word_over_and_over_is_dropped():
    assert transcribe.stutter("you you you you you you you")
    assert transcribe.stutter("quid and and and and")
    assert not transcribe.stutter("no no no")                       # real, and short
    assert not transcribe.stutter("I think, I think we should go")
    a = muted_mic_track()
    a[30 * SR:33 * SR] += speech(3, -20)
    assert cleaned(a, (2.0, 5.0, "Shall we start?"), (30.0, 33.0, "you you you you you")) == ["Shall we start?"]


def test_a_run_of_the_same_stock_word_is_dropped():
    lines = [(18.0 + i * 0.5, 18.3 + i * 0.5, "you") for i in range(6)] + [(22.0, 24.0, "Yeah, I'm good.")]
    segs = transcribe.clean_segments(whisper_result(*lines))
    assert [s["text"] for s in segs] == ["Yeah, I'm good."]
    two = transcribe.clean_segments(whisper_result((1.0, 1.5, "Thank you."), (2.0, 2.5, "Thank you."), (9.0, 10.0, "Bye.")))
    assert len(two) == 3          # twice is something people say


# --- a stock line alone on a silent track (a join chime): transcribe.drop_lone_stock ---

def seg(start, end, text):
    return {"start": start, "end": end, "text": text, "words": []}


def chime_track():
    """60 s of near silence with one 0.6 s join chime at 2 s, as loud as speech."""
    a = noise(60, -70)
    a[2 * SR:int(2.6 * SR)] += speech(0.6)
    return a


def test_thank_you_over_a_join_chime_on_a_silent_track_is_dropped():
    assert transcribe.drop_lone_stock([seg(2.0, 2.6, "Thank you.")], chime_track()) == []
    assert transcribe.drop_lone_stock([seg(12.0, 12.6, "Bye.")], chime_track(), offset=10.0) == []


def test_thank_you_in_normal_speech_stays():
    a = np.concatenate([speech(20) + noise(20, -60), noise(40, -70)])
    segs = [seg(1.0, 9.0, "So that is the plan for the next quarter."), seg(10.0, 10.8, "Thank you.")]
    assert transcribe.drop_lone_stock(segs, a) == segs


def test_a_lone_thank_you_on_a_live_line_stays():
    """Nothing else said near it, but the line carries sound around it (-35 dB room): kept."""
    a = noise(60, -35)
    a[30 * SR:31 * SR] += speech(1.0)
    segs = [seg(30.0, 31.0, "Thank you.")]
    assert transcribe.drop_lone_stock(segs, a) == segs


def test_real_lines_and_missing_audio_are_left_alone():
    segs = [seg(2.0, 2.6, "Can you hear me?")]
    assert transcribe.drop_lone_stock(segs, chime_track()) == segs
    assert transcribe.drop_lone_stock([seg(2.0, 2.6, "Thank you.")], None) == [seg(2.0, 2.6, "Thank you.")]


def test_subtitle_credits_are_stock_lines():
    assert transcribe.stock("Subtitles by the Amara.org community")
    assert transcribe.stock("Thank you for watching!") and transcribe.stock("Bye.")
    assert not transcribe.stock("Thank you for the subtitles by Friday")
    assert not transcribe.stock("Thank you, Dana, that helps")


def test_a_short_thanks_on_a_quiet_mic_with_real_talk_stays():
    """The owner's own track: quiet while the other side talks, then a short "Thanks." alone."""
    a = noise(120, -70)
    a[5 * SR:15 * SR] += speech(10.0)
    a[60 * SR:int(60.9 * SR)] += speech(0.9)
    segs = [seg(5.0, 15.0, "Let me walk you through how the rollout works for your team."), seg(60.0, 60.9, "Thanks.")]
    assert transcribe.drop_lone_stock(segs, a) == segs
