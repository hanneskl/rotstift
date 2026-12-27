import Foundation

struct Finding {
    var range: NSRange  // UTF-16, wie LanguageTool und NSString zählen
    var replacements: [String]
    var ruleID: String
}

/// Fragt den LanguageTool-Server auf diesem Mac. Der Text geht nur an 127.0.0.1.
enum LanguageTool {
    static let url = URL(string: "http://127.0.0.1:8081/v2/check")!

    /// Reine Stilkategorien, geprüft an den Regeldateien von LanguageTool 6.8 (de und en).
    static let disabledCategories = [
        "STYLE", "REDUNDANCY", "COLLOQUIALISMS", "TYPOGRAPHY",
        "GENDER_NEUTRALITY", "EMPFOHLENE_RECHTSCHREIBUNG", "WIKIPEDIA",
        "PLAIN_ENGLISH", "CREATIVE_WRITING", "REPETITIONS_STYLE", "TON_ACADEMIC",
        "AMERICAN_ENGLISH_STYLE", "BRE_STYLE_OXFORD_SPELLING",
    ]

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        config.timeoutIntervalForResource = 2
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
        let started = Date()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form([
            "text": text, "language": "auto", "preferredVariants": "de-DE,en-US",
            "level": "default", "disabledCategories": disabledCategories.joined(separator: ","),
        ])

        var data: Data?
        var failure = "keine Antwort"
        let done = DispatchSemaphore(value: 0)
        session.dataTask(with: request) { body, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { data = body } else { failure = "HTTP \(status), Fehler \((error as? URLError)?.errorCode ?? 0)" }
            done.signal()
        }.resume()
        done.wait()

        guard let data, let answer = try? JSONDecoder().decode(Response.self, from: data) else {
            log.error("LanguageTool: \(failure, privacy: .public)")
            return []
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
        return found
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
