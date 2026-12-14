#!/bin/bash
# End-to-end test of the one-line installer (./install): runs it against throwaway repos in a temp HOME,
# with a stub scripts/install.sh that only records which commit it ran from. It must take the newest
# release signed by the pinned key, never an unsigned or wrongly signed one, refuse a folder that isn't
# its clone or was changed by hand, and update an existing clone. No network; the Mac-only command line
# tools step is skipped where uname isn't Darwin, and passes through on a Mac that has them.
#   Run: test/updater/bootstrap.sh
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/callrec-bootstrap-test.XXXXXX")" && [ -n "$T" ] && [ -d "$T" ] || { echo "could not make a temp folder"; exit 1; }
trap 'rm -rf "$T"' EXIT
export HOME="$T/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$T/gitconfig" GIT_TERMINAL_PROMPT=0
mkdir -p "$HOME"
git config --global user.name "Test"; git config --global user.email "test@example.invalid"
git config --global init.defaultBranch main; git config --global advice.detachedHead false
ssh-keygen -q -t ed25519 -N '' -C pinned -f "$T/pinned"; ssh-keygen -q -t ed25519 -N '' -C other -f "$T/other"
echo "release namespaces=\"git\" $(cut -d' ' -f1,2 "$T/pinned.pub")" > "$T/signers"
export CALLREC_SIGNERS_FILE="$T/signers" CALLREC_REPO="$T/up" CALLREC_DIR="$HOME/Documents/recall"
RAN="$T/ran"

PASS=0; FAIL=0; N=0
check() { if [ "$2" = "$3" ]; then PASS=$((PASS + 1)); echo "ok   $1"; else FAIL=$((FAIL + 1)); echo "FAIL $1: wanted '$3', got '$2'"; fi; }
commit() {   # commit <msg>: a commit in the "GitHub" repo whose stub installer records HEAD and its args
  mkdir -p "$T/up/scripts"
  printf '#!/bin/bash\necho "$(git rev-parse HEAD) $*" > "%s"\n' "$RAN" > "$T/up/scripts/install.sh"
  chmod +x "$T/up/scripts/install.sh"; echo "$1" > "$T/up/msg"
  git -C "$T/up" add -A; git -C "$T/up" commit -q -m "$1"
}
release() {   # release [key] [name]: sign a release tag on HEAD
  N=$((N + 1))
  local name="${2:-release/20261214-$(printf %04d $N)-$(git -C "$T/up" rev-parse --short=7 HEAD)}"
  git -C "$T/up" -c gpg.format=ssh -c "user.signingkey=${1:-$T/pinned}" tag -s -m release "$name" HEAD
}
run() { rm -f "$RAN"; /bin/bash "$ROOT/install" "$@" </dev/null >"$T/out" 2>&1; local rc=$?; [ -n "${DEBUG:-}" ] && cat "$T/out" >&2; echo $rc; }
ran() { cut -d' ' -f1 "$RAN" 2>/dev/null; }

git init -q "$T/up"
commit v1
check "no signed release yet: stops" "$(run)" 1
check "  and installs nothing" "$(ran)" ""
grep -q "no signed release" "$T/out"; check "  and says why" $? 0

release; V1="$(git -C "$T/up" rev-parse HEAD)"
commit v2; release "$T/other"            # signed, but not by the pinned key
commit v3                                 # newest, unsigned
check "fresh install: runs" "$(run --profile x.json)" 0
check "  the newest release the pinned key signed" "$(ran)" "$V1"
check "  with the installer's options" "$(cut -d' ' -f2- "$RAN")" "--profile x.json"
check "  from a clone on that release" "$(git -C "$CALLREC_DIR" rev-parse HEAD)" "$V1"

commit v4; release; V4="$(git -C "$T/up" rev-parse HEAD)"
check "run again: updates the clone" "$(run)" 0
check "  to the newer release" "$(ran)" "$V4"

commit v5; git -C "$T/up" tag -a -m plain "release/20261214-9999-$(git -C "$T/up" rev-parse --short=7 HEAD)"
check "an unsigned tag named like a release is skipped" "$(run)" 0
check "  the last signed one runs" "$(ran)" "$V4"

commit v6; release "" "release/20261214-9998-0000000"   # signed, but its name isn't its commit
check "a signed tag whose name doesn't match its commit is skipped" "$(run)" 0
check "  the last good one runs" "$(ran)" "$V4"

commit v7; release; v7="$(git -C "$T/up" rev-parse --short=7 HEAD)"   # a release signed under one name...
obj="$(git -C "$T/up" rev-parse "release/20261214-$(printf %04d $N)-$v7")"
git -C "$T/up" tag -d "release/20261214-$(printf %04d $N)-$v7" >/dev/null
git -C "$T/up" update-ref "refs/tags/release/20261214-9997-$v7" "$obj"   # ...pushed under another
check "a signed tag pushed under another release name is skipped" "$(run)" 0
check "  the last good one runs" "$(ran)" "$V4"

git -C "$T/up" checkout -q -b side; commit side; release; git -C "$T/up" checkout -q main
check "a signed release that isn't on main is skipped" "$(run)" 0
check "  the last one on main runs" "$(ran)" "$V4"

rm -f "$RAN"; cat "$ROOT/install" | /bin/bash >"$T/out" 2>&1
check "piped into bash (curl | bash): still installs" "$(ran)" "$V4"

echo "mine" >> "$CALLREC_DIR/msg"
check "a clone changed by hand: refused" "$(run)" 1
check "  and nothing runs" "$(ran)" ""
git -C "$CALLREC_DIR" checkout -q -- msg

git init -q "$T/elsewhere"; git -C "$T/elsewhere" remote add origin "https://example.invalid/other.git"
check "a clone of another repo: refused" "$(CALLREC_DIR="$T/elsewhere" run)" 1
mkdir -p "$T/full"; echo hi > "$T/full/notes.txt"
check "a folder that isn't a clone: refused" "$(CALLREC_DIR="$T/full" run)" 1
check "  and left alone" "$(cat "$T/full/notes.txt")" "hi"

grep -v '^#' "$ROOT/scripts/release-signers" | grep . > "$T/real"
awk "/^  SIGNERS='/{f=1; sub(/^  SIGNERS='/, \"\")} f{print} f&&/'\$/{exit}" "$ROOT/install" | sed "s/'$//" > "$T/embedded"
check "the keys in install are scripts/release-signers'" "$(cat "$T/embedded")" "$(cat "$T/real")"

echo "$PASS passed, $FAIL failed"
[ $FAIL = 0 ]
