"""speakers.py: signed voice print lines (decode/learn) and voice grouping, with synthetic
vectors. No model is loaded and no audio is read."""
import json
import os

import numpy as np
import pytest


@pytest.fixture
def sp(clean_support, write_config, tmp_path, monkeypatch):
    import speakers
    monkeypatch.setattr(speakers, "PEER_VOICES", str(tmp_path / "peer-voices.json"))
    monkeypatch.setattr(speakers, "VOICES", str(tmp_path / "voices.json"))
    monkeypatch.setattr(speakers, "KEY_FILE", str(tmp_path / "voice-key"))
    write_config({"ownerName": "Alex"})
    speakers._test_tmp = tmp_path
    return speakers


def vec(seed):
    v = np.random.default_rng(seed).standard_normal(192)
    return v / np.linalg.norm(v)


def key():
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
    return Ed25519PrivateKey.generate()


def learn(sp, lines):
    p = sp._test_tmp / "seen.json"
    p.write_text(json.dumps(lines))
    sp.learn(str(p))
    return {v["name"] for v in sp._peer_store().values()}


def line(sp, name, mac, seed, k):
    return "Voice print: " + sp.encode(name, mac, vec(seed), k)


def test_decode_roundtrip_and_tamper(sp):
    k = key()
    l = sp.encode("Dana", 222222, vec(1), k)
    name, mac, pub, v = sp.decode(l)
    assert (name, mac) == ("Dana", 222222) and float(v @ vec(1)) > 0.99
    assert sp.decode(l.replace("Dana", "Dina")) is None            # name is signed
    assert sp.decode(l.replace("#222222", "#222223")) is None      # Mac number is signed
    assert sp.decode("Speaker 1" + l[4:]) is None                  # reserved label


def test_learn_binds_name_to_key(sp):
    k1, k2 = key(), key()
    assert learn(sp, [line(sp, "Dana", 222222, 1, k1)]) == {"Dana"}
    learn(sp, [line(sp, "Dana", 222222, 2, k2)])                   # someone else's key for Dana
    assert sp._peer_store()["dana"]["key"] == sp.decode(sp.encode("Dana", 222222, vec(1), k1))[2]
    learn(sp, [line(sp, "Eve", 333333, 3, k1)])                    # Dana's key under another name
    assert "eve" not in sp._peer_store()


def test_learn_skips_own_mac_and_owner_name(sp, monkeypatch):
    monkeypatch.setenv("CALLREC_MAC_NUMBER", "222222")
    assert learn(sp, [line(sp, "Dana", 222222, 1, key()), line(sp, "Alex", 333333, 2, key())]) == set()


@pytest.mark.parametrize("name", ["Alеx", "A1ex", "Aléx", "ALEX", "Αlex"])   # Cyrillic е, one, accent, case, Greek Α
def test_learn_refuses_owner_lookalikes(sp, name):
    assert learn(sp, [line(sp, name, 333333, 2, key())]) == set()


def test_learn_refuses_mixed_script_and_known_lookalikes(sp):
    assert learn(sp, [line(sp, "Dana", 222222, 1, key())]) == {"Dana"}
    assert learn(sp, [line(sp, "Dаna", 444444, 4, key())]) == {"Dana"}    # Cyrillic а: mixed script
    assert learn(sp, [line(sp, "Dama", 555555, 5, key())]) == {"Dana", "Dama"}   # a different name is fine
    assert learn(sp, [line(sp, "Darna", 666666, 6, key())]) == {"Dana", "Dama"}  # "rn" passes for "m"


def test_learn_refuses_mixed_script_unknown_name(sp):
    assert learn(sp, [line(sp, "Zоe", 222222, 1, key())]) == set()    # Cyrillic о, nobody else called Zoe


def test_learn_keeps_hebrew_names(sp):
    assert learn(sp, [line(sp, "דנה כהן", 222222, 1, key())]) == {"דנה כהן"}


def test_learn_caps_new_names_per_call(sp):
    got = learn(sp, [line(sp, n, 200000 + i, i, key()) for i, n in enumerate(["Ann", "Ben", "Cal", "Dov", "Eli"])])
    assert len(got) == sp.NEW_PER_RUN


def test_learn_refuses_print_like_owners(sp):
    sp._save_voices({sp.OWNER_KEY: {"print": list(vec(9))}})
    assert learn(sp, [line(sp, "Dana", 222222, 9, key())]) == set()


def test_learn_with_no_file_marks_refresh(sp):
    sp.learn(str(sp._test_tmp / "missing.json"))
    assert os.path.exists(sp.PEER_VOICES) and not sp.refresh_due()


# --- grouping and naming voices --------------------------------------------------------------

def noisy(base, seed, n=0.2):
    v = base + n * np.random.default_rng(seed).standard_normal(192) / np.sqrt(192)
    return v / np.linalg.norm(v)


def test_group_two_voices(sp):
    a, b = vec(1), vec(2)
    embs = [noisy(a, 10), noisy(b, 11), noisy(a, 12), noisy(b, 13), noisy(a, 14)]
    groups = sp.group(embs, [3, 3, 3, 3, 3])
    assert sorted(map(sorted, groups)) == [[0, 2, 4], [1, 3]]
    assert groups[0] == sorted(groups[0]) and len(groups[0]) == 3   # biggest first


def test_group_one_line(sp):
    assert sp.group([vec(1)], [3]) == [[0]]


def test_name_voices(sp):
    a, b = vec(1), vec(2)
    assert sp.name_voices([a], {}) == {}
    assert sp.name_voices([noisy(a, 3)], {"Dana": [a]})[0][0] == "Dana"
    weak = noisy(a, 4, n=1.8)          # far from the print: only the weak route could match it
    s = float(weak @ a)
    assert sp.WEAK <= s < sp.SAME
    assert sp.name_voices([weak], {"Dana": [a]}) == {}        # one voice, one print: SAME only
    got = sp.name_voices([weak, b], {"Dana": [a], "Ben": [b]})
    assert got[0][0] == "Dana" and got[1][0] == "Ben"


def test_label_without_audio(sp):
    segs = [{"start": 0, "end": 3}, {"start": 3, "end": 4}]
    sp.label(segs, None, 0, "Alex", room=True)
    assert [s["speaker"] for s in segs] == ["Alex", "Alex"]
    sp.label(segs, None, 0, "Alex", room=False)
    assert [s["speaker"] for s in segs] == ["Other side", "Other side"]
    sp.label([], None, 0, "Alex", room=True)
