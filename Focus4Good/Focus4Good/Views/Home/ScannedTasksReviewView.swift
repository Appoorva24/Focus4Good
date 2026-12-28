import SwiftUI

// MARK: - Scanned Tasks Review View
/// Allows users to review OCR-extracted handwritten task drafts,
/// inspect uncertain fields transparently, edit any task detail,
/// and confirm saving into TaskStore and Supabase.

struct ScannedTasksReviewView: View {
    @Binding var scannedTasks: [ScannedTask]
    var onDismissAll: () -> Void

    @Environment(TaskStore.self) private var taskStore
    @Environment(UserStore.self) private var userStore
    @Environment(\.dismiss) private var dismiss

    @State private var batchDate = Date()
    @State private var isSaving = false
    @State private var showSuccess = false
    @State private var saveError: String?
    @State private var savedCount = 0

    private var selectedTasks: [ScannedTask] {
        scannedTasks.filter { $0.isSelected && !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var reviewCount: Int {
        scannedTasks.filter { $0.isSelected && $0.needsReview }.count
    }

    var body: some View {
        VStack(spacing: 0) {
            // Summary header
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(scannedTasks.count) tasks recognized")
                        .font(.headline)
                        .foregroundStyle(AppTheme.warmTextPrimary)
                    HStack(spacing: 8) {
                        Text("\(selectedTasks.count) selected")
                            .font(.subheadline)
                            .foregroundStyle(AppTheme.warmTextSecondary)
                        if reviewCount > 0 {
                            Text("• \(reviewCount) need review")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(AppTheme.orange)
                        }
                    }
                }
                Spacer()

                Button {
                    let allSelected = scannedTasks.allSatisfy { $0.isSelected }
                    for i in scannedTasks.indices {
                        scannedTasks[i].isSelected = !allSelected
                    }
                } label: {
                    Text(scannedTasks.allSatisfy { $0.isSelected } ? "Deselect All" : "Select All")
                        .font(.subheadline.bold())
                        .foregroundStyle(AppTheme.orange)
                }
            }
            .padding(16)

            Divider()

            // Optional batch schedule date helper
            HStack(spacing: 10) {
                Image(systemName: "calendar")
                    .foregroundStyle(AppTheme.orange)
                DatePicker("Default Date", selection: $batchDate, displayedComponents: .date)
                    .labelsHidden()
                Spacer()
                Button("Apply to Undated") {
                    for i in scannedTasks.indices where scannedTasks[i].scheduledDate == nil {
                        scannedTasks[i].scheduledDate = batchDate
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.orange)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(AppTheme.orange.opacity(0.12)))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider()

            // Editable draft list
            List {
                ForEach($scannedTasks) { $task in
                    ScannedTaskRow(task: $task)
                }
            }
            .listStyle(.plain)

            Divider()

            // Confirm & Save button
            Button {
                saveTasks()
            } label: {
                HStack(spacing: 10) {
                    if isSaving {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                        Text("Add \(selectedTasks.count) Task\(selectedTasks.count == 1 ? "" : "s")")
                            .font(.headline)
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(
                    Group {
                        if selectedTasks.isEmpty {
                            Capsule().fill(Color(.systemGray4))
                        } else {
                            Capsule().fill(
                                LinearGradient(
                                    colors: [AppTheme.orange, Color(hex: "F4845F")],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                        }
                    }
                )
                .shadow(color: selectedTasks.isEmpty ? .clear : AppTheme.orange.opacity(0.3), radius: 10, y: 4)
            }
            .disabled(selectedTasks.isEmpty || isSaving)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .navigationTitle("Review Tasks")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Tasks Added!", isPresented: $showSuccess) {
            Button("Done") {
                onDismissAll()
            }
        } message: {
            Text("\(savedCount) task\(savedCount == 1 ? "" : "s") added to your schedule.")
        }
        .alert("Could Not Save Tasks", isPresented: Binding(
            get: { saveError != nil },
            set: { if !$0 { saveError = nil } }
        ), presenting: saveError) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    private func saveTasks() {
        let drafts = selectedTasks
        guard !drafts.isEmpty else { return }

        guard let userId = userStore.currentUser?.id else {
            saveError = "Please sign in to save scanned tasks."
            return
        }
        isSaving = true
        saveError = nil
        taskStore.errorMessage = nil

        let tasksToCreate: [UserTask] = drafts.map { draft in
            UserTask(
                userId: userId,
                categoryId: nil,
                title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
                scheduledDate: draft.scheduledDate,
                endDate: nil,
                scheduledTime: draft.scheduledTime,
                repeatType: .never,
                priority: draft.priority,
                difficulty: draft.difficulty,
                isCompleted: false,
                estimatedDuration: draft.estimatedDuration ?? 25,
                createdAt: Date()
            )
        }

        Task {
            await taskStore.addTasksBatch(tasksToCreate)
            await MainActor.run {
                isSaving = false
                if let err = taskStore.errorMessage {
                    saveError = err
                } else {
                    savedCount = tasksToCreate.count
                    showSuccess = true
                }
            }
        }
    }
}

// MARK: - Scanned Task Row

struct ScannedTaskRow: View {
    @Binding var task: ScannedTask
    @State private var showDateEditor = false
    @State private var showTimeEditor = false

    private var durationMinutes: Int {
        task.estimatedDuration ?? 25
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                // Selection checkbox
                Button {
                    task.isSelected.toggle()
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(task.isSelected ? AppTheme.orange : Color(.systemGray3), lineWidth: 1.5)
                            .frame(width: 22, height: 22)
                        if task.isSelected {
                            Image(systemName: "checkmark")
                                .font(.caption.bold())
                                .foregroundStyle(AppTheme.orange)
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 2)

                VStack(alignment: .leading, spacing: 6) {
                    TextField("Task name", text: $task.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(task.isSelected ? AppTheme.warmTextPrimary : AppTheme.warmTextSecondary)

                    if task.needsReview {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.caption2)
                                Text(task.reviewHints.joined(separator: " • "))
                                    .font(.caption2.weight(.medium))
                            }
                            .foregroundStyle(AppTheme.orange)

                            Text("Scanned: \"\(task.rawText)\"")
                                .font(.caption2)
                                .foregroundStyle(AppTheme.warmTextSecondary)
                                .lineLimit(2)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(AppTheme.orange.opacity(0.08))
                        )
                    }
                }
            }

            // Editable date, time, duration, priority, difficulty controls
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    // Date chip
                    Button {
                        if task.scheduledDate == nil {
                            task.scheduledDate = Date()
                            showDateEditor = true
                        } else {
                            showDateEditor.toggle()
                        }
                    } label: {
                        Label(dateLabel, systemImage: "calendar")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(task.scheduledDate != nil ? AppTheme.orange : AppTheme.warmTextSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(task.scheduledDate != nil ? AppTheme.orange.opacity(0.12) : Color(.systemGray6))
                            )
                    }
                    .buttonStyle(.plain)

                    // Time chip
                    Button {
                        if task.scheduledTime == nil {
                            task.scheduledTime = Date()
                            showTimeEditor = true
                        } else {
                            showTimeEditor.toggle()
                        }
                    } label: {
                        Label(timeLabel, systemImage: "clock")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(task.scheduledTime != nil ? AppTheme.orange : AppTheme.warmTextSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                Capsule()
                                    .fill(task.scheduledTime != nil ? AppTheme.orange.opacity(0.12) : Color(.systemGray6))
                            )
                    }
                    .buttonStyle(.plain)

                    // Duration chip / stepper
                    Menu {
                        ForEach([15, 25, 30, 45, 60, 90, 120], id: \.self) { mins in
                            Button("\(mins) min") { task.estimatedDuration = mins }
                        }
                    } label: {
                        Label(durationLabel, systemImage: "timer")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppTheme.warmTextPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color(.systemGray6)))
                    }

                    // Priority menu
                    Menu {
                        ForEach(UserTask.Priority.allCases, id: \.self) { p in
                            Button(p.displayName) { task.priority = p }
                        }
                    } label: {
                        Label(task.priority == .none ? "Priority" : task.priority.displayName, systemImage: "flag")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(task.priority == .none ? AppTheme.warmTextSecondary : AppTheme.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color(.systemGray6)))
                    }

                    // Difficulty menu
                    Menu {
                        ForEach(UserTask.Difficulty.allCases, id: \.self) { d in
                            Button(d.displayName) { task.difficulty = d }
                        }
                    } label: {
                        Label(task.difficulty == .none ? "Difficulty" : task.difficulty.displayName, systemImage: "flame")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(task.difficulty == .none ? AppTheme.warmTextSecondary : AppTheme.orange)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color(.systemGray6)))
                    }
                }
                .padding(.leading, 34)
            }

            if showDateEditor, task.scheduledDate != nil {
                HStack {
                    DatePicker(
                        "Date",
                        selection: Binding(
                            get: { task.scheduledDate ?? Date() },
                            set: { task.scheduledDate = $0 }
                        ),
                        displayedComponents: .date
                    )
                    .labelsHidden()

                    Button("Clear") {
                        task.scheduledDate = nil
                        showDateEditor = false
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                }
                .padding(.leading, 34)
            }

            if showTimeEditor, task.scheduledTime != nil {
                HStack {
                    DatePicker(
                        "Time",
                        selection: Binding(
                            get: { task.scheduledTime ?? Date() },
                            set: { task.scheduledTime = $0 }
                        ),
                        displayedComponents: .hourAndMinute
                    )
                    .labelsHidden()

                    Button("Clear") {
                        task.scheduledTime = nil
                        showTimeEditor = false
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                }
                .padding(.leading, 34)
            }
        }
        .padding(.vertical, 6)
        .opacity(task.isSelected ? 1.0 : 0.45)
    }

    private var dateLabel: String {
        guard let date = task.scheduledDate else { return "No date" }
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Today" }
        if cal.isDateInTomorrow(date) { return "Tomorrow" }
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter.string(from: date)
    }

    private var timeLabel: String {
        guard let time = task.scheduledTime else { return "No time" }
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        return formatter.string(from: time)
    }

    private var durationLabel: String {
        if let mins = task.estimatedDuration {
            return "\(mins) min"
        }
        return "25 min (default)"
    }
}
