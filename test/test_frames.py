"""frames.py: a half-written .stills.json (the stills run died while writing it) is taken again
by --who instead of costing the call its frames."""
import json
import sys

import frames


def test_who_redoes_the_stills_when_their_record_is_unreadable(tmp_path, monkeypatch):
    (tmp_path / "screen.mp4").write_bytes(b"x" * 20_000)
    (tmp_path / "frames").mkdir()
    (tmp_path / "frames" / ".stills.json").write_text('{"dur": 12')   # cut off mid-write
    ran = []

    def stills(d, out):
        ran.append(d)
        with open(f"{out}/.stills.json", "w") as f:
            json.dump({"dur": 60, "gap": 10, "saved": ["00-10.jpg"]}, f)
        return True

    monkeypatch.setattr(frames, "stills", stills)
    monkeypatch.setattr(frames, "who_is_talking", lambda d, out, dur: [])
    monkeypatch.setattr(sys, "argv", ["frames.py", str(tmp_path), "--who"])
    frames.main()
    assert ran
    assert "00-10.jpg" in (tmp_path / "frames" / "index.md").read_text()


def test_who_reuses_good_stills(tmp_path, monkeypatch):
    (tmp_path / "screen.mp4").write_bytes(b"x" * 20_000)
    (tmp_path / "frames").mkdir()
    (tmp_path / "frames" / ".stills.json").write_text(json.dumps({"dur": 60, "gap": 10, "saved": ["00-20.jpg"]}))
    monkeypatch.setattr(frames, "stills", lambda d, out: (_ for _ in ()).throw(AssertionError("redone")))
    monkeypatch.setattr(frames, "who_is_talking", lambda d, out, dur: [])
    monkeypatch.setattr(sys, "argv", ["frames.py", str(tmp_path), "--who"])
    frames.main()
    assert "00-20.jpg" in (tmp_path / "frames" / "index.md").read_text()


def test_who_is_talking_takes_unnamed_voices_old_and_new(tmp_path, monkeypatch):
    # Stills for "Speaker N", "Speaker in the room" and the older "In the room N"; never a name or "Other side".
    from PIL import Image
    segs = [{"speaker": who, "start": i * 10.0, "end": i * 10.0 + 5, "text": who}
            for i, who in enumerate(["Alex", "Speaker in the room", "In the room 2", "Speaker 1", "Other side", "Speaker Ann"])]
    (tmp_path / "transcript.json").write_text(json.dumps({"segments": segs}))
    (tmp_path / "out").mkdir()

    class Video:
        streams = type("S", (), {"video": [object()]})()
        def __enter__(self): return self
        def __exit__(self, *a): return False

    monkeypatch.setattr(frames.av, "open", lambda p: Video())
    monkeypatch.setattr(frames, "grab", lambda c, st, t: type("F", (), {"to_image": lambda self: Image.new("RGB", (8, 8))})())
    got = {label for label, *_ in frames.who_is_talking(str(tmp_path), str(tmp_path / "out"), 100)}
    assert got == {"Speaker in the room", "In the room 2", "Speaker 1"}
