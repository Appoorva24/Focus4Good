import SwiftUI

struct PomodoroView: View {
    let task: UserTask
    let targetDate: Date
    @Environment(TaskStore.self)       private var taskStore
    @Environment(UserStore.self)       private var userStore
    @Environment(ProgressStore.self)   private var progressStore
    @Environment(CalmCentreStore.self) private var calmCentreStore
    @Environment(\.dismiss)            private var dismiss
    @Environment(\.scenePhase)         private var scenePhase

    @State private var timeRemaining: Int
    @State private var isBreak = false
    @State private var currentSession = 1
    @State private var distractedCount = 0
    @State private var showEndSessionAlert = false
    @State private var showDistractionBinSheet = false
    @State private var showBreakScreen = false
    @State private var sessionComplete = false
    @State private var showPomodoroCompletePopup = false
    @State private var timer: Timer?
    @State private var totalFocusMinutes = 0
    @State private var breathePhase = false
    @State private var pulseRing = false
    @State private var rotateGlow = false
    @State private var showReturnPrompt = false
    @State private var wasRunningWhenBackgrounded = false

    private let focusQuotes = [
        "Deep work is the superpower of the 21st century.",
        "Where focus goes, energy flows.",
        "The successful warrior is the average person with laser focus.",
        "Starve your distractions. Feed your focus.",
        "Focus is not about saying yes. It's about saying no."
    ]

    private var currentQuote: String {
        let minute = Calendar.current.component(.minute, from: Date())
        return focusQuotes[minute % focusQuotes.count]
    }

    private let totalSessions: Int
    private let sessionDuration: Int
    private let breakDuration = 5 * 60
    private let pointsPerSession = 20
    private let pointsOnCompletion = 50

    init(task: UserTask, targetDate: Date = Date()) {
        self.task = task
        self.targetDate = targetDate
        let duration = task.estimatedDuration ?? 25
        self.totalSessions = max(1, Int(ceil(Double(duration) / 25.0)))
        
        let sessionLength = (duration < 25 && duration > 0) ? duration : 25
        self.sessionDuration = sessionLength * 60
        self._timeRemaining = State(initialValue: sessionLength * 60)
    }

    private var progress: Double {
        let total = isBreak ? Double(breakDuration) : Double(sessionDuration)
        return 1.0 - (Double(timeRemaining) / total)
    }

    private var timeString: String {
        String(format: "%02d:%02d", timeRemaining / 60, timeRemaining % 60)
    }

    var body: some View {
        ZStack {
            Group {
                if sessionComplete {
                    SessionCompleteView(
                        totalSessions: totalSessions,
                        totalFocusMinutes: totalFocusMinutes,
                        distractedCount: distractedCount,
                        pointsEarned: pointsOnCompletion,
                        onDismiss: { dismiss() }
                    )
                } else if showBreakScreen {
                    breakView
                } else {
                    timerView
                }
            }

            // Pomodoro session complete popup overlay
            if showPomodoroCompletePopup {
                PomodoroSessionPopup(
                    sessionNumber: currentSession,
                    totalSessions: totalSessions,
                    pointsEarned: pointsPerSession,
                    onContinue: {
                        showPomodoroCompletePopup = false
                        showBreakScreen = true
                    }
                )
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.easeInOut(duration: 0.3), value: showPomodoroCompletePopup)
        .onDisappear { timer?.invalidate() }
        .sheet(isPresented: $showDistractionBinSheet) {
            DistractionBinSheet(taskTitle: task.title) {
                distractedCount += 1
            }
        }
        .alert("End Session?", isPresented: $showEndSessionAlert) {
            Button("Keep Going", role: .cancel) {}
            Button("End Anyway", role: .destructive) { dismiss() }
        } message: {
            Text("If you stop now, you won't earn focus points. Stay a little longer and stay focused.")
        }
        .alert("Welcome Back", isPresented: $showReturnPrompt) {
            Button("Continue") {
                startTimer()
            }
        } message: {
            Text("You left the app during a focus session. Ready to resume?")
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            if newPhase == .background || newPhase == .inactive {
                if timer != nil && timeRemaining > 0 && !showBreakScreen && !sessionComplete {
                    timer?.invalidate()
                    timer = nil
                    wasRunningWhenBackgrounded = true
                }
            } else if newPhase == .active {
                if wasRunningWhenBackgrounded {
                    showReturnPrompt = true
                    wasRunningWhenBackgrounded = false
                }
            }
        }
    }

    // MARK: - Timer View
    private var timerView: some View {
        ZStack {
            // Rich layered background
            LinearGradient(
                colors: [
                    Color(hex: "FFF8F0"),
                    Color(hex: "FFF1E0"),
                    Color(hex: "FFE8CC")
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Subtle floating ambient circles
            floatingAmbient

            VStack(spacing: 0) {
                Text(task.title)
                    .font(.title3.bold())
                    .foregroundStyle(AppTheme.warmTextPrimary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                    .padding(.top, 16)

                Spacer()
                timerRing
                Spacer()

                // Motivational quote
                Text("\"\(currentQuote)\"")
                    .font(.system(size: 13, weight: .regular, design: .serif))
                    .italic()
                    .foregroundStyle(AppTheme.warmTextSecondary.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 48)
                    .padding(.bottom, 12)

                sessionInfo.padding(.bottom, 24)

                distractedButton.padding(.horizontal, 40).padding(.bottom, 16)
                endSessionButton.padding(.bottom, 48)
            }
        }
        .onAppear {
            startTimer()
            withAnimation(.linear(duration: 8).repeatForever(autoreverses: false)) {
                rotateGlow = true
            }
            withAnimation(.easeInOut(duration: 2).repeatForever(autoreverses: true)) {
                pulseRing = true
            }
        }
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    showEndSessionAlert = true
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.backward")
                            .font(.system(size: 17, weight: .semibold))
                        Text("Back")
                    }
                }
            }
            ToolbarItem(placement: .principal) {
                modeBadge
            }
        }
    }

