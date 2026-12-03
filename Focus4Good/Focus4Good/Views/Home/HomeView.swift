import SwiftUI

// MARK: - Navigation Destinations

enum HomeDestination: Hashable {
    case schedule
    case ngoList
    case pomodoro(UserTask)
}

// MARK: - HomeView

struct HomeView: View {
    @Environment(UserStore.self) private var userStore
    @Environment(TaskStore.self) private var taskStore
    @Environment(VolunteerStore.self) private var volunteerStore
    @State private var navigationPath = NavigationPath()
    @State private var showProfile = false
    @State private var appeared = false
    @State private var profileImage: UIImage? = nil
    @State private var showRescueMe = false

    private var profileImageKey: String {
        "profileImage_\(userStore.currentUser?.id.uuidString ?? "default")"
    }

    private var todayGoalProgress: Double {
        let today = Date()
        let todayTasks = taskStore.todaysTasks
        let total = todayTasks.count
        guard total > 0 else { return 0 }
        return Double(todayTasks.filter { taskStore.isTaskCompleted($0, on: today) }.count) / Double(total)
    }

    private var focusPoints: Int {
        userStore.currentUser?.focusPoints ?? 0
    }

    private var greetingEmoji: String {
        switch Calendar.current.component(.hour, from: Date()) {
        case 0..<12: return "🌅"
        case 12..<17: return "☀️"
        default: return "🌙"
        }
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            GeometryReader { geo in
                let hPad: CGFloat = 20
                let topPad: CGFloat = 12
                let bottomPad: CGFloat = 16
                let spacing: CGFloat = 16
                let cardW = max(0, geo.size.width - hPad * 2)
                let statsH = max(165, min(geo.size.height * 0.28, 215))
                let ngoH = max(210, min(geo.size.height * 0.38, 290))

                ScrollView(showsIndicators: false) {
                    VStack(spacing: spacing) {
                        unifiedPlannerCard(width: cardW)
                        statsRow(height: statsH)
                        ngoConnectCard(height: ngoH, width: cardW)
                    }
                    .padding(.horizontal, hPad)
                    .padding(.top, topPad)
                    .padding(.bottom, bottomPad)
                }
            }
            .background(homeBackground)
            .navigationTitle("Home")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showProfile = true } label: {
                        if let uiImage = profileImage {
                            Image(uiImage: uiImage)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 32, height: 32)
                                .clipShape(Circle())
                        } else {
                            Image(systemName: "person.crop.circle")
                                .font(.system(size: 22))
                                .foregroundStyle(AppTheme.orange)
                        }
                    }
                }
            }
            .sheet(isPresented: $showProfile) {
                ProfileView()
            }
            .onChange(of: showProfile) { _, isShowing in
                if !isShowing {
                    loadProfileImage()
                }
            }
            .navigationDestination(for: HomeDestination.self) { dest in
                switch dest {
                case .schedule:       ScheduleView()
                case .ngoList:        NGOListView()
                case .pomodoro(let t): PomodoroView(task: t)
                }
            }
            .sheet(isPresented: $showRescueMe) {
                RescueMeView { task in
                    navigationPath.append(HomeDestination.pomodoro(task))
                }
            }
            .onAppear {
                loadProfileImage()
                withAnimation(.easeOut(duration: 0.5).delay(0.1)) {
                    appeared = true
                }
            }
        }
    }

    // MARK: - Subviews
    
    private func loadProfileImage() {
        if let data = UserDefaults.standard.data(forKey: profileImageKey),
           let image = UIImage(data: data) {
            profileImage = image
        } else {
            profileImage = nil
        }
    }

    // MARK: - Background

    private var homeBackground: some View {
        ZStack {
            AppTheme.pageGradient
                .ignoresSafeArea()

            VStack {
                HStack {
                    Spacer()
                    Circle()
                        .fill(AppTheme.orange.opacity(0.06))
                        .frame(width: 200, height: 200)
                        .blur(radius: 60)
                        .offset(x: 60, y: -40)
                }
                Spacer()
                HStack {
                    Circle()
                        .fill(AppTheme.sage.opacity(0.05))
                        .frame(width: 180, height: 180)
                        .blur(radius: 50)
                        .offset(x: -40, y: 40)
                    Spacer()
                }
            }
            .ignoresSafeArea()
        }
    }

    // ─────────────────────────────────────────────────────────────────
    // MARK: - Unified Planner Card
    // ─────────────────────────────────────────────────────────────────

    @ViewBuilder
    private func unifiedPlannerCard(width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            // SECTION 1 — Main Planner
            plannerIntroSection(width: width)
                .padding(.horizontal, 18)
                .padding(.top, 18)
                .padding(.bottom, 16)
                .background(
                    ZStack(alignment: .topTrailing) {
                        LinearGradient(
                            colors: [Color(hex: "FFF7ED"), Color(hex: "FFEFDF")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Circle()
                            .fill(AppTheme.orange.opacity(0.09))
                            .frame(width: 160, height: 160)
                            .blur(radius: 20)
                            .offset(x: -width * 0.06, y: -24)
                            .allowsHitTesting(false)
                    }
                )

            plannerSectionDivider

            // SECTION 2 — Upcoming Task
            upcomingTaskSection
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(Color.white.opacity(0.92))

            plannerSectionDivider

            // SECTION 3 — Rescue Me
            rescueMeSection
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 16)
                .background(
                    LinearGradient(
                        colors: [Color(hex: "FFF3E4"), Color(hex: "FFE8D1")],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        }
        .frame(width: width)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(AppTheme.orange.opacity(0.14), lineWidth: 1)
        )
        .shadow(color: AppTheme.orange.opacity(0.12), radius: 12, x: 0, y: 6)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 16)
    }

    private var plannerSectionDivider: some View {
        Rectangle()
            .fill(AppTheme.orange.opacity(0.14))
            .frame(height: 1)
    }

    // MARK: Section 1 — Main Planner

    @ViewBuilder
    private func plannerIntroSection(width: CGFloat) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Let's plan\nyour day")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundStyle(AppTheme.warmTextPrimary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    navigationPath.append(HomeDestination.schedule)
                } label: {
                    HStack(spacing: 6) {
                        Text("Open Planner")
                            .font(.system(size: 14, weight: .bold))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 12, weight: .bold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(
                        Capsule()
                            .fill(AppTheme.orange)
                            .shadow(color: AppTheme.orange.opacity(0.3), radius: 8, y: 4)
                    )
                }
                .buttonStyle(HomeCardButtonStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Image("plannercard")
                .resizable()
                .scaledToFit()
                .frame(width: min(width * 0.34, 128), height: min(width * 0.34, 128))
        }
    }

    // MARK: Section 2 — Upcoming Task

    @ViewBuilder
    private var upcomingTaskSection: some View {
        let upcoming = taskStore.nextUpcomingTask()

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "calendar.badge.clock")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(AppTheme.orange)
                Text("UPCOMING TASK")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .kerning(0.8)
            }

            if let upcoming {
                let task = upcoming.task
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(task.title)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppTheme.warmTextPrimary)
                            .lineLimit(2)

                        HStack(spacing: 10) {
                            Label(
                                upcomingScheduleLabel(for: task, on: upcoming.scheduledDay),
                                systemImage: task.scheduledTime != nil ? "clock" : "calendar"
                            )
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(AppTheme.warmTextSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                            if let duration = task.estimatedDuration {
                                Label("\(duration)m", systemImage: "timer")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(AppTheme.warmTextSecondary)
                                    .lineLimit(1)
                                    .fixedSize()
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    PomodoroPlayButton(size: 42) {
                        navigationPath.append(HomeDestination.pomodoro(task))
                    }
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(hex: "FFF9F3"))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(AppTheme.orange.opacity(0.14), lineWidth: 1)
                        )
                )
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(AppTheme.sage)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("No upcoming tasks")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.warmTextPrimary)
                        Text("You're all caught up — add a task in Planner anytime.")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.warmTextSecondary)
                    }
                    Spacer()
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(hex: "FFF9F3"))
                )
            }
        }
    }

    private func upcomingScheduleLabel(for task: UserTask, on day: Date) -> String {
        let cal = Calendar.current
        let dayLabel: String
        if cal.isDateInToday(day) {
            dayLabel = "Today"
        } else if cal.isDateInTomorrow(day) {
            dayLabel = "Tomorrow"
        } else {
            dayLabel = day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        }

        if let time = task.scheduledTime {
            return "\(dayLabel) • \(time.formatted(.dateTime.hour().minute()))"
        } else {
            return "\(dayLabel) • Anytime"
        }
    }

    // MARK: Section 3 — Rescue Me

    @ViewBuilder
    private var rescueMeSection: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Rescue Me")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(AppTheme.warmTextPrimary)

                    Text("Match a task to your available time and energy.")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.warmTextSecondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    showRescueMe = true
                } label: {
                    HStack(spacing: 5) {
                        Text("Help Me Choose")
                            .font(.system(size: 13, weight: .semibold))
                        Image(systemName: "arrow.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(AppTheme.orange)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.88))
                            .overlay(
                                Capsule()
                                    .stroke(AppTheme.orange.opacity(0.4), lineWidth: 1.2)
                            )
                    )
                }
                .buttonStyle(HomeCardButtonStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            RescueMeQuestionMarksIllustration()
                .frame(width: 96, height: 84)
        }
    }

    // ─────────────────────────────────────────────────────────────────
    // MARK: - Stats Row
    // ─────────────────────────────────────────────────────────────────

    @ViewBuilder
    private func statsRow(height: CGFloat) -> some View {
        HStack(spacing: 12) {
            focusPointsCard(height: height)
            todaysGoalCard(height: height)
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 16)
    }

    // MARK: Focus Points

    @ViewBuilder
    private func focusPointsCard(height: CGFloat) -> some View {
        let pointsGoal = 500
        let progress = min(Double(focusPoints) / Double(pointsGoal), 1.0)

        VStack(spacing: 10) {
            // Header
            HStack(spacing: 6) {
                Image(systemName: "star.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.orange)
                Text("Focus Points")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.warmTextPrimary)
            }
            .padding(.top, 14)

            Spacer(minLength: 0)

            // Circular gauge
            ZStack {
                // Track
                Circle()
                    .stroke(AppTheme.orange.opacity(0.12), style: StrokeStyle(lineWidth: 8, lineCap: .round))

                // Progress arc
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        AngularGradient(
                            colors: [AppTheme.orange, AppTheme.amber, AppTheme.orange],
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360)
                        ),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(nil, value: progress)

                // Value
                VStack(spacing: 1) {
                    Text("\(focusPoints)")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.warmTextPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .animation(nil, value: focusPoints)
                    Text("pts")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(AppTheme.warmTextSecondary)
                }
            }
            .frame(width: height * 0.42, height: height * 0.42)

            Spacer(minLength: 0)

            Text("Keep going!")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(AppTheme.warmTextSecondary)
                .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .glassCard(cornerRadius: 18)
        .transaction { transaction in
            transaction.animation = nil
        }
    }

    // MARK: Today's Goal

    @ViewBuilder
    private func todaysGoalCard(height: CGFloat) -> some View {
        let progress = todayGoalProgress

        VStack(spacing: 10) {
            // Header
            HStack(spacing: 6) {
                Image(systemName: "target")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppTheme.sage)
                Text("Today's Goal")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.warmTextPrimary)
            }
            .padding(.top, 14)

            Spacer(minLength: 0)

            // Circular gauge
            ZStack {
                // Track
                Circle()
                    .stroke(AppTheme.sage.opacity(0.12), style: StrokeStyle(lineWidth: 8, lineCap: .round))

                // Progress arc
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(
                        AngularGradient(
                            colors: [AppTheme.sage, Color(hex: "6EE7B7"), AppTheme.sage],
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360)
                        ),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))

                // Value
                VStack(spacing: 1) {
                    Text("\(Int(progress * 100))")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.warmTextPrimary)
                        .contentTransition(.numericText())
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("%")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(AppTheme.warmTextSecondary)
                }
            }
            .frame(width: height * 0.42, height: height * 0.42)

            Spacer(minLength: 0)

            Text(progress >= 1.0 ? "Completed!" : (progress > 0 ? "On track!" : "Start today!"))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(progress >= 1.0 ? AppTheme.sage : AppTheme.warmTextSecondary)
                .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .glassCard(cornerRadius: 18)
    }

    // ─────────────────────────────────────────────────────────────────
    // MARK: - NGO Connect Card
    // ─────────────────────────────────────────────────────────────────

    @ViewBuilder
    private func ngoConnectCard(height: CGFloat, width: CGFloat) -> some View {
        Button {
            navigationPath.append(HomeDestination.ngoList)
        } label: {
            ZStack(alignment: .bottom) {
                // Full-bleed hero image
                Image("ngo")
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()

                // Dark gradient overlay for text readability
                LinearGradient(
                    colors: [
                        .clear,
                        Color.black.opacity(0.15),
                        Color.black.opacity(0.65),
                        Color.black.opacity(0.82)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // Content overlay
                VStack(alignment: .leading, spacing: 10) {
                    Spacer()

                    // Title & subtitle
                    VStack(alignment: .leading, spacing: 4) {
                        Text("NGO Connect")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(.white)

                        Text("Every focus point you earn helps fund a child's education")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.8))
                            .lineLimit(2)
                    }

                    // Progress bar
                    VStack(spacing: 6) {
                        GeometryReader { geo in
                            let progressWidth = geo.size.width * CGFloat(min(Double(focusPoints) / 10000.0, 1.0))
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(.white.opacity(0.2))
                                    .frame(height: 5)
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [AppTheme.orange, AppTheme.amber],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(width: max(5, progressWidth), height: 5)
                                    .shadow(color: AppTheme.orange.opacity(0.5), radius: 4, y: 0)
                            }
                        }
                        .frame(height: 5)

                        HStack {
                            Text("\(focusPoints) / 10,000 points")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.6))
                            Spacer()
                            HStack(spacing: 4) {
                                Text("Learn More")
                                    .font(.system(size: 11, weight: .semibold))
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 10, weight: .bold))
                            }
                            .foregroundStyle(AppTheme.orange)
                        }
                    }
                }
                .padding(16)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.15), radius: 12, x: 0, y: 6)
            // Points badge pinned to top-right corner
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 5) {
                    Image(systemName: "star.fill")
                        .font(.system(size: 10, weight: .bold))
                    Text("\(focusPoints) pts")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.black.opacity(0.4))
                .clipShape(Capsule())
                .padding(16)
            }
        }
        .buttonStyle(HomeCardButtonStyle())
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 16)
    }
}

