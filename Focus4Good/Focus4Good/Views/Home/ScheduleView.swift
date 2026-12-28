import SwiftUI

struct ScheduleView: View {
    @Environment(TaskStore.self) private var taskStore
    @Environment(UserStore.self) private var userStore
    @State private var showAddTask = false
    @State private var showScanNotes = false
    @State private var taskToEdit: UserTask?
    @State private var selectedTask: UserTask?
    @State private var taskPendingDelete: UserTask?

    @State private var selectedDate: Date = Date()
    @State private var isUpcomingExpanded = true
    @State private var isAnytimeExpanded = true
    @State private var isCompletedExpanded = true

    private var tasksForSelectedDate: [UserTask] {
        taskStore.tasks(for: selectedDate)
    }

    private var upcomingTasks: [UserTask] {
        tasksForSelectedDate
            .filter { !taskStore.isTaskCompleted($0, on: selectedDate) && $0.scheduledTime != nil }
            .sorted(by: TaskStore.sortChronologically)
    }

    private var anytimeTasks: [UserTask] {
        tasksForSelectedDate
            .filter { !taskStore.isTaskCompleted($0, on: selectedDate) && $0.scheduledTime == nil }
            .sorted { $0.createdAt < $1.createdAt }
    }

    private var completedTasks: [UserTask] {
        tasksForSelectedDate
            .filter { taskStore.isTaskCompleted($0, on: selectedDate) }
            .sorted(by: TaskStore.sortChronologically)
    }

    var body: some View {
        VStack(spacing: 0) {
            Text("Schedule")
                .font(.largeTitle.bold())
                .foregroundStyle(AppTheme.warmTextPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 4)
                .padding(.bottom, 8)

            calendarView

            if tasksForSelectedDate.isEmpty {
                emptyDayState
            } else {
                taskList
            }
        }
        .background(AppTheme.pageGradient.ignoresSafeArea())
        .overlay(alignment: .bottomTrailing) {
            floatingActionButtons
        }
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showAddTask) {
            AddTaskSheet(initialDate: selectedDate)
        }
        .sheet(isPresented: $showScanNotes) {
            ScanNotesView()
        }
        .sheet(item: $taskToEdit) { task in
            AddTaskSheet(initialDate: selectedDate, editingTask: task)
        }

        .navigationDestination(item: $selectedTask) { task in
            PomodoroView(task: task, targetDate: selectedDate)
        }
        .confirmationDialog(
            "Delete Repeating Task?",
            isPresented: Binding(
                get: { taskPendingDelete != nil },
                set: { if !$0 { taskPendingDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: taskPendingDelete
        ) { task in
            Button("Delete Entire Series", role: .destructive) {
                Task { await taskStore.deleteTask(task) }
                taskPendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                taskPendingDelete = nil
            }
        } message: { task in
            Text("\"\(task.title)\" repeats \(task.repeatType.displayName.lowercased()). Deleting it removes all occurrences.")
        }
        .onAppear {
            // Refresh tasks and completions whenever the schedule is opened
            guard let userId = userStore.currentUser?.id else { return }
            Task {
                await taskStore.fetchTasks(userId: userId)
                await taskStore.fetchTaskCompletions(userId: userId)
            }
        }
    }

    // MARK: - Empty Day State

    private var emptyDayState: some View {
        VStack(spacing: 16) {
            Spacer()
            ZStack {
                Circle()
                    .fill(AppTheme.orange.opacity(0.08))
                    .frame(width: 120, height: 120)
                Image(systemName: "text.badge.checkmark")
                    .font(.system(size: 48, weight: .light))
                    .foregroundStyle(AppTheme.orange.opacity(0.6))
                Image(systemName: "sparkles")
                    .font(.system(size: 18))
                    .foregroundStyle(AppTheme.orange.opacity(0.4))
                    .offset(x: 38, y: -38)
            }
            Text("No tasks for this day")
                .font(.headline)
                .foregroundStyle(AppTheme.warmTextSecondary)
            Text("Tap + to add one")
                .font(.subheadline)
                .foregroundStyle(AppTheme.warmTextSecondary.opacity(0.7))

            Spacer()
        }
    }

    // MARK: - Scrollable Calendar Strip

    private var calendarDates: [Date] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var dates: [Date] = []
        for i in -60...60 {
            if let d = cal.date(byAdding: .day, value: i, to: today) {
                dates.append(d)
            }
        }
        return dates
    }

    private var calendarView: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Month & Year header
            Text(selectedDate.formatted(.dateTime.month(.wide).year()))
                .font(.title3.bold())
                .foregroundStyle(AppTheme.warmTextPrimary)
                .padding(.horizontal, 20)
                .padding(.top, 8)

            ScrollView(.horizontal, showsIndicators: false) {
                ScrollViewReader { proxy in
                    HStack(spacing: 10) {
                        ForEach(calendarDates, id: \.self) { date in
                            let isSelected = Calendar.current.isDate(date, inSameDayAs: selectedDate)
                            let isToday = Calendar.current.isDate(date, inSameDayAs: Date())

                            Button {
                                withAnimation(.easeInOut(duration: 0.2)) { selectedDate = date }
                            } label: {
                                VStack(spacing: 6) {
                                    Text(date.formatted(.dateTime.weekday(.short)).uppercased())
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(isSelected ? .white.opacity(0.85) : AppTheme.warmTextSecondary)

                                    Text(date.formatted(.dateTime.day()))
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .foregroundStyle(isSelected ? .white : (isToday ? AppTheme.orange : AppTheme.warmTextPrimary))
                                }
                                .frame(width: 44, height: 60)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(isSelected ? AppTheme.orange : .clear)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(isToday && !isSelected ? AppTheme.orange.opacity(0.5) : .clear, lineWidth: 1.5)
                                )
                            }
                            .buttonStyle(.plain)
                            .id(date)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                    .onAppear {
                        proxy.scrollTo(Calendar.current.startOfDay(for: Date()), anchor: .center)
                    }
                }
            }

            Divider().padding(.horizontal, 16)
        }
    }

