#!/usr/bin/env python3
"""Measure how the call sounded, locally, so Claude can coach on delivery.

Usage: audio_features.py <session-dir>

Needs transcript.json (from transcribe.py, with word timestamps) and mic.m4a / system.m4a.
Writes audio_analysis.md: talk ratio, speaking pace, pauses after questions, interruptions,
monologues, hesitations, and per-turn pitch / loudness shifts against each speaker's baseline.
Claude can't hear the audio; these numbers are what it gets instead.
"""
import json
import os
import re
import subprocess
import sys
import wave

import numpy as np

SR = 16000
FILLERS = re.compile(r"\b(um+|uh+|erm|hmm+|like|you know|i mean|kind of|sort of|basically|actually"
                     r"|אה+|אמ+|אממ+|כאילו|נגיד|בעצם|יעני|כזה|סתם|איך אומרים)\b", re.I)


def fmt(t):
    t = int(max(0, t))
    return f"{t // 3600}:{(t % 3600) // 60:02d}:{t % 60:02d}" if t >= 3600 else f"{t // 60:02d}:{t % 60:02d}"


def load(d, name):
    """The track as 16 kHz mono samples, or None when it isn't there or has no sound to read (a
    track of a few packets, or one afconvert can't read: the rest is measured without it)."""
    src = os.path.join(d, f"{name}.m4a")
    if not os.path.exists(src):
        return None
    wav = os.path.join(d, f".{name}.feat.wav")
    try:
        subprocess.run(["/usr/bin/afconvert", "-f", "WAVE", "-d", "LEI16@16000", "-c", "1", src, wav],
                       check=True, capture_output=True)
        with wave.open(wav) as w:
            a = np.frombuffer(w.readframes(w.getnframes()), dtype=np.int16).astype(np.float32) / 32768.0
        return a if a.size else None
    except (OSError, subprocess.SubprocessError, wave.Error, EOFError, ValueError) as e:
        print(f"{name}.m4a could not be read ({type(e).__name__}); measured without it")
        return None
    finally:
        # Gone whether it worked or not: an hour of uncompressed audio is about 115 MB.
        try:
            os.remove(wav)
        except OSError:
            pass


def track_offsets(d):
    """Seconds into the call at which each track starts (meta.json trackOffsets, as transcribe.py
    reads them): the transcript's times are call times, the samples are the track's own."""
    try:
        with open(os.path.join(d, "meta.json")) as f:
            offsets = json.load(f).get("trackOffsets")
    except (OSError, ValueError, AttributeError):
        return {}
    out = {}
    for name, v in (offsets.items() if isinstance(offsets, dict) else []):
        try:
            v = float(v)
        except (TypeError, ValueError):
            continue
        if np.isfinite(v):
            out[name] = v
    return out


def pitch_energy(a, start, end):
    """Median F0 (Hz, autocorrelation on voiced 40 ms frames) and loudness (dBFS) for a span
    (seconds into the track `a`)."""
    if end <= 0:
        return None, None
    seg = a[int(max(0, start) * SR):int(end * SR)]
    if seg.size < SR // 4:
        return None, None
    rms = float(np.sqrt(np.mean(seg ** 2)) + 1e-9)
    db = 20 * np.log10(rms)
    n, hop = 640, 320
    f0s = []
    gate = rms * 0.5
    lo, hi = SR // 400, SR // 70  # 70–400 Hz
    for i in range(0, seg.size - n, hop):
        fr = seg[i:i + n]
        if np.sqrt(np.mean(fr ** 2)) < gate:
            continue
        fr = fr - fr.mean()
        ac = np.correlate(fr, fr, "full")[n - 1:]
        if ac[0] <= 0:
            continue
        lag = lo + int(np.argmax(ac[lo:hi]))
        if ac[lag] / ac[0] > 0.45:
            f0s.append(SR / lag)
    return (float(np.median(f0s)) if len(f0s) >= 5 else None), db


