#!/bin/bash
# Set up Call Recorder by talking to Claude: call types, coaching, where each kind of call goes
# (team / private / this Mac / ask), and the Notion databases. Claude edits config.json and checks
# it; the settings file stays editable by hand too (Settings → AI and updates → Edit settings file…).
#   setup-with-claude.sh              a conversation in Terminal
#   setup-with-claude.sh "<request>"  one request, no conversation
# Claude always edits a copy of the settings; this script applies it at the end, asking the owner
# before taking any change beyond a few wording and timing keys (apply_edit).
#   setup-with-claude.sh --auto       no one there (the app runs this once after install): Claude fills in
#                                     what it can find out itself and never chooses where calls are filed
#   setup-with-claude.sh --connect <id>  a conversation about one integration (the Connect buttons on the
#                                     Settings page; ids are in pipeline/integrations.py, "other" for anything else)
set -euo pipefail
AUTO=""; [ "${1:-}" = "--auto" ] && AUTO=1
CONNECT=""
if [ "${1:-}" = "--connect" ]; then
  CONNECT="${2:-}"
  [[ "$CONNECT" =~ ^[a-z][a-z0-9-]{0,39}$ ]] || { echo "usage: setup-with-claude.sh --connect <integration id>"; exit 2; }
fi
SUPPORT="$HOME/Library/Application Support/CallRecorder"
CONFIG="$SUPPORT/config.json"
PIPE="$SUPPORT/pipeline"
[ -f "$PIPE/setup_review.py" ] || PIPE="$(cd "$(dirname "$0")/../pipeline" && pwd)"
PY="$SUPPORT/venv/bin/python"
[ -x "$PY" ] || { echo "Call Recorder isn't installed yet: run scripts/install.sh first"; exit 1; }
[ -f "$CONFIG" ] || echo '{}' > "$CONFIG"
# Claude Code, or codex-claude (the same arguments, run by OpenAI's Codex) when the owner chose OpenAI.
PROVIDER="$("$PY" "$PIPE/ai.py" provider 2>/dev/null || echo claude)"
AI="$("$PY" "$PIPE/ai.py" name 2>/dev/null || echo Claude)"
CLAUDE="$("$PY" "$PIPE/ai.py" path 2>/dev/null || true)"
if [ "$PROVIDER" = openai ]; then
  CODEX="$("$PY" -c 'import sys; sys.path.insert(0, sys.argv[1]); import codex_shim; print(codex_shim.codex_path())' "$PIPE" 2>/dev/null || true)"
  [ -x "$CLAUDE" ] && [ -x "$CODEX" ] || { echo "Codex not found: install it (npm install -g @openai/codex, or brew install codex), run codex login, then try again"; exit 1; }
  OWN_MD="$HOME/.codex/AGENTS.md"
  AI_INSTRUCTIONS='`~/.codex/AGENTS.md`'
  CONNECTORS_HOW="with the Connect buttons in Settings (Notion, Google Calendar and Gmail: each adds that server to Codex and signs in; Gmail and Google Calendar connected as ChatGPT apps work too, with nothing to set up), as ChatGPT apps (chatgpt.com → Settings → Apps; Codex signed in with ChatGPT uses them: a tool of an app is named \`mcp__codex_apps_<app>__<tool>\`, e.g. \`mcp__codex_apps_hubspot__search_contacts\`), or for any other MCP server with \`codex mcp add\` in Terminal"
else
  [ -x "$CLAUDE" ] || { echo "Claude Code not found: install it and log in, then try again"; exit 1; }
  OWN_MD="$HOME/.claude/CLAUDE.md"
  AI_INSTRUCTIONS='`~/.claude/CLAUDE.md`'
  CONNECTORS_HOW="at claude.ai → Settings → Connectors"
