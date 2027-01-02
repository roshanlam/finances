import CryptoKit
import Foundation

/// The phone view away from home (finances/away.py on the computer).
///
/// The computer leaves a sealed copy of the read-only view on a relay. The
/// code it shows carries a secret; from it this app works out where the copy
/// is and the key that opens it. The relay never sees the secret or the key,
/// so it holds only what it cannot read. The secret stays in the Keychain.
actor Away {
    static let shared = Away()

    private var files: [String: Any] = [:]
    private var fetched: Date?
    private var loading: Task<[String: Any], Error>?
    private var owner: Connection?
    private(set) var asOf: String?

    static func valid(_ secret: String) -> Bool { raw(secret)?.count == 32 }

    private static func raw(_ text: String) -> Data? {
        var b = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        b += String(repeating: "=", count: (4 - b.count % 4) % 4)
        return Data(base64Encoded: b)
    }

    private static func part(_ secret: SymmetricKey, _ info: String, _ bytes: Int) -> SymmetricKey {
        HKDF<SHA256>.deriveKey(inputKeyMaterial: secret, info: Data("finances away \(info)".utf8),
                               outputByteCount: bytes)
    }

    /// Where the copy is on the relay: the same answer away.py's `derive` gives.
    static func id(_ secret: String) -> String? {
        guard let raw = raw(secret), raw.count == 32 else { return nil }
        return part(SymmetricKey(data: raw), "id", 16).withUnsafeBytes { Data($0) }.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// nonce (12 bytes) + AES-256-GCM of the deflated JSON.
    static func open(_ blob: Data, secret: String) throws -> [String: Any] {
        guard let raw = raw(secret), raw.count == 32, blob.count > 28,
              let box = try? AES.GCM.SealedBox(combined: blob),
              let packed = try? AES.GCM.open(box, using: part(SymmetricKey(data: raw), "key", 32)),
              let plain = try? (packed as NSData).decompressed(using: .zlib) as Data,
              let all = try? JSONSerialization.jsonObject(with: plain) as? [String: Any]
        else { throw APIError.unreadable }
        return all
    }

    func forget() {
        files = [:]; fetched = nil; loading = nil; owner = nil; asOf = nil
    }

    /// The copy, fetched again when the one in hand is more than a few seconds old,
    /// so one refresh of the screens is one download.
    private func copy(_ c: Connection) async throws -> [String: Any] {
        if owner != c { forget(); owner = c }
        if let fetched, Date().timeIntervalSince(fetched) < 15, !files.isEmpty { return files }
        if let loading { return try await loading.value }
        let task = Task<[String: Any], Error> {
            guard let id = Away.id(c.key) else { throw APIError.unreadable }
            var req = URLRequest(url: c.base.appendingPathComponent("b/" + id))
            req.cachePolicy = .reloadIgnoringLocalCacheData
            req.timeoutInterval = 20
            let data: Data, response: URLResponse
            do {
                (data, response) = try await URLSession.shared.data(for: req)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw APIError.unreachable
            }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 404 { throw APIError.refused }        // turned off on the computer
            guard code == 200 else { throw APIError.server(code) }
            let all = try Away.open(data, secret: c.key)
            guard let files = all["files"] as? [String: Any] else { throw APIError.unreadable }
            return ["files": files, "asOf": all["asOf"] as? String ?? ""]
        }
        loading = task
        defer { loading = nil }
        do {
            let got = try await task.value
            files = got["files"] as? [String: Any] ?? [:]
            asOf = got["asOf"] as? String
            fetched = Date()
            return files
        } catch {
            // No signal: what was fetched last still shows.
            if case APIError.unreachable = error, !files.isEmpty { return files }
            throw error
        }
    }

    func answer<T: Decodable>(_ c: Connection, _ path: String, query: [String: String]) async throws -> T {
        let files = try await copy(c)
        if path == "transactions" {
            guard let all = files["transactions"] as? [String: Any] else { throw APIError.unreadable }
            return try Demo.decode(Demo.transactions(query, in: all))
        }
        guard let found = files[path.replacingOccurrences(of: "/", with: "__")],
              let data = try? JSONSerialization.data(withJSONObject: found)
        else { throw APIError.unreadable }
        return try Demo.decode(data)
    }
}
