import Foundation

enum AIAssistant {
    static func ask(_ question: String) async throws -> String {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 3 else { throw AIError.short }

        var request = URLRequest(url: URL(string: "https://text.pollinations.ai/openai")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 45
        let body: [String: Any] = [
            "model": "openai-fast",
            "messages": [
                [
                    "role": "system",
                    "content": "Sen Aile Asistanı içindeki kısa Türkçe yardımcısın. Ebeveyne pratik, sade cevap ver. İlaç dozu önerme ve değiştirme. Çocuk adı, okul adı veya sağlık bilgisi isteme. En fazla 8 cümle yaz."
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
            return String(content.prefix(1200))
        }
        return String((String(data: data, encoding: .utf8) ?? "Cevap boş geldi.").prefix(1200))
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
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0.contains("-") }
            .prefix(count)
            .map { String($0) }
    }

    static func createWords(grade: String, count: Int) async throws -> [String] {
        let question = "\(grade) müfredatına uygun \(count) İngilizce kelime yaz. Bu sınıfın dersinde geçen kelimeler olsun. Her satır yalnızca \"kelime - Türkçe\" biçiminde olsun. Başka cümle yazma."
        let answer = try await ask(question)
        let words = wordLines(from: answer, count: count)
        guard words.count >= 3 else { throw AIError.shortList }
        return words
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
