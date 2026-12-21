import SwiftUI

enum CalmDestination: Hashable {
    case braindump
    case breathe
    case jpmr
    case asmr
    case deepFocus
}

struct CalmCentreView: View {

    @Environment(CalmCentreStore.self) private var store

    @State private var navigationPath = NavigationPath()
    @State private var currentTipIndex: Int = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        NavigationStack(path: $navigationPath) {
            GeometryReader { geo in
                let h = geo.size.height
                let isCompact = h < 580
                let vSpacing: CGFloat = isCompact ? 12 : 16
                let gridSpacing: CGFloat = isCompact ? 12 : 14
                let topPad: CGFloat = 4
                let bottomPad: CGFloat = isCompact ? 8 : 14
                let tipEstimatedHeight: CGFloat = 56
                let headerHeight: CGFloat = isCompact ? 32 : 36
                let contentWidth = max(0, geo.size.width - 32)
                let naturalHeroHeight = contentWidth * (896.0 / 1756.0)
                let heroHeight = min(naturalHeroHeight, max(116, h * 0.275))
                let remainingForGrid = max(
                    210,
                    h - topPad - bottomPad - heroHeight - (vSpacing * 2) - headerHeight - tipEstimatedHeight - 8
                )
                let toolCardHeight = min(148, max(104, (remainingForGrid - gridSpacing) / 2))

                VStack(alignment: .leading, spacing: vSpacing) {
                    NavigationLink(value: CalmDestination.braindump) {
                        braindumpCard(height: heroHeight)
                    }
                    .buttonStyle(.plain)

                    relaxationToolsSection(
                        cardHeight: toolCardHeight,
                        gridSpacing: gridSpacing,
                        isCompact: isCompact
                    )

                    Spacer(minLength: 4)

                    dailyTipRow
                        .offset(y: -24)
                }
                .padding(.horizontal)
                .padding(.top, topPad)
                .padding(.bottom, bottomPad)
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            .background(AppTheme.appGradient.ignoresSafeArea())
            .navigationTitle("Calm Centre")
            .navigationDestination(for: CalmDestination.self) { destination in
                switch destination {
                case .braindump:
                    BraindumpHomeView()
                        .hideTabBar()
                case .breathe:
                    BreatheSessionView()
                        .hideTabBar()
                case .jpmr:
                    JPMRSessionView()
                        .hideTabBar()
                case .asmr:
                    SensorySootheView()
                        .hideTabBar()
                case .deepFocus:
                    DeepFocusBrowseView()
                        .hideTabBar()
                }
            }
        }
        .toolbarVisibility(isDetailActive ? .hidden : .visible, for: .tabBar)
        .background(TabBarVisibilityHandler(isHidden: isDetailActive))
        .onChange(of: isDetailActive) { _, newValue in
            store.isTabBarHidden = newValue
        }
        .onAppear {
            store.isTabBarHidden = isDetailActive
        }
    }

    private var isDetailActive: Bool {
        !navigationPath.isEmpty
    }

    // MARK: - Subviews

