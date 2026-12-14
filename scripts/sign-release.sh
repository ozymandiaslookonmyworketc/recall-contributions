#!/bin/bash
# Release the current main to every auto-updating Mac: sign a release/<sha> tag and push it.
# Updaters install only commits with such a tag, signed by a key pinned on that Mac at install time
# (from scripts/release-signers; see SECURITY.md).
#   RELEASE_SIGNING_KEY   public key file (default: the first key in Secretive)
#   RELEASE_SIGNING_SOCK  ssh-agent socket holding it (default: Secretive's; Touch ID per signature)
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=updater-lib.sh
. scripts/updater-lib.sh
SEC="$HOME/Library/Containers/com.maxgoedjen.Secretive.SecretAgent/Data"
KEY="${RELEASE_SIGNING_KEY:-$(ls "$SEC"/PublicKeys/*.pub 2>/dev/null | head -1 || true)}"
SOCK="${RELEASE_SIGNING_SOCK:-$SEC/socket.ssh}"
[ -f "$KEY" ] || { echo "no signing key: set RELEASE_SIGNING_KEY to a public key file whose private key is in your ssh agent"; exit 1; }
grep -qF "$(awk '{print $2}' "$KEY")" scripts/release-signers || { echo "✗ $KEY is not listed in scripts/release-signers"; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "✗ uncommitted changes; commit first"; exit 1; }
# (The branch by its full name: a tag named "main" would make "main" mean two things.)
git fetch -q origin '+refs/heads/main:refs/remotes/origin/main' '+refs/tags/release/*:refs/tags/release/*'
SHA="$(git rev-parse HEAD)"
# (Pull only what you have read: whatever is on main when you sign goes to every Mac.)
[ "$SHA" = "$(git rev-parse refs/remotes/origin/main)" ] || { echo "✗ HEAD is not origin/main: push your commits, or pull and read what came in, then run this again"; exit 1; }
# The last release: the newest release tag before HEAD that is really signed, by your key or one this
# Mac pinned when you installed it (not by scripts/release-signers, which anyone who can push can
# change). Anyone who can push can also push a release/* tag of any name: counted from an unsigned
# one, the list below would leave out whatever came before it.
TRUST="$(mktemp "${TMPDIR:-/tmp}/callrec-signers.XXXXXX")" || { echo "✗ could not make a temporary file"; exit 1; }
trap 'rm -f "$TRUST"' EXIT
echo "release namespaces=\"git\" $(awk '{print $1" "$2}' "$KEY")" > "$TRUST"
PINNED="$HOME/Library/Application Support/CallRecorder/updater/allowed_signers"
if signers_ok "$PINNED"; then grep -vE '^[[:space:]]*(#|$)' "$PINNED" >> "$TRUST"; fi
LAST="$(newest_release_in . "$TRUST" HEAD)"
# What is shown is written by whoever pushed it: no terminal control characters (they could hide
# or rewrite lines), also not their 8-bit forms in UTF-8.
clean() { LC_ALL=C tr -d '\000-\010\013-\037\177' | LC_ALL=C sed "s/$(printf '\302')[$(printf '\200')-$(printf '\237')]//g"; }
# Users see whats-new/ once after the update; without a new note they get only "updated".
if [ -n "$LAST" ] && [ -z "$(git diff --diff-filter=A --name-only "$LAST" HEAD -- 'whats-new/2*.md')" ]; then
  echo "! no new note in whats-new/ since $LAST: this update shows nothing under What's new"
fi
# Everything since the last release goes out with this one, also commits someone else pushed:
# read it before signing (anyone who can push to main can put a commit there).
echo "What this release adds${LAST:+ since $LAST}:"
if [ -n "$LAST" ]; then git --no-pager log --stat --format='%n%h %an: %s' "$LAST..HEAD" | clean; else git --no-pager log --stat --format='%n%h %an: %s' -n 20 | clean; fi
echo
read -r -p "Reviewed all of it, and sign it for every Mac? [y/N] " yn || yn=""
case "$yn" in y*|Y*) ;; *) echo "Not signed."; exit 1 ;; esac
# Named by UTC, so tags made in different time zones sort in the order they were made.
TAG="release/$(date -u +%Y%m%d-%H%M)-${SHA:0:7}"
# A Mac moving to another repo takes only releases named later than the one it has (updater-lib.sh).
[ -z "$LAST" ] || [[ "$TAG" > "$LAST" ]] || { echo "✗ $TAG would not sort after $LAST; wait a minute and run this again"; exit 1; }
echo "Signing $TAG: $(git log -1 --format=%s | clean | cut -c1-80)   (touch the sensor if asked)"
SSH_AUTH_SOCK="$SOCK" git -c gpg.format=ssh -c user.signingkey="$KEY" tag -s "$TAG" -m "release $SHA" "$SHA"
# The same check every Mac's updater makes (with its own pinned copy of the signers).
verify_release_tag . scripts/release-signers "$TAG" || { git tag -d "$TAG" >/dev/null; echo "✗ the new tag does not verify"; exit 1; }
git push -q origin "refs/tags/$TAG"
echo "✓ released $TAG; Macs with auto-update install it within about 3 hours (when idle)"
