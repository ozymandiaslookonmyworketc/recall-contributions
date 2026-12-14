"""A call's name before the analysis names it: never an address, a meeting code or a room number
(the same rules as CallTitle in the app)."""
import json
import os

import pytest

import util

VECTORS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vectors", "call_names.json")


@pytest.mark.parametrize("v", json.load(open(VECTORS, encoding="utf-8"))["cases"], ids=lambda v: v["title"][:40] or v["app"] or "empty")
def test_shared_vectors(v):
    """The same file is read by the app's Swift tests: both sides must name each call the same way."""
    assert util.call_name(v["title"], v["app"], v["people"], is_event=v["isEvent"]) == v["name"]


KEYS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "vectors", "meeting_keys.json")


@pytest.mark.parametrize("v", json.load(open(KEYS, encoding="utf-8"))["cases"], ids=lambda v: v["url"][-40:] or "empty")
def test_meeting_keys_shared_vectors(v):
    """The same file is read by the app's Swift tests (ParityTests): a Zoom number or a Meet room is
    read out of an address the same way by the app (a rejoin of the same meeting) and here (the
    same call on another Mac)."""
    import build_prompt
    assert build_prompt.call_key({"meetingURL": v["url"]}) == (v["key"] or "none")


def test_ids_say_nothing():
    assert util.call_name("Google Meet (abc-defg-hij)", "Google Meet") == "Google Meet call"
    assert util.call_name("Meet - abc-defg-hij", "Google Meet") == "Google Meet call"
    assert util.call_name("https://meet.google.com/abc-defg-hij", "Google Meet") == "Google Meet call"
    assert util.call_name("Zoom Meeting ID: 123 4567 8901", "Zoom") == "Zoom call"
    assert util.call_name("https://app.zoom.us/wc/123456789/join", "Zoom (web)") == "Zoom call"
    assert util.call_name("Slack huddle", "Slack huddle") == "Slack huddle"


def test_what_the_title_says_is_kept():
    assert util.call_name("Meet - Weekly sync", "Google Meet") == "Weekly sync"
    assert util.call_name("Dana Levi | Microsoft Teams", "Microsoft Teams") == "Dana Levi"
    assert util.call_name("Q4-2026 planning - Zoom", "Zoom") == "Q4-2026 planning"
    assert util.call_name("Dana Levi", "WhatsApp") == "Dana Levi"
    assert util.call_name("פגישה עם דנה", "Zoom") == "פגישה עם דנה"


def test_browser_additions_say_nothing():
    t = "Meet - abc-defg-hij - Camera and microphone recording - Google Chrome - Alex (Work)"
    assert util.call_name(t, "Google Meet") == "Google Meet call"
    assert util.call_name("Weekly sync - Audio playing - Google Chrome", "Google Meet") == "Weekly sync"


def test_ordinary_words_numbers_and_dates_stay():
    assert util.call_name("Planning 2026-12-09 10:00", "Zoom") == "Planning 2026-12-09 10:00"
    assert util.call_name("Standup 09.12.2026 14:30", "Zoom") == "Standup 09.12.2026 14:30"
    assert util.call_name("The two-year-old plan", "Zoom") == "The two-year-old plan"
    assert util.call_name("Q4_2026_planning", "Zoom") == "Q4_2026_planning"
    assert util.call_name("Room 3f2a9c1e-7b4d-4e8a-9f1c-2d3e4f5a6b7c", "Zoom") == "Room"
    assert util.call_name("Zoom Meeting ID: 123 456 78", "Zoom") == "Zoom call"
    assert util.call_name("Planning 2026-12-09 3pm", "Zoom") == "Planning 2026-12-09 3pm"
    assert util.call_name("Meeting code review", "Zoom") == "Meeting code review"
    assert util.call_name("1:1", "Zoom", is_event=True) == "1:1"


def test_event_titles_lose_only_ids_and_the_app():
    assert util.call_name("Arc - design review", "Google Meet", is_event=True) == "Arc - design review"
    assert util.call_name("Order 1234567890 review", "Zoom", is_event=True) == "Order 1234567890 review"
    assert util.call_name("Sync https://meet.google.com/abc-defg-hij", "Google Meet", is_event=True) == "Sync"
    assert util.call_name("Google Meet", "Google Meet", is_event=True) == "Google Meet call"


