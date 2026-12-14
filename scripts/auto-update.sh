#!/bin/bash
# Keep Call Recorder up to date from its GitHub repo (install.sh sets this up unless --no-auto-update).
# Runs from its own LaunchAgent at login and every 3 hours. It updates only when:
#   - origin/main has a newer commit carrying a release/* tag signed by a key pinned on this Mac
#     at install time (scripts/sign-release.sh makes one); never a rewritten history, never backwards
#     (also not while moving to another repo: see FLOOR below),
#     and never unsigned code (no pinned keys: it stops, unless updater/allow-unsigned exists),
#   - the app is idle: not recording and not filing a call (it checks again just before installing),
#   - automatic updates are on (autoUpdate, default on), or the owner clicked Check now (callrec_should_check),
# then reinstalls with the same owner, signing identity and permissions. Log: ~/Library/Logs/CallRecorder/update.log
# Which tag to take is decided by select_release_target in updater-lib.sh (tested by test/updater/run.sh).
set -uo pipefail
umask 077
SUPPORT="$HOME/Library/Application Support/CallRecorder"
SRC="$SUPPORT/src"
U="$SUPPORT/updater"
LOG="$HOME/Library/Logs/CallRecorder/update.log"
export PATH="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=updater-lib.sh
. "$HERE/updater-lib.sh" || exit 1
# Only answers whether the app is idle (exit 0) or recording or filing a call (exit 1). Nothing in this
# repo calls it now (install.sh uses callrec_idle itself); kept because CONTRIBUTING.md promises it.
[ "${1:-}" = "--idle" ] && { callrec_idle "$SUPPORT"; exit $?; }

# Which LaunchAgent started this run (launchd sets XPC_SERVICE_NAME), kept in a name of our own:
# macOS can hand a child process XPC_SERVICE_NAME=0 instead, and the copy below is such a child.
export CALLREC_AGENT="${CALLREC_AGENT:-${XPC_SERVICE_NAME:-}}"

# git replaces this very file when it pulls an update, and bash reads scripts as it goes: run from a copy.
if [ "${CALLREC_UPDATER_COPY:-}" != 1 ]; then
  # (copied under another name and renamed: another run may be reading the copy right now)
  mkdir -p "$U" && cp "$0" "$U/auto-update.run.$$" && cp "$HERE/updater-lib.sh" "$U/updater-lib.sh.$$" \
    && mv -f "$U/updater-lib.sh.$$" "$U/updater-lib.sh" && mv -f "$U/auto-update.run.$$" "$U/auto-update.run" \
    || { rm -f "$U/auto-update.run.$$" "$U/updater-lib.sh.$$"; exit 1; }
  CALLREC_UPDATER_COPY=1 exec /bin/bash "$U/auto-update.run" "$@"
fi
exec >>"$LOG" 2>&1
# One run at a time (the 3-hourly timer, "Check for updates now" and a manual install.sh can overlap).
LOCK="$U/lock"
callrec_lock "$LOCK" || { echo "$(date '+%F %T') another update or install is running (pid $(cat "$LOCK/pid" 2>/dev/null || echo unknown)); trying again later"; exit 0; }
trap 'callrec_unlock "$LOCK"' EXIT
# Two of 1 MB at most: past that the log moves to update.log.1 (the one before goes). Under the lock,
# so no other run is writing to it; this run goes on in the new file.
if [ "$(stat -f %z "$LOG" 2>/dev/null || echo 0)" -gt 1000000 ]; then mv -f "$LOG" "$LOG.1"; exec >>"$LOG" 2>&1; fi
# The app's id changed once, and with it this updater's LaunchAgent: the old agent, which ran the
# update that brought the new one, is removed here, by the next run of either. A run the old agent
# started ends with that: the new agent does the checking from now on.
callrec_retire_old_updaters
if [ $? = 10 ]; then
  callrec_unlock "$LOCK"; trap - EXIT
  launchctl bootout "gui/$(id -u)/$CALLREC_AGENT" 2>/dev/null
  exit 0
