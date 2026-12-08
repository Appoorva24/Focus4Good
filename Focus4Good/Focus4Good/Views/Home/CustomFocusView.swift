import SwiftUI

struct CustomFocusView: View {
    var onStart: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var durationMinutes: Double = 30

    private let quickPresets = [15, 30, 45, 60]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                Text("Choose your duration")
                    .font(.title3.bold())
                    .foregroundStyle(AppTheme.warmTextPrimary)

                // Selected duration
                Text("\(Int(durationMinutes)) min")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .foregroundStyle(AppTheme.orange)
                    .contentTransition(.numericText())
                    .animation(.easeInOut(duration: 0.15), value: durationMinutes)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 4)

                // Native Slider + Min/Max labels
                VStack(spacing: 4) {
                    Slider(value: $durationMinutes, in: 5...120, step: 5)
                        .tint(AppTheme.orange)

                    HStack {
                        Text("5 min")
                        Spacer()
                        Text("120 min")
                    }
                    .font(.caption)
                    .foregroundStyle(AppTheme.warmTextSecondary)
                }

                // Four compact preset chips
                HStack(spacing: 8) {
                    ForEach(quickPresets, id: \.self) { mins in
                        let isSelected = Int(durationMinutes) == mins
                        Button {
                            durationMinutes = Double(mins)
                        } label: {
                            Text("\(mins)m")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isSelected ? .white : AppTheme.orange)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? AppTheme.orange : Color(hex: "FFF7ED"))
                                        .overlay(
                                            Capsule()
                                                .stroke(AppTheme.orange.opacity(isSelected ? 0 : 0.3), lineWidth: 1)
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                Spacer(minLength: 0)

                Button {
                    let chosen = Int(durationMinutes)
                    dismiss()
                    onStart(chosen)
                } label: {
                    Text("Start Focusing")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .background(Capsule().fill(AppTheme.orange))
                }
                .padding(.bottom, 8)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .background(AppTheme.pageGradient.ignoresSafeArea())
            .navigationTitle("Custom Focus")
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
        }
        .presentationDetents([.medium])
        .presentationDragIndicator(.visible)
    }
}
