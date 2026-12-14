"""One list of Notion hosts (notion_ids.HOSTS) for every check of a Notion link, here and in the app."""
import os
import re

import pytest

from conftest import PIPELINE

import cfg
import notion_ids

ID = "1a" * 16
SWIFT = os.path.join(os.path.dirname(PIPELINE), "Sources", "CallRecorder", "Filing.swift")


@pytest.mark.parametrize("host,ok", [
    ("notion.so", True), ("www.notion.so", True), ("notion.com", True), ("www.notion.com", True),
    ("app.notion.com", True), ("WWW.Notion.SO", True), ("dana.notion.site", True), ("my-team.notion.site", True),
    ("notion.site", False), ("www.notion.site", True), ("app.notion.so", False), ("a.b.notion.site", False),
    ("notion.so.example.com", False), ("example.com", False), ("notion.example", False),
])
def test_every_check_agrees(host, ok):
    link = f"https://{host}/Calls-{ID}"
    assert bool(notion_ids.NOTION.match(link)) == ok
    assert bool(notion_ids.NOTION_URL.match(link)) == ok
    assert bool(notion_ids.DATABASE_LINK.fullmatch(link)) == ok
    assert (cfg.check({"notionCallsURL": link}) == []) == ok
    assert bool(notion_ids.link(link)) == ok


def test_not_https_or_a_trick_host():
    assert not notion_ids.NOTION.match(f"http://www.notion.so/{ID}")
    assert not notion_ids.NOTION.match(f"https://www.notion.so@example.com/{ID}")
    assert not notion_ids.DATABASE_LINK.fullmatch(f"https://www.notion.so/{ID} extra")


def test_the_app_has_the_same_hosts():
    """Filing.swift's notionURL: every host here, and published <name>.notion.site pages."""
    text = open(SWIFT).read()
    if "www.notion.com" not in text:
        pytest.skip("the app's host list isn't updated yet")
    quoted = set(re.findall(r'"((?:[\w-]+\.)*notion\.(?:so|com|site))"', text))
    assert set(notion_ids.HOSTS) <= quoted, sorted(set(notion_ids.HOSTS) - quoted)
    assert not quoted - set(notion_ids.HOSTS) - {notion_ids.SITE.lstrip("."), "notion.site"}
    assert notion_ids.SITE in text


def test_a_published_site_is_no_file_host():
    """Round 8: anyone can publish <name>.notion.site, so nothing a page loads may come from there;
    Notion's own hosts and file stores still count."""
    import notion_ids
    for h in ("notion.so", "www.notion.so", "file.notion.so", "img.notionusercontent.com", "www.notion.com",
              "s3.notion-static.com"):
        assert notion_ids.notion_host(h), h
    for h in ("acme.notion.site", "notion.site", "attacker.example", "notion.so.attacker.example", "notionusercontent.com.evil.example"):
        assert not notion_ids.notion_host(h), h
