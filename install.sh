#!/bin/zsh
# Baut Rotstift.service, richtet LanguageTool ein und installiert beides für den angemeldeten Benutzer.
# Systemeinstellungen ändert das Skript nicht, es merkt sich nur ihren Stand für uninstall.sh.
set -euo pipefail
cd "${0:A:h}"
command -v brew >/dev/null || { echo "Abbruch: Homebrew fehlt, siehe https://brew.sh"; exit 1; }

# Ohne .service-Endung, sonst registriert macOS auch diese Kopie.
bundle=build/Rotstift
target="$HOME/Library/Services/Rotstift.service"
before="$HOME/Library/Application Support/Rotstift/vorher"
properties="$(brew --prefix)/etc/languagetool/server.properties"

# 1. Ausgangszustand merken, nur beim ersten Mal. Fehlende Datei = Einstellung gab es nicht.
if [[ ! -d "$before" ]]; then
    mkdir -p "$before"
    for key in NSAllowContinuousSpellChecking NSPreferredSpellServerLanguage NSPreferredSpellServerVendors \
        NSSpellCheckerAutomaticallyIdentifiesLanguages KB_SpellingLanguage; do
        defaults export -g - | plutil -extract "$key" xml1 -o "$before/$key.plist" - >/dev/null 2>&1 || rm -f "$before/$key.plist"
    done
    if brew list languagetool >/dev/null 2>&1; then
        [[ ! -f "$properties" ]] || cp "$properties" "$before/server.properties"
        brew services list | grep -q '^languagetool *started' || touch "$before/languagetool-war-aus"
    else
        touch "$before/languagetool-fehlte"
    fi
fi

# 2. LanguageTool, erreichbar nur auf 127.0.0.1
brew list languagetool >/dev/null 2>&1 || brew install languagetool
answer=j
if [[ -s "$properties" ]] && ! cmp -s languagetool.properties "$properties"; then
    echo "LanguageTool hat schon eigene Einstellungen: $properties"
    read -r "answer?Durch die schnelleren von Rotstift ersetzen? uninstall.sh stellt sie wieder her. [j/N] "
fi
if [[ "$answer" == [jJ] ]] && ! cmp -s languagetool.properties "$properties"; then
    mkdir -p "${properties:h}"
    cp languagetool.properties "$properties"
    brew services restart languagetool
else
    brew services start languagetool
fi

# 3. Dienst
rm -rf "$bundle"
mkdir -p "$bundle/Contents/MacOS"
cp Info.plist "$bundle/Contents/"
swiftc -O -swift-version 5 Sources/*.swift -o "$bundle/Contents/MacOS/Rotstift"
codesign --force --sign - --identifier de.hanneskl.rotstift "$bundle"
mkdir -p "${target:h}"
rm -rf "$target"
cp -R "$bundle" "$target"
pkill -x Rotstift || true
/System/Library/CoreServices/pbs -update
echo "Installiert: $target"

# 4. Was von Hand bleibt
[[ "$(defaults read -g NSPreferredSpellServerVendors 2>/dev/null)" == *Rotstift* ]] ||
    echo "Noch zu tun: Systemeinstellungen > Tastatur > Eingabequellen > Rechtschreibung: Deutsch (Rotstift)"
[[ "$(defaults read -g NSAllowContinuousSpellChecking 2>/dev/null)" != 0 ]] ||
    echo "Noch zu tun: Die Prüfung beim Tippen ist aus. Einschalten: defaults write -g NSAllowContinuousSpellChecking -bool true"