// ═════════════════════════════════════════════════════════════════════
// MARK: - Leaf Decoration (Focus Points card)
// ═════════════════════════════════════════════════════════════════════

struct LeafDecoration: View {
    var body: some View {
        ZStack {
            // Main stem
            LeafStem()
                .stroke(AppTheme.orange.opacity(0.5), lineWidth: 1.5)
                .frame(width: 40, height: 60)

            // Leaves
            Ellipse()
                .fill(AppTheme.orange.opacity(0.2))
                .frame(width: 14, height: 24)
                .rotationEffect(.degrees(-30))
                .offset(x: -8, y: -10)

            Ellipse()
                .fill(AppTheme.orange.opacity(0.15))
                .frame(width: 12, height: 20)
                .rotationEffect(.degrees(25))
                .offset(x: 8, y: -18)

            Ellipse()
                .fill(AppTheme.orange.opacity(0.18))
                .frame(width: 10, height: 18)
                .rotationEffect(.degrees(-15))
                .offset(x: -4, y: 6)

            Ellipse()
                .fill(AppTheme.orange.opacity(0.12))
                .frame(width: 12, height: 20)
                .rotationEffect(.degrees(35))
                .offset(x: 10, y: 0)
        }
    }
}

struct LeafStem: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.midX - 5, y: rect.minY + 10),
            control: CGPoint(x: rect.midX + 8, y: rect.midY)
        )
        return path
    }
}


