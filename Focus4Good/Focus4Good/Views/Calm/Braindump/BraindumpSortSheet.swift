import SwiftUI

struct BraindumpSortSheet: View {
    let entryText: String
    var entryTitle: String? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(UserStore.self) private var userStore
    @Environment(TaskStore.self) private var taskStore

    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var usedOfflineFallback = false
    @State private var fallbackReason: String?

    @State private var extractedTasks: [ExtractedTask] = []
    @State private var feelings: [String] = []
    @State private var ideas: [String] = []
    @State private var notes: [String] = []

    @State private var scheduleForTomorrow = false
    @State private var isAddingToPlanner = false
    @State private var tasksAddedCount: Int?
    @State private var tasksDismissed = false

    private var selectedTasks: [ExtractedTask] {
        extractedTasks.filter { $0.isSelected }
    }

    private var targetDate: Date {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return scheduleForTomorrow
            ? (cal.date(byAdding: .day, value: 1, to: today) ?? today)
            : today
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.appGradient.ignoresSafeArea()

                if isLoading {
                    loadingView
                } else if let error = errorMessage {
                    errorView(error)
                } else if extractedTasks.isEmpty && feelings.isEmpty && ideas.isEmpty && notes.isEmpty && !tasksDismissed && tasksAddedCount == nil {
                    emptyResultView
                } else {
                    sortedContentView
                }
            }
            .navigationTitle("Sort Thoughts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.warmTextPrimary)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(.ultraThinMaterial))
                    }
                }
            }
            .task {
                await runSort()
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - States

    private var loadingView: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(AppTheme.orange.opacity(0.14))
                    .frame(width: 84, height: 84)
                Image(systemName: "sparkles")
                    .font(.system(size: 34))
                    .foregroundStyle(AppTheme.orange)
            }

            ProgressView()
                .tint(AppTheme.orange)

            VStack(spacing: 6) {
                Text("Sorting your thoughts…")
                    .font(.headline)
                    .foregroundStyle(AppTheme.warmTextPrimary)

                Text("Separating tasks, feelings, and ideas")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.warmTextSecondary)
            }
        }
        .padding()
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 40))
                .foregroundStyle(AppTheme.amber)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(AppTheme.warmTextSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            Button("Try Again") {
                Task { await runSort() }
            }
            .buttonStyle(.borderedProminent)
            .tint(AppTheme.orange)
        }
    }

    private var emptyResultView: some View {
        VStack(spacing: 14) {
            Image(systemName: "brain.head.profile")
                .font(.system(size: 44))
                .foregroundStyle(AppTheme.orange.opacity(0.7))

            Text("Nothing to categorize yet")
                .font(.headline)
                .foregroundStyle(AppTheme.warmTextPrimary)

            Text("Write or speak a bit more about what's on your mind and try sorting again.")
                .font(.subheadline)
                .foregroundStyle(AppTheme.warmTextSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
        }
    }

    // MARK: - Main Content

    private var sortedContentView: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {

                if let title = entryTitle, !title.isEmpty {
                    Text(title)
                        .font(.title3.bold())
                        .foregroundStyle(AppTheme.warmTextPrimary)
                }

                if usedOfflineFallback {
                    HStack(spacing: 8) {
                        Image(systemName: "bolt.horizontal.fill")
                            .font(.caption)
                            .foregroundStyle(AppTheme.amber)
                        Text(fallbackReason.map { "Smart local sort active (\($0))" } ?? "Smart local sort active — deploy Supabase `sort-braindump` for Gemini AI.")
                            .font(.caption)
                            .foregroundStyle(AppTheme.warmTextSecondary)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AppTheme.amber.opacity(0.12))
                    )
                }

                // 1. Tasks Category (Interactive Planner Add/Reject)
                if let addedCount = tasksAddedCount {
                    tasksAddedBanner(count: addedCount)
                } else if !tasksDismissed && !extractedTasks.isEmpty {
                    tasksSectionCard
                }

                // 2. Feelings & Emotions
                if !feelings.isEmpty {
                    categoryCard(
                        title: "Feelings & Emotions",
                        icon: "heart.fill",
                        tint: AppTheme.rose,
                        items: feelings
                    )
                }

                // 3. Ideas
                if !ideas.isEmpty {
                    categoryCard(
                        title: "Ideas",
                        icon: "lightbulb.fill",
                        tint: AppTheme.amber,
                        items: ideas
                    )
                }

                // 4. Notes & Reminders
                if !notes.isEmpty {
                    categoryCard(
                        title: "Other Thoughts",
                        icon: "note.text",
                        tint: AppTheme.sky,
                        items: notes
                    )
                }
            }
            .padding(20)
            .padding(.bottom, 24)
        }
    }

    // MARK: - Tasks Section Card

    private var tasksSectionCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "checklist")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AppTheme.orange))

                VStack(alignment: .leading, spacing: 2) {
                    Text("Tasks Found")
                        .font(.headline)
                        .foregroundStyle(AppTheme.warmTextPrimary)
                    Text("Do you want to add these to your Planner?")
                        .font(.caption)
                        .foregroundStyle(AppTheme.warmTextSecondary)
                }

                Spacer()
            }

            // Target date toggle (Today / Tomorrow)
            Picker("Schedule For", selection: $scheduleForTomorrow) {
                Text("Today").tag(false)
                Text("Tomorrow").tag(true)
            }
            .pickerStyle(.segmented)

            Divider()

            VStack(spacing: 10) {
                ForEach($extractedTasks) { $task in
                    HStack(spacing: 12) {
                        Button {
                            task.isSelected.toggle()
                        } label: {
                            Image(systemName: task.isSelected ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(task.isSelected ? AppTheme.orange : Color(.systemGray3))
                        }
                        .buttonStyle(.plain)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(task.title)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(task.isSelected ? AppTheme.warmTextPrimary : AppTheme.warmTextSecondary)
                                .strikethrough(!task.isSelected)

                            HStack(spacing: 6) {
                                Label("\(task.estimatedMinutes)m", systemImage: "clock")
                                    .font(.caption2)
                                    .foregroundStyle(AppTheme.warmTextSecondary)

                                if task.priority != .none {
                                    Text(task.priority.rawValue.capitalized)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(task.priority == .high ? AppTheme.destructive : AppTheme.orange)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(AppTheme.orange.opacity(0.12)))
                                }
                            }
                        }

                        Spacer()

                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                extractedTasks.removeAll { $0.id == task.id }
                                if extractedTasks.isEmpty {
                                    tasksDismissed = true
                                }
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(AppTheme.warmTextSecondary)
                                .padding(6)
                                .background(Circle().fill(Color(.systemGray6)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Discard task")
                    }
                    .padding(.vertical, 4)
                }
            }

            // Add or Reject Action Buttons
            VStack(spacing: 10) {
                Button {
                    addSelectedTasksToPlanner()
                } label: {
                    HStack(spacing: 8) {
                        if isAddingToPlanner {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "calendar.badge.plus")
                            Text("Add to Planner (\(selectedTasks.count))")
                        }
                    }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(
                        Capsule().fill(
                            selectedTasks.isEmpty
                                ? AnyShapeStyle(AppTheme.orange.opacity(0.4))
                                : AnyShapeStyle(AppTheme.buttonGradient)
                        )
                    )
                }
                .disabled(selectedTasks.isEmpty || isAddingToPlanner)
                .buttonStyle(.plain)

                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        extractedTasks = []
                        tasksDismissed = true
                    }
                } label: {
                    Text("No, Don't Add Tasks")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(AppTheme.warmTextSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(hex: "FFF7ED"))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppTheme.orange.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: AppTheme.orange.opacity(0.08), radius: 8, x: 0, y: 4)
    }

    private func tasksAddedBanner(count: Int) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(AppTheme.sage)

            VStack(alignment: .leading, spacing: 2) {
                Text("Added \(count) \(count == 1 ? "task" : "tasks") to Planner")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(AppTheme.warmTextPrimary)
                Text(scheduleForTomorrow ? "Scheduled for tomorrow in your Schedule." : "Scheduled for today in your Schedule.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.warmTextSecondary)
            }
            Spacer()
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(hex: "FFF7ED"))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppTheme.orange.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: AppTheme.orange.opacity(0.08), radius: 8, x: 0, y: 4)
    }

    // MARK: - Non-Task Category Card

    private func categoryCard(title: String, icon: String, tint: Color, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint))

                Text(title)
                    .font(.headline)
                    .foregroundStyle(AppTheme.warmTextPrimary)

                Spacer()

                Text("\(items.count)")
                    .font(.caption.bold())
                    .foregroundStyle(tint)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(tint.opacity(0.12)))
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(tint)
                            .frame(width: 6, height: 6)
                            .padding(.top, 7)

                        Text(item)
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.warmTextPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(hex: "FFF7ED"))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppTheme.orange.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: AppTheme.orange.opacity(0.08), radius: 8, x: 0, y: 4)
    }

    // MARK: - Actions

    private func runSort() async {
        isLoading = true
        errorMessage = nil
        do {
            let outcome = try await BraindumpAIService.shared.sortThoughts(entryText)
            extractedTasks = outcome.result.tasks
            feelings = outcome.result.feelings
            ideas = outcome.result.ideas
            notes = outcome.result.notes
            usedOfflineFallback = outcome.usedOfflineFallback
            fallbackReason = outcome.fallbackReason
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func addSelectedTasksToPlanner() {
        let chosen = selectedTasks
        guard !chosen.isEmpty else { return }

        isAddingToPlanner = true
        let userId = userStore.currentUser?.id ?? DummyData.currentUser.id
        let newTasks = chosen.map { $0.toUserTask(userId: userId, scheduledDate: targetDate) }

        Task {
            await taskStore.addTasksBatch(newTasks)
            isAddingToPlanner = false
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                tasksAddedCount = newTasks.count
                extractedTasks = []
            }
        }
    }
}

#Preview {
    BraindumpSortSheet(
        entryText: "I need to submit my DSA assignment tomorrow, call mom in the evening, and I am feeling really overwhelmed with exams."
    )
    .environment(UserStore.shared)
    .environment(TaskStore.shared)
}
