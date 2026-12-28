# Rotstift

Systemweite Rechtschreib- und Grammatikprüfung für macOS, Deutsch und Englisch. Unterstreicht beim Tippen, Korrekturen per Rechtsklick. Keine Stiltipps, keine Cloud: Der Text geht nur an LanguageTool auf 127.0.0.1.

```
App → NSSpellChecker (macOS) → Rotstift.service → LanguageTool auf 127.0.0.1:8081
```

## Installieren

Braucht Homebrew. Getestet mit macOS 26 auf einem Mac mit Apple-Chip.

1. `git clone https://github.com/hanneskl/rotstift.git && cd rotstift && ./install.sh`
2. Systemeinstellungen › Tastatur › Rechtschreibung: „Deutsch (Rotstift)“ wählen
3. Offene Apps neu starten

Hat LanguageTool schon eigene Einstellungen, fragt `install.sh`, bevor es sie ersetzt.

`./uninstall.sh` stellt den Zustand vor der ersten Installation wieder her und löscht auch die gelernten Wörter.

## Anpassen

In `~/Library/Application Support/Rotstift`, Änderungen gelten ab der nächsten Prüfung:

- `woerter.txt`: gelernte Wörter, eins pro Zeile
- `config.json`: abgeschaltete Kategorien und Regel-IDs

Welche Regel eine Linie auslöst, steht im Log (nur Längen, Zeiten und Regel-IDs, nie Text):

```bash
/usr/bin/log show --last 5m --predicate 'subsystem == "de.hanneskl.rotstift"'
```

## Grenzen

- Sehr kurze Texte bleiben oft ungeprüft, weil LanguageTool ihre Sprache nicht erkennt.
- „Wort lernen“ gilt nur für unbekannte Wörter, nicht für Grammatik.
- Claude fragt Vorschläge Wort für Wort ab. Bei „das selbe“ kann darum auch „dass“ erscheinen.
- Word und Google Docs haben eine eigene Prüfung.

## Testen

```bash
swiftc Tests/probe.swift -o build/probe && build/probe
```

## Lizenz

MIT, siehe `LICENSE`. LanguageTool steht unter der LGPL und wird separat per Homebrew installiert.
