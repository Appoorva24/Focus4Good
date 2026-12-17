import Foundation

// MARK: - ADHDDailyTip

struct ADHDDailyTip: Identifiable, Codable, Hashable {
    let id: Int
    let category: String
    let quote: String
    let author: String
    let actionableTip: String

    /// Computes today's tip based on the day of the year so it changes every calendar day.
    static func tip(for date: Date = Date()) -> ADHDDailyTip {
        let calendar = Calendar.current
        let dayOfYear = calendar.ordinality(of: .day, in: .year, for: date) ?? 1
        let index = abs(dayOfYear - 1) % allTips.count
        return allTips[index]
    }

    static func tip(at index: Int) -> ADHDDailyTip {
        let safeIndex = abs(index) % allTips.count
        return allTips[safeIndex]
    }

    static let allTips: [ADHDDailyTip] = [
        ADHDDailyTip(
            id: 1,
            category: "Working Memory",
            quote: "Your mind is for having ideas, not holding them.",
            author: "David Allen",
            actionableTip: "Braindump racing thoughts onto paper or voice memos to clear your working memory."
        ),
        ADHDDailyTip(
            id: 2,
            category: "Calm",
            quote: "You can't stop the waves, but you can learn to surf.",
            author: "Jon Kabat-Zinn",
            actionableTip: "A 4-second inhale followed by a slow 6-second exhale signals your brain to ease tension."
        ),
        ADHDDailyTip(
            id: 3,
            category: "Mindfulness",
            quote: "Feelings come and go like clouds in a windy sky. Conscious breathing is my anchor.",
            author: "Thich Nhat Hanh",
            actionableTip: "Pause for three slow breaths whenever your mind feels scattered."
        ),
        ADHDDailyTip(
            id: 4,
            category: "Systems",
            quote: "You do not rise to the level of your goals. You fall to the level of your systems.",
            author: "James Clear",
            actionableTip: "Keep your daily tools visible and friction-free so starting feels natural."
        ),
        ADHDDailyTip(
            id: 5,
            category: "Momentum",
            quote: "Start where you are. Use what you have. Do what you can.",
            author: "Arthur Ashe",
            actionableTip: "Give yourself permission to do just 2 minutes of a task to break initial friction."
        ),
        ADHDDailyTip(
            id: 6,
            category: "Pacing",
            quote: "Nature does not hurry, yet everything is accomplished.",
            author: "Lao Tzu",
            actionableTip: "Give yourself a short buffer between tasks rather than forcing an abrupt switch."
        ),
        ADHDDailyTip(
            id: 7,
            category: "Rest",
            quote: "Almost everything will work again if you unplug it for a few minutes, including you.",
            author: "Anne Lamott",
            actionableTip: "Scheduled micro-rests before burnout prevent prolonged fatigue."
        ),
        ADHDDailyTip(
            id: 8,
            category: "Task Initiation",
            quote: "A journey of a thousand miles begins with a single step.",
            author: "Lao Tzu",
            actionableTip: "Make the first step small enough that it feels effortless to begin."
        ),
        ADHDDailyTip(
            id: 9,
            category: "Overthinking",
            quote: "We suffer more often in imagination than in reality.",
            author: "Seneca",
            actionableTip: "Write down what is worrying you to separate facts from overwhelm."
        ),
        ADHDDailyTip(
            id: 10,
            category: "Fresh Start",
            quote: "With the new day comes new strength and new thoughts.",
            author: "Eleanor Roosevelt",
            actionableTip: "Let go of yesterday's unfinished list and pick one small win for today."
        ),
        ADHDDailyTip(
            id: 11,
            category: "Neurodiversity",
            quote: "Having ADHD is like having a Ferrari engine for a brain with bicycle brakes.",
            author: "Edward Hallowell",
            actionableTip: "Work with your natural energy rhythms instead of forcing rigid routines."
        ),
        ADHDDailyTip(
            id: 12,
            category: "Focus",
            quote: "You have power over your mind—not outside events. Realize this, and you will find strength.",
            author: "Marcus Aurelius",
            actionableTip: "Anchor your attention to the single next action right in front of you."
        ),
        ADHDDailyTip(
            id: 13,
            category: "Resilience",
            quote: "The best way out is always through.",
            author: "Robert Frost",
            actionableTip: "Begin with the easiest 5-minute piece of a difficult task."
        ),
        ADHDDailyTip(
            id: 14,
            category: "Peace",
            quote: "Do not anticipate trouble, or worry about what may never happen. Keep in the sunlight.",
            author: "Benjamin Franklin",
            actionableTip: "Step away from screens for two minutes of quiet breathing when overwhelmed."
        ),
        ADHDDailyTip(
            id: 15,
            category: "Calm",
            quote: "Smile, breathe, and go slowly.",
            author: "Thich Nhat Hanh",
            actionableTip: "Slow your pace deliberately during transitions between activities."
        ),
        ADHDDailyTip(
            id: 16,
            category: "Presence",
            quote: "Wherever you are, be all there.",
            author: "Jim Elliot",
            actionableTip: "Close extra tabs and focus on one thing at a time."
        ),
        ADHDDailyTip(
            id: 17,
            category: "Awareness",
            quote: "The present moment is filled with joy and happiness. If you are attentive, you will see it.",
            author: "Thich Nhat Hanh",
            actionableTip: "Notice one small sensory detail around you to ground yourself."
        ),
        ADHDDailyTip(
            id: 18,
            category: "Perfectionism",
            quote: "Perfection is the enemy of progress.",
            author: "Winston Churchill",
            actionableTip: "Aim for a rough first draft rather than waiting for ideal conditions."
        ),
        ADHDDailyTip(
            id: 19,
            category: "Self-Compassion",
            quote: "Talk to yourself like you would to someone you love.",
            author: "Brené Brown",
            actionableTip: "Replace harsh self-criticism with curiosity on low-capacity days."
        ),
        ADHDDailyTip(
            id: 20,
            category: "Micro-Wins",
            quote: "Small deeds done are better than great deeds planned.",
            author: "Peter Marshall",
            actionableTip: "Celebrate finishing one small task before moving on."
        ),
        ADHDDailyTip(
            id: 21,
            category: "Action",
            quote: "Waste no more time arguing about what a good man should be. Be one.",
            author: "Marcus Aurelius",
            actionableTip: "Turn one intention into an immediate two-minute action."
        ),
        ADHDDailyTip(
            id: 22,
            category: "Consistency",
            quote: "It does not matter how slowly you go as long as you do not stop.",
            author: "Confucius",
            actionableTip: "Short, steady sessions build more momentum than sporadic marathons."
        ),
        ADHDDailyTip(
            id: 23,
            category: "Stillness",
            quote: "The quieter you become, the more you are able to hear.",
            author: "Rumi",
            actionableTip: "Try two minutes of gentle ambient sound to settle sensory overload."
        ),
        ADHDDailyTip(
            id: 24,
            category: "Sanctuary",
            quote: "Within you, there is a stillness and a sanctuary to which you can retreat at any time.",
            author: "Hermann Hesse",
            actionableTip: "Use breathing or muscle relaxation whenever you need a reset."
        ),
        ADHDDailyTip(
            id: 25,
            category: "Patience",
            quote: "Be patient toward all that is unsolved in your heart and try to love the questions themselves.",
            author: "Rainer Maria Rilke",
            actionableTip: "Give big decisions space rather than rushing under pressure."
        ),
        ADHDDailyTip(
            id: 26,
            category: "Progress",
            quote: "Little by little, one travels far.",
            author: "J.R.R. Tolkien",
            actionableTip: "Break overwhelming goals into bite-sized 15-minute blocks."
        ),
        ADHDDailyTip(
            id: 27,
            category: "Clarity",
            quote: "Nothing diminishes anxiety faster than action.",
            author: "Walter Anderson",
            actionableTip: "Pick the smallest visible step and start a short focus timer."
        ),
        ADHDDailyTip(
            id: 28,
            category: "Kindness",
            quote: "With self-compassion, we give ourselves the same kindness and care we'd give to a good friend.",
            author: "Kristin Neff",
            actionableTip: "Forgive yourself for detours and gently return to what matters."
        ),
        ADHDDailyTip(
            id: 29,
            category: "Serenity",
            quote: "Calm mind brings inner strength and self-confidence, so that's very important for good health.",
            author: "Dalai Lama",
            actionableTip: "Protect quiet space in your day for decompression."
        ),
        ADHDDailyTip(
            id: 30,
            category: "Mindset",
            quote: "One small positive thought in the morning can change your whole day.",
            author: "Dalai Lama",
            actionableTip: "Set one gentle intention before checking messages."
        ),
        ADHDDailyTip(
            id: 31,
            category: "Intentionality",
            quote: "How we spend our days is, of course, how we spend our lives.",
            author: "Annie Dillard",
            actionableTip: "Focus on one meaningful priority today rather than everything at once."
        )
    ]
}
