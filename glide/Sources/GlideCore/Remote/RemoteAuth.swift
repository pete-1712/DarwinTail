import CryptoKit
import Darwin
import Foundation
import Security

/// Authentication, strict bind-address validation, and short-token Keychain storage for Glide Remote.
public enum RemoteAuth {
    public static let pairingTokenAccount = "remote.pairing.token"
    private static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789") // 32 unambiguous chars (5 bits each)

    /// Only loopback (for `tailscale serve`) or strict Tailscale CGNAT (`100.64.0.0/10`) / ULA (`fd7a:115c:a1e0::/48`)
    /// addresses are permitted. Wildcard (`0.0.0.0`, `::`), LAN, and public IPs are always rejected.
    public static func isAllowedBindHost(_ raw: String) -> Bool {
        let host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if host == "127.0.0.1" || host == "localhost" || host == "::1" {
            return true
        }
        // Strict IPv4 Tailscale CGNAT: 100.64.0.0/10 (100.64.0.0 – 100.127.255.255)
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        if parts.count == 4,
           let a = UInt8(parts[0]),
           let b = UInt8(parts[1]),
           UInt8(parts[2]) != nil,
           UInt8(parts[3]) != nil {
            return a == 100 && (64...127).contains(b)
        }
        // Strict IPv6 Tailscale ULA: fd7a:115c:a1e0::/48
        var addr6 = in6_addr()
        if inet_pton(AF_INET6, host, &addr6) == 1 {
            return withUnsafeBytes(of: &addr6) { raw in
                raw.count >= 6
                    && raw[0] == 0xFD
                    && raw[1] == 0x7A
                    && raw[2] == 0x11
                    && raw[3] == 0x5C
                    && raw[4] == 0xA1
                    && raw[5] == 0xE0
            }
        }
        return false
    }