fi
CHECK="'$PY' '$PIPE/cfg.py' check"
WORK="$SUPPORT/setup"; mkdir -p "$WORK"; chmod 700 "$WORK"
# The file Claude edits is always a private copy: the live settings are never in a half-edited
# state, and this script (not Claude) decides at the end what is taken from it (apply_edit below).
# Claude reads Notion pages and calendar invites other people write, so every change beyond a few
# wording and timing keys is shown to the owner and asked about first; with no one there (--auto)
# only a few checked keys are taken at all.
if [ -n "$AUTO" ]; then EDIT="$WORK/auto-config.json"; SNAP="$WORK/auto-snapshot.json"
else EDIT="$WORK/edit-config.$$.json"; SNAP="$WORK/edit-snapshot.$$.json"; fi
CHECK="$CHECK '$EDIT'"
# With OpenAI, a Connect button for Notion, Google Calendar or Gmail first adds that MCP server to
# Codex and signs in to it here in Terminal (Claude's connectors are added on claude.ai instead).
# Google's servers need the owner's own OAuth client; only read-only access is asked for.
codex_has() {   # codex_has <host>: a Codex MCP server already points there
  [ -n "$(codex_server "$1")" ]
}
# The name of the owner's Codex server at this host, and a server's sign-in state (o_auth when signed in).
codex_server() {
  "$CODEX" mcp list --json 2>/dev/null | "$PY" -c 'import json, sys, urllib.parse
for x in json.load(sys.stdin):
    if (urllib.parse.urlparse(str((x.get("transport") or {}).get("url") or "")).hostname or "") == sys.argv[1]: print(x["name"]); break' "$1" 2>/dev/null || true
}
codex_named() {   # prints the name when the owner's Codex already has a server called that ("?" when unreadable)
  "$CODEX" mcp list --json 2>/dev/null | "$PY" -c 'import json, sys
try: s = json.load(sys.stdin); assert isinstance(s, list)
except Exception: print("?"); sys.exit()
print(next((x["name"] for x in s if isinstance(x, dict) and x.get("name") == sys.argv[1]), ""))' "$1" 2>/dev/null || echo "?"
}
codex_auth() {
  "$CODEX" mcp list --json 2>/dev/null | "$PY" -c 'import json, sys
for x in json.load(sys.stdin):
    if x.get("name") == sys.argv[1]: print(x.get("auth_status") or ""); break' "$1" 2>/dev/null || true
}

# Sets name to a server name the owner's Codex doesn't use yet (adding over theirs would replace it).
codex_free_name() {
  local n; n="$(codex_named "$name")"
  case "$n" in *\?*) return 1 ;; "") return 0 ;; esac
  name="callrec-$name"
  [ -z "$(codex_named "$name")" ]
}

codex_app() {   # codex_app <namespace>: "yes" when the owner's ChatGPT apps in Codex include OpenAI's own (gmail, google_calendar), "old" when they do but this Codex is too old to use them
  "$PY" -c 'import sys; sys.path.insert(0, sys.argv[1]); import codex_shim
c = codex_shim.codex_path()
e = codex_shim.codex_env(c) if c else {}
if c and not codex_shim.apps_ok(c, e):
    apps = codex_shim.saved_apps()
    print("old" if codex_shim.is_openai_app(apps, sys.argv[2]) else "no")
else:
    apps = codex_shim.apps_index(c, e, {sys.argv[2]}, force=True) if c else {}
    print("yes" if codex_shim.is_openai_app(apps, sys.argv[2]) else "no")' "$PIPE" "$1" 2>/dev/null || echo no
}

