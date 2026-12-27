#!/bin/zsh
# Baut Rotstift.service und installiert es für den angemeldeten Benutzer.
set -euo pipefail
cd "${0:A:h}"

# Ohne .service-Endung, sonst registriert macOS auch diese Kopie.
bundle=build/Rotstift
target="$HOME/Library/Services/Rotstift.service"

rm -rf "$bundle"
mkdir -p "$bundle/Contents/MacOS"
cp Info.plist "$bundle/Contents/"
swiftc -O -swift-version 5 Sources/*.swift -o "$bundle/Contents/MacOS/Rotstift"
codesign --force --sign - --identifier de.hanneskl.rotstift "$bundle"

rm -rf "$target"
cp -R "$bundle" "$target"
pkill -x Rotstift || true
/System/Library/CoreServices/pbs -update
echo "Installiert: $target"
