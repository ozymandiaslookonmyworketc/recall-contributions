"""Where in a stretch of audio someone is speaking: Silero VAD, the voice-activity detector that
WhisperX, faster-whisper (vad_filter) and whisper.cpp (--vad) put in front of Whisper.

transcribe.py drops a Whisper line that no speech region touches. Whisper large-v3-turbo writes
"Thank you." (and the odd "So, let's go.") over room noise and calls it speech; the VAD hears
that there is no voice there. It runs on the CPU (about 8 s for a 30-minute track) beside the
loudness check in transcribe.unheard(), which also works without it.

Best effort: without the silero-vad package (an older venv) or if it fails, speech_regions()
returns None and only the loudness check applies.
"""
import os
import sys

SR = 16000
THRESHOLD = 0.3     # Silero's default 0.5 missed real one-word replies ("Okay.", "Yep.") on call audio
MIN_SPEECH_MS = 100  # a one-syllable "yes" is speech
PAD_MS = 400         # widen each region: Whisper's word times are often off by a few hundred ms
TOUCH = 0.2          # a line counts as heard if a region comes this close to it (s)

_model = None
_failed = False


def _load():
    global _model, _failed
    if _model is None and not _failed:
        try:
            import torch
            from silero_vad import load_silero_vad
            torch.set_num_threads(min(4, os.cpu_count() or 1))   # leave the rest of the Mac to Whisper
            _model = load_silero_vad()
        except Exception as e:  # not installed yet, or a broken install: the loudness check still runs
            _failed = True
            print(f"voice activity detection off ({e})", file=sys.stderr)
    return _model


def speech_regions(audio):
    """[(start, end)] in seconds into `audio` (16 kHz mono float32) where Silero hears a voice,
    or None when the VAD isn't available."""
    model = _load()
    if model is None or audio is None or audio.size == 0:
        return None
    try:
        import torch
        from silero_vad import get_speech_timestamps
        model.reset_states()
        ts = get_speech_timestamps(torch.from_numpy(audio), model, sampling_rate=SR, threshold=THRESHOLD,
                                   min_speech_duration_ms=MIN_SPEECH_MS, speech_pad_ms=PAD_MS, return_seconds=True)
    except Exception as e:
        print(f"voice activity detection failed ({e})", file=sys.stderr)
        return None
    return [(float(t["start"]), float(t["end"])) for t in ts]


def heard(start, end, regions):
    """A line from `start` to `end` (seconds) touches a speech region. Always True without regions."""
    if regions is None:
        return True
    return any(b > start - TOUCH and a < end + TOUCH for a, b in regions)
