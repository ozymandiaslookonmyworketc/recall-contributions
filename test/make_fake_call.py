#!/usr/bin/env python3
"""Build a synthetic call folder (two voices via `say`) to test the pipeline end to end
without a real call or any macOS permissions.

Usage: make_fake_call.py <out-dir> [--video] [--script call.json] [--owner Name]

--script: {"title": "...", "meetingURL": "...", "lines": [["me"|"them", "<say voice>", "text"], ...]}
("me" is the Mac owner's side, the mic; any other value is the call audio.
The default is an English discovery call between two invented people; a Hebrew voice is "Carmit".)
"""
import json
import os
import subprocess
import sys
import tempfile
import wave
from datetime import datetime, timedelta

import numpy as np

SCRIPT = [
    ("me", "Daniel", "Hi Dana, thanks for making the time. I'm Alex, I used to run product at a small logistics startup, and now we're exploring what to build next."),
    ("them", "Samantha", "Sure, happy to help. I run security engineering at a fintech, about four hundred people, mostly on AWS."),
    ("me", "Daniel", "Great. So we're building an AI platform that rotates every secret automatically, with one click, across all your SaaS apps. Would that be useful for you?"),
    ("them", "Samantha", "Maybe. Honestly rotation isn't my top problem. My bigger headache is that I don't know which service accounts are still used. We have something like two thousand of them in AWS and Okta."),
    ("me", "Daniel", "Right, but rotation is part of that, right? Our tool would also rotate those."),
    ("them", "Samantha", "I guess. Last quarter an auditor flagged forty stale keys and it took my team three weeks to figure out who owned them. That was painful."),
    ("me", "Daniel", "Three weeks, wow. Do you use any tool for that today?"),
    ("them", "Samantha", "We tried Astrix for a pilot. Inventory was good but it didn't help us actually remove anything. We ended up writing scripts."),
    ("me", "Daniel", "Got it. Would you pay for something that fixes that?"),
    ("them", "Samantha", "If it actually removes access safely, yes. Budget would come from my team, probably around fifty thousand a year, but the CISO signs off."),
    ("me", "Daniel", "Okay, awesome. Thanks so much, this was super helpful. Let's stay in touch."),
    ("them", "Samantha", "Sure, good luck."),
]


def say_to_array(text, voice, tmp):
    aiff = os.path.join(tmp, "l.aiff")
    wav = os.path.join(tmp, "l.wav")
    subprocess.run(["say", "-v", voice, "-o", aiff, text], check=True)
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", aiff, wav], check=True)
    with wave.open(wav) as w:
        return np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16)


def make_video(path, clips, total, sr):
    """Cartoon 'gallery view' so the frames step has something to read: the guest's
    face frowns and looks away during the pitch, and smiles when talking budget."""
    import av
    from PIL import Image, ImageDraw
    mood_by_line = {0: "neutral", 1: "smile", 2: "frown", 3: "frown", 4: "away", 5: "neutral",
                    6: "neutral", 7: "neutral", 8: "neutral", 9: "smile", 10: "neutral", 11: "neutral"}
    starts = [st / sr for _, st, _ in clips]
    fps = 2
    c = av.open(path, "w")
    s = c.add_stream("libx264", rate=fps)
    s.width, s.height, s.pix_fmt = 1280, 720, "yuv420p"
    for i in range(int(total * fps)):
        t = i / fps
        line = max([k for k, st in enumerate(starts) if st <= t] or [0])
        mood = mood_by_line.get(line, "neutral")
        img = Image.new("RGB", (1280, 720), (32, 33, 36))
        d = ImageDraw.Draw(img)
        d.rectangle([40, 60, 880, 660], fill=(60, 64, 67))
        d.text((60, 630), "Dana (guest)", fill=(255, 255, 255))
        cx, cy = 460 if mood != "away" else 560, 330
        d.ellipse([cx - 120, cy - 150, cx + 120, cy + 150], fill=(224, 172, 105))
        ex = 0 if mood != "away" else 40
        d.ellipse([cx - 60 + ex, cy - 50, cx - 30 + ex, cy - 20], fill=(0, 0, 0))
        d.ellipse([cx + 30 + ex, cy - 50, cx + 60 + ex, cy - 20], fill=(0, 0, 0))
        if mood == "smile":
            d.arc([cx - 60, cy + 10, cx + 60, cy + 90], 0, 180, fill=(120, 0, 0), width=6)
        elif mood == "frown":
            d.arc([cx - 60, cy + 60, cx + 60, cy + 130], 180, 360, fill=(120, 0, 0), width=6)
            d.line([cx - 160, cy + 200, cx + 160, cy + 230], fill=(40, 40, 90), width=30)  # crossed arms
        else:
            d.line([cx - 50, cy + 70, cx + 50, cy + 70], fill=(120, 0, 0), width=6)
        d.rectangle([920, 460, 1240, 660], fill=(70, 74, 77))
        d.ellipse([1030, 500, 1130, 610], fill=(200, 150, 100))
        d.text((935, 635), OWNER, fill=(255, 255, 255))
        fr = av.VideoFrame.from_image(img)
        for pkt in s.encode(fr):
            c.mux(pkt)
    for pkt in s.encode():
        c.mux(pkt)
    c.close()


OWNER = "Alex"   # invented; --owner sets it


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        _make(out, tmp)


def _make(out, tmp):
    sr = 16000
    clips, t = [], 1.0
    spec = {}
    if "--script" in sys.argv:
        spec = json.load(open(sys.argv[sys.argv.index("--script") + 1]))
    global OWNER
    owner = OWNER = sys.argv[sys.argv.index("--owner") + 1] if "--owner" in sys.argv else OWNER
    for who, voice, text in spec.get("lines", SCRIPT):
        a = say_to_array(text, voice, tmp)
        clips.append(("me" if who == "me" else "them", int(t * sr), a))
        t += len(a) / sr + 0.8
    n = int((t + 1) * sr)
    tracks = {"me": np.zeros(n, np.int16), "them": np.zeros(n, np.int16)}
    for who, start, a in clips:
        tracks[who][start:start + len(a)] = a
    for who, name in (("me", "mic"), ("them", "system")):
        wav = os.path.join(tmp, name + ".wav")
        with wave.open(wav, "wb") as w:
            w.setnchannels(1); w.setsampwidth(2); w.setframerate(sr)
            w.writeframes(tracks[who].tobytes())
        subprocess.run(["afconvert", "-f", "m4af", "-d", "aac", wav, os.path.join(out, name + ".m4a")], check=True)
    if "--video" in sys.argv and not spec:
        make_video(os.path.join(out, "screen.mp4"), clips, t, sr)
    start = datetime.now().astimezone() - timedelta(seconds=t + 60)
    meta = {
        "app": "Google Meet", "title": spec.get("title", "Meet - TEST synthetic discovery call"), "meetingURL": spec.get("meetingURL", ""), "detectedBundle": "com.google.Chrome",
        "startedAt": start.isoformat(timespec="seconds"),
        "endedAt": (start + timedelta(seconds=t)).isoformat(timespec="seconds"),
        "durationSeconds": int(t), "timeZone": "Asia/Jerusalem", "ownerName": owner, "test": True,
        "trackOffsets": {"mic": 0, "system": 0, "video": 0},
        "note": "SYNTHETIC TEST CALL generated by test/make_fake_call.py; voices are macOS text-to-speech.",
    }
    json.dump(meta, open(os.path.join(out, "meta.json"), "w"), indent=1)
    open(os.path.join(out, ".recorded"), "w").close()
    print(f"made {out}: {t:.0f} s")


if __name__ == "__main__":
    main()