def main():
    d = sys.argv[1]
    tj = json.load(open(os.path.join(d, "transcript.json")))
    segs = sorted(tj.get("segments", []), key=lambda s: s["start"])
    turns = tj.get("turns", [])
    if not segs:
        print("no speech; skipping audio analysis")
        return
    audio = {"mic": load(d, "mic"), "system": load(d, "system")}
    offsets = track_offsets(d)
    speakers = sorted({s["speaker"] for s in segs})
    out = []
    out.append("# Audio analysis (measured locally from the recording)\n")
    out.append("Measured from the separate mic and call-audio tracks. Whisper drops many filler words, so filler counts "
               "are a floor. Pitch and loudness are relative to each speaker's own average on this call; "
               "\"Other side\" may mix several people.\n")

    # --- talk time, words, pace
    out.append("## Talk time and pace\n")
    out.append("| Speaker | Talk time | Share | Words | Pace (words/min) | Longest turn | Questions asked |")
    out.append("|---|---|---|---|---|---|---|")
    total_talk = sum(s["end"] - s["start"] for s in segs) or 1
    for sp in speakers:
        ss = [s for s in segs if s["speaker"] == sp]
        talk = sum(s["end"] - s["start"] for s in ss)
        words = sum(len(s["text"].split()) for s in ss)
        tt = [t for t in turns if t["speaker"] == sp]
        longest = max(tt, key=lambda t: t["end"] - t["start"]) if tt else None
        qs = sum(t["text"].count("?") for t in tt)
        out.append(f"| {sp} | {talk / 60:.1f} min | {100 * talk / total_talk:.0f}% | {words} | "
                   f"{60 * words / talk if talk else 0:.0f} | "
                   f"{(longest['end'] - longest['start']):.0f} s at {fmt(longest['start'])} | {qs} |" if longest else
                   f"| {sp} | {talk / 60:.1f} min | {100 * talk / total_talk:.0f}% | {words} | - | - | {qs} |")
    out.append("")

    # --- pauses after questions / response latency
    out.append("## Response gaps\n")
    out.append("Silence between one speaker finishing and the other starting. After a question, a long gap can mean the "
               "guest is thinking (good) and a very short gap from the Mac's owner after the guest finishes can mean they jumped in.\n")
    rows = []
    for a, b in zip(turns, turns[1:]):
        if a["speaker"] == b["speaker"]:
            continue
        gap = b["start"] - a["end"]
        if gap < 0:
            continue  # overlap: reported under interruptions
        q = a["text"].rstrip().endswith("?")
        if q or gap > 2.5 or gap < 0.3:
            kind = "after question" if q else ("long silence" if gap > 2.5 else "quick reply")
            rows.append(f"- {fmt(b['start'])} {b['speaker']} replied after **{gap:.1f} s** ({kind}) to: "
                        f"\"{a['text'][-90:].strip()}\"")
    out.extend(rows[:40] or ["- nothing notable"])
    out.append("")

    # --- overlaps / interruptions
    out.append("## Overlaps and interruptions\n")
    ov = []
    for i, s in enumerate(segs):
        for p in segs[max(0, i - 6):i]:
            if p["speaker"] != s["speaker"] and s["start"] < p["end"] - 0.4:
                ov.append(f"- {fmt(s['start'])} **{s['speaker']}** started while **{p['speaker']}** was still talking "
                          f"({p['end'] - s['start']:.1f} s overlap): \"{s['text'][:80]}\"")
                break
    out.extend(ov[:30] or ["- none detected"])
    out.append("")

    # --- monologues and mid-turn hesitation
    out.append("## Monologues and hesitations\n")
    notes = []
    for t in turns:
        if t["end"] - t["start"] > 60:
            notes.append(f"- {fmt(t['start'])} {t['speaker']} spoke for {t['end'] - t['start']:.0f} s without a break.")
    for s in segs:
        ws = s.get("words") or []
        for w1, w2 in zip(ws, ws[1:]):
            if w2["s"] - w1["e"] > 1.5:
                notes.append(f"- {fmt(w1['e'])} {s['speaker']} paused {w2['s'] - w1['e']:.1f} s mid-sentence "
                             f"(\"…{w1['w']} / {w2['w']}…\")")
    for sp in speakers:
        n = sum(len(FILLERS.findall(s["text"])) for s in segs if s["speaker"] == sp)
        notes.append(f"- {sp}: {n} filler-type words (um/uh/like/you know/kind of…; Whisper drops many fillers, and "
                     f"\"like\"/\"actually\" are sometimes real words).")
    out.extend(notes[:40])
    out.append("")

    # --- pitch / loudness per turn vs. baseline
    out.append("## Pitch and loudness by turn\n")
    out.append("Per turn, vs. that speaker's average on this call. Raised pitch and loudness often mean excitement or "
               "emphasis; a drop can mean low energy, hedging or discomfort. Only notable turns are listed.\n")
    per = []
    for t in turns:
        track = "mic" if t["speaker"] == tj.get("owner", "") else None
        # find the track from any segment in this turn
        for s in segs:
            if s["start"] >= t["start"] - 0.01 and s["speaker"] == t["speaker"]:
                track = s.get("track") or ("mic" if s["speaker"] != "Other side" else "system")
                break
        track = track or "system"
        a = audio.get(track)
        if a is None:
            continue
        off = offsets.get(track, 0.0)
        f0, db = pitch_energy(a, t["start"] - off, t["end"] - off)
        per.append((t, f0, db))
    lines = []
    for sp in speakers:
        mine = [(t, f0, db) for t, f0, db in per if t["speaker"] == sp]
        f0v = np.array([f for _, f, _ in mine if f]); dbv = np.array([x for _, _, x in mine if x is not None])
        if len(f0v) < 3 or len(dbv) < 3:
            lines.append(f"- {sp}: not enough voiced audio for a baseline.")
            continue
        fm, fs = f0v.mean(), f0v.std() + 1e-6
        dm, ds = dbv.mean(), dbv.std() + 1e-6
        lines.append(f"- {sp} baseline: pitch ~{fm:.0f} Hz, loudness {dm:.0f} dBFS.")
        for t, f0, db in mine:
            # need both a statistical outlier and a change big enough to hear
            zf = (f0 - fm) / fs if f0 and abs(f0 - fm) >= 0.1 * fm else 0
            zd = (db - dm) / ds if db is not None and abs(db - dm) >= 3 else 0
            if abs(zf) > 1.2 or abs(zd) > 1.2:
                desc = []
                if abs(zf) > 1.2:
                    desc.append(f"pitch {'up' if zf > 0 else 'down'} {abs(f0 - fm):.0f} Hz")
                if abs(zd) > 1.2:
                    desc.append(f"{'louder' if zd > 0 else 'quieter'} by {abs(db - dm):.0f} dB")
                lines.append(f"  - {fmt(t['start'])} {', '.join(desc)}: \"{t['text'][:100]}\"")
    out.extend(lines)
    open(os.path.join(d, "audio_analysis.md"), "w").write("\n".join(out) + "\n")
    print("wrote audio_analysis.md")


if __name__ == "__main__":
    main()