codex_connect() {
  local id="$1" name="" url="" host="" scopes=""
  case "$id" in
    notion|brief-notion) name=notion; url="https://mcp.notion.com/mcp"; host=mcp.notion.com ;;
    google-calendar) name=google-calendar; url="https://calendarmcp.googleapis.com/mcp/v1"; host=calendarmcp.googleapis.com
      scopes="https://www.googleapis.com/auth/calendar.calendarlist.readonly,https://www.googleapis.com/auth/calendar.events.readonly" ;;
    brief-email) name=gmail; url="https://gmailmcp.googleapis.com/mcp/v1"; host=gmailmcp.googleapis.com
      scopes="https://www.googleapis.com/auth/gmail.readonly" ;;
    *) return 0 ;;
  esac
  # Signed in to Codex with ChatGPT, the owner's ChatGPT Gmail and Google Calendar apps work as they
  # are (codex_shim.py), also beside a server of Google's that isn't signed in: no OAuth client needed.
  local app="" label=""
  case "$id" in google-calendar) app=google_calendar; label="Google Calendar" ;; brief-email) app=gmail; label=Gmail ;; esac
  local has_app=no
  [ -z "$app" ] || has_app="$(codex_app "$app")"
  if [ "$has_app" = old ]; then
    echo "Your ChatGPT $label app needs a newer Codex here: update it (npm install -g @openai/codex, or brew upgrade codex),"
    echo "then click Connect again. Or set up Google's own server below."
  fi
  if [ "$has_app" = yes ]; then
    echo "Codex already has $label through your ChatGPT apps: Call Recorder uses that. Nothing to set up."
    # A draft that failed another way before is tried again now.
    if [ "$app" = gmail ]; then rm -f "$SUPPORT/.gmail-draft-unavailable" "$SUPPORT/.gmail-draft-refused"; fi
    "$PY" -c 'import subprocess, sys
sys.path.insert(0, sys.argv[1]); import integrations
integrations.save_connectors(subprocess.run([sys.argv[2], "mcp", "list"], capture_output=True, text=True, timeout=90).stdout)' "$PIPE" "$CLAUDE" 2>/dev/null || true
    echo; return 0
  fi
  if codex_has "$host"; then
    local have; have="$(codex_server "$host")"
    if [ "$(codex_auth "$have")" = o_auth ]; then
      echo "Codex already has $name ($have), signed in."
    else
      echo "Codex already has $name ($have): signing in to it."
      "$CODEX" mcp login "$have" ${scopes:+--scopes "$scopes"} || echo "$name isn't signed in yet: try the Connect button again."
    fi
  elif ! codex_free_name; then
    echo "Couldn't add $name: Codex's server list didn't read, or it already has servers named ${name#callrec-} and callrec-${name#callrec-} for something else. Check Codex works (\`codex mcp list\`), then try again."
  elif [ -z "$scopes" ]; then
    echo "Adding Notion to Codex, then a browser page opens to let Codex read and write your Notion."
    # `mcp add` starts the sign-in itself when the server offers it: log in only if that didn't happen.
    if "$CODEX" mcp add "$name" --url "$url"; then
      [ "$(codex_auth "$name")" = o_auth ] || "$CODEX" mcp login "$name" || echo "Notion isn't connected yet: try the Connect button again."
    else
      echo "Notion isn't connected yet: try the Connect button again."
    fi
  else
    if "$CODEX" login status 2>&1 | grep -qi chatgpt; then
      echo "The easy way: connect $label in ChatGPT (chatgpt.com → Settings → Apps → $label), with the account"
      echo "Codex is signed in with, then click Connect again. Codex then uses it, nothing else to set up."
      open "https://chatgpt.com/" 2>/dev/null || true
      local yn
      read -r -p "Or set up Google's own server instead (needs an OAuth client)? [y/N] " yn || yn=""
      case "$yn" in [yY]*) ;; *) echo "Skipped."; echo; return 0 ;; esac
    fi
    echo "Google asks everyone who connects Codex to Gmail or Google Calendar to make a free OAuth client"
    echo "of their own first (two minutes, once). In the page that opens: Google Auth Platform → Clients →"
    echo "Quick setup for personal use, tick \"Use this client for an AI-powered agent\", then copy the client"
    echo "ID and secret here. The same client works for both Gmail and Calendar."
    open "https://developers.google.com/workspace/guides/configure-mcp-servers" 2>/dev/null || true
    local cid csec
    read -r -p "Client ID (or press Return to skip): " cid || cid=""
    if [ -z "$cid" ]; then echo "Skipped."; echo; return 0; fi
    read -r -s -p "Client secret: " csec || csec=""; echo
    if "$CODEX" mcp add "$name" --url "$url" --oauth-client-id "$cid" --oauth-client-secret "$csec"; then
      [ "$(codex_auth "$name")" = o_auth ] || "$CODEX" mcp login "$name" --scopes "$scopes" \
        || echo "$name isn't connected yet: try the Connect button again."
    else
      echo "$name isn't connected yet: try the Connect button again."
    fi
  fi
  # The connections in Settings read what is connected from here.
  "$PY" -c 'import subprocess, sys
