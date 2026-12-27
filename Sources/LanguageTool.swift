import Foundation

struct Finding {
    var range: NSRange  // UTF-16, wie LanguageTool und NSString zählen
    var replacements: [String]
    var ruleID: String

    /// Unbekannte Wörter. Nur für sie gilt "Wort lernen": Wer in Claude bei "das selbe" lernt,
    /// lernt dort "das", und das darf "das" -> "dass" nicht abschalten.
    var isSpelling: Bool { ruleID.contains("SPELL") || ruleID.hasPrefix("MORFOLOGIK") }
}

/// Fragt den LanguageTool-Server auf diesem Mac. Der Text geht nur an 127.0.0.1.
enum LanguageTool {
    static let url = URL(string: "http://127.0.0.1:8081/v2/check")!

    /// macOS selbst gibt nach rund 0,5 Sekunden auf. Die Anfrage läuft weiter und füllt den Cache.
    private static let patience = DispatchTimeInterval.milliseconds(400)

    private final class Findings {
        let list: [Finding]
        init(_ list: [Finding]) { self.list = list }
    }

    /// Ergebnisse je Textabschnitt, nur im Speicher. macOS schickt den Text absatzweise.
    private static var cache = emptyCache()
    private static var cachedConfig = Settings.Config()
    private static func emptyCache() -> NSCache<NSString, Findings> {
        let cache = NSCache<NSString, Findings>()
        cache.countLimit = 500
        return cache
    }

    /// Anfrage, die ihr Zeitlimit überschritten hat und noch läuft.
    private static var overdue: DispatchSemaphore?

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 15
        config.connectionProxyDictionary = [:]  // nie über einen Proxy, der Text bleibt auf dem Mac
        return URLSession(configuration: config)
    }()

    private struct Response: Decodable {
        struct Language: Decodable { let code: String }
        struct Match: Decodable {
            struct Replacement: Decodable { let value: String }
            struct Rule: Decodable { let id: String }
            let offset: Int
            let length: Int
            let replacements: [Replacement]
            let rule: Rule
        }
        let language: Language
        let matches: [Match]
    }

    /// Leere Liste auch dann, wenn der Server nicht oder zu spät antwortet.
    static func check(_ text: String) -> [Finding] {
        guard text.contains(where: \.isLetter) else { return [] }
        Settings.refresh()
        if Settings.config != cachedConfig {
            cachedConfig = Settings.config
            cache = emptyCache()
        }
        return findings(for: text).filter {
            !($0.isSpelling && Settings.isLearned((text as NSString).substring(with: $0.range)))
        }
    }

    private static func findings(for text: String) -> [Finding] {
        if let known = cache.object(forKey: text as NSString) { return known.list }
        // Hängt der Server, wartet nur die erste Prüfung. Die weiteren melden sofort nichts.
        if let running = overdue {
            guard running.wait(timeout: .now()) == .success else {
                log.error("LanguageTool: noch beschäftigt, Prüfung ausgelassen")
                return []
            }
            overdue = nil
        }
        var found: [Finding] = []
        let done = DispatchSemaphore(value: 0)
        let cache = cache
        request(text, config: cachedConfig) { result in
            if let result {
                cache.setObject(Findings(result), forKey: text as NSString)
                found = result
            }
            done.signal()
        }
        guard done.wait(timeout: .now() + patience) == .success else {
            overdue = done
            log.error("LanguageTool: Zeitlimit überschritten")
            return []
        }
        return found
    }

    /// Lädt nach dem Start beide Sprachen, sonst dauert die erste Prüfung bis zu vier Sekunden.
    /// Die Sätze enthalten je einen Tippfehler, damit auch die Vorschläge geladen werden.
    /// Nach der Anmeldung läuft LanguageTool womöglich noch nicht, darum bis zu fünf Minuten lang.
    static func warmUp(config: Settings.Config, attempts: Int = 60) {
        request("Der Schreiner baut heute einen Tich.", config: config) { result in
            if result != nil {
                request("The carpenter is building a tabel today.", config: config) { _ in }
            } else if attempts > 1 {
                DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                    warmUp(config: config, attempts: attempts - 1)
                }
            }
        }
    }

    /// Ruft `completion` auf einem Hintergrund-Thread auf, mit nil bei einem Fehler.
    private static func request(
        _ text: String, config: Settings.Config, completion: @escaping ([Finding]?) -> Void
    ) {
        let started = Date()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form([
            "text": text, "language": "auto", "preferredVariants": "de-DE,en-US", "level": "default",
            "disabledCategories": config.disabledCategories.joined(separator: ","),
            "disabledRules": config.disabledRules.joined(separator: ","),
        ])
        session.dataTask(with: request) { body, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200, let body, let answer = try? JSONDecoder().decode(Response.self, from: body) else {
                log.error("LanguageTool: HTTP \(status), Fehler \((error as? URLError)?.errorCode ?? 0)")
                return completion(nil)
            }
            // Sehr kurze Texte hält LanguageTool oft für Irisch, Bretonisch usw. Dann nichts melden.
            let known = answer.language.code.hasPrefix("de") || answer.language.code.hasPrefix("en")
            let found = known
                ? answer.matches.map {
                    includingPreviousWord(
                        Finding(
                            range: NSRange(location: $0.offset, length: $0.length),
                            replacements: $0.replacements.prefix(5).map(\.value), ruleID: $0.rule.id),
                        in: text as NSString)
                } : []
            let ms = Int(Date().timeIntervalSince(started) * 1000)
            log.notice(
                "LanguageTool: len=\(text.utf16.count) lang=\(answer.language.code, privacy: .public) ms=\(ms) rules=\(found.map(\.ruleID).joined(separator: ","), privacy: .public)")
            completion(found)
        }.resume()
    }

    /// Fehlende Kommas meldet LanguageTool als " ob" -> ", ob". Eine Stelle, die mit einem
    /// Leerzeichen beginnt, wird um das Wort davor erweitert: "nicht ob" -> "nicht, ob".
    private static func includingPreviousWord(_ finding: Finding, in text: NSString) -> Finding {
        let space = CharacterSet.whitespacesAndNewlines
        func isSpace(_ i: Int) -> Bool { UnicodeScalar(text.character(at: i)).map(space.contains) ?? false }
        var start = finding.range.location
        guard finding.range.length > 0, NSMaxRange(finding.range) <= text.length, isSpace(start) else { return finding }
        while start > 0, !isSpace(start - 1) { start -= 1 }
        let added = NSRange(location: start, length: finding.range.location - start)
        guard added.length > 0 else { return finding }
        var result = finding
        result.range = NSUnionRange(added, finding.range)
        result.replacements = finding.replacements.map { text.substring(with: added) + $0 }
        return result
    }

    private static func form(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: "\0"..."\u{7F}"))
        allowed.insert(charactersIn: "-._~")
        return Data(
            fields.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: allowed)!)" }
                .joined(separator: "&").utf8)
    }
}