    // MARK: - Task List

    private var taskList: some View {
        List {
            if !upcomingTasks.isEmpty {
                Section {
                    if isUpcomingExpanded {
                        ForEach(upcomingTasks) { task in
                            TaskRowView(
                                task: task,
                                date: selectedDate,
                                selectedTask: $selectedTask,
                                onEdit: { taskToEdit = task }
                            )
                            .listRowBackground(Color(hex: "FFF7ED"))
                        }
                        .onDelete { indexSet in
                            deleteTasks(at: indexSet, from: upcomingTasks)
                        }
                    }
                } header: {
                    collapsibleSectionHeader(
                        title: "Upcoming",
                        count: upcomingTasks.count,
                        icon: "clock.fill",
                        iconColor: AppTheme.orange,
                        isExpanded: $isUpcomingExpanded
                    )
                }
            }

            if !anytimeTasks.isEmpty {
                Section {
                    if isAnytimeExpanded {
                        ForEach(anytimeTasks) { task in
                            TaskRowView(
                                task: task,
                                date: selectedDate,
                                selectedTask: $selectedTask,
                                onEdit: { taskToEdit = task }
                            )
                            .listRowBackground(Color(hex: "FFF7ED"))
                        }
                        .onDelete { indexSet in
                            deleteTasks(at: indexSet, from: anytimeTasks)
                        }
                    }
                } header: {
                    collapsibleSectionHeader(
                        title: "Anytime",
                        count: anytimeTasks.count,
                        icon: "sun.max.fill",
                        iconColor: AppTheme.amber,
                        isExpanded: $isAnytimeExpanded
                    )
                }
            }

            if !completedTasks.isEmpty {
                Section {
                    if isCompletedExpanded {
                        ForEach(completedTasks) { task in
                            TaskRowView(
                                task: task,
                                date: selectedDate,
                                selectedTask: $selectedTask,
                                onEdit: { taskToEdit = task }
                            )
                            .listRowBackground(Color(hex: "FFF7ED"))
                        }
                        .onDelete { indexSet in
                            deleteTasks(at: indexSet, from: completedTasks)
                        }
                    }
                } header: {
                    collapsibleSectionHeader(
                        title: "Completed",
                        count: completedTasks.count,
                        icon: "checkmark.circle.fill",
                        iconColor: AppTheme.sage,
                        isExpanded: $isCompletedExpanded
                    )
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 136)
        }
    }

    private func collapsibleSectionHeader(
        title: String,
        count: Int,
        icon: String,
        iconColor: Color,
        isExpanded: Binding<Bool>
    ) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                isExpanded.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.caption.bold())
                    .foregroundStyle(iconColor)

