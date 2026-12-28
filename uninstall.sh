#!/bin/zsh
# Entfernt Rotstift und stellt den Zustand vor der ersten Installation wieder her.
set -euo pipefail

target="$HOME/Library/Services/Rotstift.service"
folder="$HOME/Library/Application Support/Rotstift"
before="$folder/vorher"
properties="$(brew --prefix)/etc/languagetool/server.properties"

if [[ ! -d "$before" ]]; then
    echo "Abbruch: Der gemerkte Ausgangszustand fehlt ($before)."
    exit 1
fi

echo "Rotstift wird entfernt, samt gelernten Wörtern und config.json in:"
echo "  $folder"
echo "Die Einstellungen der Rechtschreibprüfung gehen auf den Stand vor der Installation zurück."
[[ ! -f "$before/languagetool-fehlte" ]] || echo "LanguageTool wird mit entfernt, es kam mit Rotstift."
read -r "answer?Fortfahren? [j/N] "
[[ "$answer" == [jJ] ]] || exit 0

for key in NSAllowContinuousSpellChecking NSPreferredSpellServerLanguage NSPreferredSpellServerVendors \
    NSSpellCheckerAutomaticallyIdentifiesLanguages KB_SpellingLanguage; do
    if [[ -f "$before/$key.plist" ]]; then
        defaults write -g "$key" "$(<"$before/$key.plist")"
    else
        defaults delete -g "$key" 2>/dev/null || true
    fi
done

rm -rf "$target"
pkill -x Rotstift || true
/System/Library/CoreServices/pbs -update

if [[ -f "$before/languagetool-fehlte" ]]; then
    brew services stop languagetool || true
    brew uninstall languagetool
    rm -f "$properties"
elif [[ -f "$before/server.properties" ]]; then
    cp "$before/server.properties" "$properties"
    [[ -f "$before/languagetool-war-aus" ]] || brew services restart languagetool
fi
[[ ! -f "$before/languagetool-war-aus" ]] || brew services stop languagetool

rm -rf "$folder"
echo "Entfernt. Offene Apps nehmen die alte Prüfung nach einem Neustart der App wieder."