// ═════════════════════════════════════════════════════════════════════
// MARK: - Rescue Me Floating 3D Question Marks Illustration
// ═════════════════════════════════════════════════════════════════════

private struct RescueMeQuestionMarksIllustration: View {
    var body: some View {
        ZStack {
            // Soft warm ambient halo
            Circle()
                .fill(
                    RadialGradient(
                        colors: [AppTheme.orange.opacity(0.18), .clear],
                        center: .center,
                        startRadius: 4,
                        endRadius: 46
                    )
                )
                .frame(width: 88, height: 88)

            // Back-left medium floating "?"
            questionMark(size: 28, topHex: "FDBA74", botHex: "F97316", shadowOpacity: 0.25)
                .rotationEffect(.degrees(-18))
                .offset(x: -24, y: -12)

            // Back-right small floating "?"
            questionMark(size: 21, topHex: "FED7AA", botHex: "FB923C", shadowOpacity: 0.22)
                .rotationEffect(.degrees(22))
                .offset(x: 26, y: -22)

            // Front hero 3D orange "?"
            questionMark(size: 46, topHex: "FB923C", botHex: "EA580C", shadowOpacity: 0.35)
                .rotationEffect(.degrees(8))
                .offset(x: 4, y: 2)

            // Foreground bottom-left small "?"
            questionMark(size: 17, topHex: "FDBA74", botHex: "EA580C", shadowOpacity: 0.22)
                .rotationEffect(.degrees(-10))
                .offset(x: -22, y: 24)

            // Playful floating dots
            Circle()
                .fill(AppTheme.amber.opacity(0.55))
                .frame(width: 6, height: 6)
                .offset(x: 28, y: 20)

            Circle()
                .fill(AppTheme.orange.opacity(0.35))
                .frame(width: 4, height: 4)
                .offset(x: -4, y: -30)
        }
        .accessibilityHidden(true)
    }

    private func questionMark(size: CGFloat, topHex: String, botHex: String, shadowOpacity: Double) -> some View {
        ZStack {
            // Soft extruded 3D back layer
            Text("?")
                .font(.system(size: size, weight: .black, design: .rounded))
                .foregroundStyle(Color(hex: "C2410C").opacity(0.35))
                .offset(x: 1.5, y: 2)

            // Main gradient face with subtle highlight
            Text("?")
                .font(.system(size: size, weight: .black, design: .rounded))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color(hex: topHex), Color(hex: botHex)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(color: AppTheme.orange.opacity(shadowOpacity), radius: 5, x: 0, y: 4)
        }
    }
}

struct HomeCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.easeInOut(duration: 0.15), value: configuration.isPressed)
    }
}