    // MARK: - Break View (Figma style)
    private var breakView: some View {
        ZStack {
            AppTheme.pageGradient.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer()

                // Breathing circle
                ZStack {
                    Circle()
                        .fill(Color(hex: "FFF3E8"))
                        .frame(width: 220, height: 220)
                        .scaleEffect(breathePhase ? 1.1 : 1.0)
                        .animation(.easeInOut(duration: 2).repeatForever(autoreverses: true), value: breathePhase)

                    Circle()
                        .stroke(AppTheme.orange.opacity(0.4), lineWidth: 1.5)
                        .frame(width: 220, height: 220)

                    VStack(spacing: 6) {
                        Text(breathePhase ? "EXHALE" : "INHALE")
                            .font(.system(size: 18, weight: .light, design: .serif))
                            .foregroundStyle(AppTheme.orange)
                            .kerning(3)
                        Text("~")
                            .font(.title2)
                            .foregroundStyle(AppTheme.orange.opacity(0.6))
                    }
                }
                .onAppear { breathePhase = true }

                Spacer()

                Text(timeString)
                    .font(.system(size: 64, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.orange)

                Text("Relaxation Break")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .padding(.top, 4)

                Spacer()

                Button { skipBreak() } label: {
                    HStack(spacing: 8) {
                        Text("Skip and start new session")
                            .font(.headline)
                        Image(systemName: "play.fill")
                            .font(.subheadline)
                    }
                    .foregroundStyle(AppTheme.warmTextPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(Capsule().fill(AppTheme.orange.opacity(0.2)))
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 16)

                Button { dismiss() } label: {
                    Text("End Session")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.warmTextSecondary)
                }
                .padding(.bottom, 48)
            }
        }
        .onAppear { startBreakTimer() }
        .navigationBarBackButtonHidden(true)
    }

    // MARK: - Subviews

