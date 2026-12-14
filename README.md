<div align="center">

# 📞 Call Recorder

### Your own private call assistant, running on your Mac.

**It records your calls, writes the notes, drafts the follow-up and coaches you.**<br>
**No bot joins the call. Your recordings never leave your Mac.**

For founders, salespeople, consultants, recruiters and anyone else who lives on calls:<br>
the call intelligence big sales teams get from tools like Gong, built for one person, open source, on the Claude or ChatGPT plan you already have.

[**Install in one command**](#install) · [Why you can trust it](#why-you-can-trust-it) · [What you get](#what-you-get) · [Setup](#set-up-in-minutes)

<sub>macOS 15+ · Apple silicon · Claude Code on your claude.ai login, or OpenAI's Codex on your ChatGPT login · English, Hebrew and mixed calls · Apache-2.0</sub>

</div>

<p align="center"><img src="docs/images/review.png" width="900" alt="Watch with transcript: the call video beside its transcript, with coaching notes on the lines they are about"></p>
<p align="center"><sub>A demo call with made-up people. Every call gets this page: the video, the transcript, notes and coaching, all on your Mac.</sub></p>

> [!IMPORTANT]
> **Tell people you are recording.** Recording laws differ by place, and some require everyone's consent. Ask at the start of the call.

---

## Your next call, handled

You join the call. Call Recorder does the rest.

1. **Before:** one click joins the meeting, and a short brief tells you who they are, what you discussed last time and what is still open.
2. **During:** recording starts by itself. Missed something? **⌃E** explains it and **⌃S** sums up the last minute, on a small card only you see.
3. **After:** a few minutes later the notes are ready: summary, action items with owners and dates, a follow-up email draft and honest coaching, filed where you keep your work.

Nothing to start, nothing to stop, nobody to invite. Install it once and your next call is covered.

## Why you can trust it

A call recorder hears everything, so it has to earn its place. Here is how this one is built. Every point below is in the code, and the code is open for you to read.

**Your calls stay yours**

- 🚫 **No bot joins the call.** It records your Mac's own screen, microphone and call audio. No extra guest shows up in the meeting.
- 💻 **Recordings stay on your Mac.** Audio and video are saved in `~/CallRecordings` and never uploaded. Transcription runs on the Mac too, with Whisper.
- 🔑 **Your own Claude, not ours.** Claude runs through Claude Code on your own claude.ai login (or, if you pick OpenAI, Codex on your ChatGPT login; wherever this page says Claude or Anthropic, read Codex and OpenAI then). There is no API key, no extra account and no Call Recorder server in the middle.
- 📖 **Open source.** Apache-2.0. Read it, build it, fork it.

**Nobody on a call can turn it against you**

A guest controls what is said and shown on a call, so the app treats every transcript as untrusted.

- 🧱 **Claude's tools are fixed by the app, not by the model.** The session that files a call can read and write only that call's folder, read your calendar, work in Notion, and use any read-only lookup tools you add yourself. It can't run commands, browse the web or send messages. Every Notion write is checked by code before it happens ([`notion_guard.py`](pipeline/notion_guard.py), [`session_settings.py`](pipeline/session_settings.py)).
- ✂️ **The session that writes your notes has no connectors at all.** No Notion, no calendar, no email. Its only way out is an optional web search for each guest's role, and every query is rebuilt by the recorder from the attendees' names, companies and email domains, at most 12 words ([`search_guard.py`](pipeline/search_guard.py)).
- 📤 **Claude can't send your notes anywhere.** Notes for a folder, Apple Notes or a webhook are delivered by the recorder itself, after Claude has finished. Claude gets no tool for them.
- ✉️ **Emails are only ever drafts.** A follow-up opens as a draft when you click it, and you press Send. It can only be addressed to people from the invite or your Contacts, never to an address that was just said on the call.

**Private by default**

- 🏠 **Personal calls are never filed.** Family, friends, doctors: whatever your rules say, they stay on the Mac.
- 🔒 **Careful defaults.** Out of the box, only sales and internal calls go to the team; everything else is private. Calls are filed by themselves; you're asked only when it's unclear what kind of call it was, and each filed call's card has **Make private** / **Share with team** and **Change type…**. If a place isn't set up or a rule has a typo, the call falls back to the more private place, never the other way.
- 🙋 **It asks before recording WhatsApp calls**, and leaves FaceTime alone unless you turn it on.
- 🙈 **Cards stay out of screen sharing.** The brief, Explain and the other floating cards ask macOS to leave them out of what you share. Not every sharing app honours that, so take care when you share your whole screen.
- 🗑️ **Old videos can delete themselves.** Set `deleteVideoAfterDays` and each call's screen video is removed that many days after it was filed.

**Safe to keep installed**

- ✍️ **Signed updates.** After install, your Mac updates only to releases signed by the project's release keys. The keys are pinned on your Mac at install and never changed by an update, so a compromised GitHub account alone can't push code to you. Updates install only when you're not on a call.
- 🗣️ **Signed voice prints.** Teammates are recognised by voice prints signed with a key that never leaves each Mac, so nobody can swap in someone else's voice.

**And what does leave your Mac, plainly.** "The AI" below is Claude (Anthropic) on your claude.ai login, or OpenAI when you use Codex.

- **Each call, to the AI:** the transcript and still images from the call video, to write the notes; what your earlier calls' notes on this Mac say about the same people (`rememberEarlierCalls`, on by default); for a WhatsApp or FaceTime call, the other person's card from your Contacts when their saved name matches the call (name, company, job title, phones, emails: the app reads it on your Mac, and it goes to the AI with the call and onto the filed page); when `linkedinConnections` is set, the rows of your LinkedIn export that match the call's guests (the file is read on your Mac and only those rows go to the AI, without email addresses); and the last stretch of the call, as text, when you press ⌃E or ⌃S. Calls set to `local` and personal calls are read this way too, but are never filed to Notion, a folder or a webhook.
- **The notes:** to Notion, a folder or a webhook, only if you choose one.
- **Before a call, for the brief:** the names, email addresses and companies of the people on the invite go to the AI, with what your earlier calls with them say. To look them up, their names and companies go into a web search (`webLookup`, on by default), and their names and addresses into a search of your Notion and your Gmail when those are connected to your AI (turned on at install when the connector is there: `briefNotion`, `briefEmail`).
- **Tools you connected to your AI for other reasons:** Call Recorder finds the read-only lookups in them (a CRM, contacts, a messages archive) and **turns them on for the brief by itself**. The guests' names and addresses then go to each of those tools, and what the tools return (deal data, messages) goes to the AI. It is shown only on your screen, never filed. A connector you add later is picked up the same way. Each has its own off switch in **Settings → Before a call → Other sources**, and one you turn off stays off. Tools that may cost money wait for your **Use** there: a paid data service, or a server Call Recorder doesn't know that only looks people and companies up. Tools whose names say they read sign-ins or other secrets, bank, payment or payroll records, or health records, and every tool of a password manager, cloud account, bank, payroll or health service, are never offered or turned on (a payment service's plain customer list still is). To use one anyway, add its name to `briefTools` yourself.
- **Your own sent email:** while follow-up drafts and the brief's email lookup are on, about once a week the AI reads up to 20 of your sent email threads through your Gmail connector to learn how you write. Only a short description of your style is kept, on this Mac (`followUpLearnStyle`, on by default; `false` stops it).
- **Your calendar:** when the Mac's Calendar app has no meetings with a link, the next 12 hours of your Google Calendar (titles, times, links, descriptions, guests) go to the AI on a timer, through your Google Calendar connector, so the Join card and the brief know your meetings (`calendarConnector`, on by default; `false` stops it).
- **Now and then:** about once a week the titles and one-line descriptions of your recent calls go to the AI, to suggest call types; and setup reads your Notion, your calendar and your `CLAUDE.md`.
- **Your voice print** (numbers, not audio) is shared with teammates through the team's Notion database unless you set `shareVoicePrint` to false.

The full picture, including the limits of what is protected, is in [Privacy and security](#privacy-and-security), [SECURITY.md](SECURITY.md) and [docs/DETAILS.md](docs/DETAILS.md).

### Call Recorder and typical cloud call recorders (Gong, etc.)

| | Call Recorder | A typical cloud call recorder |
|---|---|---|
| **On the call** | Nothing joins. It records on your Mac. | A bot usually joins as a participant. |
| **Recordings** | Stay on your Mac. | Stored on the vendor's servers. |
| **AI** | Claude or ChatGPT, on your own login. | The vendor's AI, on the vendor's cloud. |
| **Cost** | Free and open source. It uses the Claude (or ChatGPT) plan you already have. | Usually priced per seat. |
| **Built for** | One person, or a small team sharing a Notion database. | Usually whole teams, rolled out by an admin. |
| **Your notes** | Notion, plain Markdown files, Apple Notes or your own webhook. | Mostly inside the vendor's app. |
| **The code** | Open. Read every line. | Closed. |

<sub>Gong is a trademark of its owner. Call Recorder is an independent open-source project and is not affiliated with, endorsed by or connected to Gong or any other vendor. Cloud products differ, so check theirs for specifics. If you need org-wide dashboards, forecasting or admin controls, a cloud product is the right tool. This one is for you.</sub>

## What you get

<p align="center"><img src="docs/images/live-cards.png" width="900" alt="Three cards in the top-right corner: Join a minute before the meeting, a brief as the call starts, and Explain during the call"></p>

### Before the call: walk in prepared

| | |
|---|---|
| 🚪 **One-click Join** | A minute before a calendar meeting with a Meet, Zoom, Teams, Webex or Whereby link, a card offers **Join** (Zoom opens straight in its app). It reads the calendars in macOS Calendar, and a work calendar that isn't there can be added by pasting its secret iCal link in Settings. |
| 🧾 **A brief as you join** | When the call starts, a card at the top right says who it's with, what you discussed last time, what's still open on both sides, and one thing to raise. It draws on your earlier calls and a guarded web search for each guest's role; on your Notion and your Gmail when those are connected to your AI; and, by itself, on the read-only lookups it finds in the other tools you connected to Claude or Codex, such as a CRM (with the open deal's stage and next step). Each source has its off switch in **Settings → Before a call**, and tools that may cost money wait for your **Use**. Your own program can be a source too. For calendar meetings it's written a few minutes ahead, so it's there the moment you press **Join**. It shows only on your screen and is never filed. |

### During the call: never lose the thread

| | |
|---|---|
| 🎙️ **Records by itself** | Zoom, Teams, Webex, Slack huddles, Discord and browser meetings (Google Meet, Zoom web, Teams web, Whereby, Jitsi…) start recording the moment they use the mic. WhatsApp calls show **Record** or **Skip** first. FaceTime is left alone unless you turn it on. Leave the call and the recording stops within seconds; rejoin the same meeting and both parts are filed as one call. While recording, a red ● with a REC timer shows in the menu bar and a small red REC badge in the corner of the screen (kept out of screen sharing where the sharing app honours it). |
| 🪟 **Films only the call** | Screen, your mic and the call audio are separate tracks. In WhatsApp and Zoom only the call window is filmed, not your chats. In a browser only the meeting's window, and its picture-in-picture while you're on another tab. Other apps stay out. |
| 💬 **Explain that: ⌃E** | Lost an acronym, a product or a name? Within about 10 seconds a small card explains the last 30 seconds, without interrupting anyone. |
| 🧭 **Summarize: ⌃S** | Drifted off or about to answer? A few lines on the last minute: decisions, numbers, asks and anything left open. |
| ⏪ **Press again to go further back** | Each press doubles how far back it looks: 1 min → 2 → 4 … up to 16 minutes. The keys are yours to change, and they're only taken while a call is recorded. |

### After the call: the work is already done

| | |
|---|---|
| 📝 **Notes that are actually useful** | Who was on the call (with emails and phones from the invite or your Contacts) and who the guest is, the substance as tight bullets, the core subjects, action items as to-dos with owners and due dates, and follow-ups, each linked to the moment it came up, plus the full transcript. With people you've met before, a **Since last time** line picks up what your earlier calls with them left open. |
| 🗂️ **Filed where you work** | Notion (a team database, your private one, or a database per category such as board or hiring), a folder of Markdown notes for Obsidian, Logseq or any synced folder, or a webhook to Zapier, Make, n8n or your own server. One call can go to several places at once, and Notion is optional. |
| ✉️ **Follow-up email, drafted** | After a work call with outsiders, Claude drafts the recap: thanks, what was decided, the action items on both sides, the next step. When the notes are ready, **Follow-up** opens it as a draft in Mail, Outlook or Gmail (WhatsApp for a phone-only contact). It's written in your own tone, learned from your sent mail, and a Hebrew recap reads right to left. With Gmail it's saved as a formatted draft in your Drafts when you click. Nothing opens or is sent by itself, and it only goes to people from the invite or your Contacts. |
| 🖼️ **Key screenshots kept** | The slides, demos, dashboards and charts shown on the call are picked from the recording and saved with the notes, in Notion or your local notes, so you can see what was on screen without replaying the video. |
| 🎯 **Honest coaching** | What went well, what didn't, missed follow-ups, talk share, pace, interruptions and body language, scored 1 to 10, every point with its timestamp. It tracks your progress from call to call. You choose which call types get it. |
| ▶️ **Watch with transcript** | Replay any call with the transcript beside the video: click a line to jump there, search, speed up, skip silences, filter by speaker, and step through each coaching point. It plays local files; nothing is uploaded. |
| 🧑‍🤝‍🧑 **Knows who spoke** | Your voice print builds itself from your first calls. Guests are named from the call app's tiles, the invite and the conversation, and a voice nobody can name stays "Speaker 2" rather than a guess. Teammates are recognised through signed voice prints. The names on the invite, and any words you list, are spelled right in the transcript, and a call taken from a meeting room with your laptop on mute is transcribed once, not twice. |

<p align="center"><img src="docs/images/review-notes.png" width="900" alt="The Notes tab: participants, core subjects, action items with owners and due dates, and follow-ups, each with the moment it came up"></p>

### And it keeps itself running

| | |
|---|---|
| 🤖 **Claude or ChatGPT** | Everything runs on Claude Code or, if that's what you use, on OpenAI's Codex with your ChatGPT sign-in: the same notes, brief, follow-ups and guards either way. |
| 🗣️ **Set up by talking to Claude** | Right after install, Claude reads your Notion, calendar and `CLAUDE.md` and fills in what you do, your call types, coaching and languages. Then tell it in plain words, like *"add a hiring category, kept on this Mac"*, and it writes the settings. |
| 🔌 **See what's connected** | Settings is in four parts, in the order of a call: **Before a call** (Join card, brief and its sources), **After a call** (where notes go, call types, follow-up email), **Recording** and **AI and updates**. Each integration shows as connected, not connected or broken, with a **Connect…** button that sets it up with Claude. |
| 🧠 **See what it learned** | **Settings → AI and updates → What it has learned** lists the voices it knows, the call types you picked for people and your email style, each with **Forget**. All of it is kept on this Mac; only your own voice print is also shared with teammates (`shareVoicePrint`). |
| 💡 **Suggested categories** | About once a week Claude looks at your recent call titles and, when a kind of call keeps showing up without a type of its own, suggests one. Nothing changes until you click **Add**. |
| 🔒 **Your sharing rules** | Per call type: the team, your private database, a database of its own, "ask me after the call", or never leave the Mac. When a place isn't set up, a call falls back to the more private one, never the other way. Change them on the **Call types and where they go** card in **Settings → After a call**. |
| 👥 **Teams without setup** | Everyone filing into the same Notion database is a team. A call three of you were on becomes one page, not three. |
| 🇮🇱 **Hebrew and mixed calls** | Hebrew, English, or Hebrew with English terms, detected through the whole call. Notes in English, Hebrew, or each call's own language. |
| 🔄 **Signed updates, with What's new** | Updates install by themselves when you're not on a call, and only releases signed by the maintainers' keys. After each one, a short **What's new** shows what changed. |
| ✅ **One window for everything** | Home shows what the app is doing, your next call and your recent calls with where each went, and says when something needs fixing. The setup check is in Settings, with a fix button next to anything that's wrong. |

## Set up in minutes

There are no forms to fill in. You run one command, and Claude does the setup.

**1. Run the installer.** [One command](#install) installs everything it needs: Python, Claude Code or OpenAI's Codex (it offers to install either and sign you in), local Whisper, signed automatic updates, and starting at login.

**2. Claude sets itself up while you wait.** Right after install, Claude reads your Notion, your calendar and your `~/.claude/CLAUDE.md` in the background and fills in what you do, your call types, which calls get coaching and your languages. A notification tells you what it set. It never decides where your calls are filed and creates nothing in Notion. That part waits for you.

**3. Allow recording, and you're done.** The app opens on one page that asks macOS for the permissions it needs. Everything else waits for you in **Settings**: choose where calls go (Claude looks through your Notion for a calls database and suggests it, or you say it in plain words, like *"add a hiring category, kept on this Mac"*), connect your tools, and meet the live keys ⌃E and ⌃S.

That's it. Your next call is recorded, and you can change anything later just by telling Claude.

## Install

**You need:** an Apple-silicon Mac on macOS 15 or newer, and either a claude.ai account with Claude Code or a ChatGPT account with OpenAI's Codex (the installer offers to install either). With Claude: in claude.ai → Settings → Connectors, connect **Google Calendar**, and **Notion** too if you'll file there. With Codex: see [Using OpenAI (Codex) instead of Claude](#using-openai-codex-instead-of-claude). Both connections are optional.

Paste this line into Terminal. It installs the latest release, after checking that the release is signed by the maintainers' key:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ronnissimm/recall/main/install)"
```

You don't need git or anything else first. The line installs Apple's command line tools if your Mac doesn't have them (click **Install** in the window that opens; it waits for them), downloads Call Recorder to `~/Documents/recall`, checks that the newest release is signed by the maintainers' key, and only then runs its installer. Want to read it before you run it? It's one short file: [`install`](install).

The installer takes care of the rest: Python 3.12+ (from Homebrew if you have it, otherwise it points you to [python.org](https://www.python.org/downloads/macos/)), Claude Code or OpenAI's Codex (it offers to install either and sign you in), local Whisper (a ~1.5 GB download the first time), signed automatic updates, and starting the app at login. When macOS asks, allow **Screen & System Audio Recording**, **Microphone** and **Notifications** for CallRecorder, and, when first needed, Calendar, Contacts and browser Automation.

Changed your mind? [Uninstall](#uninstall) is one command too, and it keeps your recordings unless you say otherwise.

The app then opens its [one-page first run](#set-up-in-minutes), and your next call is recorded.

Joining a team that already uses it? A teammate can give you their settings file (the team's database, call types and rules, never anyone's private database). Keep it outside the `~/Documents/recall` folder, and add it after the same line:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/ronnissimm/recall/main/install)" install --profile ~/Downloads/team-settings.json
```

Need to run the installer again later? Paste the same line. It brings `~/Documents/recall` to the latest signed release first, so it never puts an older version back. Any of the installer's options (`--owner`, `--notion`, `--no-auto-update` and the rest) go after `install`, as above.

<details>
<summary><b>Installing with git, forks, private copies, zip installs and verifying a release</b></summary>

**With git, by hand** (like the one-line installer, but this takes the newest release tag without checking its signature; see *Check what you install* below):

```bash
git clone https://github.com/ronnissimm/recall.git ~/Documents/recall && cd ~/Documents/recall && git checkout -q "$(git tag -l 'release/2*' | sort | tail -1)" && scripts/install.sh
```

The clone sits on a release tag, not a branch, so `git pull` doesn't update it; `git fetch -q --tags --force origin` and the same `git checkout` do. For a fork, put `CALLREC_REPO=<your fork's URL> CALLREC_SIGNERS_FILE=<a file with your fork's release keys>` in front of the one-line installer: the key written in it is upstream's.

Updates come from the repo you cloned, so a fork updates from the fork, signed by the keys in its own `scripts/release-signers`. For a private fork, sign in to GitHub once (`brew install gh && gh auth login`, HTTPS) or give the installer a read-only deploy key with `--deploy-key <file>`; see [docs/DETAILS.md](docs/DETAILS.md#automatic-updates).

**From a zip** (no GitHub access): unzip it and run `scripts/install.sh` inside. It works, but it can't update itself and the menu shows the version as "unknown". To update, install again from a newer zip.

**Check what you install.** Releases are `release/*` tags signed with the maintainers' ssh keys. The one-line installer checks that signature against the key written in it. That stops a forged release tag, but the `install` file itself comes unsigned from GitHub, so it is only as trustworthy as the repo's `main` branch. To check without relying on GitHub, get a maintainer's key out of band and compare it with `scripts/release-signers` and with the key in `install`, then `git -c gpg.ssh.allowedSignersFile=scripts/release-signers verify-tag "$(git describe --tags --exact-match)"`. The installer prints the keys it pins for updates. See [SECURITY.md](SECURITY.md).

</details>

## How it works

```mermaid
flowchart LR
    A[Call starts<br/>Zoom · Meet · Teams · WhatsApp…] --> B[Record on the Mac<br/>screen · your mic · call audio]
    B --> C[Transcribe locally<br/>Whisper on Apple silicon]
    C --> D[Measure delivery<br/>talk share · pace · pauses · pitch]
    C --> E[Claude Code<br/>on your login]
    D --> E
    B -- frames --> E
    E --> F{Call type}
    F -- shared / private --> G[(Notion)]
    F -- destinations --> H[Markdown folder · Apple Notes · webhook]
    F -- ask --> I[🔔 File to team?]
    F -- personal / local --> J[Stays on this Mac]
    E --> K[✉️ Follow-up draft]
```

1. **Detects the call.** When a call app or a browser meeting uses the microphone, recording starts. WhatsApp asks first with a small **Record** / **Skip** popup, and so does a browser meeting that may not be live (WhatsApp Web open in that browser, or a meeting tab left open behind other tabs); nothing is recorded unless you pick Record (with `recordAskedCallsFromStart` on, the call's sound so far is held in memory, never on disk, and added if you pick Record). Any app can be set to record, ask first or be ignored (`callApps`, `askApps`, `ignoredApps`).
2. **Records** the call window, your microphone and the call audio as separate tracks, so it knows who said what. Recordings stay in `~/CallRecordings`.
3. **Transcribes on the Mac** with Whisper large-v3-turbo, mostly while the call is still going on, so filing starts soon after it ends and the notes are usually ready within a few minutes. The language is detected over the whole call.
4. **Claude writes and files it.** Two headless Claude Code sessions on your own login read the transcript, the delivery measurements and stills from the video. One matches the call to your calendar, classifies it and files it by your rules; the other writes the summary, coaching and follow-up draft. A notification links to the result, and you can continue the conversation with that session later.

The details of every step are in [docs/DETAILS.md](docs/DETAILS.md), and the code layout in [ARCHITECTURE.md](ARCHITECTURE.md).

## Where calls go

Each call type goes to one place, or a list of places:

| Place | What happens |
|---|---|
| `shared` | Filed in the team's Notion database. |
| `private` | Filed in your private Notion database that only you can see. |
| `ask` | After the call a notification asks **File to team** or **Keep private**. No answer within a day keeps it private. |
| `local` | Summary and feedback stay in the call's folder on this Mac. Nothing is filed anywhere. |
| *a Notion database by name* | Name it in `notionDatabases`, such as `board` or `hiring`, and those calls are filed there. Whoever that database is shared with in Notion sees them. |
| *a destination by name* | A `folder` of Markdown notes, an `apple-notes` folder or a `webhook`, named in `destinations` (below). |

Personal calls (family, friends, doctors…) are never filed, whatever the rules say. If a place isn't set up, or a rule names a place that doesn't exist (a typo), the call falls back to the more private one, never the other way.

### Not using Notion, or not only Notion

```json
"destinations": {
  "vault": { "type": "folder",  "path": "~/Documents/Obsidian/Work/Calls" },
  "notes": { "type": "apple-notes", "folder": "Calls" },
  "crm":   { "type": "webhook", "url": "https://hooks.zapier.com/hooks/catch/…" }
},
"sharing":        { "sales": ["shared", "notes", "crm"], "internal": "vault" },
"sharingDefault": "vault"
```

| Type | What happens |
|---|---|
| `folder` | One Markdown note per call, with the date, type, guest, participants and tags as front matter, then the summary, participants, subjects, action items (as checkboxes), follow-ups and coaching. Works with Obsidian (the app's **Open note** opens it there), Logseq, iA Writer, Bear's or Craft's import folders, or a Dropbox, iCloud Drive or git-synced folder. |
| `apple-notes` | One note per call in the Mac's Notes app (and through iCloud on your iPhone), in the `folder` you name (default `Calls`, made when missing; `Work/Calls` for one inside another), in Notes' default account or the `account` you name (`iCloud`, `On My Mac`). Title, date, type and participants, then the summary, action items as ☐ checkboxes, follow-ups and coaching. macOS asks once to let Call Recorder control Notes. **Open note** opens Notes. |
| `webhook` | One JSON `POST` per call to your address: Zapier, Make or n8n (and through them Google Docs, Confluence, a CRM, Slack…), or your own server. The fields are in [docs/DETAILS.md](docs/DETAILS.md#destinations-outside-notion). |

- `"include"` chooses what goes besides the participants, subjects, action items and follow-ups: `"summary"`, `"feedback"`, `"transcript"` (default: summary and feedback). Audio and video never leave the Mac.
- A list holds at most one Notion place plus any destinations. A type that goes only to destinations skips Notion, so you can use the recorder with no Notion at all.
- The recorder sends these itself, after Claude has written the notes. Claude gets no tool for them, so nothing said or shown on a call can send the notes anywhere else.
- If a destination fails (the folder's drive isn't mounted, the webhook is down), the call is still filed, and only that destination is tried again: after 20 minutes, then 40, 60 and 80, and each time the app starts. A webhook that refuses the call (a 4xx answer other than 408 or 429) isn't tried again until its settings change.
- Each note and webhook says who the call was for (`shared`, `private`, `local` or a database's name; after an `ask`, your answer), so a webhook can keep private calls out of what teammates see.

### Adding a category

Call types are yours to define. Tell Claude in **Set up with Claude…** something like *"add a board-meeting category and file those in our Board database"*, or add two lines to the settings file:

```json
"callTypes":       { "board_meeting": "meeting or call with the company's board of directors", ... },
"notionDatabases": { "board": "https://www.notion.so/<the board database>" },
"sharing":         { "board_meeting": "board", ... }
```

The description is what Claude uses to recognise the call, so write it the way you'd explain it to a colleague.

About once a week Claude also looks at the titles and one-line descriptions of the calls filed in the last two months. When at least three are a kind of call with no type of its own, Settings suggests one, with **Add** and **Dismiss**. Nothing changes until you click Add, and Add only adds the type: where those calls go follows `sharingDefault` until you pick a place. Claude gets no tools for this and sees nothing else (`pipeline/suggest_types.py`).

The **Call types and where they go** card (**Settings → After a call**) lists every type on one line with where it goes; click a type to edit its description, coaching or remove it, or add a type, without Claude. It shows the place a type really goes to: a type sent to a database that isn't set up says where its calls go for now. Places are the ones you have set up; for a new database, or several places for one type, use **Change with Claude…** (`pipeline/calltypes.py`).

## Set up by talking to Claude

Right after install, Claude starts on this by itself in the background (`setup-with-claude.sh --auto`): from your Notion, your calendar and `~/.claude/CLAUDE.md` it fills in what you do, your call types, coaching and languages, and a notification says what it set. It also turns on the brief's Notion and email lookups when those connectors are connected, and picks where follow-up emails open. It never chooses where calls are filed and creates nothing in Notion: that waits for you. It runs once, while nothing is set up yet.

Which lookup tools the brief may use is never Claude's choice. The recorder itself (`pipeline/discover_tools.py`) lists the tools in your other connectors and turns on the read-only ones whose names say they are about people, companies, deals, conversations or meetings, at most 10 a connector and 30 in all. It does that at this first setup, whose notification names them, and again with the setup check (on the first run, when Settings opens, and when the window opens more than ten minutes after the last check; at most once an hour), so a connector you add later joins the brief the same way. Each connector has its off switch in **Settings → Before a call → Other sources**; one turned off stays off. Tools that may cost money (a paid data service, or an unknown server that only looks people and companies up) wait for **Use**; tools for sign-ins, bank, payment or payroll records, or health records are never offered or turned on.

**Set up with Claude…** in **Settings → After a call** (**Change with Claude…** once it is set up) opens a Claude Code session that asks about your work and writes the settings for you: what your calls are about, your call types and which get coaching, where each type goes, your team's Notion database (and a private one it can create), destinations outside Notion, and the language of your calls and notes. For a single change, run `scripts/setup-with-claude.sh "add a hiring category, kept on this Mac"`. Claude edits a private copy of the settings; when the session ends, every change except a few wording and timing keys (`aboutUs`, call type descriptions, shortcuts, card timings) is shown in full and taken only after you answer y (`pipeline/setup_review.py`). If the window closes first, those changes wait in `config.pending.json` and the next setup run asks about them.

It reads your Notion, your calendar and your `CLAUDE.md`; anything beyond that needs your OK on screen. It can edit only the settings file, create your private database (after you OK it) and run the settings check; it can't read the update key, the app's signing keychain or your voice key. **Settings → After a call** lists what Claude set, with **Change with Claude…**, and you can always edit the settings by hand (**Settings → AI and updates → Edit settings file…**).

### Using OpenAI (Codex) instead of Claude

Everything works the same way with [Codex](https://developers.openai.com/codex), OpenAI's command line agent, signed in with your ChatGPT account (or an API key). Call Recorder uses whichever of the two is installed; with both, the first run and the **Settings** page ask which one (`"aiProvider": "claude"` or `"openai"` in the settings). Optional: `openaiModel` (and `openaiFastModel` for the live keys, `openaiFilingModel` for filing in Notion) pick the model; by default Codex's own.

The same limits apply as with Claude. Codex's own shell, web search and plugins are turned off for every session, and so are your ChatGPT apps except the ones a session is given (below); files are read and written through Call Recorder's own small tool server with the same rules (`pipeline/callrec_mcp.py`), a web search runs only after the same check and in a separate session that sees nothing but the query, and Notion writes go through the same guard. `pipeline/codex_shim.py` explains how. Codex still loads your own global instructions, hooks and skills from `~/.codex` (as Claude Code loads your `~/.claude/CLAUDE.md`), so keep anything there that should not shape call notes out of it.

Connections are Codex MCP servers instead of claude.ai connectors: **Connect…** in Settings adds Notion's server (`https://mcp.notion.com/mcp`) and signs in. For Gmail and Google Calendar, the easy way is ChatGPT's own apps: signed in to Codex with ChatGPT, connect Gmail and Google Calendar at chatgpt.com → Settings → Apps and Call Recorder uses them as they are (the brief's email history, your email style, Gmail drafts, the calendar for the Join card). Google's own servers work too but need a free OAuth client of your own first ([Google's steps](https://developers.google.com/workspace/guides/configure-mcp-servers)); Connect walks you through it and asks only for read access, so Gmail drafts go through the ChatGPT Gmail app whenever you have it. Calendar is optional either way: the app reads invites from the Mac's Calendar too. Other tools (a CRM) can be ChatGPT apps too, found and offered for the brief like Claude's connectors and named `mcp__codex_apps_<app>__<tool>`, or servers added with `codex mcp add`, named `mcp__<server>__<tool>`, in `extraTools` or `briefTools`. A session gets only the apps it uses; Codex turns an app on whole, so every tool of it that the session wasn't given is refused, and so is anything the app marks destructive.

Only one thing stays Claude-only: opening LinkedIn profiles in your Chrome for the brief (`briefLinkedIn`) needs the Claude in Chrome extension.


### Using a local model

Codex can run the notes on a model on your own Mac instead of OpenAI's: [Ollama](https://ollama.com) (0.13.3 or newer) or [LM Studio](https://lmstudio.ai) (0.3.29 or newer), or any server that speaks OpenAI's Responses API. Install Codex (no ChatGPT sign-in needed), pull a model, then set it in **Settings → AI → Local model** (`"localModel": "gpt-oss:20b"`, the name as the server lists it, `"localServer": "ollama"`, `"lmstudio"` or the server's `http://` address, and `"localVision": true` only if the model can see images). **Check everything** says whether the server answers and has the model. Every session keeps the same guards; only the model changes.

What you give up:

- **Quality depends on the model.** Filing to Notion takes many tool calls in a row, and small models (under about 20B) often get it wrong or stop halfway. gpt-oss-20b, Qwen3-30B or bigger is the realistic floor; filing to a folder or Obsidian is the safest.
- **No web search** (it is OpenAI's own tool), so guests' roles aren't looked up.
- **No ChatGPT apps.** The brief's email history, Gmail drafts and the calendar read need a Gmail or Google Calendar server added to Codex itself (`codex mcp add`).
- **No screenshots** unless `localVision` is on: a text-only model is told to go on without them, and no key screenshots are kept with the notes.
- **Slower.** A long call needs 64k or more of context and can take many minutes on a laptop; the live answers and the brief at the start of a call may run out of time.
- **A server that isn't on this Mac** (an `http://` address elsewhere) gets the call's text; **Check everything** says so. A `localServer` that isn't an address stops the calls rather than sending them to OpenAI.

### Connections

Settings lists everything Call Recorder can connect to, each in the part of a call it is for (**Before a call**, **After a call**, **AI and updates**), and shows for each one whether it is connected (green), not connected (grey) or set up but not working (red). **Connect…** or **Change…** opens Set up with Claude about just that integration (`setup-with-claude.sh --connect <id>`); a claude.ai connector opens claude.ai's connector settings. **Connect something else…** asks Claude whether, and how, Call Recorder can use any other tool. The list is `pipeline/integrations.py`: see [CONTRIBUTING.md](CONTRIBUTING.md#adding-an-integration) to add one.

## Using it

The menu bar icon (a phone with a sound wave) shows the status; while recording it's a red ● with a REC timer, and a small red REC badge sits in the top-right corner (kept out of screen shares where the sharing app honours it; click it for the menu, drag it aside, or turn it off at **REC badge** in **Settings → Recording**; it hides by itself while Zoom, Meet in Chrome, Edge, Arc, Brave or Firefox, Teams, Webex or Slack shares your screen; Meet in Safari isn't detected, and detection uses the Screen Recording permission the app already has). **⌃⌥R** opens its menu at the pointer, handy when the notch hides menu bar icons. Open the window any time from Spotlight or **Open Call Recorder…** (⌘,) in the menu.

- **⌃E** explains the last 30 seconds; **⌃S** summarizes the last minute. Press either again within 15 seconds to go twice as far back (up to 16 minutes). Change keys with `shortcuts`, or ask Claude to.
- **Join card**: shows a minute before a calendar meeting with a link and closes after 3 minutes (`joinPopupSeconds`); turn it off or add a calendar's iCal link at **Join card** in **Settings → Before a call**.
- **Brief**: shows when a call starts recording, for 4 minutes (`briefSeconds`). Who the call is with comes from the calendar event going on now or the contact of a WhatsApp or FaceTime call; when neither says, there is no card. macOS is asked to leave it out of screen sharing, but not every app honours that, so mind it when you share your whole screen.
- **Ready card**: when a call's notes are ready, a card offers **Review**, **Notion** and the follow-up email; it closes after a minute (`readyPopupSeconds`; 0 turns it off, and a notification says it instead). It is the one signal after a call: the "Filed" notification goes quietly into Notification Center, without a banner. If the card closes by itself and you never touched it, that notification is shown as a normal one, so you see it when you are back.
- **Follow-up email**: never opens by itself. **Follow-up** on the ready card opens the draft for you to check and send, and so do a call's **Follow-up** button on Home, its submenu under **Recent calls** in the menu, and the review page's Notes tab. Pick where it opens at **Follow-up email** in **Settings → After a call**.
- **Next call**: Home and the menu show your next meeting with someone else on the invite (from the Mac's Calendar or the Google Calendar connector, while the Join card or the brief is on): when, who, **Join**, and **View brief** once its brief is written.
- **Stop recording**, **Record now**, or **Pause auto-recording** for an hour, three hours, until tomorrow, or until you resume.
- **Recent calls**: ✓ filed, ? waiting for your "file to team?" answer, ✗ failed. On Home, click a call to watch it with the transcript; its **…** menu opens it in Notion, as a note or in Finder, and changes its type. A failed one, or one that is retrying, has *Try filing again*.
- **Suggest a feature…** (in the menu, and **Settings → AI and updates**): say in plain words what you'd like; **Write it up with Claude** (or Codex) turns it into a clear request, which you edit, then **Open on GitHub** fills in a new issue for you to post. **See others' ideas** opens the project's Ideas, where you vote with a 👍 instead of asking twice. **Build it myself…** has your own Claude Code or Codex build the idea in Terminal, in a fresh copy of the project: it writes the code, runs the tests and reviews its own change for bugs, sandboxed away from your recordings and settings. You see the whole change, and a check flags anything personal in it (emails, phone numbers, names, keys); only your typed yes forks the project and opens a draft pull request from your GitHub account (needs `git` and GitHub's `gh`, signed in). **Report a bug…** works the same way for something that goes wrong: write it up and post it, or **Fix it myself**, where your AI reads copies of this Mac's logs (the app's logs and the latest calls' `pipeline.log`, never a recording or transcript; deleted when it's done), finds the cause, fixes it with a test and reviews the fix, and any line copied from your logs into the change is flagged before you send it. What you build there never reaches your own app: updates still come only from signed releases.
- Problems such as a missing permission or Claude being signed out show at the top of the menu, each with the one click that fixes it. To keep notifications on screen until you close them, choose **Alerts** for Call Recorder (**Settings → Choose Alerts…**).

## Updates

The Mac checks the repo every 3 hours and installs a new version only while no call is being recorded or filed. It installs **only releases signed by the maintainers' keys**, which are pinned on your Mac at install and never changed by an update, so a compromised GitHub account alone can't push code to your Mac. After an update it shows **What's new**, which stays in its window. Turn automatic updates off in **Settings → AI and updates** (then only **Check now** installs a new version), or remove the updater with `scripts/install.sh --no-auto-update`. How releases are signed, and how a signing key is changed, is in [SECURITY.md](SECURITY.md).

## Privacy and security

- Audio and video stay on your Mac. The transcript, stills from the video and the notes go to Anthropic (Claude), or to OpenAI when you use Codex, and to Notion when a call is filed, and the notes to any other destination you set (a folder, a webhook). Calls set to `local` and personal calls are still read by Claude to write their notes, but are never filed anywhere.
- The brief sends the names and email addresses of the people on the invite to the AI and to every lookup that is on: the web search, your Notion and Gmail when connected, and the read-only tools found in your other connectors, which are turned on by themselves (off switches in **Settings → Before a call → Other sources**; tools that may cost money wait for **Use**, and tools for sign-ins, bank, payment or payroll records, or health records are never offered or turned on). What those lookups return goes to the AI and is shown only on your screen. What a connected tool returns is someone else's text: the session that reads it can only look things up, and the brief is written from it as data.
- About once a week, while follow-up drafts and the brief's email lookup are on, the AI reads up to 20 of your sent email threads to learn your style; only a short description is kept, on this Mac (`followUpLearnStyle`). The whole list of what leaves the Mac is under [Why you can trust it](#why-you-can-trust-it).
- The filing session can't be talked into anything by a guest. The tools it may use are fixed by the app, not by the model or the settings: it can read and write files only in that call's folder, read your calendar, and read and write pages in Notion. It can't run commands, browse the web, send messages or delete anything, except its own duplicate page when two Macs race to file the same call. A second session that writes the summary and coaching at the same time has even less: it can read that call's folder and write only into its `analysis/` subfolder, with no Notion, calendar or any other connector. Its only way out is the guarded web search for guests' roles (`webLookup`).
- Your voice print (192 numbers, made on your Mac from your own mic in calls on two days that agree, and shared only after it has recognised you on three more days; or from a recording with `pipeline/speakers.py enroll <name> <file>` if you prefer) goes only on pages filed in the team's Notion database, so teammates' recorders can name you. Whoever can open that database can read it; it can't be turned back into audio. Each print is signed with a key that never leaves your Mac, and a teammate's Mac keeps a name bound to the key it first saw, so nobody can swap in someone else's voice. Prints are read only from pages in the team database, by the recorder itself, never from what a guest shows or says. A teammate's print is forgotten 60 days after their last page. Voices this Mac learns from your calls (people named in two calls) never leave it. `"shareVoicePrint": false` keeps yours on your Mac. **Forget** on an automatic print of your voice deletes it from this Mac for good: your voice is not learned from calls again unless you record a sample (`speakers.py enroll`), and copies already on filed team pages stay there. **Watch with transcript** is a page in the call's folder that plays the local files; nothing is uploaded.
- The update channel is signed (see above), and the app is signed with a key that is created on your Mac. What that does and doesn't protect against is in [SECURITY.md](SECURITY.md).
- Follow-up emails and briefs are never sent anywhere by the app. A follow-up opens as a draft that you send yourself, only to addresses from the invite or your Contacts card, never one that was only said on the call. A brief is shown on your screen and kept in the support folder, never filed.

## Settings reference

`~/Library/Application Support/CallRecorder/config.json`. You rarely need to edit it: Set up with Claude and the Settings page cover most of it. Open the full list:

<details>
<summary><b>All settings</b></summary>

| Key | What it does |
|---|---|
| `ownerName` | Your first name: labels your microphone, and is who the coaching is for. |
| `aboutUs` | A few sentences on what you do and what your calls are about. |
| `callTypes` | Your call types: name → one-line description. |
| `feedbackCallTypes`, `feedbackHeading` | Which types get coaching (`[]` for none), and the section's title. |
| `sharing`, `sharingDefault` | Call type → `shared` / `private` / `ask` / `local`, a name from `notionDatabases` or `destinations`, or a list (one Notion place plus destinations). When left out: sales and internal calls `shared`, investor `private`, partner and other business `private`, and `sharingDefault` `private`. |
| `destinations` | Places outside Notion by name: a `folder` of Markdown notes, `apple-notes` or a `webhook` (see *Not using Notion*). |
| `notionDatabases` | More Notion databases by name (name → link), for categories with their own audience. |
| `notionCallsURL` | The team's Notion database. |
| `privateNotionURL` | Your private Notion database. |
| `callLanguage` | `auto`, or a code such as `he` or `en` to force one language. |
| `outputLanguage` | `English`, `Hebrew`, … or `match` to write each call's notes in its own language. |
| `callApps`, `askApps`, `ignoredApps`, `browserMeetingTitles`, `browserMeetingURLs` | What counts as a call: recorded by itself, recorded after asking (WhatsApp by default), or never (FaceTime by default). |
| `recordAskedCallsFromStart` | Off by default. On: a call that asks first is held in memory (never on disk, at most the last 5 minutes) from the moment it is noticed, and Record adds it to the front; Skip or no answer throws it away. The other person isn't told; some places require everyone's consent. |
| `callWindowTitles` | For apps whose call has a window of its own: pieces of that window's title (bundle id → list). Only that window is filmed. WhatsApp and Zoom by default. |
| `recordScreen`, `minimumCallSeconds`, `deleteVideoAfterDays` | Video on/off, shortest call kept, video retention. |
| `keyFrames` | On by default. The few frames of the screen recording with important information (slides, demos, dashboards, charts, documents; never just faces), up to 20 a call, saved with the notes: an **On screen** section on the Notion page and in local notes, a `screens` list in webhooks, and marked in the summary and transcript. Also a switch in Settings → Recording. |
| `autoUpdate` | On by default. New signed releases install by themselves (checked every 3 hours, only while no call is recording or filing). `false`: nothing is installed until you click **Check now**. Also a switch in Settings → AI and updates. |
| `shareVoicePrint`, `voicePrints` | Share your voice print with teammates through the team database (default on); add a print by hand (rarely needed). |
| `shortcuts` | Keys for `explain`, `summarize` and `menu`, e.g. `{"explain": "ctrl+E", "summarize": "ctrl+S", "menu": "ctrl+opt+R"}`. Also `"⌃⌥E"`, `"cmd+shift+1"` or `"F5"`; `""` turns one off. A letter or digit needs ctrl, opt or cmd. |
| `readyPopupSeconds` | How long the "ready to review" card stays when a call is filed (default 60; 0 for none). |
| `calendarLinks` | Secret iCal (ICS) addresses of calendars that aren't in macOS Calendar, for the Join card; read every 10 minutes by this Mac only. They sit in `config.json`, which Set up with Claude and the Connect buttons show to Claude (or Codex). Easiest from **Settings → Before a call → Join card**. |
| `calendarConnector` | When the Mac's Calendar app doesn't have that Google account or its meetings (even when it has other meetings), or there is no calendar access, and no calendar link is read, the Join card and the brief read your Google Calendar through your claude.ai Google Calendar connector: about every 15 minutes near a meeting, less often otherwise, never while you're away. One read finds out whether the Mac's Calendar already has it; when it does, it isn't read, only checked again once a week (the same account) or after 6 hours to a day (the same meetings). Each read is a short Claude session that can only list events, and sends the next 12 hours of your calendar to Claude. Default on; `false` stops it and deletes the last read. With Codex it reads through your ChatGPT Google Calendar app or Google's own server, and the events go to OpenAI. |
| `joinPopup`, `joinPopupMinutesBefore`, `joinPopupSeconds` | The Join card before calendar meetings with a Meet, Zoom, Teams, Webex or Whereby link (default on; also a switch in Settings), how many minutes before the start it shows (default 1), and after how many seconds it closes itself (default 180; 0 turns the card off). |
| `brief`, `briefSeconds` | The brief when a call starts (default on; also a switch in Settings), and after how many seconds it closes itself (default 240; 0 turns it off). Its web search of each guest's role follows `webLookup`. |
| `vocabulary`, `transcriptionHints` | Words transcription should spell right (product names, jargon), given to it after the call's people's names, which it gets from the invite and Contacts card; `transcriptionHints: false` gives it none (default on). Both are in **Settings → Recording**. |
| `briefNotion`, `briefEmail` | Let the brief search your Notion (pages about the guest) and your Gmail (recent threads with them), read-only. Off until set, but the first setup turns each on when its connector is connected; switches in **Settings → Before a call**. |
| `briefLinkedIn` | Let the brief look each guest up on LinkedIn in your signed-in Chrome (Claude in Chrome): one people search and one profile a guest, read only, never a click or message (default off; needs `webLookup` and Claude Code). The guest may see that you viewed their profile, and the tab opens in your real Chrome, so it is never used while a call is recorded: only for a brief written ahead between calls. A guest's page text is kept for 7 days and reused instead of opening LinkedIn again. Switched in **Settings → Before a call**. |
| `rememberEarlierCalls` | Give the notes and coaching what your earlier calls on this Mac say (a **Since last time** line, open items, your progress), only from earlier calls that went where this call's notes can go (default on; `false` turns it off; also a switch in **Settings → After a call**). |
| `teammates` | Names or emails of people on your side (co-founders, colleagues), like `["Alex Kim", "alex@yourco.com"]`. The brief is never about them when someone else is on the call. Anyone on most of your recent calls counts too, without setting it. When other Macs file into your database, a call whose invite names none of them is filed without the usual few minutes' wait for those Macs. |
| `briefTools` | Other read-only lookup tools Claude calls for the brief, such as a CRM search or your own contacts or messages archive (full MCP tool names, the same rule as `extraTools`). The recorder fills this in by itself from the tools you connected to Claude or Codex (see *Set up by talking to Claude*); a connector's switch under **Other sources** takes its tools out and keeps them out, and you can add names by hand. The people on the invite are sent to each tool listed. With a CRM, the brief adds a "Deal" line (stage, amount, next step, last activity) when it finds an open deal that is clearly theirs. What they return is shown only on your screen and kept in `briefs/` in the support folder, never on a Notion page. |
| `briefCommand`, `briefCommandSeconds` | Your own program for the brief (full path, or `["/path", "--flag"]`): it gets `{"title", "event", "meetingURL", "people": [{"name", "email", …}]}` as JSON on stdin and prints notes on stdout within `briefCommandSeconds` (default 15). For a home-grown CRM, notes folder or database. |
| `briefModel` | Model for the brief (default: `explainModel`). |
| `filingModel` | Model for the session that files a call in Notion (calendar, page, copying in the summary): `sonnet` by default, to use less of your plan. The summary and coaching are written by a second session on your account's default model. `"default"` puts filing on that model too. With Codex: low reasoning effort, and `openaiFilingModel` picks its model. |
| `briefAheadMinutes` | For a meeting in macOS Calendar with someone else on the invite, the brief is written this many minutes before it starts (default 10; 0 = only once the call starts), so it shows the moment you join. It is shown when you press **Join**, when the meeting's recording starts, or at the meeting's start if nothing is recording yet (a minute before for one with no meeting link, such as in person), once, and deleted once the meeting is over. An invite you haven't answered counts only when a teammate (`teammates`, by address) sent it. |
| `followUpOpenIn` | Where the follow-up email draft opens: `auto` (default), `mail`, `outlook`, `default` (whatever opens email links), `gmail`, `outlookWeb`, `copy` (clipboard), or `off` for no drafts. `auto` uses your default email app when you chose one, else Gmail or Outlook on the web when `followUpAccount` is such an address, else Mail; a contact with only a phone number gets WhatsApp. |
| `followUpGmailDraft` | With Gmail as the place, clicking **Follow-up** saves the draft in your Gmail Drafts through your Gmail connector (claude.ai's, or with Codex your ChatGPT Gmail app; formatted, right to left where it should be, with your signature) and opens it. Nothing is made before you click. A Gmail connector with read-only access can't make drafts: then, and with `false` opens a plain compose link instead (default on). |
| `followUpAccount` | Your own email address: picks the Gmail or Outlook account in the browser. Never a recipient. |
| `followUpCallTypes`, `followUpStyle` | Which call types get a draft (default all but personal); your own wishes for the emails in a sentence (tone, length, how you sign). |
| `followUpLearnStyle` | With `briefEmail` on, learn how you write from your own sent mail about once a week, so drafts sound like you (default on; `false` turns it off). Only a short description is kept; see or edit it under **Follow-up email** in **Settings → After a call**, and forget it in **What it has learned**. |
| `extraTools` | Optional read-only lookup tools (for example a CRM search, or a contacts archive that holds your LinkedIn connections) the filing session uses to add each guest's professional background (role, company, earlier roles, with source and date) to the page and summary. Only a confident match is used, and never message content or private notes. |
| `linkedinConnections` | Path of `Connections.csv` from your own LinkedIn data export (or the unzipped folder). A guest who is one of your connections gets their role and company from it. Only the rows matching a call's guests are given to Claude, without email addresses. |
| `feedbackRepo` | The GitHub repo (`owner/name`) **Suggest a feature** sends ideas and pull requests to. By default the repo this Mac takes its updates from. |
| `webLookup` | Web-search each guest's name and company for their role and background (default on). Each query is rebuilt by the recorder from the attendees' names, companies and email domains, at most 12 words. |

</details>

Check a settings file with `~/Library/Application\ Support/CallRecorder/venv/bin/python pipeline/cfg.py check`. More detail on how each part works is in [docs/DETAILS.md](docs/DETAILS.md).

## Built on

Nothing below is shipped in this repo: the installer gets the packages from PyPI and the models from Hugging Face.

| Part | Licence |
|---|---|
| [mlx-whisper](https://github.com/ml-explore/mlx-examples/tree/main/whisper), with OpenAI's Whisper large-v3-turbo weights (`mlx-community/whisper-large-v3-turbo`) | MIT |
| [Silero VAD](https://github.com/snakers4/silero-vad) | MIT |
| [SpeechBrain](https://speechbrain.github.io) and its ECAPA speaker model (`speechbrain/spkrec-ecapa-voxceleb`) | Apache-2.0 |
| PyTorch and torchaudio | BSD-style |
| [PyAV](https://github.com/PyAV-Org/PyAV) (its wheels bundle FFmpeg, LGPL) | BSD-3-Clause |
| Pillow | MIT-CMU |
| NumPy | BSD-3-Clause |
| cryptography | Apache-2.0 or BSD-3-Clause |
| huggingface_hub | Apache-2.0 |

## License

[Apache License 2.0](LICENSE); see also [NOTICE](NOTICE). Contributions are welcome under the same license; see [CONTRIBUTING.md](CONTRIBUTING.md). Report security problems privately, as [SECURITY.md](SECURITY.md) describes.

## Uninstall

```bash
~/Documents/recall/scripts/uninstall.sh            # add --dry-run to see what it would remove
```

It removes the app, both LaunchAgents, `~/Library/Application Support/CallRecorder` (settings, Whisper, the update copy and key, the app's signing keychain, your voice key) and the logs. It asks before deleting your recordings in `~/CallRecordings`, and keeps them unless you type `delete`; even then it deletes only the call folders Call Recorder made, and anything else in that folder stays. Claude Code keeps its own record of each session that filed a call, with the transcript it read, in `~/.claude/projects`: the uninstaller lists those folders and asks before deleting them too (Codex keeps none). It prints the commands that reset the macOS permissions and the app's preferences (`tccutil reset All org.callrecorder.app; defaults delete org.callrecorder.app`) and that delete the Whisper model from Hugging Face's shared cache (`~/.cache/huggingface`, about 1.5 GB) instead of running them.