                Text(title)
                    .font(.headline)
                    .foregroundStyle(AppTheme.warmTextPrimary)
                    .textCase(nil)

                Text("\(count)")
                    .font(.caption2.bold())
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.white.opacity(0.7)))

                Spacer()

                Image(systemName: "chevron.down")
                    .font(.caption.bold())
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .rotationEffect(.degrees(isExpanded.wrappedValue ? 0 : -90))
            }
            .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
    }

    private func deleteTasks(at indexSet: IndexSet, from source: [UserTask]) {
        for index in indexSet where source.indices.contains(index) {
            let taskToDelete = source[index]
            if taskToDelete.repeatType != .never {
                taskPendingDelete = taskToDelete
            } else {
                Task { await taskStore.deleteTask(taskToDelete) }
            }
        }
    }

    // MARK: - Floating Action Buttons (OCR above Add Task)

    private var floatingActionButtons: some View {
        VStack(spacing: 14) {
            Button {
                showScanNotes = true
            } label: {
                Image(systemName: "doc.text.viewfinder")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(AppTheme.orange))
                    .shadow(color: AppTheme.orange.opacity(0.35), radius: 8, x: 0, y: 4)
            }
            .accessibilityLabel("Scan handwritten notes")

            Button {
                showAddTask = true
            } label: {
                Image(systemName: "plus")
                    .font(.title2.bold())
                    .foregroundStyle(.white)
                    .frame(width: 56, height: 56)
                    .background(Circle().fill(AppTheme.orange))
                    .shadow(color: AppTheme.orange.opacity(0.35), radius: 8, x: 0, y: 4)
            }
            .accessibilityLabel("Add task")
        }
        .padding(.trailing, 24)
        .padding(.bottom, 32)
    }
}

struct TaskRowView: View {
    let task: UserTask
    let date: Date
    @Binding var selectedTask: UserTask?
    var onEdit: () -> Void
    @Environment(TaskStore.self) private var taskStore

    private var isCompleted: Bool {
        taskStore.isTaskCompleted(task, on: date)
    }

    var body: some View {
        HStack(spacing: 14) {
            Button {
                Task { await taskStore.toggleCompletion(for: task, on: date) }
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isCompleted ? AppTheme.orange : Color(.systemGray3), lineWidth: 1.5)
                        .frame(width: 22, height: 22)
                    if isCompleted {
                        Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(AppTheme.orange)
                    }
                }
            }
            .buttonStyle(.plain)

            Button {
                onEdit()
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(task.title)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(isCompleted ? AppTheme.warmTextSecondary : AppTheme.warmTextPrimary)
                            .strikethrough(isCompleted)
                            .lineLimit(1)

                        HStack(spacing: 8) {
                            if task.repeatType != .never {
                                tagView(task.repeatType.displayName, color: .purple)
                            }
                            if let time = task.scheduledTime {
                                HStack(spacing: 3) {
                                    Image(systemName: "clock").font(.caption2)
                                    Text(time.formatted(.dateTime.hour().minute())).font(.caption)
                                }
                                .foregroundStyle(AppTheme.warmTextSecondary)
                            }
                            if let duration = task.estimatedDuration {
                                HStack(spacing: 3) {
                                    Image(systemName: "timer").font(.caption2)
                                    Text("\(duration)m").font(.caption)
                                }
                                .foregroundStyle(AppTheme.warmTextSecondary)
                            }
                        }
                    }

                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !isCompleted {
                PomodoroPlayButton(size: 38) {
                    selectedTask = task
                }
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button {
                onEdit()
            } label: {
                Label("Edit Task", systemImage: "pencil")
            }

            Button(role: .destructive) {
                Task { await taskStore.deleteTask(task) }
            } label: {
                Label("Delete Task", systemImage: "trash")
            }
        }
    }

    private func tagView(_ text: String, color: Color) -> some View {
        Text(text).font(.caption2.bold()).foregroundStyle(color)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.15)))
    }
}
