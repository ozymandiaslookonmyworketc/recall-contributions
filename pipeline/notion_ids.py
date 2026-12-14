"""Notion links and ids, parsed one way for every script (build_prompt, find_notion, cfg,
notion_guard, doctor, review).

Ids are compared in one form: 32 lowercase hex digits, no dashes.
"""
import json
import os
import re

TOOL_PREFIX = "mcp__claude_ai_Notion__"   # the claude.ai Notion connector's tools

# The hosts Notion serves page and database links from, for every check of a Notion link here and
# in the app (Filing.swift notionURL keeps the same list; test_notion_ids.py ties the two), plus
# a published page's <name>.notion.site.
HOSTS = ("notion.so", "www.notion.so", "notion.com", "www.notion.com", "app.notion.com")
SITE = ".notion.site"
_HOST = "(?i:" + "|".join(re.escape(h) for h in HOSTS) + r"|[a-z0-9][a-z0-9-]*" + re.escape(SITE) + ")"
# A link the prompt may name as a filing place, and the review page may open.
NOTION = re.compile(rf"^https://{_HOST}/")
# A whole URL (no spaces or quotes) that the database finder may suggest.
NOTION_URL = re.compile(rf"^https://{_HOST}/[\w\-/?=&#.%]+$")
# A database link the welcome window may save (cfg.py set-notion): must carry a 32-digit id.
DATABASE_LINK = re.compile(rf"https://{_HOST}/\S*[0-9a-f]{{32}}\S*", re.I)
ID = re.compile(r"[0-9a-f]{32}|[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}", re.I)
# The first <data-source url="collection://…"> tag Notion puts at the top of a fetched database.
DATA_SOURCE = re.compile(r'<data-source url="\{?\{?collection://([0-9a-f]{8}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{4}-?[0-9a-f]{12})', re.I)
# Hosts whose images and embeds a filed page may show (Notion's own file storage). Not a
# published page's <name>.notion.site: anyone can publish one, so a picture there is anyone's.
NOTION_HOST = re.compile(r"(^|\.)(notion\.so|notion\.com|notion-static\.com|notionusercontent\.com)$", re.I)


def text(v):
    return v.strip() if isinstance(v, str) else ""


def link(v):
    """`v` if it is a Notion https link, else ""."""
    v = text(v)
    return v if NOTION.match(v) else ""


def norm(i):
    return i.replace("-", "").lower()


def ids(obj):
    """Every Notion id in a string or (as JSON) any other value, normalised."""
    return {norm(m) for m in ID.findall(obj if isinstance(obj, str) else json.dumps(obj))}


def dashed(i):
    """32 hex digits as a dashed UUID (the form collection:// urls use)."""
    i = norm(i)
    return f"{i[:8]}-{i[8:12]}-{i[12:16]}-{i[16:20]}-{i[20:]}"


def shared_target(c):
    """(link, data source id) of the team database. The env overrides are for tests, and either
    one replaces BOTH settings: a test database's link must never be paired with the real
    database's id from config.json (a test call once went to the real database that way)."""
    env_url, env_db = os.environ.get("CALLREC_NOTION_URL", ""), os.environ.get("CALLREC_NOTION_DB", "")
    if env_url or env_db:
        return env_url, env_db
    return link(c.get("notionCallsURL")), text(c.get("notionCallsDatabase"))


def team_ids(c):
    """The team database's ids from the settings (database id and/or data source id)."""
    return ids(" ".join(shared_target(c)))


def notion_host(host):
    return bool(host) and bool(NOTION_HOST.search(host.rstrip(".")))
