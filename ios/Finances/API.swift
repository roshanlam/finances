import Foundation
import Observation
import Security

/// Where the finances server is and the key that opens its read-only phone view.
///
/// Both come from the link behind the code on the computer's dashboard:
/// `http://192.168.1.20:8787/?key=…`. The address is not a secret and lives in
/// preferences; the key lives in the Keychain.
///
/// Away from home the link is `https://relay/#away=…` instead: the address is
/// a relay holding a sealed copy, and the key is the secret that opens it
/// (see Away.swift).
struct Connection: Equatable {
    let base: URL
    let key: String
    var away = false

    /// Read a scanned or pasted link. Nil when it is not a phone-view link.
    init?(link: String) {
        guard let parts = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parts.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = parts.host, !host.isEmpty else { return nil }
        let secret = parts.fragment.flatMap { $0.hasPrefix("away=") ? String($0.dropFirst(5)) : nil }
        guard let key = secret ?? parts.queryItems?.first(where: { $0.name == "key" })?.value,
              !key.isEmpty, secret == nil || Away.valid(key)
        else { return nil }
        var base = URLComponents()
        base.scheme = scheme
        base.host = host
        base.port = parts.port
        guard let url = base.url else { return nil }
        self.base = url
        self.key = key
        self.away = secret != nil
    }

    private init(base: URL, key: String, away: Bool = false) {
        self.base = base
        self.key = key
        self.away = away
    }

    var address: String {
        if isDemo { return "Made-up data, in this app" }
        if away { return "A copy from your computer, away from home" }
        return base.host.map { h in base.port.map { "\(h):\($0)" } ?? h } ?? ""
    }

    /// The made-up data the app carries (see Demo.swift). Never saved: the
    /// next launch starts at the first screen again.
    static let demo = Connection(base: URL(string: "http://demo.invalid")!, key: "demo")
    var isDemo: Bool { self == Self.demo }

    // MARK: saved

    private static let defaultsKey = "server"
    private static let awayKey = "serverAway"
    private static let service = "dev.finances.app.phone-key"

    static func saved() -> Connection? {
        guard let s = UserDefaults.standard.string(forKey: defaultsKey), let base = URL(string: s),
              let key = Keychain.read(service: service) else { return nil }
        return Connection(base: base, key: key, away: UserDefaults.standard.bool(forKey: awayKey))
    }

    func save() {
        UserDefaults.standard.set(base.absoluteString, forKey: Self.defaultsKey)
        UserDefaults.standard.set(away, forKey: Self.awayKey)
        Keychain.write(key, service: Self.service)
    }

    static func forget() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        UserDefaults.standard.removeObject(forKey: awayKey)
        Keychain.delete(service: service)
    }
}

enum Keychain {
    private static func query(_ service: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
         kSecAttrAccount as String: "key"]
    }
    static func read(service: String) -> String? {
        var q = query(service)
        q[kSecReturnData as String] = true
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    static func write(_ value: String, service: String) {
        delete(service: service)
        var q = query(service)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(q as CFDictionary, nil)
    }
    static func delete(service: String) { SecItemDelete(query(service) as CFDictionary) }
}

enum APIError: LocalizedError {
    case refused, unreachable, notLocal, server(Int), unreadable

    var errorDescription: String? {
        switch self {
        case .refused:
            "This phone's key no longer works. The phone view was turned off on your computer, or turned on again with a new code."
        case .unreachable:
            "Your computer did not answer. Check that this phone is on the same Wi-Fi and that finances is running."
        case .notLocal:
            "iOS only allows a plain connection to an address on your home network, and this one does not look like one. Under the phone button on your computer, tick \"Use this computer's name\" and scan the code again."
        case .server(let code):
            "The server answered with an error (\(code))."
        case .unreadable:
            "The answer was not what this app expected. The app or finances may need updating."
        }
    }
}

/// Read-only calls to the phone view. It only ever sends GET.
struct Client {
    let connection: Connection

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil            // the key is sent by hand, from the Keychain
        c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 12
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        if connection.isDemo { return try Demo.answer(path, query: query) }
        if connection.away { return try await Away.shared.answer(connection, path, query: query) }
        var parts = URLComponents(url: connection.base.appendingPathComponent("api/" + path),
                                  resolvingAgainstBaseURL: false)!
        if !query.isEmpty {
            parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var req = URLRequest(url: parts.url!)
        req.setValue("finances_phone=\(connection.key)", forHTTPHeaderField: "Cookie")
        let data: Data, response: URLResponse
        do {
            (data, response) = try await Self.session.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch let e as URLError where e.code == .appTransportSecurityRequiresSecureConnection {
            throw APIError.notLocal
        } catch {
            throw APIError.unreachable
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 403 { throw APIError.refused }
        guard code == 200 else { throw APIError.server(code) }
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw APIError.unreadable }
    }
}

/// Everything the screens show, fetched together and kept until refreshed.
@Observable
@MainActor
final class Store {
    private(set) var connection: Connection? = Connection.saved()

    var summary: Summary?
    var months: [MonthRow] = []
    var categories: [CategoryRow] = []
    var recurring: RecurringList?
    var networth: NetWorth?
    var statements: [Statement] = []
    var payments: [Payments.Due] = []

    var loading = false
    var error: String?
    /// The key was refused: the only way on is a new code.
    var refused = false

    var client: Client? { connection.map(Client.init) }

    /// Try a link before keeping it, so a bad scan is said at once.
    func connect(link: String) async -> String? {
        guard let c = Connection(link: link) else {
            return "That is not a finances link. Scan the code under the phone button on your computer's dashboard."
        }
        if c.away { await Away.shared.forget() }
        do {
            let _: Summary = try await Client(connection: c).get("summary")
        } catch APIError.unreachable where c.away {
            return "The copy could not be fetched. Check that this phone is online and try again."
        } catch {
            return error.localizedDescription
        }
        c.save()
        connection = c
        refused = false
        await load()
        return nil
    }

    /// Show the app on the made-up data it carries, with no computer.
    func startDemo() async {
        connection = .demo
        refused = false
        error = nil
        await load()
    }

    func disconnect() {
        Connection.forget()
        connection = nil
        summary = nil
        months = []; categories = []; recurring = nil; networth = nil; statements = []; payments = []
        error = nil
        refused = false
    }

    func load() async {
        guard let client, !loading else { return }
        loading = true
        defer { loading = false }
        do {
            // The summary first: it carries the currency every figure is shown in.
            let s: Summary = try await client.get("summary")
            Money.currency = s.currency
            summary = s
            async let m: Months = client.get("months")
            async let c: Categories = client.get("categories")
            async let r: RecurringList = client.get("recurring")
            async let n: NetWorth = client.get("networth")
            async let st: Statements = client.get("statements")
            async let p: Payments = client.get("payments")
            months = try await m.months
            categories = try await c.categories
            recurring = try await r
            networth = try await n
            statements = (try? await st.statements) ?? []
            payments = (try? await p.payments) ?? []
            error = nil
        } catch is CancellationError {
        } catch let e as APIError {
            if case .refused = e { refused = true }
            error = e.localizedDescription
        } catch {
            self.error = error.localizedDescription
        }
    }
}
