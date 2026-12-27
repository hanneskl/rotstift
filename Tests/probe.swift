// Fragt den Dienst so ab wie eine App. Anbieter nur für diesen Prozess wählen:
// build/probe -NSPreferredSpellServers "((de, Rotstift))"
import AppKit

_ = NSApplication.shared  // ohne NSApplication sieht NSSpellChecker nur Apples Anbieter
let checker = NSSpellChecker.shared
print("Sprachen:", checker.availableLanguages.filter { $0.hasPrefix("de") || $0.contains("Rotstift") })
print("aktuell:", checker.language(), "automatisch:", checker.automaticallyIdentifiesLanguages)
let language = "de"
print("setLanguage(\(language)):", checker.setLanguage(language))
checker.automaticallyIdentifiesLanguages = false

for text in ["Ich möcht3e aber", "Ich habe das selbe Problem", "😀 Ich möcht3e das selbe", "Erster Satz.\nZweiter: möcht3e"] {
    let ns = text as NSString
    var hits: [String] = []
    for r in checker.check(text, range: NSRange(location: 0, length: ns.length),
                           types: NSTextCheckingResult.CheckingType.spelling.rawValue,
                           options: nil, inSpellDocumentWithTag: 0, orthography: nil, wordCount: nil) {
        let guesses = checker.guesses(forWordRange: r.range, in: text, language: language, inSpellDocumentWithTag: 0) ?? []
        hits.append("\(r.range) '\(ns.substring(with: r.range))' -> \(guesses)")
    }
    let old = checker.checkSpelling(of: text, startingAt: 0)
    print("\(text.debugDescription)\n   kombiniert: \(hits)\n   einzeln: \(old)")
}

/// Ablauf wie Chromium beim Rechtsklick: Wort für Wort, Halt beim ersten Fehler.
func rightClick(_ phrase: String) -> String {
    for word in phrase.split(separator: " ").map(String.init) {
        let hit = checker.checkSpelling(of: word, startingAt: 0, language: nil, wrap: false,
                                        inSpellDocumentWithTag: 0, wordCount: nil)
        guard hit.length > 0 else { continue }
        let guesses = checker.guesses(forWordRange: hit, in: word, language: checker.language(), inSpellDocumentWithTag: 0) ?? []
        return "Halt bei '\(word)' \(hit) -> \(guesses)"
    }
    return "kein Vorschlag"
}
print("Rechtsklick wie Chromium:")
for phrase in ["das selbe", "möcht3e", "selbe", "Problem"] { print("   \(phrase): \(rightClick(phrase))") }
