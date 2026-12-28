import SwiftUI

struct AddTaskSheet: View {
    @Environment(TaskStore.self) private var taskStore
    @Environment(UserStore.self) private var userStore
    @Environment(\.dismiss) private var dismiss

    var initialDate: Date?
    var editingTask: UserTask?

    @State private var title = ""
    @State private var isDateEnabled = false
    @State private var selectedDate = Date()
    @State private var isEndDateEnabled = false
    @State private var endDate = Date()
    @State private var isTimeEnabled = false
    @State private var selectedTime = Date()
    @State private var repeatType: UserTask.RepeatType = .never
    @State private var priority: UserTask.Priority = .none
    @State private var difficulty: UserTask.Difficulty = .none
    @State private var estimatedDuration = 25

    private var isEditing: Bool { editingTask != nil }

    init(initialDate: Date? = nil, editingTask: UserTask? = nil) {
        self.initialDate = initialDate
        self.editingTask = editingTask
        if let task = editingTask {
            let baseDate = task.scheduledDate ?? initialDate ?? Date()
            _title = State(initialValue: task.title)
            _isDateEnabled = State(initialValue: task.scheduledDate != nil)
            _selectedDate = State(initialValue: baseDate)
            _isEndDateEnabled = State(initialValue: task.endDate != nil)
            _endDate = State(initialValue: task.endDate ?? baseDate)
            _isTimeEnabled = State(initialValue: task.scheduledTime != nil)
            _selectedTime = State(initialValue: task.scheduledTime ?? Date())
            _repeatType = State(initialValue: task.repeatType)
            _priority = State(initialValue: task.priority)
            _difficulty = State(initialValue: task.difficulty)
            _estimatedDuration = State(initialValue: task.estimatedDuration ?? 25)
        } else {
            let date = initialDate ?? Date()
            _selectedDate = State(initialValue: date)
            _isDateEnabled = State(initialValue: false)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.pageGradient.ignoresSafeArea()
                
                List {
                    Section {
                        TextField("Task Name", text: $title).font(.body).foregroundStyle(AppTheme.warmTextPrimary)
                    } header: { Text("Task Name").foregroundStyle(AppTheme.warmTextPrimary).textCase(nil) }
                    .listRowBackground(AppTheme.cardBg)

                Section {
                    Toggle(isOn: $isDateEnabled.animation()) {
                        Label("Start Date", systemImage: "calendar")
                            .foregroundStyle(AppTheme.warmTextPrimary)
                    }
                    .tint(AppTheme.orange)

                    if isDateEnabled {
                        DatePicker("", selection: $selectedDate, displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .tint(AppTheme.orange)
                            .onChange(of: selectedDate) { _, newDate in
                                if endDate < newDate {
                                    endDate = newDate
                                }
                            }
                    }

                    Toggle(isOn: $isEndDateEnabled.animation()) {
                        Label("End Date", systemImage: "calendar.badge.clock")
                            .foregroundStyle(isDateEnabled ? AppTheme.warmTextPrimary : AppTheme.warmTextSecondary)
                    }
                    .tint(AppTheme.orange)
                    .disabled(!isDateEnabled)
                    .onChange(of: isDateEnabled) { _, enabled in
                        if !enabled {
                            isEndDateEnabled = false
                        }
                    }

                    if isDateEnabled && isEndDateEnabled {
                        DatePicker("", selection: $endDate, in: selectedDate..., displayedComponents: .date)
                            .datePickerStyle(.graphical)
                            .tint(AppTheme.orange)
                    }

                    Toggle(isOn: $isTimeEnabled.animation()) {
                        Label("Time", systemImage: "clock")
                            .foregroundStyle(AppTheme.warmTextPrimary)
                    }
                    .tint(AppTheme.orange)

                    if isTimeEnabled {
                        DatePicker("", selection: $selectedTime, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel)
                            .tint(AppTheme.orange)
                    }
                } header: { Text("Date & Time").foregroundStyle(AppTheme.warmTextPrimary).textCase(nil) }
                .listRowBackground(AppTheme.cardBg)

                Section {
                    Picker(selection: $repeatType) {
                        ForEach(UserTask.RepeatType.allCases, id: \.self) { type in
                            Text(type.displayName).tag(type)
                        }
                    } label: {
                        Label("Repeat", systemImage: "arrow.2.circlepath")
                            .foregroundStyle(AppTheme.warmTextPrimary)
                    }
                    .pickerStyle(.menu)
                    .tint(AppTheme.warmTextPrimary)
                    
                    Picker(selection: $priority) {
                        ForEach(UserTask.Priority.allCases, id: \.self) { level in
                            Text(level.displayName).tag(level)
                        }
                    } label: {
                        Label("Priority", systemImage: "flag")
                            .foregroundStyle(AppTheme.warmTextPrimary)
                    }
                    .pickerStyle(.menu)
                    .tint(AppTheme.warmTextPrimary)

                    Picker(selection: $difficulty) {
                        ForEach(UserTask.Difficulty.allCases, id: \.self) { diff in
                            Text(diff.displayName).tag(diff)
                        }
                    } label: {
                        Label("Difficulty", systemImage: "flame")
                            .foregroundStyle(AppTheme.warmTextPrimary)
                    }
                    .pickerStyle(.menu)
                    .tint(AppTheme.warmTextPrimary)
                } header: { Text("Repeat & Priority").foregroundStyle(AppTheme.warmTextPrimary).textCase(nil) }
                .listRowBackground(AppTheme.cardBg)

                Section {
                    HStack {
                        Label("Duration", systemImage: "timer")
                            .foregroundStyle(AppTheme.warmTextPrimary)
                        Spacer()
                        Stepper("\(estimatedDuration) min", value: $estimatedDuration, in: 5...240, step: 5)
                            .fixedSize()
                    }
                } header: { Text("More Options").foregroundStyle(AppTheme.warmTextPrimary).textCase(nil) }
                .listRowBackground(AppTheme.cardBg)
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .navigationTitle(isEditing ? "Edit Task" : "Add Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .fontWeight(.semibold)
                            .foregroundStyle(AppTheme.orange)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    let isInvalid = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button { saveTask() } label: {
                        Image(systemName: "checkmark")
                            .fontWeight(.semibold)
                            .foregroundStyle(isInvalid ? AppTheme.warmTextSecondary : AppTheme.orange)
                    }
                    .disabled(isInvalid)
                }
            }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .alert("Error Saving Task",
               isPresented: Binding(
                   get: { taskStore.errorMessage != nil },
                   set: { if !$0 { taskStore.errorMessage = nil } }
               ),
               presenting: taskStore.errorMessage
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message)
        }
    }

    private func pickerRow(icon: String, label: String, value: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Label(label, systemImage: icon).foregroundStyle(AppTheme.warmTextPrimary)
                Spacer()
                Text(value).foregroundStyle(AppTheme.warmTextPrimary)
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(AppTheme.warmTextSecondary)
            }
        }
        .buttonStyle(.plain)
    }

    private func saveTask() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else { return }

        let resolvedDate: Date = isDateEnabled
            ? Calendar.current.startOfDay(for: selectedDate)
            : Calendar.current.startOfDay(for: Date())
        let resolvedEndDate: Date? = (isDateEnabled && isEndDateEnabled)
            ? Calendar.current.startOfDay(for: max(endDate, selectedDate))
            : nil
        let resolvedTime: Date? = isTimeEnabled ? selectedTime : nil

        Task {
            taskStore.errorMessage = nil
            if var existing = editingTask {
                existing.title = trimmedTitle
                existing.scheduledDate = resolvedDate
                existing.endDate = resolvedEndDate
                existing.scheduledTime = resolvedTime
                existing.repeatType = repeatType
                existing.priority = priority
                existing.difficulty = difficulty
                existing.estimatedDuration = estimatedDuration
                await taskStore.updateTask(existing)
            } else {
                guard let userId = userStore.currentUser?.id else {
                    taskStore.errorMessage = "Please sign in to save tasks."
                    return
                }
                let task = UserTask(
                    userId: userId,
                    categoryId: nil,
                    title: trimmedTitle,
                    scheduledDate: resolvedDate,
                    endDate: resolvedEndDate,
                    scheduledTime: resolvedTime,
                    repeatType: repeatType,
                    priority: priority,
                    difficulty: difficulty,
                    isCompleted: false,
                    estimatedDuration: estimatedDuration,
                    createdAt: Date()
                )
                await taskStore.addTask(task)
            }
            if taskStore.errorMessage == nil {
                await MainActor.run {
                    dismiss()
                }
            }
        }
    }
}

extension UserTask.RepeatType {
    var displayName: String {
        switch self {
        case .never: return "Never"
        case .daily: return "Daily"
        case .weekdays: return "Weekdays"
        case .weekends: return "Weekends"
        case .weekly: return "Weekly"
        case .fortnightly: return "Fortnightly"
        case .monthly: return "Monthly"
        case .every3Months: return "Every 3 Months"
        case .every6Months: return "Every 6 Months"
        case .yearly: return "Yearly"
        case .custom: return "Custom"
        }
    }
}

extension UserTask.Priority {
    var displayName: String {
        switch self {
        case .none: return "None"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }
}

extension UserTask.Difficulty {
    var displayName: String {
        switch self {
        case .none: return "None"
        case .easy: return "Easy"
        case .medium: return "Medium"
        case .hard: return "Hard"
        }
    }
}