    private var floatingAmbient: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [AppTheme.orange.opacity(0.08), .clear],
                        center: .center,
                        startRadius: 10,
                        endRadius: 200
                    )
                )
                .frame(width: 400, height: 400)
                .offset(x: -100, y: -200)
                .scaleEffect(pulseRing ? 1.1 : 0.9)

            Circle()
                .fill(
                    RadialGradient(
                        colors: [Color(hex: "FFD4A0").opacity(0.1), .clear],
                        center: .center,
                        startRadius: 10,
                        endRadius: 180
                    )
                )
                .frame(width: 350, height: 350)
                .offset(x: 120, y: 300)
                .scaleEffect(pulseRing ? 0.9 : 1.1)
        }
    }

    private var modeBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(AppTheme.orange)
                .frame(width: 6, height: 6)
                .scaleEffect(pulseRing ? 1.3 : 1.0)
            Text("DEEP FOCUS")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.orange)
                .kerning(1.5)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(.white.opacity(0.6))
                .overlay(
                    Capsule()
                        .stroke(AppTheme.orange.opacity(0.15), lineWidth: 1)
                )
        )
    }

    private var timerRing: some View {
        ZStack {
            // Outer ambient glow
            Circle()
                .fill(
                    RadialGradient(
                        colors: [AppTheme.orange.opacity(0.06), .clear],
                        center: .center,
                        startRadius: 100,
                        endRadius: 180
                    )
                )
                .frame(width: 320, height: 320)
                .scaleEffect(pulseRing ? 1.05 : 0.95)

            // Background track
            Circle()
                .stroke(AppTheme.orange.opacity(0.1), lineWidth: 14)
                .frame(width: 240, height: 240)

            // Secondary subtle ring
            Circle()
                .stroke(AppTheme.orange.opacity(0.05), lineWidth: 28)
                .frame(width: 240, height: 240)

            // Progress ring with gradient
            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    AngularGradient(
                        colors: [
                            Color(hex: "FF8C42"),
                            AppTheme.orange,
                            Color(hex: "FFB347"),
                            Color(hex: "FF8C42")
                        ],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 14, lineCap: .round)
                )
                .frame(width: 240, height: 240)
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: progress)
                .shadow(color: AppTheme.orange.opacity(0.4), radius: 8, x: 0, y: 0)

            // Glowing dot at progress tip (offset (0, -120) starts at 12 o'clock; rotate clockwise by 360 * progress)
            if progress > 0.002 && progress < 1.0 {
                Circle()
                    .fill(.white)
                    .frame(width: 12, height: 12)
                    .shadow(color: AppTheme.orange.opacity(0.6), radius: 5)
                    .offset(y: -120)
                    .rotationEffect(.degrees(360 * progress))
                    .animation(.linear(duration: 1), value: progress)
            }

            // Time display
            VStack(spacing: 4) {
                Text(timeString)
                    .font(.system(size: 54, weight: .bold, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [AppTheme.warmTextPrimary, AppTheme.warmTextPrimary.opacity(0.8)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                Text("remaining")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .kerning(1.5)
                    .textCase(.uppercase)
            }
        }
    }

    private var sessionInfo: some View {
        VStack(spacing: 10) {
            Text("SESSION \(currentSession) OF \(totalSessions)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(AppTheme.warmTextSecondary)
                .kerning(1.5)
            HStack(spacing: 8) {
                ForEach(0..<totalSessions, id: \.self) { index in
                    Capsule()
                        .fill(index < currentSession ? AppTheme.orange : AppTheme.orange.opacity(0.15))
                        .frame(width: index < currentSession ? 24 : 8, height: 8)
                        .animation(.spring(response: 0.4), value: currentSession)
                }
            }
        }
    }

    private var distractedButton: some View {
        Button {
            showDistractionBinSheet = true
        } label: {
            Text("Distraction Bin")
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Capsule().fill(AppTheme.orange))
        }
    }

    private var endSessionButton: some View {
        Button { showEndSessionAlert = true } label: {
            Text("End Session").font(.subheadline).foregroundStyle(AppTheme.warmTextSecondary)
        }
    }

    // MARK: - Timer Logic
    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            guard timeRemaining > 0 else { handleSessionEnd(); return }
            timeRemaining -= 1
        }
    }

    private func startBreakTimer() {
        timeRemaining = breakDuration
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            guard timeRemaining > 0 else { handleBreakEnd(); return }
            timeRemaining -= 1
        }
    }

    private func handleSessionEnd() {
        timer?.invalidate()
        let sessionMinutes = sessionDuration / 60
        totalFocusMinutes += sessionMinutes

        if currentSession >= totalSessions {
            // All sessions done — award task completion bonus (+50)
            guard let userId = userStore.currentUser?.id else {
                sessionComplete = true
                return
            }
            let isSavedTask = taskStore.tasks.contains { $0.id == task.id }
            Task {
                // Mark saved task complete on the targeted date without double-awarding the +10 checkbox bonus
                if isSavedTask && !taskStore.isTaskCompleted(task, on: targetDate) {
                    await taskStore.toggleCompletion(for: task, on: targetDate, awardPoints: false)
                }
                // Award full Pomodoro completion points (50)
                await userStore.updateFocusPoints(by: pointsOnCompletion)
                // Record this session's focus minutes and completion points
                await progressStore.addFocusTime(minutes: sessionMinutes, userId: userId)
                await progressStore.addPointsEarned(points: pointsOnCompletion, userId: userId)
            }
            sessionComplete = true
        } else {
            // Session complete but more to go — award per-session points (+20) and show popup
            if let userId = userStore.currentUser?.id {
                Task {
                    await userStore.updateFocusPoints(by: pointsPerSession)
                    await progressStore.addFocusTime(minutes: sessionMinutes, userId: userId)
                    await progressStore.addPointsEarned(points: pointsPerSession, userId: userId)
                }
            }
            showPomodoroCompletePopup = true
        }
    }

    private func handleBreakEnd() {
        timer?.invalidate()
        currentSession += 1
        timeRemaining = sessionDuration
        showBreakScreen = false
        startTimer()
    }

    private func skipBreak() {
        timer?.invalidate()
        currentSession += 1
        timeRemaining = sessionDuration
        showBreakScreen = false
        breathePhase = false
        startTimer()
    }
}

