import SwiftUI

struct OnboardingView: View {
    // Called by Focus4GoodApp when the user finishes/skips onboarding
    let onComplete: () -> Void

    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false
    @State private var currentPage = 0

    private let pages = DummyData.onboardingPages

    var body: some View {
        ZStack(alignment: .top) {
            AppTheme.pageGradient
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // ── Top navigation bar ───────────────────────────
                HStack {
                    Button {
                        if currentPage > 0 {
                            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                                currentPage -= 1
                            }
                        }
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppTheme.warmTextPrimary)
                            .frame(width: 42, height: 42)
                            .background(
                                Circle()
                                    .fill(Color.white.opacity(0.72))
                                    .overlay(
                                        Circle()
                                            .stroke(AppTheme.orange.opacity(0.14), lineWidth: 1)
                                    )
                            )
                    }
                    .disabled(currentPage == 0)
                    .opacity(currentPage > 0 ? 1 : 0)
                    .accessibilityLabel("Back")

                    Spacer()

                    Button("Skip") {
                        markSeenAndComplete()
                    }
                    .font(.body.weight(.medium))
                    .foregroundStyle(AppTheme.warmTextSecondary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

                // ── Swipable onboarding pages ────────────────────
                TabView(selection: $currentPage) {
                    ForEach(0..<pages.count, id: \.self) { index in
                        OnboardingPageContent(
                            page: pages[index],
                            pageIndex: index,
                            totalPages: pages.count,
                            currentPage: $currentPage,
                            onFinish: markSeenAndComplete
                        )
                        .tag(index)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }
        }
    }

    private func markSeenAndComplete() {
        hasSeenOnboarding = true
        UserDefaults.standard.set(true, forKey: "hasSeenOnboarding")
        onComplete()
    }
}

// MARK: - Single Page Content

private struct OnboardingPageContent: View {
    let page: (title: String, subtitle: String, imageName: String)
    let pageIndex: Int
    let totalPages: Int
    @Binding var currentPage: Int
    let onFinish: () -> Void

    @State private var cardAppeared = false

    var body: some View {
        GeometryReader { geo in
            let cardSize = min(max(geo.size.width - 64, 240), 300)

            VStack(spacing: 0) {
                Spacer(minLength: 14)

                // ── Consistent Illustration Card ─────────────────
                Group {
                    if page.imageName == "onboarding_progress" {
                        OnboardingProgressIllustration(size: cardSize)
                    } else {
                        Image(page.imageName)
                            .resizable()
                            .scaledToFill()
                            .frame(width: cardSize, height: cardSize)
                            .clipped()
                    }
                }
                .frame(width: cardSize, height: cardSize)
                .background(Color(hex: "FFF7ED"))
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(AppTheme.orange.opacity(0.14), lineWidth: 1)
                )
                .shadow(color: AppTheme.orange.opacity(0.14), radius: 18, x: 0, y: 10)
                .scaleEffect(cardAppeared ? 1.0 : 0.90)
                .opacity(cardAppeared ? 1 : 0)
                .animation(.spring(response: 0.55, dampingFraction: 0.78), value: cardAppeared)

                Spacer(minLength: 28)

                // ── Heading & Subtitle ───────────────────────────
                VStack(spacing: 14) {
                    Text(page.title)
                        .font(.system(size: 27, weight: .bold, design: .rounded))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(AppTheme.warmTextPrimary)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 28)

                    Text(page.subtitle)
                        .font(.system(size: 16.5, weight: .regular))
                        .foregroundStyle(AppTheme.warmTextSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(6)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 34)
                }

                Spacer(minLength: 26)

                // ── Pagination Indicator ─────────────────────────
                HStack(spacing: 8) {
                    ForEach(0..<totalPages, id: \.self) { index in
                        Capsule()
                            .fill(index == pageIndex ? AppTheme.orange : AppTheme.orange.opacity(0.24))
                            .frame(width: index == pageIndex ? 28 : 8, height: 8)
                            .animation(.spring(response: 0.35, dampingFraction: 0.75), value: pageIndex)
                    }
                }
                .padding(.bottom, 28)

                // ── Primary CTA Button ───────────────────────────
                Button(action: handleNext) {
                    Text(pageIndex == totalPages - 1 ? "Get Started" : "Next")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 54)
                        .background(Capsule().fill(AppTheme.buttonGradient))
                        .shadow(color: AppTheme.orange.opacity(0.28), radius: 10, y: 4)
                }
                .padding(.horizontal, 28)
                .padding(.bottom, 34)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            cardAppeared = false
            withAnimation { cardAppeared = true }
        }
    }

    private func handleNext() {
        if pageIndex == totalPages - 1 {
            onFinish()
        } else {
            withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                currentPage += 1
            }
        }
    }
}

