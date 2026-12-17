import SwiftUI

struct ASMRMiniPlayerView: View {
    @Environment(CalmCentreStore.self) private var store
    var audio = ASMRAudioService.shared

    var body: some View {
        if let soundName = audio.currentSoundName, !store.isASMRPlayerPresented {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    // Artwork
                    if let imageName = store.activeAsmrSound?.imageUrl, !imageName.isEmpty {
                        Image(imageName)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 48, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    } else {
                        Image(systemName: "waveform")
                            .font(.title2)
                            .foregroundColor(AppTheme.orange)
                            .frame(width: 48, height: 48)
                            .background(AppTheme.orange.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    // Title & Status
                    VStack(alignment: .leading, spacing: 2) {
                        Text(soundName)
                            .font(.headline)
                            .foregroundColor(AppTheme.textPrimary)
                            .lineLimit(1)

                        Text(audio.isPlaying ? "Playing ASMR" : "Paused")
                            .font(.caption)
                            .foregroundColor(AppTheme.textSecondary)
                    }

                    Spacer(minLength: 8)

                    // Playback Controls
                    HStack(spacing: 4) {
                        Button {
                            if audio.isPlaying {
                                audio.pause()
                            } else {
                                audio.resume()
                            }
                        } label: {
                            Image(systemName: audio.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3)
                                .foregroundColor(AppTheme.textPrimary)
                                .frame(width: 36, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(audio.isPlaying ? "Pause" : "Play")

                        Button {
                            audio.playNext()
                        } label: {
                            Image(systemName: "forward.fill")
                                .font(.title3)
                                .foregroundColor(audio.hasNextSound ? AppTheme.textPrimary : AppTheme.textSecondary.opacity(0.35))
                                .frame(width: 36, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!audio.hasNextSound)
                        .accessibilityLabel("Next Sound")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                // Playback Progress Bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(AppTheme.orange.opacity(0.15))
                        Rectangle()
                            .fill(AppTheme.orange)
                            .frame(width: max(0, geo.size.width * audio.playbackProgress))
                    }
                }
                .frame(height: 2.5)
            }
            .background(.ultraThinMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .shadow(color: Color.black.opacity(0.1), radius: 8, x: 0, y: 4)
            .padding(.horizontal, 16)
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .onTapGesture {
                store.showGlobalASMRPlayer = true
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
