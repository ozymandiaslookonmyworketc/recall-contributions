"""Key screenshots (pipeline/keyframes.py): what the session may choose, the pictures made from
it, the guarded Notion upload (notion_guard.py), the other destinations (deliver.py) and the
prompt's parts (build_prompt.py)."""
import base64
import io
import json
import os

import pytest
from PIL import Image

from conftest import PIPELINE, run_py

N = "mcp__claude_ai_Notion__"
UID = "2c4e5d6f-1a2b-4c3d-8e9f-0a1b2c3d4e5f"
TEAM = "https://www.notion.so/team/Calls-" + "1a" * 16


def jpeg(color=(20, 90, 200), size=(160, 90)):
    b = io.BytesIO()
    Image.new("RGB", size, color).save(b, "JPEG")
    return b.getvalue()


@pytest.fixture
def call(tmp_path):
    d = tmp_path / "calls" / "2026-01-02_1030-meet"
    (d / "frames").mkdir(parents=True)
    for n in ("00-15.jpg", "02-30.jpg", "05-00.jpg", "1-02-03.jpg"):
        (d / "frames" / n).write_bytes(jpeg())
    (d / "frames" / "who-speaker-2-03-00.jpg").write_bytes(jpeg())
    (d / "meta.json").write_text(json.dumps({"ownerName": "Alex", "startedAt": "2026-01-02T10:30:00+02:00",
                                             "endedAt": "2026-01-02T11:00:00+02:00", "app": "Google Meet"}))
    return d


def choose(d, rows, where="analysis"):
    p = d / where / "keyframes.json" if where else d / "keyframes.json"
    p.parent.mkdir(exist_ok=True)
    p.write_text(json.dumps(rows))


# ---------------------------------------------------------------- choosing and making them

def test_only_frames_the_recorder_took_are_kept(call):
    import keyframes
    choose(call, [{"frame": "05-00.jpg", "caption": "Pricing‮ tiers\n\x00 $10/$20", "kind": "slide"},
                  {"frame": "02-30.jpg", "caption": "Dashboard", "kind": "bogus"},
                  {"frame": "02-30.jpg", "caption": "again"},                       # the same frame twice
                  {"frame": "../meta.json"}, {"frame": "who-speaker-2-03-00.jpg"},   # not a still's name
                  {"frame": "09-09.jpg"},                                          # no such still
                  {"frame": "/etc/passwd"}, "junk", {"frame": 5}])
    got = keyframes.chosen(str(call))
    assert [x["frame"] for x in got] == ["02-30.jpg", "05-00.jpg"]                 # in call order
    assert got[0]["kind"] == "other" and got[1]["kind"] == "slide"
    assert got[1]["caption"] == "Pricing tiers $10/$20" and got[1]["t"] == 300
    assert keyframes.seconds("1-02-03.jpg") == 3723 and keyframes.seconds("x.jpg") is None


def test_at_most_twenty_and_the_call_folder_copy_wins(call):
    import keyframes
    for i in range(30):
        (call / "frames" / f"10-{i:02d}.jpg").write_bytes(jpeg())
    choose(call, [{"frame": f"10-{i:02d}.jpg", "caption": str(i)} for i in range(30)])
    assert len(keyframes.chosen(str(call))) == keyframes.MOST == 20
    choose(call, [{"frame": "00-15.jpg", "caption": "intro slide"}], where="")
    assert [x["frame"] for x in keyframes.chosen(str(call))] == ["00-15.jpg"]


def test_a_link_is_never_read_or_written(call, tmp_path):
    import keyframes
    (tmp_path / "elsewhere.json").write_text(json.dumps([{"frame": "00-15.jpg"}]))
    (call / "analysis").mkdir()
    os.symlink(tmp_path / "elsewhere.json", call / "analysis" / "keyframes.json")
    assert keyframes.chosen(str(call)) == []
    os.remove(call / "analysis" / "keyframes.json")
    choose(call, [{"frame": "00-15.jpg"}])
    os.symlink(tmp_path, call / "keyframes")
    assert keyframes.render(str(call), "00-15.jpg") == ""


