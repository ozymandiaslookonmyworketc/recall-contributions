import voice_lines as vl


def test_normalise():
    assert vl.normalise("Voice print\\: x") == "Voice print: x"
    assert vl.normalise("Voice print&#58; x") == "Voice print: x"
    assert vl.normalise("Voice print&amp;#58; x") == "Voice print: x"
    assert vl.normalise("Voice​ print⁠:") == "Voice print:"
    assert vl.normalise("Voice print：") == "Voice print:"


def test_mentions():
    assert vl.mentions("Voice print: a") == 1
    assert vl.mentions("V.o.i.c.e-p_r_i_n_t :") == 1
    assert vl.mentions("voice prints are biometric") == 0


def test_scripts_and_skeleton():
    assert not vl.mixed_script("דנה כהן") and not vl.mixed_script("Dana O'Neil")
    assert vl.mixed_script("Dаna")   # Cyrillic а
    assert vl.skeleton("Alеx") == vl.skeleton("ALEX") == vl.skeleton("A1ex") == vl.skeleton("Aléx")
    assert vl.skeleton("Darna") == vl.skeleton("Dama")
    assert vl.skeleton("Dana") != vl.skeleton("Dina")
