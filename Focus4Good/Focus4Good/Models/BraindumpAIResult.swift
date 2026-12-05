import Foundation

// MARK: - AI Segregated Braindump Result

struct BraindumpAIResult: Codable, Hashable {
    var tasks: [ExtractedTask]
    var feelings: [String]
    var ideas: [String]
    var notes: [String]

    enum CodingKeys: String, CodingKey {
        case tasks, feelings, ideas, notes
    }

    init(
        tasks: [ExtractedTask] = [],
        feelings: [String] = [],
        ideas: [String] = [],
        notes: [String] = []
    ) {
        self.tasks = tasks
        self.feelings = feelings
        self.ideas = ideas
        self.notes = notes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tasks = (try? c.decodeIfPresent([ExtractedTask].self, forKey: .tasks)) ?? []
        feelings = (try? c.decodeIfPresent([String].self, forKey: .feelings)) ?? []
        ideas = (try? c.decodeIfPresent([String].self, forKey: .ideas)) ?? []
        notes = (try? c.decodeIfPresent([String].self, forKey: .notes)) ?? []
    }

    var isEmpty: Bool {
        tasks.isEmpty && feelings.isEmpty && ideas.isEmpty && notes.isEmpty
    }
}

// MARK: - Extracted Task Item

struct ExtractedTask: Identifiable, Codable, Hashable {
    var id: UUID
    var title: String
    var estimatedMinutes: Int
    var priority: UserTask.Priority
    var isSelected: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case estimatedMinutes = "estimated_minutes"
        case priority
    }

    init(
        id: UUID = UUID(),
        title: String,
        estimatedMinutes: Int = 25,
        priority: UserTask.Priority = .none,
        isSelected: Bool = true
    ) {
        self.id = id
        self.title = title
        self.estimatedMinutes = min(max(estimatedMinutes, 5), 240)
        self.priority = priority
        self.isSelected = isSelected
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        title = try c.decode(String.self, forKey: .title).trimmingCharacters(in: .whitespacesAndNewlines)

        let rawDuration = (try? c.decodeIfPresent(Int.self, forKey: .estimatedMinutes)) ?? 25
        estimatedMinutes = min(max(rawDuration, 5), 240)

        let rawPriority = (try? c.decodeIfPresent(String.self, forKey: .priority))?.lowercased() ?? "none"
        priority = UserTask.Priority(rawValue: rawPriority) ?? .none

        isSelected = true
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(estimatedMinutes, forKey: .estimatedMinutes)
        try c.encode(priority.rawValue, forKey: .priority)
    }

    func toUserTask(userId: UUID, scheduledDate: Date) -> UserTask {
        UserTask(
            userId: userId,
            categoryId: nil,
            title: title,
            scheduledDate: scheduledDate,
            endDate: nil,
            scheduledTime: nil,
            repeatType: .never,
            priority: priority,
            difficulty: .none,
            isCompleted: false,
            estimatedDuration: estimatedMinutes,
            createdAt: Date()
        )
    }
}