// MARK: - Pomodoro Session Complete Popup

struct PomodoroSessionPopup: View {
    let sessionNumber: Int
    let totalSessions: Int
    let pointsEarned: Int
    let onContinue: () -> Void

    var body: some View {
        ZStack {
            // Dimmed background
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture {} // block taps

            VStack(spacing: 24) {
                Spacer()

                // Badge icon
                ZStack {
                    Circle()
                        .fill(Color(hex: "FFF3E8"))
                        .frame(width: 100, height: 100)

                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(AppTheme.orange)
                }

                VStack(spacing: 8) {
                    Text("Well done!")
                        .font(.title2.bold())
                        .foregroundStyle(AppTheme.textPrimary)

                    Text("Session \(sessionNumber) of \(totalSessions) complete.\nTake a moment to notice how\nyour body feels")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                }

                Text("+ \(pointsEarned) Focus Points")
                    .font(.title.bold())
                    .foregroundStyle(AppTheme.orange)
                    .padding(.top, 8)

                Spacer()

                Button(action: onContinue) {
                    Text("Start Break")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(Capsule().fill(AppTheme.orange))
                }
                .padding(.horizontal, 32)
                .padding(.bottom, 48)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.appGradient.ignoresSafeArea())
            .clipShape(RoundedRectangle(cornerRadius: 32))
            .padding(.horizontal, 16)
            .padding(.vertical, 40)
            .shadow(color: Color.black.opacity(0.2), radius: 20, y: 10)
        }
    }
}

// MARK: - Overwhelmed Sheet
struct OverwhelmedSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onGoToCalmCentre: () -> Void

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "figure.mind.and.body")
                .font(.system(size: 52))
                .foregroundStyle(AppTheme.orange)
                .padding(.top, 32)

            VStack(spacing: 8) {
                Text("Feeling a little overwhelmed?")
                    .font(.title3.bold())
                    .foregroundStyle(AppTheme.warmTextPrimary)
                    .multilineTextAlignment(.center)
                Text("You seem quite distracted right now. Would you like to take a short break and reset your focus?")
                    .font(.subheadline)
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            VStack(spacing: 12) {
                Button {
                    dismiss()
                    onGoToCalmCentre()
                } label: {
                    Text("End Session")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Capsule().fill(AppTheme.orange))
                }
                .padding(.horizontal, 32)

                Button {
                    dismiss()
                } label: {
                    Text("Stay in session")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.warmTextSecondary)
                }
            }
            .padding(.bottom, 32)
        }
        .presentationDetents([.fraction(0.5)])
        .presentationDragIndicator(.visible)
        .background(AppTheme.pageGradient)
    }
}

// MARK: - Session Complete
struct SessionCompleteView: View {
    let totalSessions: Int
    let totalFocusMinutes: Int
    let distractedCount: Int
    let pointsEarned: Int
    let onDismiss: () -> Void