fi
# Its owner quit Call Recorder from the menu: don't bring it back with an update (it starts at the next login).
if [ -f "$SUPPORT/user-quit" ] && ! pgrep -xq CallRecorder; then echo "$(date '+%F %T') Call Recorder was quit; not updating until it runs again"; exit 0; fi
KEY="$U/deploy_key"
if [ -f "$KEY" ]; then
  # (a stalled connection gives up instead of holding the lock)
  export GIT_SSH_COMMAND="ssh -F /dev/null -i '$KEY' -o IdentitiesOnly=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile='$U/known_hosts' -o BatchMode=yes -o ConnectTimeout=30 -o ServerAliveInterval=15 -o ServerAliveCountMax=4"
fi
export GIT_TERMINAL_PROMPT=0

cd "$SRC" 2>/dev/null || { echo "$(date '+%F %T') no source copy at $SRC"; exit 1; }
SIGNERS="$U/allowed_signers"   # pinned at install time; never taken from a fetch
PENDING="$U/pending"           # a fetched version waiting for the app to be idle
MOVED="$U/moved-from"          # the release that moved this Mac to a new repo, until it updates from there
FLOOR="$U/moved-floor"         # that release's tag name: while moving, only releases named later count
PENDING_TAG="$U/pending-release"  # "<release tag> <its tagger date>" of PENDING, noted when it is fetched
RELEASE="$U/installed-release" # "<commit> <release tag>" of the release last installed by this updater
INSTALLED="$(head -1 "$SUPPORT/version" 2>/dev/null | cut -d' ' -f1)"
# A release can move its Macs to another repo (scripts/update-source; see callrec_update_source).
# The new repo's history is its own, so the first release from it is taken without the
# fast-forward rule, still only when it is signed by a pinned key and named later than the release
# that asked for the move. Only once that release is installed, not just fetched: a Mac whose
# install waits for a call to end (or failed) would otherwise be left on a build that is on no
# path to the new repo's releases, and never update again.
NEWSRC=""; [ "$INSTALLED" = "$(git rev-parse HEAD)" ] && NEWSRC="$(callrec_update_source "$SRC")"
# The floor: the release installed here (noted at install, as its tag may be deleted upstream and
# pruned since), or the newest signed release this commit is or comes after, whichever is later.
# With neither, the Mac doesn't move: any old signed release in the new repo would count.
MOVEFLOOR=""
if [ -n "$NEWSRC" ]; then
  MOVEFLOOR="$(newest_release_in "$SRC" "$SIGNERS" HEAD)"
  r="$(cat "$RELEASE" 2>/dev/null || true)"
  [ "${r%% *}" = "$INSTALLED" ] && [[ "${r#* }" =~ $CALLREC_TAG_RE ]] && [[ "${r#* }" > "$MOVEFLOOR" ]] && MOVEFLOOR="${r#* }"
  if [ -z "$MOVEFLOOR" ] && signers_ok "$SIGNERS"; then
    echo "$(date '+%F %T') not moving to $NEWSRC: no signed release found for the installed build ${INSTALLED:0:7}, so older releases there could not be told apart; staying with $(git remote get-url origin)"
    NEWSRC=""
  fi
fi
if [ -n "$NEWSRC" ]; then
  echo "$(date '+%F %T') release $(git rev-parse --short HEAD) moves updates to $NEWSRC${MOVEFLOOR:+ (only releases named after $MOVEFLOOR count)}"
  echo "$MOVEFLOOR" > "$FLOOR" && git rev-parse HEAD > "$MOVED" && git remote set-url origin "$NEWSRC" \
    || { echo "$(date '+%F %T') could not move to $NEWSRC"; exit 1; }
  # The old repo's release tags mean nothing in the new one.
  git tag -l 'release/*' | xargs git tag -d >/dev/null 2>&1 || true