def test_people_and_older_titles():
    assert util.call_name("Meet - abc-defg-hij", "Google Meet", ["Dana Levi", "Tom Cohen"]) == "Call with Dana Levi and Tom Cohen"
    assert util.meta_title({"app": "Google Meet", "title": "Google Meet (abc-defg-hij)",
                            "invitees": [{"name": "Dana Levi", "email": "d@x.com"}]}) == "Call with Dana Levi"
    assert util.meta_title({"app": "Teams (web)", "title": "Teams meeting"}) == "Teams call"
    # A name this version wrote is kept as it is (re-tidying it must not cut the number off).
    assert util.meta_title({"app": "WhatsApp", "title": "Call with +972 50 123 4567", "windowTitle": "+972 50 123 4567"}) \
        == "Call with +972 50 123 4567"
    assert util.meta_title({"app": "Google Meet", "title": "Arc - design review", "windowTitle": "Meet - abc-defg-hij"}) \
        == "Arc - design review"
    assert util.meta_title({"app": "WhatsApp", "title": "+972 50 123 4567", "contact": {"phones": ["+972 50 123 4567"]}}) \
        == "Call with +972 50 123 4567"


def test_nothing_known():
    assert util.call_name("", "") == ""
    assert util.call_name("", "Manual recording") == ""
    assert util.meta_title({"app": "Manual recording", "title": ""}) == "Call"
    assert util.meta_title(None) == "Call"
    assert util.meta_title({"app": "Google Meet", "title": "Google Meet (abc-defg-hij)"}) == "Google Meet call"


def test_the_call_key_still_finds_the_meet_code():
    import build_prompt
    # Newer meta.json: the code is only in the window's own title.
    assert build_prompt.call_key({"title": "Google Meet call", "windowTitle": "Meet - abc-defg-hij"}) == "meet:abc-defg-hij"
    # Older meta.json.
    assert build_prompt.call_key({"title": "Google Meet (abc-defg-hij)"}) == "meet:abc-defg-hij"


def test_a_zoom_link_gives_the_zoom_key_whatever_the_title_says():
    import build_prompt
    m = {"meetingURL": "https://zoom.us/j/1234567890", "title": "Team meeting - pre-seed-ask"}
    assert build_prompt.call_key(m) == "zoom:1234567890"
    assert build_prompt.call_key({**m, "windowTitle": "Zoom Meeting"}) == "zoom:1234567890"
    # A calendar title is never read for a bare code once the window has its own title.
    assert build_prompt.call_key({"title": "Team meet - pre-seed-ask", "windowTitle": "Zoom Meeting"}) == "none"
    assert build_prompt.call_key({"title": "Weekly", "windowTitle": "Meet - abc-defg-hij", "app": "Google Meet"}) == "meet:abc-defg-hij"
    assert build_prompt.call_key({"meetingURL": "https://zoom.us/j/1234567890", "windowTitle": "Meet - abc-defg-hij"}) == "zoom:1234567890"
    # The app's own rule for a code (CallTitle.meetCode): not a piece of a longer hyphenated word.
    assert build_prompt.call_key({"windowTitle": "Meet - pre-seed-asks-more"}) == "none"
    assert build_prompt.call_key({"windowTitle": "Meet - xabc-defg-hij"}) == "none"
    # Another app with "meet" in its name is not Google Meet, unless the address says so.
    assert build_prompt.call_key({"title": "Weekly", "windowTitle": "abc-defg-hij", "app": "Jitsi Meet"}) == "none"
    assert build_prompt.call_key({"title": "Weekly", "windowTitle": "Jitsi Meet - abc-defg-hij", "app": "Jitsi Meet"}) == "none"
    assert build_prompt.call_key({"windowTitle": "abc-defg-hij", "app": "Jitsi Meet",
                                  "meetingURL": "https://meet.google.com/abc-defg-hij"}) == "meet:abc-defg-hij"
    assert build_prompt.call_key({"title": "Weekly", "windowTitle": "abc-defg-hij", "app": "Google Meet"}) == "meet:abc-defg-hij"