    var body: some View {
        ZStack {
            Color(.systemBackground).ignoresSafeArea()
            VStack(spacing: 32) {
                Spacer()
                VStack(spacing: 8) {
                    Text("Well Done").font(.largeTitle.bold()).foregroundStyle(AppTheme.textPrimary)
                    Text("Focus session complete").font(.subheadline).foregroundStyle(AppTheme.textSecondary)
                }

                ZStack {
                    Circle()
                        .fill(LinearGradient(colors: [Color(hex: "FFD700"), Color(hex: "FFA500")], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 160, height: 160)
                        .shadow(color: Color(hex: "FFD700").opacity(0.5), radius: 20)
                    VStack(spacing: 4) {
                        Image(systemName: "trophy.fill").font(.system(size: 32)).foregroundStyle(.white.opacity(0.9))
                        Text("\(totalSessions) Session\(totalSessions > 1 ? "s" : "")").font(.headline.bold()).foregroundStyle(.white)
                        Text("COMPLETED").font(.caption.bold()).foregroundStyle(.white.opacity(0.85)).kerning(1.2)
                    }
                }

                HStack(spacing: 0) {
                    statItem(label: "TOTAL FOCUS", value: "\(totalFocusMinutes)m")
                    Divider().frame(height: 40)
                    statItem(label: "DISTRACTIONS", value: "\(distractedCount)")
                }
                .padding(.vertical, 20)
                .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemBackground)))
                .padding(.horizontal, 40)

                Text("+ \(pointsEarned) Focus Points").font(.title2.bold()).foregroundStyle(AppTheme.orange)

                Spacer()

                Button(action: onDismiss) {
                    Text("Go to Planner").font(.headline).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 56)
                        .background(Capsule().fill(AppTheme.orange))
                }
                .padding(.horizontal, 32).padding(.bottom, 48)
            }
        }
        .navigationBarBackButtonHidden(true)
    }

    private func statItem(label: String, value: String) -> some View {
        VStack(spacing: 4) {
            Text(label).font(.caption).foregroundStyle(AppTheme.textSecondary).kerning(0.5)
            Text(value).font(.title3.bold()).foregroundStyle(AppTheme.textPrimary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Distraction Bin Sheet

private struct DistractionBinSheet: View {
    let taskTitle: String
    var onSaved: () -> Void

    @Environment(CalmCentreStore.self) private var calmCentreStore
    @Environment(UserStore.self) private var userStore
    @Environment(\.dismiss) private var dismiss

    @State private var distractionText = ""
    @State private var isSaving = false
    @FocusState private var isFieldFocused: Bool

    private var trimmedText: String {
        distractionText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What's distracting you?")
                        .font(.title2.bold())
                        .foregroundStyle(AppTheme.warmTextPrimary)

                    Text("Write it down and park it in your Brain Dump so you can return to your focus session.")
                        .font(.subheadline)
                        .foregroundStyle(AppTheme.warmTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                TextField("Write whatever is on your mind...", text: $distractionText, axis: .vertical)
                    .lineLimit(5...10)
                    .font(.body)
                    .foregroundStyle(AppTheme.warmTextPrimary)
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color(.secondarySystemGroupedBackground))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(AppTheme.orange.opacity(0.2), lineWidth: 1)
                    )
                    .focused($isFieldFocused)

                Spacer(minLength: 0)

                Button {
                    saveToBrainDump()
                } label: {
                    Group {
                        if isSaving {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Text("Save to Brain Dump")
                        }
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .background(
                        Capsule()
                            .fill(trimmedText.isEmpty ? Color(.systemGray4) : AppTheme.orange)
                    )
                }
                .disabled(trimmedText.isEmpty || isSaving)
            }
            .padding(20)
            .background(AppTheme.pageGradient.ignoresSafeArea())
            .navigationTitle("Distraction Bin")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                }
            }
            .onAppear {
                isFieldFocused = true
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func saveToBrainDump() {
        let content = trimmedText
        guard !content.isEmpty, !isSaving, let userId = userStore.currentUser?.id else { return }

        isSaving = true

        Task {
            await calmCentreStore.addBrainDumpEntry(
                content: content,
                title: "Distraction: \(taskTitle)",
                userId: userId
            )
            await MainActor.run {
                isSaving = false
                onSaved()
                dismiss()
            }
        }
    }
}
