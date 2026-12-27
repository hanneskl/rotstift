// Testsätze aus dem Briefing, abgefragt wie eine App, plus Rechtsklick wie Chromium.
// swiftc Tests/probe.swift -o build/probe && build/probe   (Rotstift muss als Sprache gewählt sein)
import AppKit

_ = NSApplication.shared  // ohne NSApplication sieht NSSpellChecker nur Apples Anbieter
let checker = NSSpellChecker.shared
let tests: [(String, [String])] = [
    ("Ich möcht3e aber", ["möcht3e"]),
    ("Ich habe das selbe Problem", ["das selbe"]),
    ("Ich glaube, das er kommt.", ["das"]),
    ("Ich weiß nicht ob er kommt.", ["nicht ob"]),
    ("😀 Schöne Grüsse aus Moosach", ["Grüsse"]),
    ("Das ist halt eigentlich irgendwie ganz gut.", []),
    ("This is a eror.", ["a", "eror"]),  // LanguageTool meldet zu Recht auch a -> an
    ("Erster Satz.\nIch weiß nicht ob er kommt.", ["nicht ob"]),
    ("Servus", []),
]

func rightClick(_ phrase: String) -> [String] {
    for word in phrase.split(separator: " ").map(String.init) {
        let hit = checker.checkSpelling(of: word, startingAt: 0, language: nil, wrap: false, inSpellDocumentWithTag: 0, wordCount: nil)
        if hit.length > 0 {
            return checker.guesses(forWordRange: hit, in: word, language: checker.language(), inSpellDocumentWithTag: 0) ?? []
        }
    }
    return []
}

for (text, expected) in tests {
    let ns = text as NSString
    let started = Date()
    let results = checker.check(text, range: NSRange(location: 0, length: ns.length),
                                types: NSTextCheckingResult.CheckingType.spelling.rawValue,
                                options: nil, inSpellDocumentWithTag: 0, orthography: nil, wordCount: nil)
    let ms = Int(Date().timeIntervalSince(started) * 1000)
    let hits = results.map { ns.substring(with: $0.range) }
    print(hits == expected ? "OK  " : "ABWEICHUNG", text.debugDescription, "\(ms) ms")
    for (hit, result) in zip(hits, results) {
        let guesses = checker.guesses(forWordRange: result.range, in: text, language: checker.language(), inSpellDocumentWithTag: 0) ?? []
        print("      '\(hit)' \(result.range) Vorschlag: \(guesses) | Rechtsklick in Claude: \(rightClick(hit))")
    }
}
