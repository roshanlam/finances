import Darwin
import Foundation

/// The dashboard, run by the Python this app carries.
///
/// It listens on this Mac only (127.0.0.1) and keeps everything in
/// `~/Library/Application Support/finances`: the store, and the statements
/// dropped onto the dashboard. Quitting the app stops it.
@MainActor
final class Server: ObservableObject {
    enum State: Equatable {
        case starting
        case running(URL)
        case failed(String)
    }

    @Published private(set) var state: State = .starting

    /// Where the store and the statements live.
    static let dataFolder: URL = {
        // Another folder, for a second store (and for desktop/smoke.py).
        if let other = ProcessInfo.processInfo.environment["FINANCES_DATA"], !other.isEmpty {
            return URL(fileURLWithPath: other, isDirectory: true)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("finances", isDirectory: true)
    }()

    static var statementsFolder: URL { dataFolder.appendingPathComponent("PDFs", isDirectory: true) }

    /// The same port each time when it is free, so the dashboard's own saved
    /// settings (kept by the web view per address) survive a restart.
    private static let preferredPort = 8791

    private var process: Process?
    private let output = Output()
    private var attempt = 0

    func start() {
        stop()
        attempt += 1
        let attempt = self.attempt
        state = .starting

        guard let resources = Bundle.main.resourceURL else {
            state = .failed("The app is missing its resources.")
            return
        }
        let python = resources.appendingPathComponent("python/bin/python3.12")
        let launcher = resources.appendingPathComponent("launcher.py")
        guard FileManager.default.isExecutableFile(atPath: python.path) else {
            state = .failed("The app is missing the Python it carries. Build it with macos/build.sh.")
            return
        }

        let folder = Self.dataFolder
        do {
            try FileManager.default.createDirectory(at: Self.statementsFolder, withIntermediateDirectories: true)
        } catch {
            state = .failed("Could not create \(folder.path): \(error.localizedDescription)")
            return
        }

        output.start(logTo: folder.appendingPathComponent("finances.log"))
        let port = Self.freePort(preferring: Self.preferredPort)
        let url = URL(string: "http://127.0.0.1:\(port)/")!

        let p = Process()
        p.executableURL = python
        p.arguments = [launcher.path, "--db", folder.appendingPathComponent("finances.db").path,
                       "--port", String(port), "--host", "127.0.0.1", "--no-build"]
        p.currentDirectoryURL = folder
        var env = ProcessInfo.processInfo.environment
        // Only the Python inside the app, and nothing written into the app.
        for key in ["PYTHONHOME", "PYTHONPATH", "PYTHONSTARTUP", "VIRTUAL_ENV"] { env.removeValue(forKey: key) }
        env["PYTHONNOUSERSITE"] = "1"
        env["PYTHONDONTWRITEBYTECODE"] = "1"
        env["PYTHONUNBUFFERED"] = "1"
        env["FINANCES_PDF_DIR"] = Self.statementsFolder.path
        p.environment = env

        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let output = self.output
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil } else { output.append(data) }
        }
        p.terminationHandler = { [weak self] proc in
            Task { @MainActor in
                guard let self, self.attempt == attempt, self.process === proc else { return }
                self.process = nil
                self.state = .failed(self.explain("The dashboard stopped."))
            }
        }

        do {
            try p.run()
        } catch {
            state = .failed("Could not start the dashboard: \(error.localizedDescription)")
            return
        }
        process = p

        Task { [weak self] in
            let ready = await Self.waitUntilReady(url)
            guard let self, self.attempt == attempt, self.process === p else { return }
            if ready {
                self.state = .running(url)
            } else if p.isRunning {
                self.state = .failed(self.explain("The dashboard did not answer in time."))
            }
        }
    }

    func stop() {
        guard let p = process else { return }
        process = nil
        p.terminationHandler = nil
        if p.isRunning { p.terminate() }
    }

    private func explain(_ what: String) -> String {
        let tail = output.tail()
        return tail.isEmpty ? what : what + "\n\n" + tail
    }

    private static func waitUntilReady(_ base: URL) async -> Bool {
        let health = base.appendingPathComponent("api/health")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 2
        let session = URLSession(configuration: config)
        for _ in 0..<150 {                                  // about 30 seconds
            if let (_, response) = try? await session.data(from: health),
               (response as? HTTPURLResponse)?.statusCode == 200 {
                return true
            }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
        return false
    }

    /// `preferred` if nothing is listening there, otherwise any free port.
    private static func freePort(preferring preferred: Int) -> Int {
        func bindPort(_ port: Int) -> Int? {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { return nil }
            defer { close(fd) }
            // As the dashboard itself does, so a port just released by the
            // last run counts as free.
            var yes: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = in_port_t(port).bigEndian
            addr.sin_addr.s_addr = inet_addr("127.0.0.1")
            let bound = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bound == 0 else { return nil }
            var out = sockaddr_in()
            var len = socklen_t(MemoryLayout<sockaddr_in>.size)
            let named = withUnsafeMutablePointer(to: &out) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &len) }
            }
            return named == 0 ? Int(in_port_t(bigEndian: out.sin_port)) : nil
        }
        return bindPort(preferred) ?? bindPort(0) ?? preferred
    }
}

/// What the dashboard printed: all of it in `finances.log` beside the store,
/// and the last of it in memory for the message shown if it fails.
private final class Output: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""
    private var file: FileHandle?

    /// A fresh log for this run.
    func start(logTo url: URL) {
        lock.lock(); defer { lock.unlock() }
        text = ""
        try? file?.close()
        FileManager.default.createFile(atPath: url.path, contents: nil)
        file = try? FileHandle(forWritingTo: url)
    }

    func append(_ data: Data) {
        lock.lock(); defer { lock.unlock() }
        try? file?.write(contentsOf: data)
        text += String(decoding: data, as: UTF8.self)
        if text.count > 6000 { text = String(text.suffix(4000)) }
    }

    func tail() -> String {
        lock.lock(); defer { lock.unlock() }
        return text.split(separator: "\n").suffix(12).joined(separator: "\n")
    }
}