def test_render_uses_the_still_without_video_and_only_chosen_frames(call):
    import keyframes
    choose(call, [{"frame": "02-30.jpg", "caption": "Dashboard"}])
    assert keyframes.render(str(call), "05-00.jpg") == ""          # not chosen
    p = keyframes.render(str(call), "02-30.jpg")
    assert p == str(call / "keyframes" / "02-30.jpg") and open(p, "rb").read() == (call / "frames" / "02-30.jpg").read_bytes()
    assert os.stat(p).st_mode & 0o777 == 0o600
    # Chosen again without it: its picture goes.
    choose(call, [{"frame": "05-00.jpg", "caption": "Chart"}])
    keyframes.clear(str(call))
    assert os.listdir(call / "keyframes") == []


def test_render_takes_the_frame_again_from_the_video(call):
    av = pytest.importorskip("av")
    import numpy as np
    import keyframes
    # 4 s of 640x360 video: red for 2 s, then blue.
    with av.open(str(call / "screen.mp4"), "w") as c:
        st = c.add_stream("libx264", rate=5)
        st.width, st.height, st.pix_fmt = 640, 360, "yuv420p"
        for i in range(20):
            a = np.zeros((360, 640, 3), dtype=np.uint8)
            a[..., 0 if i < 10 else 2] = 255
            for pkt in st.encode(av.VideoFrame.from_ndarray(a, format="rgb24")):
                c.mux(pkt)
        for pkt in st.encode():
            c.mux(pkt)
    (call / "frames" / "00-03.jpg").write_bytes(jpeg((0, 0, 255)))   # the still the session saw, small
    (call / "frames" / ".times.json").write_text(json.dumps({"00-03.jpg": 3.0}))
    choose(call, [{"frame": "00-03.jpg", "caption": "blue"}])
    img = Image.open(keyframes.render(str(call), "00-03.jpg"))
    assert img.size == (640, 360)
    r, g, b = img.getpixel((320, 180))
    assert b > 200 and r < 60      # from the video at 3 s, at its full size


def test_cli_renders_and_respects_the_switch(call, write_config):
    choose(call, [{"frame": "00-15.jpg", "caption": "x"}], where="")
    write_config({"keyFrames": False})
    rc, out, _ = run_py("keyframes.py", str(call))
    assert rc == 0 and not (call / "keyframes").exists()
    write_config({})
    rc, out, _ = run_py("keyframes.py", str(call))
    assert rc == 0 and "1 key screenshots" in out and (call / "keyframes" / "00-15.jpg").exists()


# ---------------------------------------------------------------- the Notion upload

@pytest.fixture
def guard(tmp_path, call, write_config, monkeypatch):
    write_config({"ownerName": "Alex", "notionCallsURL": TEAM})
    scope = tmp_path / "scope.json"
    scope.write_text(json.dumps({"destinations": ["1a" * 16], "voice_lines": []}))
    env = {"CALLREC_GUARD_FILE": str(tmp_path / "pages.json"), "CALLREC_SCOPE_FILE": str(scope),
           "CALLREC_CALL_DIR": str(call)}
    for k, v in env.items():
        monkeypatch.setenv(k, v)
    choose(call, [{"frame": "02-30.jpg", "caption": "Pricing [draft]", "kind": "slide"}])

    def run(event, tool, inp, resp=None):
        ev = {"hook_event_name": event, "tool_name": N + tool, "tool_input": inp}
        if resp is not None:
            ev["tool_response"] = resp
        return run_py("notion_guard.py", stdin=json.dumps(ev), env=env)
    run.env, run.scope = env, scope
    return run


def answer(fid=UID, url=None, **kw):
    body = {"file_upload_id": fid, "filename": "02-30.jpg", "content_type": "image/jpeg",
            "upload_url": url or f"https://api.notion.com/v1/mcp/file_uploads/{fid}/send", "upload_method": "POST",
            "upload_headers": {"authorization": "Bearer tok", "x-evil": "1"}, "upload_form_field": "file", **kw}
    return [{"type": "text", "text": json.dumps(body)}]


