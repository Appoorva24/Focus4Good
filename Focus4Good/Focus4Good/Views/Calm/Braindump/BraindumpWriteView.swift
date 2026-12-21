import SwiftUI
import PencilKit

struct BraindumpWriteView: View {

    enum DumpMode: String, CaseIterable {
        case write = "Write"
        case draw = "Draw"
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(UserStore.self) private var userStore
    @Environment(CalmCentreStore.self) private var store
    @FocusState private var isEditorFocused: Bool

    @State private var selectedMode: DumpMode = .write
    @State private var text = ""
    @State private var canvasData = Data()
    @State private var hasDrawing = false
    @State private var showSavedPopup = false
    @State private var showDiscardConfirmation = false
    @State private var showNameAlert = false
    @State private var entryTitle = ""
    @State private var isCanvasActive = false
    @State private var clearTrigger = UUID()
    @State private var undoTrigger = UUID()

    // Speech-to-Text State
    @State private var speechRecognizer = SpeechRecognizer()
    @State private var initialTextBeforeSpeech = ""
    @State private var isAcceptingTranscript = false
    @State private var isPulsing = false

    // AI Sort State
    @State private var savedTextForSort = ""
    @State private var savedTitleForSort: String?
    @State private var showSortSheet = false

    private var hasText: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canSave: Bool {
        hasText || hasDrawing
    }

    var body: some View {
        ZStack {
            editorContent
            if showSavedPopup { savedOverlay }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: showSavedPopup)
        .navigationTitle("Braindump")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .hideTabBar()
        .alert("Name your dump", isPresented: $showNameAlert) {
            TextField("", text: $entryTitle)
            Button("Save") { performSave() }
                .tint(.primary)
            Button("Skip", role: .cancel) {
                entryTitle = ""
                performSave()
            }
                .tint(.primary)
        }
        .confirmationDialog(
            "Discard this dump?",
            isPresented: $showDiscardConfirmation,
            titleVisibility: .visible
        ) {
            Button("Discard", role: .destructive) {
                stopDictation()
                isCanvasActive = false
                dismiss()
            }
            Button("Keep Writing", role: .cancel) {
                if selectedMode == .draw {
                    isCanvasActive = true
                }
            }
        } message: {
            Text("Your thoughts won't be saved. That's okay — the act of writing itself helps clear your mind.")
        }
        .onChange(of: isEditorFocused) { _, focused in
            if focused {
                if speechRecognizer.state == .recording {
                    stopDictation()
                } else if speechRecognizer.state == .idle {
                    isAcceptingTranscript = false
                }
            }
        }
        .onChange(of: speechRecognizer.transcript) { _, newTranscript in
            guard !newTranscript.isEmpty, isAcceptingTranscript else { return }
            if initialTextBeforeSpeech.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                text = newTranscript
            } else if let lastChar = initialTextBeforeSpeech.last, lastChar.isWhitespace || lastChar.isNewline {
                text = "\(initialTextBeforeSpeech)\(newTranscript)"
            } else {
                text = "\(initialTextBeforeSpeech) \(newTranscript)"
            }
        }
        .onChange(of: speechRecognizer.isListening) { _, listening in
            // When mic goes active, animate the pulse indicator
            isPulsing = listening
        }
        .onChange(of: speechRecognizer.state) { _, newState in
            if newState == .idle {
                isAcceptingTranscript = false
            }
        }
        .onDisappear {
            isAcceptingTranscript = false
            isCanvasActive = false
            speechRecognizer.cancelListening()
        }
        .sheet(isPresented: $showSortSheet) {
            BraindumpSortSheet(entryText: savedTextForSort, entryTitle: savedTitleForSort)
        }
    }

    // MARK: - Editor

    private var editorContent: some View {
        VStack(spacing: 12) {
            modePicker

            if selectedMode == .write {
                speechStatusBanner
                textEditorArea
            } else {
                drawingCanvasArea
            }
        }
        .background(AppTheme.appGradient.ignoresSafeArea())
    }

