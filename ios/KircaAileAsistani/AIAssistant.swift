import Foundation

enum AIAssistant {
    static func ask(_ question: String, kind: String = "") async throws -> String {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else { throw AIError.short }
        let kelime = kind == "kelime"
        let system = kelime
            ? "Yalnızca istenen satırları yaz. Her satır 'ingilizce - türkçe - kısa örnek cümle'. Aynı İngilizce kelimeyi tekrarlama. Numara, başlık ve başka cümle yazma."
            : "Sen Aile Asistanı içindeki kısa Türkçe yardımcısın. Ebeveyne pratik, sade cevap ver. İlaç dozu önerme ve değiştirme. Çocuk adı, okul adı veya sağlık bilgisi isteme. En fazla 8 cümle yaz."
        let limit = kelime ? 2500 : 1200

        var request = URLRequest(url: URL(string: "https://text.pollinations.ai/openai")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 45
        let body: [String: Any] = [
            "model": "openai-fast",
            "messages": [
                [
                    "role": "system",
                    "content": system
                ],
                ["role": "user", "content": trimmed]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw AIError.failed }
        if http.statusCode == 402 || http.statusCode == 429 {
            let wait = http.value(forHTTPHeaderField: "Retry-After")
            throw AIError.rateLimited(wait)
        }
        guard http.statusCode >= 200 && http.statusCode < 300 else { throw AIError.failed }

        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let choices = json["choices"] as? [[String: Any]],
           let message = choices.first?["message"] as? [String: Any],
           let content = message["content"] as? String {
            return String(content.prefix(limit))
        }
        return String((String(data: data, encoding: .utf8) ?? "Cevap boş geldi.").prefix(limit))
    }

    static func wordKey(_ line: String) -> String {
        let left = line.components(separatedBy: " - ").first ?? line
        var key = left.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["to ", "a ", "an ", "the "] where key.hasPrefix(prefix) {
            key.removeFirst(prefix.count)
            break
        }
        return String(key.filter { $0.isLetter || $0 == "'" || $0 == "-" })
    }

    static func scrub(_ text: String, email: String, children: [Child]) -> String {
        var clean = text
        var hidden = [email]
        for child in children {
            hidden.append(child.name)
            if let school = child.school { hidden.append(school) }
        }
        for word in hidden where !word.isEmpty {
            clean = clean.replacingOccurrences(of: word, with: "…", options: .caseInsensitive)
        }
        let normalized = clean
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(normalized.prefix(800))
    }

    static func wordLines(from answer: String, count: Int) -> [String] {
        answer
            .components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"^\s*\d+[\).\-\s]+"#, with: "", options: .regularExpression) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.contains("-") }
            .prefix(count)
            .map { String($0) }
    }

    static func createWords(grade: String, count: Int, avoid: [String] = []) async throws -> [String] {
        var seen = Set(avoid.map(wordKey).filter { !$0.isEmpty })
        var picked: [String] = []
        for _ in 0..<2 where picked.count < count {
            let need = count - picked.count
            let ban = seen.sorted().suffix(70).joined(separator: ", ")
            let question = "\(grade) müfredatına uygun \(need) yeni İngilizce kelime yaz. Hepsi birbirinden farklı olsun. Bu kelimeleri yazma: \(ban.isEmpty ? "yok" : ban). Her satır: ingilizce - türkçe - kısa örnek cümle. Başka satır yazma."
            let answer = try await ask(question, kind: "kelime")
            for line in wordLines(from: answer, count: need + 8) {
                let key = wordKey(line)
                guard !key.isEmpty, !seen.contains(key), picked.count < count else { continue }
                seen.insert(key)
                picked.append(line)
            }
        }
        guard picked.count >= min(3, count) else { throw AIError.shortList }
        return picked
    }

    enum AIError: LocalizedError {
        case short
        case failed
        case rateLimited(String?)
        case shortList

        var errorDescription: String? {
            switch self {
            case .short:
                return "Bir soru yaz."
            case .failed:
                return "Cevap alınamadı."
            case .rateLimited(let wait):
                if let wait { return "Ücretsiz sınır doldu. \(wait) sn sonra tekrar dene." }
                return "Ücretsiz sınır doldu. Biraz sonra tekrar dene."
            case .shortList:
                return "Liste kısa geldi. Bir kez daha dene."
            }
        }
    }
}
