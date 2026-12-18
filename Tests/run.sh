#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

work=$(mktemp -d "${TMPDIR:-/tmp}/sideport.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
export TMPDIR="$work"

# Only the shared model and file writer, never the CLI or menu entry points.
xcrun swiftc -target arm64-apple-macosx14.0 -swift-version 5 -D SIDEPORT_TESTING \
  -module-cache-path "$work/cache" Sources/Shared.swift Tests/Regression.swift -o "$work/tests"
"$work/tests"
