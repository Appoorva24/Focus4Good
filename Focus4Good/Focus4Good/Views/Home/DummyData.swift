import Foundation

struct DummyData {

    static let currentUser = User(
        id: UUID(uuidString: "6E56A708-77CF-4AB9-BEDE-687E092E0CC5") ?? UUID(),
        fullName: "Shreya Singh",
        email: "singhshreya0422@gmail.com",
        profileImageUrl: nil,
        authProvider: "email",
        focusPoints: 0,
        currentLevel: 1,
        bestStreak: 0,
        currentStreak: 0
    )

    // No pre-loaded tasks — user adds their own
    static let tasks: [UserTask] = []

    static let ngos: [NGO] = [
        NGO(
            id: UUID(),
            name: "Sondhara Welfare Trust",
            location: "Maharashtra, India",
            mission: "Empowering communities through sustainable development, education, and welfare programs.",
            founderName: "Sondhara Trust",
            founderPhone: "+91-00000-00000",
            imageName: "sondhara_logo",
            studentCount: 38000,
            yearsActive: 15,
            projectCount: 12,
            isVerified: true,
            galleryImages: ["ngo", "ngo", "ngo", "ngo"]
        )
    ]

    static func volunteerEvents(for ngoId: UUID) -> [VolunteerEvent] {
        [
            VolunteerEvent(
                id: UUID(),
                ngoId: ngoId,
                title: "Teaching Drive — South Delhi",
                location: "South Delhi",
                eventDate: Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date(),
                participantCount: 24
            ),
            VolunteerEvent(
                id: UUID(),
                ngoId: ngoId,
                title: "Community Awareness Walk",
                location: "Connaught Place, Delhi",
                eventDate: Calendar.current.date(byAdding: .day, value: 14, to: Date()) ?? Date(),
                participantCount: 50
            )
        ]
    }



    static let onboardingPages: [(title: String, subtitle: String, imageName: String)] = [
        ("Struggling with ADHD?", "When your mind feels like it's doing a hundred things at once, let's take it one small step at a time.", "o1"),
        ("Make Your Day Feel Manageable", "Plan tasks, build focus with Pomodoro, and find your next step with Rescue Me.", "o2"),
        ("Find Your Calm", "Reset with breathing, relaxation and ASMR tools.", "o4"),
        ("See How Far You've Come", "Celebrate every small win. Track your weekly and monthly progress, completed tasks, focus time and growing streaks.", "onboarding_progress")
    ]
}
