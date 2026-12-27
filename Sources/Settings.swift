import Foundation

/// Gelernte Wörter und abgeschaltete Regeln in ~/Library/Application Support/Rotstift.
/// Beide Dateien lassen sich von Hand ändern und gelten ab der nächsten Prüfung.
enum Settings {
    struct Config: Codable, Equatable {
        /// Reine Stilkategorien, geprüft an den Regeldateien von LanguageTool 6.8 (de und en).
        var disabledCategories = [
            "STYLE", "REDUNDANCY", "COLLOQUIALISMS", "TYPOGRAPHY",
            "GENDER_NEUTRALITY", "EMPFOHLENE_RECHTSCHREIBUNG", "WIKIPEDIA",
            "PLAIN_ENGLISH", "CREATIVE_WRITING", "REPETITIONS_STYLE", "TON_ACADEMIC",
            "AMERICAN_ENGLISH_STYLE", "BRE_STYLE_OXFORD_SPELLING",
        ]
        var disabledRules: [String] = []
    }

    private(set) static var config = Config()
    private static var words: Set<String> = []
    private static var configDate: Date?
    private static var wordsDate: Date?

    private static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Rotstift")
    private static let configFile = folder.appendingPathComponent("config.json")
    private static let wordsFile = folder.appendingPathComponent("woerter.txt")

    /// Liest geänderte Dateien neu ein. Ist config.json fehlerhaft, gilt der letzte gültige Stand.
    static func refresh() {
        let newConfigDate = modified(configFile)
        if newConfigDate != configDate {
            configDate = newConfigDate
            if let data = try? Data(contentsOf: configFile) {
                do { config = try JSONDecoder().decode(Config.self, from: data) } catch {
                    log.error("config.json ist fehlerhaft und wird ignoriert")
                }
            }
        }
        let newWordsDate = modified(wordsFile)
        if newWordsDate != wordsDate {
            wordsDate = newWordsDate
            let text = (try? String(contentsOf: wordsFile, encoding: .utf8)) ?? ""
            words = Set(text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) })
        }
    }

    static func createConfigIfMissing() {
        guard !FileManager.default.fileExists(atPath: configFile.path) else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) { write(data, to: configFile) }
    }

    /// Ein klein gelerntes Wort gilt auch groß am Satzanfang.
    static func isLearned(_ word: String) -> Bool {
        words.contains(word) || words.contains(word.prefix(1).lowercased() + word.dropFirst())
    }

    static func setLearned(_ word: String, _ learned: Bool) {
        guard !word.isEmpty else { return }  // macOS meldet auch leere Zeilen aus seinem Wörterbuch
        refresh()
        if learned { words.insert(word) } else { words.remove(word) }
        write(Data(words.sorted().map { $0 + "\n" }.joined().utf8), to: wordsFile)
        wordsDate = modified(wordsFile)
    }

    private static func modified(_ file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    private static func write(_ data: Data, to file: URL) {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
        } catch {
            log.error("\(file.lastPathComponent, privacy: .public) nicht geschrieben: \((error as NSError).code)")
        }
    }
}
