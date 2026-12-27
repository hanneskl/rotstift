import Foundation
import os

// Getippten Text nie loggen, nur Längen, Anzahlen und Methodennamen.
let log = Logger(subsystem: "de.hanneskl.rotstift", category: "server")

struct Finding {
    let range: NSRange  // UTF-16
    let replacements: [String]
}

/// M0: zwei feste Treffer, noch ohne LanguageTool.
func findings(in text: String) -> [Finding] {
    let fixed = [("möcht3e", "möchte"), ("das selbe", "dasselbe")]
    let ns = text as NSString
    var result: [Finding] = []
    for (wrong, right) in fixed {
        var start = 0
        while start < ns.length {
            let hit = ns.range(
                of: wrong, options: .caseInsensitive,
                range: NSRange(location: start, length: ns.length - start))
            if hit.location == NSNotFound { break }
            result.append(Finding(range: hit, replacements: [right]))
            start = NSMaxRange(hit)
        }
    }
    return result.sorted { $0.range.location < $1.range.location }
}

final class Delegate: NSObject, NSSpellServerDelegate {

    /// Zuletzt gemeldete Treffer über mehrere Wörter, nur im Speicher.
    /// Chromium prüft beim Rechtsklick jedes Wort einzeln, hält beim ersten Fehler an und
    /// ersetzt dann die ganze unterstrichene Stelle. Darum gilt das erste Wort eines solchen
    /// Treffers in der Einzelabfrage als falsch und bekommt dessen Vorschläge.
    private var recentPhrases: [(firstWord: String, replacements: [String])] = []

    private func remember(_ found: [Finding], in text: String) {
        for finding in found {
            let words = (text as NSString).substring(with: finding.range).split(whereSeparator: \.isWhitespace)
            guard words.count > 1 else { continue }
            let entry = (firstWord: String(words[0]), replacements: finding.replacements)
            recentPhrases.removeAll { $0 == entry }
            recentPhrases.insert(entry, at: 0)
        }
        recentPhrases = Array(recentPhrases.prefix(50))
    }

    private func phraseReplacements(forFirstWord word: String) -> [String] {
        recentPhrases.filter { $0.firstWord == word }.flatMap(\.replacements)
    }

    /// Kombinierte Prüfung. Laut NSSpellServer.h muss `offset` auf jede Position addiert werden.
    func spellServer(
        _ sender: NSSpellServer, check stringToCheck: String, offset: Int,
        types checkingTypes: NSTextCheckingTypes, options: [String: Any]? = nil,
        orthography: NSOrthography?, wordCount: UnsafeMutablePointer<Int>
    ) -> [NSTextCheckingResult]? {
        wordCount.pointee = -1
        // Alles als Rechtschreibfehler melden: Chromium fragt nur diesen Typ ab.
        let wantsSpelling = checkingTypes & NSTextCheckingResult.CheckingType.spelling.rawValue != 0
        let found = wantsSpelling ? findings(in: stringToCheck) : []
        remember(found, in: stringToCheck)
        log.notice(
            "check: len=\(stringToCheck.utf16.count) offset=\(offset) types=\(checkingTypes) hits=\(found.count)")
        return found.map {
            .spellCheckingResult(
                range: NSRange(location: $0.range.location + offset, length: $0.range.length))
        }
    }

    /// Alte Einzelmethode: nur der erste Treffer.
    func spellServer(
        _ sender: NSSpellServer, findMisspelledWordIn stringToCheck: String, language: String,
        wordCount: UnsafeMutablePointer<Int>, countOnly: Bool
    ) -> NSRange {
        wordCount.pointee = -1
        var found = countOnly ? [] : findings(in: stringToCheck)
        if !countOnly, found.isEmpty {
            let replacements = phraseReplacements(forFirstWord: stringToCheck)
            if !replacements.isEmpty {
                let whole = NSRange(location: 0, length: stringToCheck.utf16.count)
                found = [Finding(range: whole, replacements: replacements)]
            }
        }
        log.notice(
            "findMisspelledWord: len=\(stringToCheck.utf16.count) lang=\(language, privacy: .public) countOnly=\(countOnly) hits=\(found.count)")
        return found.first?.range ?? NSRange(location: NSNotFound, length: 0)
    }

    /// Alte Einzelmethode: hier nur, um zu sehen, ob sie jemand aufruft.
    func spellServer(
        _ sender: NSSpellServer, checkGrammarIn stringToCheck: String, language: String?,
        details: AutoreleasingUnsafeMutablePointer<NSArray?>?
    ) -> NSRange {
        log.notice("checkGrammar: len=\(stringToCheck.utf16.count)")
        return NSRange(location: NSNotFound, length: 0)
    }

    func spellServer(
        _ sender: NSSpellServer, suggestGuessesForWord word: String, inLanguage language: String
    ) -> [String]? {
        let guesses = findings(in: word).first?.replacements ?? phraseReplacements(forFirstWord: word)
        log.notice(
            "suggestGuesses: len=\(word.utf16.count) lang=\(language, privacy: .public) guesses=\(guesses.count)")
        return guesses
    }
}

let server = NSSpellServer()
let delegate = Delegate()
server.delegate = delegate

// Sprache und Anbieter müssen zu NSLanguages und NSSpellChecker in Info.plist passen.
guard server.registerLanguage("de", byVendor: "Rotstift") else {
    log.error("registerLanguage fehlgeschlagen")
    exit(1)
}
log.notice("gestartet")
server.run()