    /// Generates a 60-bit cryptographically random, easy-to-type pairing code (`XXXX-XXXX-XXXX`).
    public static func generatePairingToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 12)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            fatalError("RemoteAuth: SecRandomCopyBytes failed with status \(status)")
        }
        let chars = bytes.map { alphabet[Int($0 & 0x1F)] }
        return "\(String(chars[0..<4]))-\(String(chars[4..<8]))-\(String(chars[8..<12]))"
    }

    public static func currentToken() -> String? {
        guard let t = KeychainStore.load(account: pairingTokenAccount), !t.isEmpty else { return nil }
        return t
    }

    @discardableResult
    public static func getOrCreateToken() -> String {
        if let existing = currentToken() { return existing }
        let fresh = generatePairingToken()
        _ = KeychainStore.save(key: fresh, account: pairingTokenAccount)
        return fresh
    }

    @discardableResult
    public static func rotateToken() -> String {
        let fresh = generatePairingToken()
        _ = KeychainStore.save(key: fresh, account: pairingTokenAccount)
        return fresh
    }

    public static func normalized(_ token: String) -> String {
        token.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// Constant-time UTF-8 string comparison to avoid timing leaks on pairing token / session cookie checks.
    public static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let a = Array(lhs.utf8)
        let b = Array(rhs.utf8)
        let maxLen = max(a.count, b.count)
        var diff: UInt8 = a.count == b.count ? 0 : 1
        for i in 0..<maxLen {
            let ca: UInt8 = i < a.count ? a[i] : 0
            let cb: UInt8 = i < b.count ? b[i] : 0
            diff |= (ca ^ cb)
        }
        return diff == 0 && !a.isEmpty
    }

    public static func generateSessionID() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else {
            fatalError("RemoteAuth: SecRandomCopyBytes failed with status \(status)")
        }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// SHA-256 hex digest of a session ID so raw cookies are never stored in memory or persisted storage.
    public static func hashSessionID(_ sid: String) -> String {
        SHA256.hash(data: Data(sid.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

public struct RemoteIdentity: Codable, Sendable, Equatable {
    public var tailscaleLogin: String?
    public var tailscaleName: String?
    public var peerDescription: String

    public init(tailscaleLogin: String? = nil, tailscaleName: String? = nil, peerDescription: String = "local") {
        self.tailscaleLogin = tailscaleLogin
        self.tailscaleName = tailscaleName
        self.peerDescription = peerDescription
    }
}

public enum RemoteAuthResult: Sendable, Equatable {
    case authorized(RemoteIdentity)
    case unauthorized(String)
    case rateLimited(retryAfterSeconds: Int)
}

/// Injectable backing store for persisted hashed sessions (Keychain in production, in-memory mock in tests).
public struct RemoteSessionPersistence: Sendable {
    public static let defaultAccount = "remote.sessions.v1"

    public var load: @Sendable () -> Data?
    public var save: @Sendable (Data) -> Void
    public var clear: @Sendable () -> Void

    public init(
        load: @escaping @Sendable () -> Data?,
        save: @escaping @Sendable (Data) -> Void,
        clear: @escaping @Sendable () -> Void
    ) {
        self.load = load
        self.save = save
        self.clear = clear
    }

    public static func keychain(account: String = RemoteSessionPersistence.defaultAccount) -> RemoteSessionPersistence {
        RemoteSessionPersistence(
            load: {
                guard let raw = KeychainStore.load(account: account), !raw.isEmpty else { return nil }
                return Data(raw.utf8)
            },
            save: { data in
                guard let encoded = String(data: data, encoding: .utf8) else { return }
                _ = KeychainStore.save(key: encoded, account: account)
            },
            clear: {
                KeychainStore.delete(account: account)
            }
        )
    }
}

/// Manages active short-lived PWA session cookies (stored strictly as SHA-256 hashes),
/// optional Keychain/mock persistence, server-side revocation, and per-peer brute-force rate limiting.
public actor RemoteSessionStore {
    public static let defaultMaxSessions = 16

    private struct Session: Codable {
        var idHash: String
        var identity: RemoteIdentity
        var createdAt: Date
        var expiresAt: Date
    }

    private struct FailureBucket {
        var count: Int
        var lockedUntil: Date?
        var lastSeen: Date
    }

    private static let maxFailureBuckets = 1024
    private static let failureTTL: TimeInterval = 300
    private static let globalFailureWindowSeconds: TimeInterval = 60
    private static let globalMaxFailuresPerWindow = 20

    private var sessions: [String: Session] = [:]
    private var failures: [String: FailureBucket] = [:]
    private var globalFailureTimestamps: [Date] = []
    private let sessionTTL: TimeInterval
    private let maxFailures: Int
    private let lockoutSeconds: TimeInterval
    private let maxSessions: Int
    private let persistence: RemoteSessionPersistence?

    public init(
        sessionTTL: TimeInterval = 12 * 3600,
        maxFailures: Int = 5,
        lockoutSeconds: TimeInterval = 30,
        maxSessions: Int = RemoteSessionStore.defaultMaxSessions,
        persistence: RemoteSessionPersistence? = nil
    ) {
        self.sessionTTL = sessionTTL
        self.maxFailures = maxFailures
        self.lockoutSeconds = lockoutSeconds
        self.maxSessions = max(1, maxSessions)
        self.persistence = persistence

        if let persistence, let data = persistence.load() {
            let (loaded, corrupt, needsRewrite) = Self.decodePersistedSessions(data, maxSessions: self.maxSessions, now: Date())
            if corrupt {
                // Fail closed on corrupt persisted JSON.
                self.sessions = [:]
                persistence.clear()
            } else {
                self.sessions = loaded
                if needsRewrite {
                    Self.persistSessions(loaded, via: persistence)
                }
            }
        }
    }

    public func revokeAll() {
        sessions.removeAll()
        failures.removeAll()
        globalFailureTimestamps.removeAll()
        persistence?.clear()
    }

    @discardableResult
    public func revoke(cookieHeader: String?) -> Bool {
        guard let sid = Self.extractCookie(named: "glide_sid", from: cookieHeader), !sid.isEmpty else {
            return false
        }
        return revoke(sessionIDHash: RemoteAuth.hashSessionID(sid))
    }

    @discardableResult
    public func revoke(sessionIDHash: String) -> Bool {
        guard !sessionIDHash.isEmpty else { return false }
        guard let matchedKey = sessions.keys.first(where: { RemoteAuth.constantTimeEquals($0, sessionIDHash) }) else {
            return false
        }
        sessions.removeValue(forKey: matchedKey)
        pruneExpired()
        persist()
        return true
    }

    public func isAllowedUser(login: String?, allowlist: [String]) -> Bool {
        let cleaned = allowlist.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return true }
        guard let login = login?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !login.isEmpty else {
            return false
        }
        return cleaned.contains(login)
    }

    public func validateSession(cookieHeader: String?, identity: RemoteIdentity, allowlist: [String]) -> RemoteIdentity? {
        guard isAllowedUser(login: identity.tailscaleLogin, allowlist: allowlist) else { return nil }
        guard let sid = Self.extractCookie(named: "glide_sid", from: cookieHeader), !sid.isEmpty else { return nil }
        let before = sessions.count
        pruneExpired()
        if sessions.count != before {
            persist()
        }
        let candidateHash = RemoteAuth.hashSessionID(sid)
        guard let match = sessions.values.first(where: { RemoteAuth.constantTimeEquals($0.idHash, candidateHash) }) else {
            return nil
        }
        if let expectedLogin = match.identity.tailscaleLogin {
            guard let actualLogin = identity.tailscaleLogin,
                  expectedLogin.lowercased() == actualLogin.lowercased() else {
                return nil
            }
        }
        return identity.tailscaleLogin != nil ? identity : match.identity
    }

    public func authenticate(
        presentedToken: String?,
        expectedToken: String,
        identity: RemoteIdentity,
        allowlist: [String],
        peerKey: String
    ) -> RemoteAuthResult {
        guard isAllowedUser(login: identity.tailscaleLogin, allowlist: allowlist) else {
            return .unauthorized("Tailscale account is not in remoteAllowedUsers.")
        }
        let now = Date()
        pruneFailures(now: now)
        if let bucket = failures[peerKey], let until = bucket.lockedUntil, until > now {
            return .rateLimited(retryAfterSeconds: max(1, Int(ceil(until.timeIntervalSince(now)))))
        }
        if globalFailureTimestamps.count >= Self.globalMaxFailuresPerWindow,
           let oldest = globalFailureTimestamps.first {
            let remaining = Self.globalFailureWindowSeconds - now.timeIntervalSince(oldest)
            if remaining > 0 {
                return .rateLimited(retryAfterSeconds: max(1, Int(ceil(remaining))))
            }
        }
        guard let raw = presentedToken, !raw.isEmpty else {
            return .unauthorized("Pairing token required.")
        }
        let ok = RemoteAuth.constantTimeEquals(RemoteAuth.normalized(raw), RemoteAuth.normalized(expectedToken))
        if ok {
            failures.removeValue(forKey: peerKey)
            return .authorized(identity)
        }
        if failures[peerKey] == nil && failures.count >= Self.maxFailureBuckets {
            evictOldestFailureBucket(now: now)
        }
        var bucket = failures[peerKey] ?? FailureBucket(count: 0, lockedUntil: nil, lastSeen: now)
        bucket.lastSeen = now
        bucket.count += 1
        if bucket.count >= maxFailures {
            bucket.lockedUntil = now.addingTimeInterval(lockoutSeconds)
            bucket.count = 0
        }
        failures[peerKey] = bucket
        globalFailureTimestamps.append(now)
        return .unauthorized("Invalid pairing token.")
    }

    private func pruneFailures(now: Date) {
        failures = failures.filter { _, bucket in
            if let until = bucket.lockedUntil, until > now { return true }
            return now.timeIntervalSince(bucket.lastSeen) <= Self.failureTTL
        }
        let cutoff = now.addingTimeInterval(-Self.globalFailureWindowSeconds)
        globalFailureTimestamps.removeAll { $0 <= cutoff }
    }

    private func evictOldestFailureBucket(now: Date) {
        if let victim = failures.filter({ ($0.value.lockedUntil ?? .distantPast) <= now })
            .min(by: { $0.value.lastSeen < $1.value.lastSeen })?.key {
            failures.removeValue(forKey: victim)
            return
        }
        if let victim = failures.min(by: { $0.value.lastSeen < $1.value.lastSeen })?.key {
            failures.removeValue(forKey: victim)
        }
    }

    public func issueSession(for identity: RemoteIdentity) -> String {
        pruneExpired()
        let sid = RemoteAuth.generateSessionID()
        let idHash = RemoteAuth.hashSessionID(sid)
        let now = Date()
        let latestCreated = sessions.values.map(\.createdAt).max() ?? .distantPast
        let createdAt = max(now, latestCreated.addingTimeInterval(0.000_001))
        while sessions.count >= maxSessions,
              let oldestKey = sessions.min(by: { $0.value.createdAt < $1.value.createdAt })?.key {
            sessions.removeValue(forKey: oldestKey)
        }
        sessions[idHash] = Session(
            idHash: idHash,
            identity: identity,
            createdAt: createdAt,
            expiresAt: now.addingTimeInterval(sessionTTL)
        )
        persist()
        return sid
    }

    private func pruneExpired() {
        let now = Date()
        sessions = sessions.filter { $0.value.expiresAt > now }
    }

    private func persist() {
        guard let persistence else { return }
        Self.persistSessions(sessions, via: persistence)
    }

    private static func persistSessions(_ sessions: [String: Session], via persistence: RemoteSessionPersistence) {
        if sessions.isEmpty {
            persistence.clear()
            return
        }
        let ordered = sessions.values.sorted { $0.createdAt < $1.createdAt }
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.sortedKeys]
        if let data = try? enc.encode(ordered) {
            persistence.save(data)
        }
    }

    private static func decodePersistedSessions(
        _ data: Data,
        maxSessions: Int,
        now: Date
    ) -> (sessions: [String: Session], corrupt: Bool, needsRewrite: Bool) {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        guard let list = try? dec.decode([Session].self, from: data) else {
            return ([:], true, false)
        }
        var active = list.filter { !$0.idHash.isEmpty && $0.expiresAt > now }
        var needsRewrite = active.count != list.count
        active.sort { $0.createdAt < $1.createdAt }
        if active.count > maxSessions {
            active = Array(active.suffix(maxSessions))
            needsRewrite = true
        }
        var map: [String: Session] = [:]
        map.reserveCapacity(active.count)
        for s in active {
            map[s.idHash] = s
        }
        if map.count != active.count {
            needsRewrite = true
        }
        return (map, false, needsRewrite)
    }

    public static func extractCookie(named name: String, from header: String?) -> String? {
        guard let header, !header.isEmpty else { return nil }
        for part in header.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("\(name)=") {
                return String(trimmed.dropFirst(name.count + 1))
            }
        }
        return nil
    }
}
