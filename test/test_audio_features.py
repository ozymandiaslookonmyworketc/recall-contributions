"""audio_features.py: pitch and loudness are measured at the right moment of each track, and a
track with (almost) nothing in it doesn't stop the analysis."""
import json
import os
import subprocess

import numpy as np
import pytest

SR = 16000


def tone(seconds, hz, amp=0.3):
    t = np.arange(int(seconds * SR)) / SR
    return (amp * np.sin(2 * np.pi * hz * t)).astype(np.float32)


def write_call(d, turns, offsets=None):
    segs = [{"start": t["start"], "end": t["end"], "speaker": t["speaker"], "text": t["text"],
             "track": "mic" if t["speaker"] == "Alex" else "system"} for t in turns]
    (d / "transcript.json").write_text(json.dumps({"segments": segs, "turns": turns, "owner": "Alex"}))
    (d / "meta.json").write_text(json.dumps({"ownerName": "Alex", **({"trackOffsets": offsets} if offsets else {})}))


def run(monkeypatch, d, audio):
    import sys
    import audio_features as af
    monkeypatch.setattr(af, "load", lambda _d, name: audio.get(name))
    monkeypatch.setattr(sys, "argv", ["audio_features.py", str(d)])
    af.main()
    return (d / "audio_analysis.md").read_text()


def test_pitch_is_read_where_the_track_has_the_turn(tmp_path, monkeypatch):
    """The call audio started 30 s into the call: a turn at 40 s is 10 s into that track."""
    turns = [{"start": 30.0 + 2 * i, "end": 31.5 + 2 * i, "speaker": "Dana", "text": f"line {i}"} for i in range(5)]
    turns.append({"start": 40.0, "end": 41.5, "speaker": "Dana", "text": "the high one"})
    write_call(tmp_path, turns, {"system": 30.0, "mic": 0.0})
    system = np.concatenate([tone(10, 150), tone(1.5, 260), tone(2, 150)])
    out = run(monkeypatch, tmp_path, {"system": system})
    high = [l for l in out.splitlines() if "the high one" in l]
    assert high and "pitch up" in high[0]
    assert "Dana baseline" in out


@pytest.mark.parametrize("samples", [0, 1, 800, 5000])
def test_a_near_empty_track_is_no_crash(tmp_path, monkeypatch, samples):
    turns = [{"start": 1.0 * i, "end": 1.0 * i + 0.8, "speaker": "Alex" if i % 2 else "Dana", "text": "hi?"} for i in range(6)]
    write_call(tmp_path, turns)
    a = tone(samples / SR, 150) if samples else np.zeros(0, np.float32)
    out = run(monkeypatch, tmp_path, {"mic": a, "system": a})
    assert "not enough voiced audio" in out


def test_a_track_afconvert_cant_read_is_left_out(tmp_path, monkeypatch, capsys):
    import audio_features as af
    (tmp_path / "mic.m4a").write_bytes(b"")

    def fail(*a, **k):
        raise subprocess.CalledProcessError(1, a[0])
    monkeypatch.setattr(af.subprocess, "run", fail)
    assert af.load(str(tmp_path), "mic") is None
    assert "could not be read" in capsys.readouterr().out
    assert not os.path.exists(tmp_path / ".mic.feat.wav")


def test_track_offsets_ignore_what_isnt_a_number(tmp_path):
    import audio_features as af
    (tmp_path / "meta.json").write_text(json.dumps({"trackOffsets": {"mic": 1.5, "system": "x", "video": None}}))
    assert af.track_offsets(str(tmp_path)) == {"mic": 1.5}
    (tmp_path / "meta.json").write_text("[1]")
    assert af.track_offsets(str(tmp_path)) == {}