    private func braindumpCard(height: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            LinearGradient(
                colors: [
                    Color(hex: "FFF2E6"),
                    Color(hex: "FFF1E5"),
                    Color(hex: "FFF0E3")
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            HStack(alignment: .center, spacing: 4) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Braindump")
                        .font(.system(.title2, design: .default, weight: .bold))
                        .foregroundStyle(.primary)
                        .minimumScaleFactor(0.85)

                    Text("Get the noise out\nof your head.")
                        .font(.system(.caption2, design: .default, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)

                    Spacer().frame(height: 2)

                    HStack(spacing: 4) {
                        Text("Start Dumping")
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10))
                    }
                    .font(.system(.caption, design: .default, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.orange)
                    .clipShape(Capsule())
                }
                .layoutPriority(1)
                .padding(.leading, 18)

                Image("BRAINDUMPCARD")
                    .resizable()
                    .scaledToFit()
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.035),
                                .init(color: .black, location: 0.965),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .black, location: 0.04),
                                .init(color: .black, location: 0.97),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(maxWidth: .infinity, maxHeight: max(0, height - 12), alignment: .trailing)
                    .padding(.trailing, 8)
                    .padding(.vertical, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 4)
    }

    private func relaxationToolsSection(cardHeight: CGFloat, gridSpacing: CGFloat, isCompact: Bool) -> some View {
        let twoLineLabelHeight: CGFloat = isCompact ? 42 : 48
        let oneLineLabelHeight: CGFloat = isCompact ? 32 : 36
        let twoLineImageHeight = max(56, cardHeight - twoLineLabelHeight)
        let oneLineImageHeight = max(64, cardHeight - oneLineLabelHeight)

        return VStack(alignment: .leading, spacing: isCompact ? 10 : 12) {
            Text("Relaxation Tools")
                .font(.title3)
                .fontWeight(.bold)
                .foregroundStyle(.primary)

            LazyVGrid(columns: columns, spacing: gridSpacing) {
                NavigationLink(value: CalmDestination.breathe) {
                    VStack(spacing: 0) {
                        Image("breathe")
                            .resizable()
                            .scaledToFill()
                            .scaleEffect(1.15)
                            .offset(x: -15, y: 10)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: twoLineImageHeight, maxHeight: twoLineImageHeight)
                            .clipped()

                        VStack(alignment: .center) {
                            Text("4-7-8 Breathing Technique")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(height: twoLineLabelHeight)
                        .background(Color(hex: "FFF7ED"))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 4)
                }
                .buttonStyle(.plain)

                NavigationLink(value: CalmDestination.jpmr) {
                    VStack(spacing: 0) {
                        Image("JPMR")
                            .resizable()
                            .scaledToFill()
                            .scaleEffect(1.15)
                            .offset(y: 10)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: twoLineImageHeight, maxHeight: twoLineImageHeight)
                            .clipped()

                        VStack(alignment: .center) {
                            Text("Jacobson's Progressive Muscle Relaxation")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .minimumScaleFactor(0.78)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(height: twoLineLabelHeight)
                        .background(Color(hex: "FFF7ED"))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 4)
                }
                .buttonStyle(.plain)

                NavigationLink(value: CalmDestination.asmr) {
                    VStack(spacing: 0) {
                        Image("ASMR")
                            .resizable()
                            .scaledToFill()
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: oneLineImageHeight, maxHeight: oneLineImageHeight)
                            .clipped()

                        VStack(alignment: .center) {
                            Text("ASMR Sounds")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(height: oneLineLabelHeight)
                        .background(Color(hex: "FFF7ED"))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 4)
                }
                .buttonStyle(.plain)

                NavigationLink(value: CalmDestination.deepFocus) {
                    VStack(spacing: 0) {
                        Image("DEEPFOCUS")
                            .resizable()
                            .scaledToFill()
                            .scaleEffect(1.3)
                            .offset(x: 5, y: 0)
                            .frame(minWidth: 0, maxWidth: .infinity, minHeight: oneLineImageHeight, maxHeight: oneLineImageHeight)
                            .clipped()

                        VStack(alignment: .center) {
                            Text("Deep Focus")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, alignment: .center)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(height: oneLineLabelHeight)
                        .background(Color(hex: "FFF7ED"))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.04), radius: 8, x: 0, y: 4)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var todayTip: ADHDDailyTip {
        ADHDDailyTip.tip(at: currentTipIndex - 1)
    }

    private var dailyTipRow: some View {
        VStack(spacing: 6) {
            Text("\"\(todayTip.quote)\"")
                .font(.subheadline)
                .fontWeight(.medium)
                .italic()
                .foregroundStyle(AppTheme.warmTextPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)

            Text("— \(todayTip.author)")
                .font(.caption)
                .fontWeight(.medium)
                .foregroundStyle(AppTheme.warmTextSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
    }
}

#Preview {
    CalmCentreView()
        .environment(CalmCentreStore.shared)
}
