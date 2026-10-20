import SwiftUI

/// Settings tab for the user's own TMDB token. Releases ship without one, so this is where a
/// new install starts. The token is checked with TMDB before it is saved to the Keychain.
struct TMDBSettingsView: View {
    @Environment(AppServices.self) private var services

    @State private var draft = ""
    @State private var source: TMDBCredentials.Source = .none
    @State private var isSaving = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("TMDB API token").font(.headline)
                Text("Ryuuji gets titles, posters and episodes from TMDB with your own free token. Sign in at themoviedb.org, open Settings › API, and copy the API Read Access Token (the long one, not the API Key).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Link("Open TMDB API settings", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                    .font(.caption)
            }

            SecureField("API Read Access Token", text: $draft)
                .textFieldStyle(.roundedBorder)
                .onSubmit { Task { await save() } }

            HStack {
                Button("Save") { Task { await save() } }
                    .disabled(TMDBCredentials.normalize(draft) == nil || isSaving)
                if source == .user {
                    Button("Remove", role: .destructive) { remove() }
                        .disabled(isSaving)
                }
                if isSaving {
                    ProgressView().controlSize(.small)
                }
            }

            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                status
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear { source = services.credentials.source }
    }

    @ViewBuilder
    private var status: some View {
        switch source {
        case .user:
            Label("Using your token, stored in the Keychain.", systemImage: "checkmark.seal")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .bundled:
            Label("Using the token built into this copy from Config/Secrets.xcconfig. A token saved here takes its place.", systemImage: "hammer")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .none:
            Label("No token yet. Search, adding titles and refresh need one.", systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }

    private func save() async {
        guard let token = TMDBCredentials.normalize(draft), !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        error = nil
        do {
            try await LiveTMDBClient(token: token).verifyToken()
        } catch TMDBError.httpStatus(401) {
            error = "TMDB rejected this token. Copy the API Read Access Token, not the shorter API Key."
            return
        } catch {
            self.error = "Couldn't reach TMDB to check the token. Try again when you're online."
            return
        }
        do {
            try services.credentials.save(token)
            draft = ""
            source = services.credentials.source
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func remove() {
        error = nil
        do {
            try services.credentials.remove()
            source = services.credentials.source
        } catch {
            self.error = error.localizedDescription
        }
    }
}