    private var modePicker: some View {
        Picker("Mode", selection: $selectedMode) {
            ForEach(DumpMode.allCases, id: \.self) { mode in
                Label(mode.rawValue, systemImage: mode == .write ? "pencil.line" : "hand.draw")
                    .tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
        .padding(.top, 8)
        .onChange(of: selectedMode) { _, newMode in
            if newMode == .write {
                isCanvasActive = false
                isEditorFocused = true
            } else {
                stopDictation()
                isEditorFocused = false
                isCanvasActive = true
            }
        }
    }

    @ViewBuilder
    private var speechStatusBanner: some View {
        switch speechRecognizer.state {
        case .requestingPermission:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(AppTheme.orange)
                Text("Preparing microphone…")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.warmTextSecondary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .transition(.opacity)

        case .recording:
            HStack(spacing: 8) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 8, height: 8)
                SpeechWaveformView(level: speechRecognizer.audioLevel)
                Text("Listening… speak your thoughts")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.warmTextPrimary)
                Spacer()
                Text(speechRecognizer.selectedLanguage.shortLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(AppTheme.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(AppTheme.orange.opacity(0.12)))
            }
            .padding(.horizontal, 20)
            .transition(.opacity)

        case .processing:
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                    .tint(AppTheme.orange)
                Text("Finalizing transcription…")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.warmTextSecondary)
                Spacer()
            }
            .padding(.horizontal, 20)
            .transition(.opacity)

        case .permissionDenied:
            HStack(spacing: 8) {
                Image(systemName: "mic.slash.fill")
                    .font(.caption)
                    .foregroundStyle(AppTheme.destructive)
                Text(speechRecognizer.errorMessage ?? "Microphone or speech recognition access denied.")
                    .font(.caption)
                    .foregroundStyle(AppTheme.destructive)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button("Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.orange)
                Button {
                    speechRecognizer.clearError()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppTheme.warmTextSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss message")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(AppTheme.destructive.opacity(0.1))
            )
            .padding(.horizontal)

        case .unavailable, .error:
            if let speechError = speechRecognizer.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "mic.slash.fill")
                        .font(.caption)
                        .foregroundStyle(AppTheme.destructive)
                    Text(speechError)
                        .font(.caption)
                        .foregroundStyle(AppTheme.destructive)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Retry") {
                        startDictation()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppTheme.orange)
                    Button {
                        speechRecognizer.clearError()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(AppTheme.warmTextSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Dismiss error")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(AppTheme.destructive.opacity(0.1))
                )
                .padding(.horizontal)
            }