fi
MOVING=0; [ -f "$MOVED" ] && [ "$(cat "$MOVED")" = "$(git rev-parse HEAD)" ] && MOVING=1

# take_release: fetch-free. Chooses the release to update to from what was just fetched and moves
# this copy there (writing PENDING), or exits.
take_release() {
  local HEAD TARGET rc BASE f r
  HEAD="$(git rev-parse HEAD)"
  if ! signers_ok "$SIGNERS" && [ -f "$U/allow-unsigned" ]; then
    # Opted out of signed releases by hand (touch updater/allow-unsigned): follow origin/main.
    [ -f "$U/unsigned-noted" ] || { echo "$(date '+%F %T') no pinned release signers and allow-unsigned is set: following origin/main unsigned"; : > "$U/unsigned-noted"; }
    TARGET="$(git rev-parse refs/remotes/origin/main)"
    if [ $MOVING = 0 ] && ! git merge-base --is-ancestor HEAD "$TARGET"; then
      echo "$(date '+%F %T') origin/main ($TARGET) does not fast-forward from $HEAD; not updating"; exit 1
    fi
  else
    # Signed releases only (see select_release_target). An unsigned main, however new, is ignored.
    if [ $MOVING = 1 ]; then BASE=none; else BASE=HEAD; fi
    TARGET="$(select_release_target "$SRC" "$SIGNERS" "$BASE" "$([ $MOVING = 1 ] && cat "$FLOOR" 2>/dev/null)")"; rc=$?
    [ $rc = 2 ] && { echo "$(date '+%F %T') not updating: no release signers are pinned on this Mac (reinstall with scripts/install.sh to pin them)"; exit 1; }
    [ $rc = 0 ] && [ $MOVING = 1 ] && [ -z "$TARGET" ] && { echo "$(date '+%F %T') no signed release at $(git remote get-url origin) yet; staying on ${HEAD:0:7}"; exit 0; }
    [ $rc = 0 ] && [ -n "$TARGET" ] || { echo "$(date '+%F %T') not updating: could not choose a release"; exit 1; }
  fi
  [ "$HEAD" = "$TARGET" ] && return 0
  # A broken script would stop updates for good: check the new ones parse (with the bash they run under).
  for f in scripts/auto-update.sh scripts/install.sh scripts/updater-lib.sh; do
    git show "$TARGET:$f" 2>/dev/null | /bin/bash -n || { echo "$(date '+%F %T') $f in $TARGET is missing or does not parse; not updating"; exit 1; }
  done
  if [ $MOVING = 1 ]; then
    git checkout -q -B main "$TARGET" || { echo "$(date '+%F %T') checkout of $TARGET failed"; exit 1; }
  else
    git merge -q --ff-only "$TARGET" || { echo "$(date '+%F %T') merge failed"; exit 1; }
  fi
  # The release's tag, with its date read now that it has just been verified: a later fetch may
  # replace the tag (an unsigned one could carry any date) or prune it.
  r="$(release_tag_at "$SRC" "$SIGNERS" "$TARGET")"
  [ -n "$r" ] && r="$r $(git for-each-ref --format='%(taggerdate:unix)' "refs/tags/$r" 2>/dev/null)"
  echo "$r" > "$PENDING_TAG"
  echo "$TARGET" > "$PENDING"
  echo "$(date '+%F %T') fetched $TARGET: $(git log -1 --format=%s)"
}
# --prune: release tags deleted upstream (junk someone pushed) are not kept and checked again every run.
# Times out on a stalled https connection. Offline, an update fetched earlier is still installed.
# (The branch by its full name: a tag someone pushed named "main" would make "main" mean two things.)
if ! callrec_should_check "$SUPPORT"; then
  # Automatic updates are off. A version Check now fetched while a call was on still installs once idle.
  [ -f "$PENDING" ] || { echo "$(date '+%F %T') automatic updates are off; not checking (Check now in Settings still does)"; exit 0; }
  echo "$(date '+%F %T') automatic updates are off; $(cut -c1-7 "$PENDING") was fetched by Check now and installs once the app is idle"