sys.path.insert(0, sys.argv[1]); import integrations
integrations.save_connectors(subprocess.run([sys.argv[2], "mcp", "list"], capture_output=True, text=True, timeout=90).stdout)' "$PIPE" "$CLAUDE" 2>/dev/null || true
  echo
}

# What is connected on this Mac now (pipeline/integrations.py), so Claude can suggest what's missing.
INTEGRATIONS="$("$PY" "$PIPE/integrations.py" --text 2>/dev/null || echo "(couldn't read the list)")"
# Where the owner writes email, as far as this Mac can tell (for the follow-up drafts).
MAILAPP="$("$PY" "$PIPE/followup.py" detect 2>/dev/null || echo '{}')"
# The read-only tools found in the owner's connectors (discover_tools.py), already on or waiting for an OK.
FOUND_TOOLS="$("$PY" "$PIPE/discover_tools.py" --text 2>/dev/null || echo "  (couldn't read the list)")"
GUIDE="$("$PY" -c 'import sys; print(open(sys.argv[1]).read().replace("{{CONFIG}}", sys.argv[2]).replace("{{CHECK}}", sys.argv[3]).replace("{{MAIL_APP}}", sys.argv[4]).replace("{{INTEGRATIONS}}", sys.argv[5]).replace("{{AI}}", sys.argv[6]).replace("{{AI_INSTRUCTIONS}}", sys.argv[7]).replace("{{CONNECTORS_HOW}}", sys.argv[8]).replace("{{FOUND_TOOLS}}", sys.argv[9]))' "$PIPE/setup.md" "$EDIT" "$CHECK" "$MAILAPP" "$INTEGRATIONS" "$AI" "$AI_INSTRUCTIONS" "$CONNECTORS_HOW" "$FOUND_TOOLS")"
N="mcp__claude_ai_Notion__"
G="mcp__claude_ai_Google_Calendar__"
# This session may read and edit its copy of the settings file, run only the check, read the owner's own
# ~/.claude/CLAUDE.md (~/.codex/AGENTS.md with OpenAI), read the calendar, and use Notion to find databases and create the private one,
# so it can look things up itself before asking, and open the Google or Outlook page where a calendar's
# iCal link is. It can't read the update key, the signing keychain
# or the voice key (the Support folder is added for the settings file). Anything else it tries needs
# the owner's OK on screen.
SETTINGS="$("$PY" - "$EDIT" "$CHECK" "$N" "$G" "$SUPPORT" "$OWN_MD" "$AUTO" "$CONFIG" <<'PY'
import json, sys
cfg, check, n, g, support, claude_md, auto, live = sys.argv[1:9]
secret = [f"/{support}/updater/**", f"/{support}/signing/**", f"/{support}/voice-key"]
print(json.dumps({"permissions": {
    "allow": [f"Read(/{cfg})", f"Edit(/{cfg})", f"Read(/{claude_md})", f"Bash({check})",   # exactly that command: the check takes no arguments
              # Opening the page where a calendar's secret iCal link is (the Join card's calendars).
              *([] if auto else ["Bash(open https://calendar.google.com/calendar/r/settings)",
                                 "Bash(open https://outlook.office.com/calendar/options/calendar/SharedCalendars)",
                                 "Bash(open https://outlook.live.com/calendar/options/calendar/SharedCalendars)"]),
              n + "notion-search", n + "notion-fetch",
              *[g + t for t in ("list_calendars", "list_events", "search_events", "get_event")]],
    # With no one there (--auto), nothing is created in Notion.
    # Changing the columns of a database (only ever: adding Participants, after the owner said yes in the
    # conversation) asks the owner on screen each time.
    "ask": [] if auto else [n + "notion-create-database", n + "notion-update-data-source"],
    "deny": ["WebFetch", "WebSearch", *([n + "notion-create-database", n + "notion-update-data-source"] if auto else []), n + "notion-delete-pages", n + "notion-move-pages", n + "notion-update-page",
             n + "notion-create-pages", n + "notion-duplicate-page",
             *[f"Read({p})" for p in secret], *[f"Edit({p})" for p in secret],
             f"Edit(/{live})"],   # the live file: only through the copy, as the script applies it
}}))
PY
)"
# apply_edit <mode> [<text>] [hangup]: takes Claude's copy ($EDIT) into the live settings, as they
# are now (a key the owner changed meanwhile, by hand or in the app, stays theirs), and only if the
# result passes the check; otherwise the settings stay as they were. The modes (auto, ask, request)
# and what each takes without asking: pipeline/setup_review.py (ALLOW). Any other change is shown
# in full and asked about in this Terminal.
# setup_review starts with Ctrl-C ignored: a press while Python starts up (often the second press
# of the ones that ended Claude) would otherwise stop it before anything is saved or kept. Its own
# handler, set first thing in main, turns Ctrl-C back on (stop asking, keep what is unanswered).
run_review() {
  ( trap '' INT; exec "$PY" "$PIPE/setup_review.py" "$@" )
}
apply_edit() {
  run_review "$1" "${2:-}" "$EDIT" "$CONFIG" "$SNAP" "$WORK" ${3:+"$3"}
}
cd "$WORK"
if [ -n "$AUTO" ]; then
  # One run at a time (an app restart mid-run must not start a second); a lock left by a crash expires.
  LOCK="$WORK/auto.lock"
  CPID=""
  find "$LOCK" -maxdepth 0 -mmin +15 -exec rmdir {} \; 2>/dev/null || true
  mkdir "$LOCK" 2>/dev/null || { echo "another setup run is going"; exit 75; }
  # Only once the lock is ours: a run that is turned away (or stopped before this) must not
  # remove the lock or the working copies of the run that holds it.
  trap 'rmdir "$LOCK" 2>/dev/null || true; rm -f "$EDIT" "$SNAP"' EXIT
  trap '[ -n "$CPID" ] && kill "$CPID" 2>/dev/null; exit 143' TERM INT
  cp "$CONFIG" "$EDIT"; chmod 600 "$EDIT"
  cp "$CONFIG" "$SNAP"; chmod 600 "$SNAP"   # to tell what the owner changed meanwhile
  # Claude never sets which lookup tools see the people on a call (briefTools): the read-only ones in
  # the owner's connectors are chosen by their names (discover_tools.py, below), never by Claude.
  AUTO_ASK="The owner just installed Call Recorder and is not here to answer: do the setup yourself, without asking anything. Look things up as the guide says (the settings file, Notion, the calendar, $OWN_MD), then write only what you are confident of: aboutUs (at most 600 characters), callTypes (names in lower-case snake_case, at most 10), feedbackCallTypes, feedbackHeading, callLanguage, outputLanguage, where follow-up drafts open (followUpOpenIn, followUpAccount: the guide says how to tell). Do NOT set notionCallsURL, privateNotionURL, notionDatabases, destinations, sharing, sharingDefault, briefTools or any other key, and create nothing in Notion: where calls are filed is the owner's choice, made later in Set up with $AI. Keep every other key exactly as it is. Run the check until it says settings OK. Then answer with at most 5 short lines for the owner, no headings: what you set and where it came from, and the Notion database(s) you found that could hold their calls (by name), to confirm in Set up with $AI."
  # In the background, so stopping this script (the app does after 10 minutes) stops Claude too.
  # Its working folder holds the copy; the Support folder isn't added.
  "$CLAUDE" -p "$AUTO_ASK" --settings "$SETTINGS" --setting-sources project --append-system-prompt "$GUIDE" \
    < /dev/null > "$WORK/auto-summary.txt" &
  CPID=$!
  STATUS=0; wait "$CPID" || STATUS=$?
  CPID=""
  [ "$STATUS" -eq 0 ] || { echo "setup run failed (exit $STATUS); settings not changed"; exit 1; }
  # Calendar invites and Notion pages are written by others: only a few keys are taken from
  # Claude's copy (apply_edit auto). Brief sources (Notion, Gmail) are turned on only when that
  # connector is connected now.
  MCP_LIST="$("$PY" -c 'import subprocess, sys
try: print(subprocess.run([sys.argv[1], "mcp", "list"], capture_output=True, text=True, timeout=90, stdin=subprocess.DEVNULL).stdout)
except Exception: pass' "$CLAUDE" 2>/dev/null || true)"
  apply_edit auto "$MCP_LIST"
  # The read-only tools in the owner's other connectors that help the brief: chosen by their names
  # (discover_tools.py, never by Claude), turned on, and said in the summary with how to turn them off.
  # First in the summary, so the notification (its first lines) says it.
  FOUND="$("$PY" "$PIPE/discover_tools.py" summary 2>/dev/null || true)"
  if [ -n "$FOUND" ]; then
    { printf '%s\n\n' "$FOUND"; cat "$WORK/auto-summary.txt"; } > "$WORK/auto-summary.new" && mv "$WORK/auto-summary.new" "$WORK/auto-summary.txt"
  fi
  touch "$WORK/auto-done"
  cat "$WORK/auto-summary.txt"
  echo "Settings taken: $(cat "$WORK/auto-taken.txt" 2>/dev/null)"
  exit 0
fi
echo "Call Recorder setup: tell $AI how you want your calls handled. Type /exit when done."
echo
FIRST="Help me set up Call Recorder. Read my current settings and look up what you can yourself (Notion, my calendar), then show me what you'd set and ask only what's missing."
# Changes the last run couldn't ask about (its Terminal window was closed): asked about first.
PENDING="$SUPPORT/config.pending.json"
if [ -f "$PENDING" ]; then
  echo "Your last Set up with $AI ended before you could OK some changes (the window was closed):"
  run_review pending "" "$PENDING" "$CONFIG" "" "$WORK" || true
  echo
fi
trap 'rm -f "$EDIT" "$SNAP"' EXIT
cp "$CONFIG" "$EDIT"; chmod 600 "$EDIT"
cp "$CONFIG" "$SNAP"; chmod 600 "$SNAP"   # to tell what Claude changed, and what the owner changed meanwhile
# However Claude exits (Ctrl-C, /exit after an error), its copy is still applied and checked at the end.
# Closing the Terminal window (HUP) or stopping this (TERM) too, and Ctrl-C at one of its questions:
# what nobody OK'd is kept in config.pending.json for the next run (setup_review.py), never thrown
# away. The app's check (doctor.py) says when changes are waiting there.
MODE=ask; REQUEST=""; APPLYING=""
on_hangup() {
  trap '' HUP TERM INT
  # Already applying: setup_review.py itself saw the signal and keeps what it couldn't ask.
  [ -n "$APPLYING" ] || apply_edit "$MODE" "$REQUEST" hangup > "$WORK/hangup.log" 2>&1 || true
  exit 129
}
trap on_hangup HUP TERM
trap ':' INT   # Ctrl-C stops Claude; the copy is still applied below
if [ -n "$CONNECT" ]; then
  [ "$PROVIDER" = openai ] && codex_connect "$CONNECT"
  FIRST="$("$PY" "$PIPE/integrations.py" ask "$CONNECT")" || { echo "Nothing to set up for \"$CONNECT\" here: use Set up with $AI."; exit 2; }
  "$CLAUDE" --settings "$SETTINGS" --setting-sources project --add-dir "$SUPPORT" --append-system-prompt "$GUIDE" "$FIRST" || true
elif [ -n "${1:-}" ]; then   # one request without a conversation, e.g. setup-with-claude.sh "add a hiring category filed in <link>"
  MODE=request; REQUEST="$1"
  "$CLAUDE" -p "$1" --settings "$SETTINGS" --setting-sources project --add-dir "$SUPPORT" --append-system-prompt "$GUIDE" || true
else
  "$CLAUDE" --settings "$SETTINGS" --setting-sources project --add-dir "$SUPPORT" --append-system-prompt "$GUIDE" "$FIRST" || true
fi
APPLYING=1
STATUS=0; apply_edit "$MODE" "$REQUEST" || STATUS=$?
"$PY" "$PIPE/cfg.py" check "$CONFIG" && [ "$STATUS" -eq 0 ] && echo "Settings saved. Call Recorder uses them from the next call."
exit "$STATUS"
