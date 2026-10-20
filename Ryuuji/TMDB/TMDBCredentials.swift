import Foundation
import Security
import Synchronization

/// The TMDB token Ryuuji sends. Each user brings their own: it is entered in Settings and
/// kept in the Keychain. Local builds can also bake one in through Config/Secrets.xcconfig;
/// release builds ship without one.
nonisolated final class TMDBCredentials: Sendable {
    enum Source: Sendable {
        /// Saved by the user in Settings.
        case user
        /// Built into this copy from Config/Secrets.xcconfig.
        case bundled
        case none
    }

    private let storage: any TokenStorage
    private let bundled: String?
    private let saved: Mutex<String?>

    init(storage: any TokenStorage = KeychainTokenStorage(), bundled: String? = AppConfig.tmdbToken) {
        self.storage = storage
        self.bundled = bundled
        saved = Mutex(storage.read().flatMap(Self.normalize))
    }

    /// The user's token when one is saved, otherwise the bundled one.
    var token: String? { saved.withLock { $0 } ?? bundled }

    var source: Source {
        if saved.withLock({ $0 }) != nil { return .user }
        return bundled == nil ? .none : .bundled
    }

    func save(_ raw: String) throws {
        guard let token = Self.normalize(raw) else { return }
        try storage.write(token)
        saved.withLock { $0 = token }
    }

    func remove() throws {
        try storage.write(nil)
        saved.withLock { $0 = nil }
    }

    /// Trims whitespace and a pasted "Bearer " prefix; nil when nothing is left.
    static func normalize(_ raw: String) -> String? {
        var token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.lowercased().hasPrefix("bearer ") {
            token = String(token.dropFirst("bearer ".count)).trimmingCharacters(in: .whitespaces)
        }
        return token.isEmpty ? nil : token
    }
}

/// Where the user's token is persisted.
nonisolated protocol TokenStorage: Sendable {
    func read() -> String?
    /// Replaces the stored token; nil deletes it.
    func write(_ token: String?) throws
}

nonisolated struct KeychainTokenStorage: TokenStorage {
    var service = "moe.ryuuji.Ryuuji.tmdb"
    var account = "api-read-access-token"

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func read() -> String? {
        var query = query
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func write(_ token: String?) throws {
        let deleted = SecItemDelete(query as CFDictionary)
        guard deleted == errSecSuccess || deleted == errSecItemNotFound else { throw KeychainError(status: deleted) }
        guard let token else { return }

        var item = query
        item[kSecAttrLabel as String] = "Ryuuji TMDB token"
        item[kSecValueData as String] = Data(token.utf8)
        let added = SecItemAdd(item as CFDictionary, nil)
        guard added == errSecSuccess else { throw KeychainError(status: added) }
    }
}

nonisolated struct KeychainError: LocalizedError {
    let status: OSStatus

    var errorDescription: String? {
        let reason = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
        return "Couldn't update the Keychain: \(reason)"
    }
}
