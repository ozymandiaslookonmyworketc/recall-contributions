#!/bin/bash
# Runs the Swift tests. With full Xcode this is just `swift test`; with only the Command Line
# Tools the Testing framework is not on the default search path, so point the build at it.
set -euo pipefail
cd "$(dirname "$0")/.."
# Log lines from the tests go to a throwaway folder, not the real ~/Library/Logs/CallRecorder.
export CALLREC_LOG_DIR="$(mktemp -d)"; trap 'rm -rf "$CALLREC_LOG_DIR"' EXIT
FW=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
LIB=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
if [[ "$(xcode-select -p 2>/dev/null)" == /Library/Developer/CommandLineTools && -d "$FW/Testing.framework" ]]; then
  swift test -Xswiftc -F -Xswiftc "$FW" -Xlinker -F -Xlinker "$FW" \
    -Xlinker -rpath -Xlinker "$FW" -Xlinker -rpath -Xlinker "$LIB" "$@"
  exit
fi
swift test "$@"
