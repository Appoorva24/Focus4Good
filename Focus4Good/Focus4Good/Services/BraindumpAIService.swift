import Foundation
import Supabase

// MARK: - Braindump AI Service

@MainActor
final class BraindumpAIService {

    static let shared = BraindumpAIService()
    private init() {}

    struct SortOutcome {
        let result: BraindumpAIResult
        let usedOfflineFallback: Bool
        let fallbackReason: String?
    }

    enum BraindumpAIError: LocalizedError {
        case emptyText

        var errorDescription: String? {
            switch self {
            case .emptyText:
                return "There is no text to sort in this braindump."
            }
        }
    }

    private struct SortRequestPayload: Encodable {
        let text: String
    }

    private struct EdgeFunctionErrorBody: Decodable {
        let error: String?
        let details: String?
    }

    /// Sends the braindump text to the Supabase Edge Function (`sort-braindump`) powered by Gemini.
    /// Falls back gracefully to an on-device heuristic sorter if the Edge Function is unreachable or fails.
    func sortThoughts(_ text: String) async throws -> SortOutcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw BraindumpAIError.emptyText
        }

        do {
            let result: BraindumpAIResult = try await SupabaseManager.shared.client.functions.invoke(
                "sort-braindump",
                options: .init(body: SortRequestPayload(text: trimmed))
            )
            return SortOutcome(result: result, usedOfflineFallback: false, fallbackReason: nil)
        } catch {
            let reason = extractReadableError(error)
            print("⚠️ BraindumpAIService Edge Function fallback: \(reason)")
            let fallback = localHeuristicSort(trimmed)
            return SortOutcome(result: fallback, usedOfflineFallback: true, fallbackReason: reason)
        }
    }

    private func extractReadableError(_ error: Error) -> String {
        if case FunctionsError.httpError(let code, let data) = error {
            if let parsed = try? JSONDecoder().decode(EdgeFunctionErrorBody.self, from: data) {
                let parts = [parsed.error, parsed.details].compactMap { $0 }.filter { !$0.isEmpty }
                if !parts.isEmpty {
                    return "HTTP \(code): \(parts.joined(separator: " — "))"
                }
            }
            if let raw = String(data: data, encoding: .utf8), !raw.isEmpty {
                return "HTTP \(code): \(raw)"
            }
        }
        return error.localizedDescription
    }

    // MARK: - On-Device Heuristic Fallback

    /// Clause-based classifier used only when offline or when Gemini Edge Function fails.
    private func localHeuristicSort(_ text: String) -> BraindumpAIResult {
        let clauses = splitIntoClauses(text)

        var tasks: [ExtractedTask] = []
        var feelings: [String] = []
        var ideas: [String] = []
        var notes: [String] = []

        for clause in clauses {
            let lower = clause.lowercased()

            if isFeelingClause(lower) {
                feelings.append(summarizeFeeling(lower, original: clause))
            } else if isVagueWorkloadIntro(lower) {
                notes.append("Lots of things on your plate right now")
            } else if isTaskClause(lower) {
                let cleaned = cleanTaskTitle(clause)
                if !cleaned.isEmpty {
                    let priority: UserTask.Priority = (lower.contains("urgent") || lower.contains("asap") || lower.contains("zaroori") || lower.contains("important") || lower.contains("practical") || lower.contains("placement")) ? .high : .none
                    tasks.append(ExtractedTask(title: cleaned, estimatedMinutes: 25, priority: priority))
                }
            } else if isIdeaClause(lower) {
                ideas.append(capitalizeFirst(formatCase(clause)))
            } else {
                notes.append(capitalizeFirst(formatCase(clause)))
            }
        }

        return BraindumpAIResult(
            tasks: tasks,
            feelings: Array(NSOrderedSet(array: feelings)) as? [String] ?? feelings,
            ideas: ideas,
            notes: Array(NSOrderedSet(array: notes)) as? [String] ?? notes
        )
    }

    private func splitIntoClauses(_ text: String) -> [String] {
        var normalized = text

        let separators = ["\n", ". ", "! ", "? ", "; ", ", "]
        for sep in separators {
            normalized = normalized.replacingOccurrences(of: sep, with: "|")
        }

        let conjunctions = [" and also ", " and ", " aur ", " phir ", " fir ", " but ", " lekin ", " then "]
        for conj in conjunctions {
            normalized = normalized.replacingOccurrences(of: conj, with: "|", options: .caseInsensitive)
        }

        normalized = normalized.replacingOccurrences(
            of: #"\b(hai|hain|hoon|hu)\b\s+"#,
            with: "$1|",
            options: [.regularExpression, .caseInsensitive]
        )

        normalized = normalized.replacingOccurrences(
            of: #"\s+(?=(?:i need to|i have to|i must|i should|need to|have to|gotta|remind me to)\b)"#,
            with: "|",
            options: [.regularExpression, .caseInsensitive]
        )

        return normalized
            .components(separatedBy: "|")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 3 }
    }

    private func isVagueWorkloadIntro(_ lower: String) -> Bool {
        let introPhrases = [
            "saara kaam", "sara kaam", "bahut kaam", "bahaut kaam", "bohot kaam",
            "itna kaam", "so much work", "lots of work", "lot of work", "many things to do"
        ]
        return introPhrases.contains { lower.contains($0) }
    }

    private func isTaskClause(_ lower: String) -> Bool {
        let taskKeywords = [
            "need to ", "have to ", "got to ", "gotta ", "must ", "should ",
            "remind me to ", "don't forget to ", "todo", "to-do",
            "submit ", "finish ", "complete ", "call ", "email ", "message ",
            "buy ", "study ", "read ", "prepare ", "clean ", "pay ", "fix ",
            "write ", "revise ", "send ", "schedule ", "book ", "pack ",
            "karna", "karni", "karne", "krna", "krni",
            "banana", "banani", "banane",
            "padhna", "padhni", "padhne",
            "likhna", "likhni",
            "bhejna", "bhejni",
            "lana", "lani",
            "jana", "jaana",
            "dena", "lena",
            "dekhna", "seekhna", "sikhna", "karwana",
            "practical", "assignment", "exam", "file "
        ]
        return taskKeywords.contains { lower.contains($0) }
    }

    private func isFeelingClause(_ lower: String) -> Bool {
        let feelingKeywords = [
            "feel ", "feeling ", "anxious", "stress", "stressed", "overwhelmed",
            "tired", "exhausted", "sad", "worried", "scared", "nervous",
            "frustrated", "confused", "lonely", "happy", "grateful", "calm",
            "lag raha", "lag rahi", "tension", "ghabrahat", "thak", "bura lag",
            "darr", "dar lag", "pareshan", "samajh ni", "samajh nahi", "kya karu",
            "kya hoga", "kaise karu", "kaise karungi", "kaise karunga", "nahi lagi"
        ]
        return feelingKeywords.contains { lower.contains($0) }
    }

    private func summarizeFeeling(_ lower: String, original: String) -> String {
        if lower.contains("job") || lower.contains("placement") {
            return "Worried about placements and career outcomes"
        }
        if lower.contains("samajh") || lower.contains("kya karu") || lower.contains("confused") {
            return "Feeling overwhelmed and unsure where to start"
        }
        if lower.contains("kaise karu") || lower.contains("itna kaam") || lower.contains("overwhelmed") {
            return "Feeling pressured by how much needs to get done"
        }
        if lower.contains("stress") || lower.contains("tension") || lower.contains("anxious") {
            return "Feeling stressed and anxious"
        }
        if lower.contains("tired") || lower.contains("thak") || lower.contains("exhausted") {
            return "Feeling mentally or physically drained"
        }
        return capitalizeFirst(formatCase(original))
    }

    private func isIdeaClause(_ lower: String) -> Bool {
        let ideaKeywords = [
            "idea", "what if", "maybe ", "could try", "we can ", "i can ",
            "design ", "create ", "build ", "project ", "soch raha", "soch rahi",
            "try kar"
        ]
        return ideaKeywords.contains { lower.contains($0) }
    }

    private func cleanTaskTitle(_ raw: String) -> String {
        var result = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = [
            "i need to ", "i have to ", "i must ", "i should ", "i gotta ",
            "need to ", "have to ", "remind me to ", "don't forget to ",
            "mujhe ", "kal ", "aaj ", "today ", "tomorrow ", "also ", "then "
        ]
        for prefix in prefixes {
            if result.lowercased().hasPrefix(prefix) {
                result = String(result.dropFirst(prefix.count))
            }
        }
        let suffixes = [" hai", " hain", " hoon", " hu", " bhi hai"]
        for suffix in suffixes {
            if result.lowercased().hasSuffix(suffix) {
                result = String(result.dropLast(suffix.count))
            }
        }
        result = formatCase(result.trimmingCharacters(in: .whitespacesAndNewlines))
        return capitalizeFirst(result)
    }

    private func formatCase(_ text: String) -> String {
        if text == text.uppercased() && text.count > 4 {
            return text.lowercased()
        }
        return text
    }

    private func capitalizeFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.uppercased() + text.dropFirst()
    }
}