elif git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=60 \
     fetch -q --force --prune origin '+refs/heads/main:refs/remotes/origin/main' '+refs/tags/release/*:refs/tags/release/*'; then
  take_release
else
  echo "$(date '+%F %T') fetch failed"
  [ -f "$PENDING" ] || exit 1
fi
# Install only what this updater fetched (a build installed by hand from another checkout is left alone).
[ -f "$PENDING" ] || exit 0
NEW="$(git rev-parse HEAD)"
[ "$INSTALLED" = "$NEW" ] && { rm -f "$PENDING" "$PENDING_TAG"; exit 0; }
# Only forward: never replace a newer build (installed by hand from a later commit) with an older
# release, and leave a build from a commit this copy doesn't know alone.
# After a move the installed build is the release that asked for it, from the old repo's history.
if [ -n "$INSTALLED" ] && [ "$INSTALLED" != "$(cat "$MOVED" 2>/dev/null)" ] \
   && ! git merge-base --is-ancestor "$INSTALLED" "$NEW" 2>/dev/null; then
  # A build from a commit that was never pushed (installed by hand) is unknown here: it gives way
  # to a release made after it was installed, so a Mac can't stay on it forever. So does one from
  # another history (installed by hand from a clone of the repo this Mac moved away from: its
  # commit can still be here, kept by the reflog, but nothing in this repo comes after it).
  # When the release was made is its tag's date (signed with it; a commit can be older than its
  # release), as noted when the tag was verified at fetch time; a fetch since may have replaced or
  # pruned the tag. A note without a date (written by an older updater) has the tag checked again;
  # with neither, the commit's time.
  r=""; t=""; read -r r t 2>/dev/null < "$PENDING_TAG" || true
  [[ "$t" =~ ^[0-9]+$ ]] || { t=""; [[ "$r" =~ $CALLREC_TAG_RE ]] && verify_release_tag "$SRC" "$SIGNERS" "$r" \
    && t="$(git for-each-ref --format='%(taggerdate:unix)' "refs/tags/$r" 2>/dev/null)"; }
  [[ "$t" =~ ^[0-9]+$ ]] || t="$(git log -1 --format=%ct "$NEW")"
  if { ! git cat-file -e "$INSTALLED^{commit}" 2>/dev/null || [ -z "$(git merge-base "$INSTALLED" "$NEW" 2>/dev/null)" ]; } \
     && [ "$t" -gt "$(callrec_mtime "$SUPPORT/version")" ]; then
    echo "$(date '+%F %T') installed build ${INSTALLED:0:7} isn't in this repo's history; $NEW is a later release"
  else
    echo "$(date '+%F %T') installed build ${INSTALLED:0:7} is newer than or not on the path to $NEW; not replacing it"
    rm -f "$PENDING" "$PENDING_TAG"; exit 0
  fi
fi

if ! callrec_idle "$SUPPORT"; then echo "$(date '+%F %T') update $NEW waiting: the app is recording or filing a call"; exit 0; fi
echo "$(date '+%F %T') installing $NEW (was ${INSTALLED:-unknown})"
if scripts/install.sh --update; then
  # Which release this is, for the floor of a later move (see MOVEFLOOR).
  r=""; read -r r _ 2>/dev/null < "$PENDING_TAG" || true; [ -n "$r" ] || r="$(newest_release_in "$SRC" "$SIGNERS" "$NEW")"
  if [ -n "$r" ]; then echo "$NEW $r" > "$RELEASE"; else rm -f "$RELEASE"; fi
  rm -f "$PENDING" "$PENDING_TAG" "$MOVED" "$FLOOR"
  echo "$(date '+%F %T') updated to $NEW"
else
  echo "$(date '+%F %T') install failed; the previous app stays in place"
fi