        case .idle:
            EmptyView()
        }
    }

    private var textEditorArea: some View {
        ZStack(alignment: .bottomTrailing) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $text)
                    .focused($isEditorFocused)
                    .scrollContentBackground(.hidden)
                    .contentMargins(.bottom, 72, for: .scrollContent)
                    .font(.body)
                    .padding(16)

                if text.isEmpty && !speechRecognizer.isListening {
                    Text("Write freely or speak your thoughts…")
                        .font(.body)
                        .foregroundStyle(Color(.placeholderText))
                        .padding(.leading, 21)
                        .padding(.top, 24)
                        .allowsHitTesting(false)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(hex: "FFF7ED"))
            )

            // Floating language selector + mic button — bottom right corner
            HStack(alignment: .center, spacing: 10) {
                languageSelectorButton
                micButton
            }
            .padding(16)
        }
        .padding(.horizontal)
        .padding(.bottom, 13)
    }

    private var languageSelectorButton: some View {
        let isBusy = speechRecognizer.state == .recording
            || speechRecognizer.state == .requestingPermission
            || speechRecognizer.state == .processing
        return Menu {
            ForEach(SpeechRecognizer.SpeechLanguage.allCases) { language in
                let supported = speechRecognizer.isLanguageSupported(language)
                Button {
                    speechRecognizer.selectedLanguage = language
                    speechRecognizer.clearError()
                } label: {
                    HStack {
                        Text(supported ? language.displayName : "\(language.displayName) (Unavailable)")
                        if speechRecognizer.selectedLanguage == language {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "globe")
                    .font(.caption2.weight(.semibold))
                Text(speechRecognizer.selectedLanguage.shortLabel)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(AppTheme.warmTextPrimary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(Color(hex: "FFEDD5"))
                    .shadow(color: .black.opacity(0.06), radius: 4, x: 0, y: 2)
            )
        }
        .disabled(isBusy)
        .opacity(isBusy ? 0.55 : 1.0)
        .accessibilityLabel("Speech recognition language: \(speechRecognizer.selectedLanguage.displayName)")
    }

    private var micButton: some View {
        let isBusy = speechRecognizer.state == .requestingPermission || speechRecognizer.state == .processing
        return Button {
            if speechRecognizer.state == .recording {
                stopDictation()
            } else if !isBusy {
                startDictation()
            }
        } label: {
            ZStack {
                Circle()
                    .fill(speechRecognizer.state == .recording ? Color.red : Color.accentColor)
                    .frame(width: 52, height: 52)
                    .shadow(color: (speechRecognizer.state == .recording ? Color.red : Color.accentColor).opacity(0.4), radius: 8, x: 0, y: 4)
                    .scaleEffect(speechRecognizer.state == .recording && isPulsing ? 1.12 : 1.0)
                    .animation(
                        speechRecognizer.state == .recording
                            ? .easeInOut(duration: 0.6).repeatForever(autoreverses: true)
                            : .default,
                        value: isPulsing
                    )

                if isBusy {
                    ProgressView()
                        .tint(.white)
                } else {
                    Image(systemName: speechRecognizer.state == .recording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                }
            }
        }
        .disabled(isBusy)
        .buttonStyle(.plain)
        .accessibilityLabel(speechRecognizer.state == .recording ? "Stop recording" : "Start voice recording")
        .onAppear {
            if speechRecognizer.isListening { isPulsing = true }
        }
    }

    private var drawingCanvasArea: some View {
        BraindumpCanvasView(
            canvasData: $canvasData,
            hasDrawing: $hasDrawing,
            isActive: $isCanvasActive,
            clearTrigger: $clearTrigger,
            undoTrigger: $undoTrigger
        )
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: "FFF7ED"))
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal)
        .padding(.bottom, 13)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if selectedMode == .draw && hasDrawing {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    undoTrigger = UUID()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .fontWeight(.semibold)
                        .foregroundStyle(.primary)
                }
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                stopDictation()
                promptForName()
            } label: {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(canSave ? Color.accentColor : Color(.placeholderText))
            }
            .disabled(!canSave)
        }
    }

    // MARK: - Saved Overlay

    private var savedOverlay: some View {
        ZStack {
            AppTheme.appGradient
                .ignoresSafeArea()
                .onTapGesture {
                    showSavedPopup = false
                    dismiss()
                }

            VStack(spacing: 20) {
                Image(systemName: "brain.head.profile.fill")
                    .font(.system(size: 56))
                    .foregroundStyle(Color.accentColor)
                    .symbolEffect(.bounce, value: showSavedPopup)

                Text("Mind cleared!")
                    .font(.title2)
                    .fontWeight(.bold)

                Text("Great job getting those thoughts out.\nYour mind feels lighter already.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                Text("+ 10 Focus Points")
                    .font(.headline)
                    .foregroundStyle(Color.accentColor)

                if !savedTextForSort.isEmpty {
                    Button {
                        showSortSheet = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                            Text("Sort Thoughts")
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.accentColor.opacity(0.12))
                        )
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    showSavedPopup = false
                    dismiss()
                } label: {
                    Text("Close")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.accentColor)
                        )
                }
                .padding(.top, 4)
            }
            .padding(32)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(hex: "FFF7ED"))
                    .shadow(color: .black.opacity(0.15), radius: 20, x: 0, y: 10)
            )
            .padding(.horizontal, 40)
            .transition(.scale.combined(with: .opacity))
        }
    }

    // MARK: - Speech & Actions

    private func startDictation() {
        isEditorFocused = false
        initialTextBeforeSpeech = text
        isAcceptingTranscript = true
        speechRecognizer.transcript = ""
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        speechRecognizer.startListening()
    }

    private func stopDictation() {
        if speechRecognizer.state == .requestingPermission {
            isAcceptingTranscript = false
            speechRecognizer.cancelListening()
            return
        }
        guard speechRecognizer.isListening || speechRecognizer.state == .recording else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        speechRecognizer.stopListening()
    }

    // MARK: - Save

    private func promptForName() {
        guard hasText || hasDrawing else { return }
        stopDictation()
        isEditorFocused = false
        isCanvasActive = false
        entryTitle = ""
        showNameAlert = true
    }

    private func performSave() {
        stopDictation()
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedTitle = entryTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let titleToSave: String? = trimmedTitle.isEmpty ? nil : trimmedTitle
        let drawingToSave: Data? = hasDrawing ? canvasData : nil
        let currentUserId = userStore.currentUser?.id ?? DummyData.currentUser.id

        savedTextForSort = trimmedText
        savedTitleForSort = titleToSave

        Task {
            await store.addBrainDumpEntry(
                content: trimmedText,
                drawingData: drawingToSave,
                title: titleToSave,
                userId: currentUserId,
                folderId: nil
            )
        }
        showSavedPopup = true
    }
}

private struct SpeechWaveformView: View {
    let level: Float

    private let barWeights: [CGFloat] = [0.45, 0.8, 1.0, 0.75, 0.5]

    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(barWeights.indices, id: \.self) { index in
                let clamped = CGFloat(min(max(level, 0.08), 1.0))
                let height = 4 + (10 * clamped * barWeights[index])
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(AppTheme.orange)
                    .frame(width: 2.5, height: height)
            }
        }
        .frame(height: 14, alignment: .center)
        .animation(.easeOut(duration: 0.1), value: level)
    }
}

#Preview {
    NavigationStack {
        BraindumpWriteView()
            .environment(CalmCentreStore.shared)
    }
}