// MARK: - Cohesive Progress Onboarding Illustration (Screen 4)

private struct OnboardingProgressIllustration: View {
    let size: CGFloat

    private let barHeights: [CGFloat] = [0.34, 0.56, 0.44, 0.72, 0.62, 0.90, 0.78]
    private let dayLabels = ["M", "T", "W", "T", "F", "S", "S"]

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: "FFF7ED"), Color(hex: "FFE8D2")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Soft warm ambient glow behind cards
            Circle()
                .fill(AppTheme.orange.opacity(0.14))
                .frame(width: size * 0.68, height: size * 0.68)
                .blur(radius: 26)
                .offset(x: size * 0.16, y: -size * 0.18)

            Circle()
                .fill(AppTheme.amber.opacity(0.16))
                .frame(width: size * 0.50, height: size * 0.50)
                .blur(radius: 22)
                .offset(x: -size * 0.24, y: size * 0.22)

            VStack(spacing: size * 0.045) {
                // Top metric pills row
                HStack(spacing: size * 0.04) {
                    // Streak badge
                    HStack(spacing: 5) {
                        Image(systemName: "flame.fill")
                            .font(.system(size: size * 0.052, weight: .bold))
                            .foregroundStyle(AppTheme.orange)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("7 Days")
                                .font(.system(size: size * 0.046, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.warmTextPrimary)
                            Text("Streak")
                                .font(.system(size: size * 0.032, weight: .medium))
                                .foregroundStyle(AppTheme.warmTextSecondary)
                        }
                    }
                    .padding(.horizontal, size * 0.04)
                    .padding(.vertical, size * 0.028)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.92))
                            .shadow(color: AppTheme.orange.opacity(0.10), radius: 8, y: 4)
                    )

                    // Focus time badge
                    HStack(spacing: 5) {
                        Image(systemName: "timer")
                            .font(.system(size: size * 0.050, weight: .bold))
                            .foregroundStyle(AppTheme.orange)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("4h 20m")
                                .font(.system(size: size * 0.046, weight: .bold, design: .rounded))
                                .foregroundStyle(AppTheme.warmTextPrimary)
                            Text("Focused")
                                .font(.system(size: size * 0.032, weight: .medium))
                                .foregroundStyle(AppTheme.warmTextSecondary)
                        }
                    }
                    .padding(.horizontal, size * 0.04)
                    .padding(.vertical, size * 0.028)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color.white.opacity(0.92))
                            .shadow(color: AppTheme.orange.opacity(0.10), radius: 8, y: 4)
                    )
                }

                // Weekly progress bar chart card
                VStack(alignment: .leading, spacing: size * 0.032) {
                    HStack {
                        Text("Weekly Wins")
                            .font(.system(size: size * 0.044, weight: .bold, design: .rounded))
                            .foregroundStyle(AppTheme.warmTextPrimary)
                        Spacer()
                        HStack(spacing: 3) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: size * 0.038))
                            Text("12 tasks")
                                .font(.system(size: size * 0.034, weight: .semibold))
                        }
                        .foregroundStyle(AppTheme.orange)
                    }

                    HStack(alignment: .bottom, spacing: size * 0.03) {
                        ForEach(0..<barHeights.count, id: \.self) { idx in
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(
                                        idx >= 5
                                            ? AnyShapeStyle(AppTheme.buttonGradient)
                                            : AnyShapeStyle(AppTheme.orange.opacity(0.28 + Double(idx) * 0.08))
                                    )
                                    .frame(height: size * 0.28 * barHeights[idx])

                                Text(dayLabels[idx])
                                    .font(.system(size: size * 0.030, weight: .medium))
                                    .foregroundStyle(AppTheme.warmTextSecondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                    .frame(height: size * 0.34, alignment: .bottom)
                }
                .padding(size * 0.05)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color.white.opacity(0.95))
                        .shadow(color: AppTheme.orange.opacity(0.12), radius: 10, y: 5)
                )

                // Mini completion pill
                HStack(spacing: 8) {
                    Image(systemName: "sparkles")
                        .font(.system(size: size * 0.042, weight: .semibold))
                        .foregroundStyle(AppTheme.orange)
                    Text("Every small win adds up")
                        .font(.system(size: size * 0.038, weight: .semibold))
                        .foregroundStyle(AppTheme.warmTextPrimary)
                    Spacer()
                    Text("+240 pts")
                        .font(.system(size: size * 0.036, weight: .bold, design: .rounded))
                        .foregroundStyle(AppTheme.orange)
                }
                .padding(.horizontal, size * 0.045)
                .padding(.vertical, size * 0.028)
                .background(
                    Capsule()
                        .fill(Color.white.opacity(0.90))
                        .shadow(color: AppTheme.orange.opacity(0.08), radius: 6, y: 3)
                )
            }
            .padding(size * 0.07)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
