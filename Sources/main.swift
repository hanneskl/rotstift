import Foundation
import os

// Getippten Text nie loggen, nur Längen, Anzahlen und Methodennamen.
let log = Logger(subsystem: "de.hanneskl.rotstift", category: "server")

final class Delegate: NSObject, NSSpellServerDelegate {

    /// Zuletzt gemeldete Treffer, nur im Speicher. Vorschläge fragt macOS getrennt und ohne Satz ab.
    /// Chromium prüft beim Rechtsklick zudem jedes Wort einzeln, hält beim ersten Fehler an und
    /// ersetzt dann die ganze unterstrichene Stelle. Darum gilt auch das erste Wort eines
    /// Treffers über mehrere Wörter in der Einzelabfrage als falsch.
    private var recent: [(phrase: String, firstWord: String, replacements: [String])] = []

    private func remember(_ found: [Finding], in text: String) {
        for finding in found {
            let phrase = (text as NSString).substring(with: finding.range)
            let firstWord = phrase.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? phrase
            recent.removeAll { $0.phrase == phrase }
            recent.insert((phrase, firstWord, finding.replacements), at: 0)
        }
        recent = Array(recent.prefix(200))
    }

    private func recentReplacements(for text: String) -> [String]? {
        let hits = recent.filter { $0.phrase == text } + recent.filter { $0.phrase != text && $0.firstWord == text }
        return hits.isEmpty ? nil : hits.flatMap(\.replacements)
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
        let found = wantsSpelling ? LanguageTool.check(stringToCheck) : []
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
        var found: [Finding] = []
        if !countOnly, let replacements = recentReplacements(for: stringToCheck) {
            let whole = NSRange(location: 0, length: stringToCheck.utf16.count)
            found = [Finding(range: whole, replacements: replacements, ruleID: "")]
        } else if !countOnly {
            found = LanguageTool.check(stringToCheck)
            remember(found, in: stringToCheck)
        }
        log.notice(
            "findMisspelledWord: len=\(stringToCheck.utf16.count) lang=\(language, privacy: .public) countOnly=\(countOnly) hits=\(found.count)")
        return found.min { $0.range.location < $1.range.location }?.range ?? NSRange(location: NSNotFound, length: 0)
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
        let guesses = recentReplacements(for: word) ?? LanguageTool.check(word).first?.replacements ?? []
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
