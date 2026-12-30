import Foundation
import Supabase

@MainActor
@Observable
class TaskStore {
    
    // MARK: - State
    var tasks: [UserTask] = []
    var categories: [TaskCategory] = []
    var isLoading = false
    var errorMessage: String?
    
    /// Per-day completion tracking for repeating tasks.
    /// Maps task ID → set of date strings ("yyyy-MM-dd") that are completed.
    var taskCompletions: [UUID: Set<String>] = [:]
    
    // MARK: - Computed (UNCHANGED — these still work!)
    var todaysTasks: [UserTask] {
        return tasks(for: Date())
    }
    var completedTasks: [UserTask] { tasks.filter { $0.isCompleted } }
    var pendingTasks: [UserTask] { tasks.filter { !$0.isCompleted } }
    func tasks(for category: TaskCategory) -> [UserTask] {
        tasks.filter { $0.categoryId == category.id }
    }

    // MARK: - Upcoming Task & Chronological Sorting Helpers

    /// Minutes since midnight (0...1439) for comparing `scheduledTime` values independent of base date.
    static func timeOfDayMinutes(for date: Date) -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }

    /// Chronologically compares two optional `scheduledTime` values (timed tasks before untimed, then `createdAt`).
    static func sortChronologically(_ lhs: UserTask, _ rhs: UserTask) -> Bool {
        switch (lhs.scheduledTime, rhs.scheduledTime) {
        case let (t1?, t2?):
            let m1 = timeOfDayMinutes(for: t1)
            let m2 = timeOfDayMinutes(for: t2)
            if m1 != m2 { return m1 < m2 }
            return lhs.createdAt < rhs.createdAt
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        case (nil, nil):
            return lhs.createdAt < rhs.createdAt
        }
    }

    /// Returns the next upcoming incomplete task (and the calendar day it occurs on), considering
    /// scheduled tasks chronologically and skipping completed or blank-title tasks.
    func nextUpcomingTask(referenceDate: Date = Date()) -> (task: UserTask, scheduledDay: Date)? {
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: referenceDate)
        let nowMinutes = Self.timeOfDayMinutes(for: referenceDate)

        func isValidIncomplete(_ task: UserTask, on day: Date) -> Bool {
            !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !isTaskCompleted(task, on: day)
        }

        // 1. Today's upcoming timed tasks (>= current time)
        let todayIncomplete = tasks(for: todayStart).filter { isValidIncomplete($0, on: todayStart) }
        let futureTimedToday = todayIncomplete
            .filter { task in
                guard let time = task.scheduledTime else { return false }
                return Self.timeOfDayMinutes(for: time) >= nowMinutes
            }
            .sorted(by: Self.sortChronologically)
        if let first = futureTimedToday.first {
            return (first, todayStart)
        }

        // 2. Today's anytime tasks (no scheduled time)
        let anytimeToday = todayIncomplete
            .filter { $0.scheduledTime == nil }
            .sorted { $0.createdAt < $1.createdAt }
        if let first = anytimeToday.first {
            return (first, todayStart)
        }

        // 3. Future days within a 60-day horizon (timed chronologically, then anytime)
        for dayOffset in 1...60 {
            guard let day = cal.date(byAdding: .day, value: dayOffset, to: todayStart) else { continue }
            let dayIncomplete = tasks(for: day)
                .filter { isValidIncomplete($0, on: day) }
                .sorted(by: Self.sortChronologically)
            if let first = dayIncomplete.first {
                return (first, day)
            }
        }

        // 4. Any non-repeating incomplete tasks scheduled beyond the 60-day horizon
        if let horizonEnd = cal.date(byAdding: .day, value: 60, to: todayStart) {
            let farFuture = tasks
                .filter { task in
                    guard task.repeatType == .never,
                          !task.isCompleted,
                          !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          let scheduled = task.scheduledDate else { return false }
                    return cal.startOfDay(for: scheduled) > horizonEnd
                }
                .sorted { lhs, rhs in
                    let d1 = cal.startOfDay(for: lhs.scheduledDate!)
                    let d2 = cal.startOfDay(for: rhs.scheduledDate!)
                    if d1 != d2 { return d1 < d2 }
                    return Self.sortChronologically(lhs, rhs)
                }
            if let first = farFuture.first, let day = first.scheduledDate {
                return (first, cal.startOfDay(for: day))
            }
        }

        // 5. Fallback to earlier incomplete timed tasks from today if nothing else is upcoming
        let earlierToday = todayIncomplete
            .filter { $0.scheduledTime != nil }
            .sorted(by: Self.sortChronologically)
        if let first = earlierToday.first {
            return (first, todayStart)
        }

        return nil
    }
    
    // MARK: - Filter Tasks for a Specific Date
    func tasks(for date: Date) -> [UserTask] {
        let cal = Calendar.current
        let targetComponents = cal.dateComponents([.year, .month, .day, .weekday], from: date)
        let targetYMD = targetComponents.year! * 10000 + targetComponents.month! * 100 + targetComponents.day!
        
        return tasks.filter { task in
            guard let startDate = task.scheduledDate else { return false }
            
            let startComponents = cal.dateComponents([.year, .month, .day, .weekday], from: startDate)
            let startYMD = startComponents.year! * 10000 + startComponents.month! * 100 + startComponents.day!
            
            // If the target date is before the task's start date, it shouldn't appear
            if targetYMD < startYMD { return false }
            
            // If the task has an end date, and the target date is strictly after it, it shouldn't appear
            if let endDate = task.endDate {
                let endComponents = cal.dateComponents([.year, .month, .day], from: endDate)
                let endYMD = endComponents.year! * 10000 + endComponents.month! * 100 + endComponents.day!
                if targetYMD > endYMD { return false }
            }
            
            if task.repeatType == .never {
                // For non-repeating tasks with an end date: show every day from start to end (inclusive).
                // For non-repeating tasks without an end date: show only on the exact start date.
                if task.endDate != nil {
                    return true // targetDate is already validated to be within [taskStart, taskEnd]
                } else {
                    return targetYMD == startYMD
                }
            }
            
            // Evaluate repetition rules
            let targetDayStart = cal.startOfDay(for: date)
            let taskDayStart = cal.startOfDay(for: startDate)
            let daysDifference = cal.dateComponents([.day], from: taskDayStart, to: targetDayStart).day ?? 0
            
            switch task.repeatType {
            case .never:
                return false
            case .daily:
                return true
            case .weekdays:
                let weekday = cal.component(.weekday, from: date)
                return weekday >= 2 && weekday <= 6 // 2=Mon, 6=Fri
            case .weekends:
                let weekday = cal.component(.weekday, from: date)
                return weekday == 1 || weekday == 7 // 1=Sun, 7=Sat
            case .weekly:
                return startComponents.weekday == targetComponents.weekday
            case .fortnightly:
                return startComponents.weekday == targetComponents.weekday && (daysDifference % 14 == 0)
            case .monthly:
                return startComponents.day == targetComponents.day
            case .every3Months:
                let monthDiff = cal.dateComponents([.month], from: taskDayStart, to: targetDayStart).month ?? 0
                return startComponents.day == targetComponents.day && (monthDiff % 3 == 0)
            case .every6Months:
                let monthDiff = cal.dateComponents([.month], from: taskDayStart, to: targetDayStart).month ?? 0
                return startComponents.day == targetComponents.day && (monthDiff % 6 == 0)
            case .yearly:
                return startComponents.day == targetComponents.day && startComponents.month == targetComponents.month
            case .custom:
                return false
            }
        }
    }
    
    static let shared = TaskStore()
    private var client: SupabaseClient { SupabaseManager.shared.client }
    
    private var currentUserId: UUID?
    private var tasksCacheKey: String? {
        currentUserId.map { "cached_user_tasks_\($0.uuidString)" }
    }
    private var completionsCacheKey: String? {
        currentUserId.map { "cached_task_completions_\($0.uuidString)" }
    }
    
    init() {
    }
    
    func configureForUser(_ userId: UUID) {
        if currentUserId != userId {
            currentUserId = userId
            tasks = []
            taskCompletions = [:]
            loadLocalData()
        }
    }
    
    // MARK: - Local Persistence
    private func loadLocalData() {
        if let tasksCacheKey,
           let data = UserDefaults.standard.data(forKey: tasksCacheKey),
           let cached = try? JSONDecoder().decode([UserTask].self, from: data) {
            self.tasks = cached.map { normalizeTaskDates($0) }
            print("📦 Loaded \(self.tasks.count) tasks from local storage")
        }
        if let completionsCacheKey,
           let data = UserDefaults.standard.data(forKey: completionsCacheKey),
           let rawMap = try? JSONDecoder().decode([String: [String]].self, from: data) {
            var map: [UUID: Set<String>] = [:]
            for (k, v) in rawMap {
                if let uuid = UUID(uuidString: k) {
                    map[uuid] = Set(v)
                }
            }
            self.taskCompletions = map
            print("📦 Loaded completions for \(map.count) tasks from local storage")
        }
    }
    
    private func saveTasksLocally() {
        if let tasksCacheKey, let data = try? JSONEncoder().encode(tasks) {
            UserDefaults.standard.set(data, forKey: tasksCacheKey)
        }
        if let completionsCacheKey {
            let rawMap = Dictionary(uniqueKeysWithValues: taskCompletions.map { ($0.key.uuidString, Array($0.value)) })
            if let data = try? JSONEncoder().encode(rawMap) {
                UserDefaults.standard.set(data, forKey: completionsCacheKey)
            }
        }
    }
    
    // MARK: - Date Normalization
    /// Normalizes scheduledDate and endDate to startOfDay to eliminate timezone drift
    /// from Supabase encode/decode cycles.
    private func normalizeTaskDates(_ task: UserTask) -> UserTask {
        let cal = Calendar.current
        var t = task
        if let date = t.scheduledDate {
            t.scheduledDate = cal.startOfDay(for: date)
        }
        if let date = t.endDate {
            t.endDate = cal.startOfDay(for: date)
        }
        return t
    }
    
    // MARK: - Fetch Tasks from Supabase
    func fetchTasks(userId: UUID) async {
        configureForUser(userId)
        isLoading = true
        defer { isLoading = false }
        do {
            let fetched: [UserTask] = try await client
                .from("tasks")
                .select()
                .eq("user_id", value: userId.uuidString)
                .order("created_at", ascending: false)
                .execute()
                .value
            
            let normalizedFetched = fetched.map { normalizeTaskDates($0) }
            tasks = normalizedFetched
            saveTasksLocally()
            print("✅ Synced \(tasks.count) tasks from Supabase")
        } catch {
            errorMessage = error.localizedDescription
            print("⚠️ fetchTasks: \(error.localizedDescription), using \(tasks.count) local tasks")
        }
    }

    // MARK: - Clear (called on sign-out)
    func clearData() {
        if let tasksCacheKey {
            UserDefaults.standard.removeObject(forKey: tasksCacheKey)
        }
        if let completionsCacheKey {
            UserDefaults.standard.removeObject(forKey: completionsCacheKey)
        }
        currentUserId = nil
        tasks = []
        categories = []
        taskCompletions = [:]
        errorMessage = nil
        UserDefaults.standard.removeObject(forKey: "cached_user_tasks")
        UserDefaults.standard.removeObject(forKey: "cached_task_completions")
    }
    
    // MARK: - Add Task
    func addTask(_ task: UserTask) async {
        // 1. Normalize dates
        let taskToAdd = normalizeTaskDates(task)
        print("📝 Adding task: \(taskToAdd.title) | scheduledDate=\(String(describing: taskToAdd.scheduledDate)) | endDate=\(String(describing: taskToAdd.endDate))")
        
        // 2. Insert into local tasks array immediately and persist
        var updatedTasks = tasks
        if let existingIndex = updatedTasks.firstIndex(where: { $0.id == taskToAdd.id }) {
            updatedTasks[existingIndex] = taskToAdd
        } else {
            updatedTasks.insert(taskToAdd, at: 0)
        }
        tasks = updatedTasks // Force trigger SwiftUI observation
        saveTasksLocally()
        print("✅ Task inserted locally: \(taskToAdd.title)")
        
        // 3. Schedule notification if time is set
        if taskToAdd.scheduledTime != nil {
            await NotificationManager.shared.scheduleNotification(for: taskToAdd)
        }
        
        // 4. Try syncing to Supabase
        do {
            let inserted: UserTask = try await client
                .from("tasks")
                .insert(taskToAdd)
                .select()
                .single()
                .execute()
                .value
            
            var finalTask = inserted
            if finalTask.scheduledDate == nil && taskToAdd.scheduledDate != nil {
                finalTask.scheduledDate = Calendar.current.startOfDay(for: taskToAdd.scheduledDate!)
            } else {
                finalTask = normalizeTaskDates(finalTask)
            }
            if finalTask.endDate == nil && taskToAdd.endDate != nil {
                finalTask.endDate = Calendar.current.startOfDay(for: taskToAdd.endDate!)
            }
            
            if let idx = tasks.firstIndex(where: { $0.id == taskToAdd.id || $0.id == finalTask.id }) {
                var updated = tasks
                updated[idx] = finalTask
                tasks = updated
                saveTasksLocally()
            }
            errorMessage = nil
            print("☁️ Task synced to Supabase: \(finalTask.title)")
        } catch {
            errorMessage = error.localizedDescription
            print("⚠️ Supabase sync skipped/failed (offline/bypassed): \(error.localizedDescription)")
        }
    }
    
    // MARK: - Add Tasks Batch
    func addTasksBatch(_ taskItems: [UserTask]) async {
        for task in taskItems {
            await addTask(task)
        }
    }
    
    // MARK: - Update Task
    private struct TaskUpdatePayload: Encodable {
        let categoryId: UUID?
        let title: String
        let scheduledDate: String?
        let endDate: String?
        let scheduledTime: String?
        let repeatType: UserTask.RepeatType
        let priority: UserTask.Priority
        let difficulty: UserTask.Difficulty
        let isCompleted: Bool
        let estimatedDuration: Int?

        enum CodingKeys: String, CodingKey {
            case categoryId = "category_id"
            case title
            case scheduledDate = "scheduled_date"
            case endDate = "end_date"
            case scheduledTime = "scheduled_time"
            case repeatType = "repeat_type"
            case priority
            case difficulty
            case isCompleted = "is_completed"
            case estimatedDuration = "estimated_duration"
        }

        init(task: UserTask) {
            self.categoryId = task.categoryId
            self.title = task.title
            self.scheduledDate = task.scheduledDate.map { SupabaseDateCoding.encodeDateOnly($0) }
            self.endDate = task.endDate.map { SupabaseDateCoding.encodeDateOnly($0) }
            self.scheduledTime = task.scheduledTime.map { SupabaseDateCoding.encodeTimeOnly($0) }
            self.repeatType = task.repeatType
            self.priority = task.priority
            self.difficulty = task.difficulty
            self.isCompleted = task.isCompleted
            self.estimatedDuration = task.estimatedDuration
        }

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(categoryId, forKey: .categoryId)
            try c.encode(title, forKey: .title)
            try c.encode(scheduledDate, forKey: .scheduledDate)
            try c.encode(endDate, forKey: .endDate)
            try c.encode(scheduledTime, forKey: .scheduledTime)
            try c.encode(repeatType, forKey: .repeatType)
            try c.encode(priority, forKey: .priority)
            try c.encode(difficulty, forKey: .difficulty)
            try c.encode(isCompleted, forKey: .isCompleted)
            try c.encode(estimatedDuration, forKey: .estimatedDuration)
        }
    }

    func updateTask(_ task: UserTask) async {
        let normalized = normalizeTaskDates(task)
        if let index = tasks.firstIndex(where: { $0.id == normalized.id }) {
            tasks[index] = normalized
            saveTasksLocally()
            await NotificationManager.shared.cancelNotification(for: normalized.id)
            if normalized.scheduledTime != nil {
                await NotificationManager.shared.scheduleNotification(for: normalized)
            }
        }
        
        do {
            let payload = TaskUpdatePayload(task: normalized)
            try await client
                .from("tasks")
                .update(payload)
                .eq("id", value: normalized.id.uuidString)
                .execute()
        } catch {
            print("⚠️ updateTask Supabase sync error: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Delete Task
    func deleteTask(_ task: UserTask) async {
        tasks.removeAll { $0.id == task.id }
        taskCompletions.removeValue(forKey: task.id)
        saveTasksLocally()
        await NotificationManager.shared.cancelNotification(for: task.id)
        
        do {
            try await client
                .from("tasks")
                .delete()
                .eq("id", value: task.id.uuidString)
                .execute()
        } catch {
            print("⚠️ deleteTask Supabase sync error: \(error.localizedDescription)")
        }
    }
    
    // MARK: - Toggle Completion (legacy — non-repeating tasks)
    func toggleCompletion(for task: UserTask, awardPoints: Bool = true) async {
        // For repeating tasks, use the per-day version with today's date
        if task.repeatType != .never {
            await toggleCompletion(for: task, on: Date(), awardPoints: awardPoints)
            return
        }
        var updated = task
        updated.isCompleted.toggle()
        await updateTask(updated)
        if let userId = UserStore.shared.currentUser?.id {
            if updated.isCompleted {
                await ProgressStore.shared.incrementTasksCompleted(userId: userId)
                if awardPoints {
                    await ProgressStore.shared.addPointsEarned(points: 10, userId: userId)
                    await UserStore.shared.updateFocusPoints(by: 10)
                }
            } else {
                await ProgressStore.shared.decrementTasksCompleted(userId: userId)
                if awardPoints {
                    await ProgressStore.shared.addPointsEarned(points: -10, userId: userId)
                    await UserStore.shared.updateFocusPoints(by: -10)
                }
            }
        }
    }
    
    // MARK: - Per-Day Completion (for repeating tasks)
    
    /// Check if a task is completed on a specific date.
    /// For non-repeating tasks, uses the `isCompleted` flag.
    /// For repeating tasks, checks the `taskCompletions` dictionary.
    func isTaskCompleted(_ task: UserTask, on date: Date) -> Bool {
        if task.repeatType == .never {
            return task.isCompleted
        }
        let dateKey = Self.dateKey(from: date)
        return taskCompletions[task.id]?.contains(dateKey) ?? false
    }
    
    /// Toggle completion for a task on a specific date.
    /// For repeating tasks, inserts/deletes from `task_completions` table.
    /// For non-repeating tasks, falls back to the non-repeating toggle.
    func toggleCompletion(for task: UserTask, on date: Date, awardPoints: Bool = true) async {
        if task.repeatType == .never {
            await toggleCompletion(for: task, awardPoints: awardPoints)
            return
        }
        
        let dateKey = Self.dateKey(from: date)
        let isCurrentlyCompleted = taskCompletions[task.id]?.contains(dateKey) ?? false
        
        if isCurrentlyCompleted {
            // Remove completion locally immediately
            taskCompletions[task.id]?.remove(dateKey)
            saveTasksLocally()
            print("✅ Removed completion locally for \(task.title) on \(dateKey)")
            
            if let userId = UserStore.shared.currentUser?.id {
                await ProgressStore.shared.decrementTasksCompleted(userId: userId)
                if awardPoints {
                    await ProgressStore.shared.addPointsEarned(points: -10, userId: userId)
                    await UserStore.shared.updateFocusPoints(by: -10)
                }
            }
            
            do {
                try await client
                    .from("task_completions")
                    .delete()
                    .eq("task_id", value: task.id.uuidString)
                    .eq("completed_date", value: dateKey)
                    .execute()
            } catch {
                print("⚠️ Remove completion Supabase error: \(error.localizedDescription)")
            }
        } else {
            // Add completion locally immediately
            if taskCompletions[task.id] == nil {
                taskCompletions[task.id] = []
            }
            taskCompletions[task.id]?.insert(dateKey)
            saveTasksLocally()
            print("✅ Added completion locally for \(task.title) on \(dateKey)")
            
            // Increment progress
            if let userId = UserStore.shared.currentUser?.id {
                await ProgressStore.shared.incrementTasksCompleted(userId: userId)
                if awardPoints {
                    await ProgressStore.shared.addPointsEarned(points: 10, userId: userId)
                    await UserStore.shared.updateFocusPoints(by: 10)
                }
            }
            
            do {
                let completion = TaskCompletion(
                    taskId: task.id,
                    completedDate: dateKey
                )
                try await client
                    .from("task_completions")
                    .insert(completion)
                    .execute()
            } catch {
                print("⚠️ Add completion Supabase error: \(error.localizedDescription)")
            }
        }
    }
    
    // MARK: - Fetch Task Completions
    func fetchTaskCompletions(userId: UUID) async {
        configureForUser(userId)
        let taskIds = tasks.filter { $0.userId == userId }.map { $0.id.uuidString }
        guard !taskIds.isEmpty else {
            taskCompletions = [:]
            saveTasksLocally()
            return
        }
        do {
            let fetched: [TaskCompletion] = try await client
                .from("task_completions")
                .select()
                .in("task_id", values: taskIds)
                .execute()
                .value
            
            var rebuilt: [UUID: Set<String>] = [:]
            for c in fetched {
                rebuilt[c.taskId, default: []].insert(c.completedDate)
            }
            taskCompletions = rebuilt
            saveTasksLocally()
            print("✅ Fetched \(fetched.count) task completions")
        } catch {
            print("⚠️ fetchTaskCompletions error: \(error.localizedDescription), using local completions")
        }
    }
    
    // MARK: - Date Key Helper
    private static let dateKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
    
    static func dateKey(from date: Date) -> String {
        let cal = Calendar.current
        let day = cal.startOfDay(for: date)
        return dateKeyFormatter.string(from: day)
    }
    
    // MARK: - Categories
    func fetchCategories() async {
        isLoading = true
        do {
            let fetched: [TaskCategory] = try await client
                .from("task_categories")
                .select()
                .execute()
                .value
            categories = fetched
        } catch {
            // Auth bypassed — suppress user-facing error
        }
        isLoading = false
    }
    
    func addCategory(_ category: TaskCategory) async {
        do {
            let inserted: TaskCategory = try await client
                .from("task_categories")
                .insert(category)
                .select()
                .single()
                .execute()
                .value
            categories.append(inserted)
        } catch {
            // Auth bypassed — suppress user-facing error
        }
    }
    
    func updateCategory(_ category: TaskCategory) async {
        do {
            try await client
                .from("task_categories")
                .update(category)
                .eq("id", value: category.id.uuidString)
                .execute()
            if let index = categories.firstIndex(where: { $0.id == category.id }) {
                categories[index] = category
            }
        } catch {
            // Auth bypassed — suppress user-facing error
        }
    }
    
    func deleteCategory(_ category: TaskCategory) async {
        do {
            try await client
                .from("task_categories")
                .delete()
                .eq("id", value: category.id.uuidString)
                .execute()
            categories.removeAll { $0.id == category.id }
        } catch {
            // Auth bypassed — suppress user-facing error
        }
    }
}