def test_upload_asks_only_for_a_chosen_frame(guard, write_config):
    assert guard("PreToolUse", "notion-create-file-upload", {"filename": "02-30.jpg"})[0] == 0
    for bad in ({"filename": "05-00.jpg"}, {"filename": "../screen.mp4"}, {"filename": "x.html"},
                {"filename": "02-30.jpg", "content_type": "text/html"}, {"filename": "02-30.jpg", "extra": 1}, {}):
        rc, _, err = guard("PreToolUse", "notion-create-file-upload", bad)
        assert rc == 2 and "Blocked" in err, bad
    write_config({"ownerName": "Alex", "notionCallsURL": TEAM, "keyFrames": False})
    assert guard("PreToolUse", "notion-create-file-upload", {"filename": "02-30.jpg"})[0] == 2


def test_upload_refused_to_a_refile_session_and_without_a_scope(guard):
    guard.scope.write_text(json.dumps({"destinations": [], "voice_lines": [],
                                       "refile": {"page": "6f" * 16, "action": "trash", "dir": "x", "mac": 1}}))
    assert guard("PreToolUse", "notion-create-file-upload", {"filename": "02-30.jpg"})[0] == 2
    os.remove(guard.scope)
    assert guard("PreToolUse", "notion-create-file-upload", {"filename": "02-30.jpg"})[0] == 2


@pytest.mark.parametrize("url", [
    "https://evil.example/v1/file_uploads/{id}/send",
    "http://api.notion.com/v1/file_uploads/{id}/send",
    "https://api.notion.com.evil.example/v1/file_uploads/{id}/send",
    "https://user@api.notion.com/v1/file_uploads/{id}/send",
    "https://api.notion.com:8443/v1/file_uploads/{id}/send",
    "https://api.notion.com/v1/file_uploads/{id}/send?x=1",
    "https://api.notion.com/v1/file_uploads/2c4e5d6f-1a2b-4c3d-8e9f-000000000000/send",   # another upload's
    "https://api.notion.com/v1/pages/{id}",
])
def test_upload_goes_only_to_notions_own_address(guard, url):
    rc, out, err = guard("PostToolUse", "notion-create-file-upload", {"filename": "02-30.jpg"},
                         answer(url=url.format(id=UID)))
    assert rc == 2 and "could not upload" in err and "additionalContext" not in out


def guard_in_process(monkeypatch, ev):
    import notion_guard
    out = io.StringIO()
    monkeypatch.setattr("sys.stdout", out)
    try:
        notion_guard.main(ev)
        rc = 0
    except SystemExit as e:
        rc = e.code
    return rc, out.getvalue()


def test_upload_sends_the_picture_and_then_only_its_id_may_go_on_a_page(guard, call, monkeypatch):
    import notion_guard
    sent = []
    monkeypatch.setattr(notion_guard, "send_upload", lambda url, headers, field, path, name: sent.append((url, headers, field, path, name)) or {})
    ev = {"hook_event_name": "PostToolUse", "tool_name": N + "notion-create-file-upload",
          "tool_input": {"filename": "02-30.jpg"}, "tool_response": answer()}
    rc, out = guard_in_process(monkeypatch, ev)
    assert rc == 0
    (url, headers, field, path, name), = sent
    assert url.startswith("https://api.notion.com/") and headers == {"authorization": "Bearer tok"}   # no other header
    assert path == str(call / "keyframes" / "02-30.jpg") and name == "02-30.jpg" and field == "file"
    ctx = json.loads(out)["hookSpecificOutput"]["additionalContext"]
    assert f"![Pricing (draft)](file-upload://{UID})" in ctx
    page = {"page_id": "6f" * 16, "command": "insert_content", "position": {"type": "end"}}
    ok = {"hook_event_name": "PreToolUse", "tool_name": N + "notion-create-pages",
          "tool_input": {"parent": {"database_id": "1a" * 16},
                         "pages": [{"properties": {"Name": "x"}, "content": f"## On screen\n![Pricing](file-upload://{UID})"}]}}
    assert guard_in_process(monkeypatch, ok)[0] == 0
    other = "9" * 8 + UID[8:]
    for content in (f"![x](file-upload://{other})", f'<image source="file-upload://{other}"></image>',
                    "![x](file-upload://not-an-id)", f"![x](file-upload:{UID})"):
        bad = {"hook_event_name": "PreToolUse", "tool_name": N + "notion-update-page",
               "tool_input": {**page, "content": content}}
        rc, _ = guard_in_process(monkeypatch, bad)
        assert rc == 2, content


