import SwiftUI

/// The "Log SxEy?" offer for a detected episode (LIB-296). Renders nothing without a
/// suggestion; logging only happens on the button press.
struct PlaybackSuggestionBanner: View {
    enum Style {
        /// A floating capsule over the main window.
        case floating
        /// A row at the top of the menu bar extra.
        case menuBar
    }

    var style: Style
    /// Overrides the environment's undo manager (the menu bar extra has its own stack).
    var undoManager: UndoManager?

    @Environment(PlaybackDetector.self) private var detector
    @Environment(\.undoManager) private var environmentUndoManager

    var body: some View {
        if let suggestion = detector.suggestion {
            content(suggestion)
                .transition(.move(edge: style == .floating ? .bottom : .top).combined(with: .opacity))
        }
    }

    @ViewBuilder
    private func content(_ suggestion: PlaybackSuggestion) -> some View {
        let message = "Log \(suggestion.episode.code) of \(suggestion.titleName)?"
        switch style {
        case .floating:
            HStack(spacing: 12) {
                Image(systemName: "play.tv")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(message).font(.headline).lineLimit(1)
                    Text("Playing in \(suggestion.sourceName) · \(suggestion.episode.name)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Button("Log", action: log)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                Button("Dismiss", systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Don't log this episode")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: 520)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.separator))
            .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Detected \(suggestion.titleName) \(suggestion.episode.code) playing in \(suggestion.sourceName)")
        case .menuBar:
            VStack(alignment: .leading, spacing: 6) {
                Label(message, systemImage: "play.tv")
                    .font(.caption.weight(.medium))
                    .lineLimit(2)
                HStack {
                    Button("Log", action: log)
                    Button("Dismiss", action: dismiss)
                }
                .controlSize(.small)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(0.12))
        }
    }

    private func log() {
        withAnimation { detector.logSuggestion(undoManager: undoManager ?? environmentUndoManager) }
    }

    private func dismiss() {
        withAnimation { detector.dismissSuggestion() }
    }
}
