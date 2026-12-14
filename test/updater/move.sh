#!/bin/bash
# End-to-end test of a move between repos: runs scripts/auto-update.sh against throwaway repos in a
# temp HOME, with a stub install.sh that only records the version. A release in the old repo names a
# new one in scripts/update-source; the Mac must switch to it, wait for its first signed release,
# take it although its history is unrelated, and then follow it as usual. No network.
#   Run: test/updater/move.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# (Never on without a temp folder: HOME below would be "/home", and the tests would reach real files.)
T="$(mktemp -d "${TMPDIR:-/tmp}/callrec-move-test.XXXXXX")" && [ -n "$T" ] && [ -d "$T" ] || { echo "could not make a temp folder"; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_TERMINAL_PROMPT=0
mkdir -p "$HOME"
git config --global user.name "Test"; git config --global user.email "test@example.invalid"
git config --global init.defaultBranch main; git config --global advice.detachedHead false
NEWURL="https://github.com/example/moved.git"
git config --global url."$T/new".insteadOf "$NEWURL"     # the "GitHub" repo is a local one
S="$HOME/Library/Application Support/CallRecorder"; U="$S/updater"; LOG="$HOME/Library/Logs/CallRecorder/update.log"
mkdir -p "$U" "$(dirname "$LOG")"
# The updater waits while the app records or files a call (callrec_idle). When the real app is open on
# the Mac running these tests, its pgrep finds it and then reads this HOME's app state: "idle", just written.
idle_state() { printf '{"state":"idle","at":%s,"recordings":[]}\n' "$(date +%s)" > "$S/state.json"; }
ssh-keygen -q -t ed25519 -N '' -C pinned -f "$T/pinned"; ssh-keygen -q -t ed25519 -N '' -C other -f "$T/other"
echo "release namespaces=\"git\" $(cut -d' ' -f1,2 "$T/pinned.pub")" > "$U/allowed_signers"

PASS=0; FAIL=0; N=0
check() { if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1: wanted '$3', got '$2'"; fi; }
repo() {   # repo <dir>: our updater scripts and a stub installer
  git init -q "$1"; mkdir -p "$1/scripts"
  cp "$ROOT/scripts/auto-update.sh" "$ROOT/scripts/updater-lib.sh" "$1/scripts/"; basename "$1" > "$1/name"
  printf '#!/bin/bash\necho "$(git -C "$(dirname "$0")/.." rev-parse HEAD) test" > "$HOME/Library/Application Support/CallRecorder/version"\n' > "$1/scripts/install.sh"
  chmod +x "$1/scripts/install.sh"; git -C "$1" add -A; git -C "$1" commit -q -m "first in $(basename "$1")"
}
release() {   # release <dir> [key]: sign a release tag on its HEAD
  N=$((N + 1))
  git -C "$1" -c gpg.format=ssh -c "user.signingkey=${2:-$T/pinned}" tag -s -m release \
    "release/20261206-$(printf %04d $N)-$(git -C "$1" rev-parse --short=7 HEAD)" HEAD
}
run() { idle_state; bash "$S/src/scripts/auto-update.sh" 2>/dev/null; }
installed() { cut -c1-40 "$S/version"; }
head_of() { git -C "$1" rev-parse HEAD; }

repo "$T/old"; release "$T/old"
git clone -q "$T/old" "$S/src"; echo "$(head_of "$T/old") test" > "$S/version"
FIRST="$(head_of "$T/old")"
echo "$NEWURL" > "$T/old/scripts/update-source"; git -C "$T/old" add -A; git -C "$T/old" commit -q -m move; release "$T/old"
# A call is being filed when that release arrives: it is fetched, and waits.
mkdir -p "$HOME/CallRecordings/call1/.lock"; echo "$$ $(LC_ALL=C TZ=UTC ps -o lstart= -p $$)" > "$HOME/CallRecordings/call1/.lock/owner"
run
check "a call is on: the release that names a new repo waits" "$(installed)" "$FIRST"
rm -rf "$HOME/CallRecordings/call1/.lock"
run
check "the release that names a new repo is installed like any other" "$(installed)" "$(head_of "$T/old")"
check "origin unchanged until that release runs the updater" "$(git -C "$S/src" config remote.origin.url)" "$T/old"

repo "$T/new"
run
check "moved: origin is the new repo" "$(git -C "$S/src" config remote.origin.url)" "$NEWURL"
check "moved, new repo has no release: stays put" "$(installed)" "$(head_of "$T/old")"
check "moved: the old repo's release tags are gone" "$(git -C "$S/src" tag -l 'release/*' | wc -l | tr -d ' ')" "0"
# Someone who can push to the new repo puts an older signed release from the old repo on its main.
OLDTAG="$(git -C "$T/old" tag -l 'release/*' --points-at "$FIRST")"; NEWMAIN="$(head_of "$T/new")"
git -C "$T/new" fetch -q "$T/old" "refs/tags/$OLDTAG:refs/tags/$OLDTAG"; git -C "$T/new" update-ref refs/heads/main "$FIRST"
run
check "moved: an older signed release on the new repo's main is not taken" "$(installed)" "$(head_of "$T/old")"
git -C "$T/new" update-ref refs/heads/main "$NEWMAIN"; git -C "$T/new" tag -d "$OLDTAG" >/dev/null
release "$T/new" "$T/other"; run
check "moved, release signed by an unpinned key: not taken" "$(installed)" "$(head_of "$T/old")"
release "$T/new"; run
check "moved, signed release: taken although the history is unrelated" "$(installed)" "$(head_of "$T/new")"
check "moved: done, the marker is cleared" "$([ -e "$U/moved-from" ] && echo left || echo cleared)" "cleared"
git -C "$T/new" commit -q --allow-empty -m unsigned; run
check "after the move: an unsigned newer main is ignored" "$(installed)" "$(git -C "$T/new" rev-parse HEAD~1)"
release "$T/new"; run
check "after the move: the next signed release is taken" "$(installed)" "$(head_of "$T/new")"
# A tag named "main" pushed to the repo: "main" then names the tag, but the updater fetches the branch.
git -C "$T/new" tag -a -m x main HEAD; git -C "$T/new" commit -q --allow-empty -m "after a tag named main"; release "$T/new"; run
check "a tag named main in the repo doesn't stop updates" "$(installed)" "$(head_of "$T/new")"
git -C "$T/new" tag -d main >/dev/null
JUNK="release/20991231-2359-$(git -C "$T/new" rev-parse --short=7 HEAD)"; git -C "$T/new" tag "$JUNK"; run
check "a junk release tag is fetched" "$(git -C "$S/src" tag -l "$JUNK")" "$JUNK"
git -C "$T/new" tag -d "$JUNK" >/dev/null; run
check "once deleted upstream, it is pruned (not checked again every run)" "$(git -C "$S/src" tag -l "$JUNK")" ""
git -C "$T/new" checkout -q --orphan rewritten; git -C "$T/new" commit -q --allow-empty -m rewritten
git -C "$T/new" branch -q -f main HEAD; git -C "$T/new" checkout -q main; release "$T/new"; run
check "after the move: a rewritten history is refused again" "$([ "$(installed)" = "$(head_of "$T/new")" ] && echo installed || echo refused)" "refused"

# The move release's tag is deleted upstream while its install waits for a call: the next run prunes
# the tag and installs it. The move must still use that release as its floor (noted at install).
NEWURL2="https://github.com/example/moved-again.git"; git config --global url."$T/new2".insteadOf "$NEWURL2"
fresh_mac() {   # fresh_mac <repo>: a new update copy of <repo>, installed at its HEAD
  rm -rf "$S/src"; rm -f "$U/moved-from" "$U/moved-floor" "$U/pending" "$U/pending-release" "$U/installed-release"
  git clone -q "$1" "$S/src"; echo "$(head_of "$1") test" > "$S/version"
}
repo "$T/old2"; release "$T/old2"; V1="$(head_of "$T/old2")"; git -C "$T/old2" commit -q --allow-empty -m v2; release "$T/old2"
fresh_mac "$T/old2"
echo "$NEWURL2" > "$T/old2/scripts/update-source"; git -C "$T/old2" add -A; git -C "$T/old2" commit -q -m move; release "$T/old2"
R="$(head_of "$T/old2")"; RTAG="$(git -C "$T/old2" tag -l 'release/*' --points-at "$R")"
mkdir -p "$HOME/CallRecordings/call1/.lock"; echo "$$ $(LC_ALL=C TZ=UTC ps -o lstart= -p $$)" > "$HOME/CallRecordings/call1/.lock/owner"
run; git -C "$T/old2" tag -d "$RTAG" >/dev/null; rm -rf "$HOME/CallRecordings/call1/.lock"; run
check "tag deleted upstream while waiting: the release is still installed" "$(installed)" "$R"
check "the installed release is noted with its tag" "$(cat "$U/installed-release" 2>/dev/null)" "$R $RTAG"
git init -q "$T/new2"; OLDTAG="$(git -C "$T/old2" tag -l 'release/*' --points-at "$V1")"
git -C "$T/new2" fetch -q "$T/old2" "refs/tags/$OLDTAG:refs/tags/$OLDTAG"; git -C "$T/new2" update-ref refs/heads/main "$V1"
run
check "its tag pruned: moves with the noted release as the floor" "$(cat "$U/moved-floor" 2>/dev/null)" "$RTAG"
run
check "its tag pruned: an older signed release on the new main is not taken" "$(installed)" "$R"

# Installed at a commit that names a new repo but with no signed release on or before it: no floor,
# so it does not move (an old signed release there would be taken) and says why.
rm -rf "$T/new2"; repo "$T/old3"; fresh_mac "$T/old3"
echo "$NEWURL2" > "$S/src/scripts/update-source"; git -C "$S/src" add -A; git -C "$S/src" commit -q -m move
echo "$(head_of "$S/src") test" > "$S/version"
git init -q "$T/new2"; git -C "$T/new2" fetch -q "$T/old2" "refs/tags/$OLDTAG:refs/tags/$OLDTAG"; git -C "$T/new2" update-ref refs/heads/main "$V1"
run
check "no signed release for the installed build: does not move" "$(git -C "$S/src" config remote.origin.url)" "$T/old3"
check "no signed release for the installed build: says why" "$(grep -c 'not moving to' "$LOG")" "1"
check "no signed release for the installed build: nothing else installed" "$(installed)" "$(head_of "$S/src")"

# After a move, the owner pulls their own clone of the old repo (its tip is the release that moved)
# and installs from it by hand (install.sh refuses that unless --allow-other-repo; see run.sh). The
# build is on no path to the new repo's releases, but its commit can still be in the update copy
# (kept by the reflog): the next release made after it was installed replaces it, an older one doesn't.
NEWURL3="https://github.com/example/moved-third.git"; git config --global url."$T/new3".insteadOf "$NEWURL3"
repo "$T/old4"; release "$T/old4"; fresh_mac "$T/old4"; git clone -q "$T/old4" "$T/userclone"
echo "$NEWURL3" > "$T/old4/scripts/update-source"; git -C "$T/old4" add -A; git -C "$T/old4" commit -q -m move; release "$T/old4"
R="$(head_of "$T/old4")"; run
repo "$T/new3"; release "$T/new3"; run; run
check "third move: the new repo's first release is installed" "$(installed)" "$(head_of "$T/new3")"
git -C "$T/userclone" pull -q; echo "$(head_of "$T/userclone") test" > "$S/version"   # the hand reinstall
check "the hand reinstall from the old clone puts the moving release back" "$(installed)" "$R"
check "its commit is still known to the update copy" "$(git -C "$S/src" cat-file -t "$R")" "commit"
run
check "no new release: the hand-installed build stays" "$(installed)" "$R"
export GIT_COMMITTER_DATE="2001-01-01T00:00:00Z"   # (also the date git gives a tag made meanwhile)
git -C "$T/new3" commit -q --allow-empty -m n2; release "$T/new3"; run
check "a release made before the hand install does not replace it" "$(installed)" "$R"
# What counts is when the release was signed, not when its commit was made.
git -C "$T/new3" commit -q --allow-empty -m n3; GIT_COMMITTER_DATE="2099-01-01T00:00:00Z" release "$T/new3"; unset GIT_COMMITTER_DATE; run
check "the next release made after it replaces the build from the old history (its commit is older)" "$(installed)" "$(head_of "$T/new3")"
check "and says why" "$(grep -c "isn't in this repo's history" "$LOG")" "1"
# A release waits for a call to end, and meanwhile someone who can push (but not sign) replaces its
# tag by an unsigned one of the same name dated long ago: the forged date doesn't count (its commit's does).
repo "$T/new5"; fresh_mac "$T/new5"; echo "1111111111111111111111111111111111111111 hand" > "$S/version"
touch -t 202001010000 "$S/version"   # (installed by hand from a commit never pushed, in 2020)
git -C "$T/new5" commit -q --allow-empty -m n2; release "$T/new5"
FTAG="$(git -C "$T/new5" tag -l 'release/*' --points-at HEAD)"
mkdir -p "$HOME/CallRecordings/call1/.lock"; echo "$$ $(LC_ALL=C TZ=UTC ps -o lstart= -p $$)" > "$HOME/CallRecordings/call1/.lock/owner"; run
GIT_COMMITTER_DATE="2001-01-01T00:00:00Z" git -C "$T/new5" tag -f -a -m release "$FTAG" HEAD >/dev/null
rm -rf "$HOME/CallRecordings/call1/.lock"; run
check "a waiting release whose tag was replaced by an unsigned one: its forged date is not used" "$(installed)" "$(head_of "$T/new5")"
# The same, with a release whose commit is older than the hand install (signed after it): the date
# that counts is the one noted when the tag was verified at fetch time, so neither a replaced nor a
# deleted tag makes it fall back to the commit's older time.
for how in replaced deleted; do
  rm -rf "$T/new6"; repo "$T/new6"; fresh_mac "$T/new6"; echo "1111111111111111111111111111111111111111 hand" > "$S/version"
  touch -t 202001010000 "$S/version"
  GIT_COMMITTER_DATE="2001-01-01T00:00:00Z" git -C "$T/new6" commit -q --allow-empty -m n2; release "$T/new6"
  FTAG="$(git -C "$T/new6" tag -l 'release/*' --points-at HEAD)"
  mkdir -p "$HOME/CallRecordings/call1/.lock"; echo "$$ $(LC_ALL=C TZ=UTC ps -o lstart= -p $$)" > "$HOME/CallRecordings/call1/.lock/owner"; run
  check "a waiting release ($how): its tag and verified date are noted" \
    "$(sed -n 's/^\(release\/[^ ]*\) [0-9][0-9]*$/\1/p' "$U/pending-release")" "$FTAG"
  if [ $how = deleted ]; then git -C "$T/new6" tag -d "$FTAG" >/dev/null
  else GIT_COMMITTER_DATE="2001-01-01T00:00:00Z" git -C "$T/new6" tag -f -a -m release "$FTAG" HEAD >/dev/null; fi
  rm -rf "$HOME/CallRecordings/call1/.lock"; run
  check "a waiting release with an old commit, its tag then $how: still installed" "$(installed)" "$(head_of "$T/new6")"
done

# The mirror image: this Mac has NOT moved yet (asleep, or its updater hasn't run since the release
# that names the new repo), and its owner clones the new repo and installs from it by hand. Left on
# the old repo, the update copy would never take the new repo's releases. install.sh's setup_updater
# clones it again from the new repo (callrec_reset_source) and swaps it in only once that worked.
# Run here as it is in install.sh, with only launchctl and pin_signers stubbed (the rest of the
# installer needs a Mac).
hand_install() {   # hand_install <clone>: setup_updater as an install run by hand from <clone>
  ( set -euo pipefail
    . "$ROOT/scripts/updater-lib.sh"
    for f in pin_source_copy clone_update_copy fetch_kept_copy setup_updater; do eval "$(awk -v f="$f() {" '$0 == f, /^}/' "$ROOT/scripts/install.sh")"; done
    launchctl() { return 0; }; pin_signers() { :; }
    SRC="$1"; SUPPORT="$S"; LOGS="$(dirname "$LOG")"; UPLIST="$T/updater.plist"; ULABEL=test; LOCKED=0
    AUTO=1; NOAUTO=0; UPDATE=0; DEPLOY_KEY=""
    ORIGIN="$(git -C "$1" config --get remote.origin.url)"; REPO_HTTPS="$(github_https "$ORIGIN")"   # (as set: get-url would give the local repo it maps to)
    REPO_SSH="git@github.com:${REPO_HTTPS#https://github.com/}"
    setup_updater ) 2>&1
}
NEWURL4="https://github.com/example/moved-fourth.git"; git config --global url."$T/new4".insteadOf "$NEWURL4"
git config --global url."$T/nowhere".insteadOf "git@github.com:example/moved-fourth.git"   # (never the network)
repo "$T/old5"; release "$T/old5"; fresh_mac "$T/old5"
echo "$NEWURL4" > "$T/old5/scripts/update-source"; git -C "$T/old5" add -A; git -C "$T/old5" commit -q -m move; release "$T/old5"
repo "$T/new4"; release "$T/new4"
git clone -q "$T/new4" "$T/clone4"; git -C "$T/clone4" remote set-url origin "$NEWURL4"
echo "$(head_of "$T/new4") test" > "$S/version"   # the hand install from a clone of the new repo
for f in moved-from moved-floor pending pending-release installed-release; do echo stale > "$U/$f"; done
mv "$T/new4" "$T/new4.away"; out="$(hand_install "$T/clone4")"; mv "$T/new4.away" "$T/new4"
check "hand install, the new repo can't be reached: the old update copy is kept" "$(git -C "$S/src" config remote.origin.url)" "$T/old5"
check "and what the updater noted about it" "$(ls "$U" | grep -cE '^(moved-from|moved-floor|pending|pending-release|installed-release)$')" "5"
check "and says to run the installer again" "$([[ "$out" == *"run scripts/install.sh again"* ]] && echo said)" "said"
check "also in the update log" "$(tail -1 "$LOG" | grep -c 'installed by hand: the update copy was not replaced')" "1"
check "and leaves no half-made copy" "$([ -e "$S/src.new" ] && echo left || echo none)" "none"
out="$(hand_install "$T/clone4")"
check "hand install from the new repo: the update copy follows it" "$(git -C "$S/src" config remote.origin.url)" "$NEWURL4"
check "and what the updater noted about the old one is dropped" "$(ls "$U" | grep -cE '^(moved-from|moved-floor|pending|pending-release|installed-release)$')" "0"
check "and says so" "$([[ "$out" == *"from now on they come from $NEWURL4"* ]] && echo said)" "said"
run
check "then: the hand-installed build stays" "$(installed)" "$(head_of "$T/new4")"
git -C "$T/new4" commit -q --allow-empty -m n2; release "$T/new4"; run
check "then: the new repo's next release is installed" "$(installed)" "$(head_of "$T/new4")"
check "a hand install from the repo it follows keeps the update copy (letter case aside)" \
  "$(. "$ROOT/scripts/updater-lib.sh"; callrec_reset_source "$S" "https://github.com/Example/Moved-Fourth.git" && echo dropped || echo kept)" "kept"
# A deploy key kept from an earlier install (of another repo, say) that this repo refuses: a public
# repo is cloned over https instead, and the key is dropped.
git -C "$S/src" remote set-url origin "https://github.com/example/elsewhere.git"
echo "not a key" > "$U/deploy_key"; echo "github.com ssh-ed25519 AAAA" > "$U/known_hosts"
out="$(hand_install "$T/clone4")"
check "a refused kept deploy key: cloned over https" "$(git -C "$S/src" config remote.origin.url)" "$NEWURL4"
check "and the key is removed" "$(ls "$U" | grep -cE '^(deploy_key|known_hosts)$')" "0"
# The same repo, kept (not cloned again), fetching with a kept key it now refuses (the repo went
# public and the key was removed from it): the copy switches to https and the key is dropped.
git -C "$S/src" remote set-url origin "git@github.com:example/moved-fourth.git"
echo "not a key" > "$U/deploy_key"; echo "github.com ssh-ed25519 AAAA" > "$U/known_hosts"; KEPT="$(head_of "$S/src")"
out="$(hand_install "$T/clone4")"
check "a refused kept key on the kept copy: it now follows https" "$(git -C "$S/src" config remote.origin.url)" "$NEWURL4"
check "and is not cloned again" "$(head_of "$S/src")" "$KEPT"
check "and the key is removed" "$(ls "$U" | grep -cE '^(deploy_key|known_hosts)$')" "0"
check "and says so" "$([[ "$out" == *"now fetches over https and the key is removed"* ]] && echo said)" "said"
# Neither the key nor https answers: the copy and the key stay, and the installer says so.
git -C "$S/src" remote set-url origin "git@github.com:example/moved-fourth.git"
echo "not a key" > "$U/deploy_key"; echo "github.com ssh-ed25519 AAAA" > "$U/known_hosts"
mv "$T/new4" "$T/new4.away"; out="$(hand_install "$T/clone4")"; mv "$T/new4.away" "$T/new4"
check "neither the kept key nor https answers: the copy is kept" "$(git -C "$S/src" config remote.origin.url)" "git@github.com:example/moved-fourth.git"
check "and the key stays" "$(ls "$U" | grep -cE '^(deploy_key|known_hosts)$')" "2"
check "and says why" "$([[ "$out" == *"could not fetch with the kept deploy key"* ]] && echo said)" "said"
echo "$PASS passed, $FAIL failed"
[ $FAIL = 0 ] || { echo "--- update.log"; cat "$LOG"; exit 1; }
