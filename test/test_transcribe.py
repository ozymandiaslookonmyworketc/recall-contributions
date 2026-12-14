"""transcribe.read_tracks(): one track afconvert can't read doesn't cost the call its transcript."""
import json
import subprocess

import numpy as np
import pytest

import transcribe


def broken(*names):
    def to_wav(src, dst):
        if any(src.endswith(f"{n}.m4a") for n in names):
            raise subprocess.CalledProcessError(1, "afconvert", stderr=b"Error: ExtAudioFileOpenURL failed ('dta?')")
        open(dst, "w").close()
        return True
    return to_wav


def test_one_unreadable_track_is_left_out(tmp_path, monkeypatch, capsys):
    monkeypatch.setattr(transcribe, "to_wav", broken("mic"))
    monkeypatch.setattr(transcribe, "load_wav", lambda path: np.zeros(16000, dtype=np.float32))
    audio, unreadable = transcribe.read_tracks(str(tmp_path))
    assert list(audio) == ["system"] and unreadable == ["mic"]
    assert "mic.m4a can't be read" in capsys.readouterr().out
    assert not list(tmp_path.glob(".*.wav"))          # the temporary wav is gone either way


def test_a_missing_track_is_not_an_error(tmp_path, monkeypatch):
    monkeypatch.setattr(transcribe, "to_wav", lambda src, dst: False)
    assert transcribe.read_tracks(str(tmp_path)) == ({}, [])


def test_a_wav_that_cannot_be_loaded_counts_as_unreadable(tmp_path, monkeypatch):
    monkeypatch.setattr(transcribe, "to_wav", broken())
    audio, unreadable = transcribe.read_tracks(str(tmp_path))    # the real load_wav on an empty file
    assert audio == {} and unreadable == ["mic", "system"]


def test_main_fails_only_when_no_track_could_be_read(tmp_path, monkeypatch):
    (tmp_path / "meta.json").write_text(json.dumps({"ownerName": "Alex"}))
    monkeypatch.setattr(transcribe.sys, "argv", ["transcribe.py", str(tmp_path)])
    monkeypatch.setattr(transcribe, "to_wav", broken("mic", "system"))
    with pytest.raises(SystemExit) as e:
        transcribe.main()
    assert e.value.code == transcribe.NO_AUDIO
    assert not (tmp_path / "transcript.md").exists()
