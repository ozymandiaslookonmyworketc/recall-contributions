#!/usr/bin/env python3
"""Speak the synthetic discovery call out loud (two macOS voices) during a live test call,
so the recorder has something to capture on both the mic and the system audio."""
import subprocess, sys, time, os
sys.path.insert(0, os.path.dirname(__file__))
from make_fake_call import SCRIPT
for _ in range(int(sys.argv[1]) if len(sys.argv) > 1 else 1):
    for who, voice, text in SCRIPT:
        subprocess.run(["say", "-v", voice, text])
        time.sleep(0.8)