def test_upload_failure_tells_the_session_to_leave_it_out(guard, monkeypatch):
    import notion_guard

    def boom(*a):
        raise OSError("down")
    monkeypatch.setattr(notion_guard, "send_upload", boom)
    ev = {"hook_event_name": "PostToolUse", "tool_name": N + "notion-create-file-upload",
          "tool_input": {"filename": "02-30.jpg"}, "tool_response": answer()}
    assert guard_in_process(monkeypatch, ev)[0] == 2
    st = json.load(open(guard.env["CALLREC_GUARD_FILE"]))
    assert st["uploads"] == []     # so the page may not show it


def test_filing_settings_have_the_upload_only_when_on():
    import session_settings
    on = session_settings.settings("/c", "/py", "/g/notion_guard.py", key_frames=True)
    off = session_settings.settings("/c", "/py", "/g/notion_guard.py", key_frames=False)
    tool = N + "notion-create-file-upload"
    assert tool in on["permissions"]["allow"] and tool not in off["permissions"]["allow"]
    assert any(h["matcher"] == tool for h in on["hooks"]["PreToolUse"]) and any(h["matcher"] == tool for h in on["hooks"]["PostToolUse"])
    assert tool in session_settings.refile_settings("/py", "/g/notion_guard.py")["permissions"]["deny"]


# ---------------------------------------------------------------- other destinations

def filed(call):
    (call / "result.json").write_text(json.dumps({"filed": False, "local": True, "call_type": "internal",
                                                  "title": "Dana Cohen (Acme) — rollout plan", "one_line": "x"}))
    (call / "summary.md").write_text("# Dana Cohen (Acme) — rollout plan\n\n## Summary\n- Pricing in three tiers (screenshot 02:30)\n")
    (call / "feedback.md").write_text("## Call feedback\n- Good.\n")
    (call / "transcript.md").write_text("[00:01] **Alex:** hello\n\n[02:31] **Dana:** here is pricing\n\n[06:00] **Alex:** bye\n")
    (call / ".filed").touch()
    choose(call, [{"frame": "02-30.jpg", "caption": "Pricing ![x](https://evil.example/p) tiers", "kind": "slide"},
                  {"frame": "05-00.jpg", "caption": "Roadmap", "kind": "chart"}], where="")


def test_folder_note_has_the_pictures_beside_it(tmp_path, call, write_config):
    import deliver
    filed(call)
    vault = tmp_path / "Vault" / "Calls"
    c = write_config({"ownerName": "Alex", "destinations": {"vault": {"type": "folder", "path": str(vault),
                                                                      "include": ["summary", "feedback", "transcript", "screens"]}},
                      "sharing": {"internal": "vault"}})
    os.makedirs(vault.parent)
    assert deliver.deliver(c, str(call))
    note = json.load(open(call / ".delivered.json"))["vault"]["where"]
    stem = os.path.basename(note)[:-3]
    shots = vault / f"{stem} screenshots"
    assert sorted(os.listdir(shots)) == ["02-30.jpg", "05-00.jpg"]
    text = open(note).read()
    body = text.split("\n---\n", 1)[1]
    assert body.index("## Summary") < body.index("## On screen") < body.index("## Call feedback") < body.index("## Transcript")
    images = [l for l in body.split("\n") if l.startswith("![")]
    from urllib.parse import quote
    assert len(images) == 2 and all("](" + quote(stem) + "%20screenshots/" in l for l in images)
    assert images[0].startswith("![Pricing x https://evil.example/p tiers](")   # the caption can't add an image
    assert body.count("![") == 2                                      # the note's only images are these
    assert "📷 Screenshot (02:30): " in body and body.index("📷 Screenshot (02:30)") < body.index("[02:31]")
    assert body.index("📷 Screenshot (05:00)") < body.index("[06:00]")


