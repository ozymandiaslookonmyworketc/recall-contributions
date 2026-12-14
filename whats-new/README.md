# What's new

The app shows these notes once after an update (and keeps them under **What's new** in its window).

One file per change a user would notice, added in the same pull request as the change:

- Name: `YYYY-MM-DD-short-name.md` (the date it merges; newest shows first).
- First line: `# ` and a short title, in plain words (at most 80 characters).
- Then one or two sentences: what it does for the user and where to find it (at most 400 characters).
  `**bold**` and `` `code` `` work; nothing else.
- Core changes only: no fixes nobody would notice, no internals, no names of people.

`test/test_whats_new.py` checks every file. A fresh install marks every note as already seen.
