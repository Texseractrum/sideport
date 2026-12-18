#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $(uname -m) != arm64 ]]; then
  echo "Build Sideport on Apple silicon using a native arm64 terminal." >&2
  exit 1
fi
APP="$PWD/build/Sideport.app"
# Never ship leftover files from a previous build.
rm -rf -- "$APP" "$PWD/build/Sideport.iconset"
mkdir -p build/Sideport.iconset
CACHE="${SIDEPORT_CACHE:-$PWD/build/cache}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$CACHE"
compile(){ xcrun swiftc -target arm64-apple-macosx14.0 -swift-version 5 -module-cache-path "$CACHE" "$@"; }
compile Resources/Icon.swift -o build/makeicon
build/makeicon "$PWD/build/Sideport.iconset"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp build/Sideport.icns "$APP/Contents/Resources/Sideport.icns"
compile Sources/Shared.swift Sources/CLI.swift -o "$APP/Contents/MacOS/sideport-cli"
compile Sources/Shared.swift Sources/Menu.swift -o "$APP/Contents/MacOS/Sideport"
plutil -lint "$APP/Contents/Info.plist"
# Use a specific Keychain signing identity only when the builder requests it.
if [[ -n "${SIDEPORT_SIGN_IDENTITY:-}" ]]; then
  flags=(--force --sign "$SIDEPORT_SIGN_IDENTITY" --options runtime --timestamp)
else
  flags=(--force --sign -)
fi
/usr/bin/codesign "${flags[@]}" --identifier dev.screenhop.cli "$APP/Contents/MacOS/sideport-cli"
/usr/bin/codesign "${flags[@]}" --identifier dev.screenhop.menu "$APP"
/usr/bin/codesign --verify --strict --deep --verbose=2 "$APP"
if [[ -n "${SIDEPORT_SIGN_IDENTITY:-}" ]]; then
  for target in "$APP/Contents/MacOS/sideport-cli" "$APP"; do
    /usr/bin/codesign --verify --strict -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and certificate 1[field.1.2.840.113635.100.6.2.6] exists' "$target"
    details=$(/usr/bin/codesign -dvvv "$target" 2>&1)
    grep -q '^Timestamp=' <<<"$details"
    grep -q 'flags=0x10000(runtime)' <<<"$details"
  done
fi