def test_folder_note_without_screens_lists_none(tmp_path, call, write_config):
    import deliver
    filed(call)
    vault = tmp_path / "Vault" / "Calls"
    os.makedirs(vault.parent)
    c = write_config({"ownerName": "Alex", "keyFrames": False,
                      "destinations": {"vault": {"type": "folder", "path": str(vault)}}, "sharing": {"internal": "vault"}})
    assert deliver.deliver(c, str(call))
    assert os.listdir(vault) == [os.path.basename(json.load(open(call / ".delivered.json"))["vault"]["where"])]
    assert "On screen" not in open(json.load(open(call / ".delivered.json"))["vault"]["where"]).read()


def test_webhook_and_apple_notes_get_the_pictures(call, write_config):
    import deliver
    filed(call)
    c = write_config({"ownerName": "Alex"})
    p = deliver.payload(c, str(call), deliver.DEFAULT_INCLUDE, pictures=True)
    assert [x["time"] for x in p["screens"]] == ["02:30", "05:00"]
    assert base64.b64decode(p["screens"][0]["jpeg_base64"])[:2] == b"\xff\xd8"
    assert "jpeg_base64" not in deliver.payload(c, str(call), deliver.DEFAULT_INCLUDE)["screens"][0]
    assert "screens" not in deliver.payload(c, str(call), ("summary",))
    # A webhook gets them only when its include asks (a body of several MB, someone else's server).
    assert "screens" not in deliver.includes({"type": "webhook", "url": "https://x.example/h"})
    assert "screens" in deliver.includes({"type": "folder", "path": "/x"})
    html = deliver.notes_html(p, deliver.screens(c, str(call), deliver.DEFAULT_INCLUDE))
    assert html.count('<img src="data:image/jpeg;base64,') == 2 and "evil.example/p\"" not in html
    assert "<h2>On screen</h2>" in html and "callrec-screens-" not in html
    assert "<img" not in deliver.notes_html(p)                       # text only without them


# ---------------------------------------------------------------- the prompt

def test_prompt_parts_follow_the_switch(call, write_config):
    import build_prompt
    tpl = open(os.path.join(PIPELINE, "prompt.md")).read()
    write_config({"ownerName": "Alex", "notionCallsURL": TEAM})
    on = {r: build_prompt.build(tpl, str(call), r) for r in (None, "filing", "analysis")}
    for r, out in on.items():
        assert "`keyframes.json`" in out and "## On screen" in out and "(screenshot mm:ss)" in out, r
        assert "up to 20" in out
    assert "analysis/keyframes.json" in on["analysis"] and "analysis/keyframes.json" in on["filing"]
    write_config({"ownerName": "Alex", "notionCallsURL": TEAM, "keyFrames": False})
    for r in (None, "filing", "analysis"):
        out = build_prompt.build(tpl, str(call), r)
        assert "keyframes" not in out and "On screen" not in out and "{{" not in out.split("```json", 1)[0], r


# ---------------------------------------------------------------- round 1 audit fixes

def test_an_upload_attached_by_id_alone_is_refused(guard, monkeypatch):
    import notion_guard
    monkeypatch.setattr(notion_guard, "send_upload", lambda *a: {})
    guard_in_process(monkeypatch, {"hook_event_name": "PostToolUse", "tool_name": N + "notion-create-file-upload",
                                   "tool_input": {"filename": "02-30.jpg"}, "tool_response": answer()})
    for props in ({"Name": "x", "Slides": [{"type": "file_upload", "file_upload": {"id": UID}}]},
                  {"Name": "x", "Slides": json.dumps([{"type": "file_upload", "file_upload": {"id": UID}}])},
                  {"Name": "x", "Slides": json.dumps([{"type": "file_upload", "file_upload": {"id": UID}}]).replace("_", "\\u005f")}):
        ev = {"hook_event_name": "PreToolUse", "tool_name": N + "notion-create-pages",
              "tool_input": {"parent": {"database_id": "1a" * 16}, "pages": [{"properties": props, "content": "x"}]}}
        assert guard_in_process(monkeypatch, ev)[0] == 2, props


