#!/usr/bin/env python3
"""Sample still frames from screen.mp4 so Claude can read body language and shared screens.

Usage: frames.py <session-dir>

Writes frames/<mm-ss>.jpg (timestamps match transcript.md) and frames/index.md.
Evenly spaced, at most MAX_FRAMES, near-duplicate frames (static screen) skipped.
"""
import json
import re
import os
import sys

import av
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import util  # noqa: E402
from voice_lines import unnamed  # noqa: E402

MAX_FRAMES = int(os.environ.get("CALLREC_MAX_FRAMES", "60"))
MIN_GAP = 10.0     # seconds between samples, at least
WIDTH = 1600       # px; enough to see faces in a gallery view


def fmt(t):
    t = int(t)
    return f"{t // 3600}-{(t % 3600) // 60:02d}-{t % 60:02d}" if t >= 3600 else f"{t // 60:02d}-{t % 60:02d}"


def grab(c, st, t):
    """The first frame at or after `t` seconds (or the last one before it)."""
    c.seek(int(t / st.time_base), stream=st, backward=True)
    frame = None
    for f in c.decode(st):
        frame = f
        if f.time is not None and f.time >= t:
            break
    return frame


def video_offset(d):
    try:
        return float(json.load(open(os.path.join(d, "meta.json"))).get("trackOffsets", {}).get("video", 0.0))
    except Exception:
        return 0.0


def stills(d, out):
    """Evenly spaced stills; needs only screen.mp4, so it runs while the call is transcribed.
    Remembers what it saved in frames/.stills.json for the index. False when there's no video."""
    src = os.path.join(d, "screen.mp4")
    offset = video_offset(d)
    with av.open(src) as c:
        st = c.streams.video[0]
        dur = float(st.duration * st.time_base) if st.duration else float(c.duration or 0) / 1e6
        if dur <= 0:
            print("video has no duration")
            return False
        gap = max(MIN_GAP, dur / MAX_FRAMES)
        targets = list(np.arange(gap / 2, dur, gap))
        saved, last_small, times = [], None, {}
        for t in targets:
            frame = grab(c, st, t)
            if frame is None:
                continue
            img = frame.to_image()
            small = np.asarray(img.convert("L").resize((64, 36)), dtype=np.float32)
            if last_small is not None and np.abs(small - last_small).mean() < 0.02:
                continue  # identical frame (screen frozen or call window hidden)
            last_small = small
            if img.width > WIDTH:
                img = img.resize((WIDTH, int(img.height * WIDTH / img.width)))
            ts = t + offset
            name = f"{fmt(ts)}.jpg"
            img.convert("RGB").save(os.path.join(out, name), quality=80)
            saved.append(name)
            times[name] = float(frame.time if frame.time is not None else t)   # exact: rounding could pick the next frame
    # Each still's exact time in the video: its name rounds down to the second (keyframes.py takes
    # the same picture again at full size from there).
    util.atomic_write_json(os.path.join(out, ".times.json"), times)
    util.atomic_write_json(os.path.join(out, ".stills.json"), {"dur": dur, "gap": gap, "saved": saved})   # never half-written: --who trusts it
    print(f"saved {len(saved)} frames")
    return True


def who_is_talking(d, out, dur):
    """For each voice the transcript couldn't name ("Speaker N" on the call audio, "Speaker in the
    room" / "Speaker in the room N" on the mic; "In the room N" in older transcripts), stills from
    the middle of its two longest lines. The call app outlines the active speaker's tile and shows
    their name. Needs transcript.json."""
    who = []
    try:
        segs = json.load(open(os.path.join(d, "transcript.json"))).get("segments", [])
    except Exception:
        segs = []
    offset = video_offset(d)
    # Best effort: a decoding problem here must not cost the frames already saved or index.md.
    try:
        with av.open(os.path.join(d, "screen.mp4")) as c:
            st = c.streams.video[0]
            labels = sorted({str(s.get("speaker") or "") for s in segs} - {""},
                            key=lambda x: (re.sub(r"\d+$", "", x), int(m.group()) if (m := re.search(r"\d+$", x)) else 0))
            for label in [x for x in labels if unnamed(x)][:6]:   # at most 6 voices
                longest = sorted((s for s in segs if s.get("speaker") == label), key=lambda s: s["start"] - s["end"])[:2]
                for s in longest:
                    ts = (s["start"] + s["end"]) / 2
                    t = ts - offset
                    if t < 0 or t > dur:
                        continue
                    frame = grab(c, st, t)
                    if frame is None:
                        continue
                    img = frame.to_image()
                    if img.width > WIDTH:
                        img = img.resize((WIDTH, int(img.height * WIDTH / img.width)))
                    name = f"who-{label.replace(' ', '-').lower()}-{fmt(ts)}.jpg"
                    img.convert("RGB").save(os.path.join(out, name), quality=85)
                    who.append((label, ts, name, s["text"][:80]))
    except Exception as e:
        print(f"who-is-talking stills skipped: {e}")
    return who


def main():
    """frames.py <dir>: everything. --stills: only the evenly spaced stills (process.sh runs this
    beside transcription). --who: the rest, after the transcript (the stills too if not done yet)."""
    d = sys.argv[1]
    part = sys.argv[2] if len(sys.argv) > 2 else ""
    src = os.path.join(d, "screen.mp4")
    if not os.path.exists(src) or os.path.getsize(src) < 10_000:
        print("no screen.mp4; skipping frames")
        return
    out = os.path.join(d, "frames")
    os.makedirs(out, exist_ok=True)
    done = os.path.join(out, ".stills.json")
    def read_done():
        try:
            with open(done) as f:
                s = json.load(f)
            return s["dur"], s["gap"], s["saved"]
        except (OSError, ValueError, KeyError, TypeError):
            return None
    if part != "--who" or read_done() is None:
        if not stills(d, out):
            return
    if part == "--stills":
        return
    dur, gap, saved = read_done()
    who = who_is_talking(d, out, dur)
    with open(os.path.join(out, "index.md"), "w") as f:
        f.write(f"{len(saved)} frames from screen.mp4 ({dur / 60:.1f} min, one every ~{gap:.0f} s, "
                f"unchanged screens skipped). File name = time in the call (mm-ss), same clock as transcript.md.\n\n")
        for name in saved:
            f.write(f"- {name}\n")
        if who:
            f.write("\n## Who is talking\n\nStills taken while a voice the transcript couldn't name was speaking "
                    "(the call app outlines the active speaker's tile and shows their name):\n\n")
            for label, ts, name, text in who:
                f.write(f"- {name}: **{label}** saying \"{text}\"\n")
    os.remove(done)


if __name__ == "__main__":
    main()
