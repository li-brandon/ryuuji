import Foundation
import Synchronization
import Testing
@testable import Ryuuji

struct TMDBCredentialsTests {
    nonisolated final class MemoryTokenStorage: TokenStorage, Sendable {
        let stored: Mutex<String?>
        init(_ token: String? = nil) { stored = Mutex(token) }
        func read() -> String? { stored.withLock { $0 } }
        func write(_ token: String?) throws { stored.withLock { $0 = token } }
    }

    @Test func noTokenAnywhere() {
        let credentials = TMDBCredentials(storage: MemoryTokenStorage(), bundled: nil)
        #expect(credentials.token == nil)
        #expect(credentials.source == .none)
    }

    @Test func bundledTokenIsTheFallback() {
        let credentials = TMDBCredentials(storage: MemoryTokenStorage(), bundled: "built-in")
        #expect(credentials.token == "built-in")
        #expect(credentials.source == .bundled)
    }

    @Test func savedTokenWinsOverBundled() throws {
        let storage = MemoryTokenStorage()
        let credentials = TMDBCredentials(storage: storage, bundled: "built-in")
        try credentials.save("  mine \n")
        #expect(credentials.token == "mine")
        #expect(credentials.source == .user)
        #expect(storage.read() == "mine")
    }

    @Test func savedTokenIsLoadedAtLaunch() {
        let credentials = TMDBCredentials(storage: MemoryTokenStorage("mine"), bundled: nil)
        #expect(credentials.token == "mine")
        #expect(credentials.source == .user)
    }

    @Test func removeFallsBackToBundled() throws {
        let storage = MemoryTokenStorage("mine")
        let credentials = TMDBCredentials(storage: storage, bundled: "built-in")
        try credentials.remove()
        #expect(credentials.token == "built-in")
        #expect(storage.read() == nil)
    }

    @Test func normalizeStripsWhitespaceAndBearerPrefix() {
        #expect(TMDBCredentials.normalize("  abc  ") == "abc")
        #expect(TMDBCredentials.normalize("Bearer abc") == "abc")
        #expect(TMDBCredentials.normalize("bearer  abc\n") == "abc")
        #expect(TMDBCredentials.normalize("   ") == nil)
    }

    @Test func clientReadsTheCurrentTokenOnEachRequest() async throws {
        let credentials = TMDBCredentials(storage: MemoryTokenStorage(), bundled: nil)
        let client = LiveTMDBClient(token: { credentials.token })
        await #expect(throws: TMDBError.missingToken) {
            try await client.search("frieren")
        }
        try credentials.save("mine")
        #expect(client.token() == "mine")
    }
}