def test_tries_are_counted_when_asked(guard):
    for _ in range(2):
        assert guard("PreToolUse", "notion-create-file-upload", {"filename": "02-30.jpg"})[0] == 0
    # A third ask (in parallel with the others, or after Notion failed) is refused.
    assert guard("PreToolUse", "notion-create-file-upload", {"filename": "02-30.jpg"})[0] == 2


def test_captions_lose_tags_and_code(call):
    import keyframes
    choose(call, [{"frame": "02-30.jpg", "caption": "Pricing <img src=x> `tiers`"}])
    assert keyframes.chosen(str(call))[0]["caption"] == "Pricing img src=x tiers"
    assert keyframes.seconds("02-30.jpg\n") is None and keyframes.seconds("\u0660\u0662-\u0663\u0661.jpg") is None


def make_video(path, change_at, fps=5, seconds=4):
    av = pytest.importorskip("av")
    import numpy as np
    with av.open(str(path), "w") as c:
        st = c.add_stream("libx264", rate=fps)
        st.width, st.height, st.pix_fmt = 640, 360, "yuv420p"
        for i in range(fps * seconds):
            a = np.zeros((360, 640, 3), dtype=np.uint8)
            a[..., 0 if i / fps < change_at else 2] = 255
            for pkt in st.encode(av.VideoFrame.from_ndarray(a, format="rgb24")):
                c.mux(pkt)
        for pkt in st.encode():
            c.mux(pkt)


def test_the_picture_is_the_still_the_session_saw(call):
    import keyframes
    # The screen turns blue at 2.6 s; the still was taken at 2.8 s (named 00-02, blue).
    make_video(call / "screen.mp4", 2.6)
    (call / "frames" / "00-02.jpg").write_bytes(jpeg((0, 0, 255)))
    choose(call, [{"frame": "00-02.jpg", "caption": "blue slide"}])
    # Without the exact time (an older recorder's stills) the still itself is used.
    p = keyframes.render(str(call), "00-02.jpg")
    assert open(p, "rb").read() == (call / "frames" / "00-02.jpg").read_bytes()
    # With the exact time frames.py keeps, the full-size frame is taken from there.
    os.remove(p)
    (call / "frames" / ".times.json").write_text(json.dumps({"00-02.jpg": 2.8}))
    img = Image.open(keyframes.render(str(call), "00-02.jpg"))
    assert img.size == (640, 360) and img.getpixel((320, 180))[2] > 200


def test_frames_keep_each_stills_exact_time(call):
    import frames
    make_video(call / "screen.mp4", 99, seconds=30)
    out = call / "frames2"
    out.mkdir()
    assert frames.stills(str(call), str(out))
    times = json.load(open(out / ".times.json"))
    assert times and all(abs(t - (int(n[:2]) * 60 + int(n[3:5]))) < 1 for n, t in times.items())


def test_no_stills_no_screenshot_instructions(call, write_config):
    import build_prompt
    import shutil
    shutil.rmtree(call / "frames")
    write_config({"ownerName": "Alex", "notionCallsURL": TEAM})
    tpl = open(os.path.join(PIPELINE, "prompt.md")).read()
    for r in (None, "filing", "analysis"):
        assert "keyframes" not in build_prompt.build(tpl, str(call), r)


def test_https_trusts_macos_certificates_when_python_has_none(monkeypatch, tmp_path):
    import ssl
    import util
    loaded = []
    monkeypatch.delenv("SSL_CERT_FILE", raising=False)
    monkeypatch.setattr(ssl, "get_default_verify_paths",
                        lambda: ssl.DefaultVerifyPaths(str(tmp_path / "none.pem"), str(tmp_path / "none"), "", "", "", ""))
    monkeypatch.setattr(util, "SYSTEM_CERTS", str(tmp_path / "cert.pem"))
    (tmp_path / "cert.pem").write_text("x")
    monkeypatch.setattr(ssl.SSLContext, "load_verify_locations", lambda self, *a, **k: loaded.append(a))
    util.https_handler()
    assert loaded == [(str(tmp_path / "cert.pem"),)]
