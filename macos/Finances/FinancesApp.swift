import AppKit
import SwiftUI

/// finances for the Mac: the dashboard in a window, with nothing to install.
///
/// The app carries Python and the finances package. On launch it starts the
/// dashboard on this Mac only and shows it; on quit it stops it. Statements
/// and the store stay in `~/Library/Application Support/finances`.
@main
struct FinancesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var server = Server()
    @StateObject private var controls = DashboardView.Controls()

    var body: some Scene {
        Window("finances", id: "main") {
            RootView(server: server, controls: controls)
                .frame(minWidth: 420, minHeight: 560)
                .onAppear {
                    delegate.server = server
                    server.start()
                }
        }
        .defaultSize(width: 1320, height: 900)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Show Statements in Finder") { reveal(Server.statementsFolder) }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
                Button("Show Data Folder in Finder") { reveal(Server.dataFolder) }
            }
            CommandGroup(after: .toolbar) {
                Button("Reload") { controls.reload() }.keyboardShortcut("r")
                Button("Back") { controls.back() }.keyboardShortcut("[")
                Button("Forward") { controls.forward() }.keyboardShortcut("]")
                Divider()
                Button("Open in Browser") {
                    if case .running(let url) = server.state { NSWorkspace.shared.open(url) }
                }
                Button("Restart Dashboard") { server.start() }
                Divider()
            }
            CommandGroup(replacing: .help) {
                Button("finances on GitHub") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/roshanlam/finances#readme")!)
                }
                Button("Report a Problem") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/roshanlam/finances/issues")!)
                }
            }
        }
    }

    private func reveal(_ folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    @MainActor var server: Server?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { server?.stop() }
    }
}

struct RootView: View {
    @ObservedObject var server: Server
    @ObservedObject var controls: DashboardView.Controls

    var body: some View {
        ZStack {
            Mist()
            switch server.state {
            case .starting:
                Starting()
            case .running(let url):
                DashboardView(url: url, controls: controls)
            case .failed(let message):
                Failed(message: message) { server.start() }
            }
        }
    }
}

/// The dashboard's own page colour, so the window looks the same before it loads.
private struct Mist: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            scheme == .dark ? Color(red: 0.06, green: 0.08, blue: 0.07)
                            : Color(red: 0.894, green: 0.910, blue: 0.918)
            RadialGradient(colors: [Color("AccentColor").opacity(0.2), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 900)
        }
        .ignoresSafeArea()
    }
}

private struct Mark: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
            .fill(Color("AccentColor"))
            .frame(width: 64, height: 64)
            .overlay(Text("f").font(.system(size: 38, weight: .medium, design: .serif)).foregroundStyle(.white))
    }
}

private struct Starting: View {
    var body: some View {
        VStack(spacing: 18) {
            Mark()
            Text("Opening your finances").font(.system(size: 22, design: .serif))
            ProgressView().controlSize(.small)
        }
    }
}

private struct Failed: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Mark()
            Text("The dashboard could not start").font(.system(size: 22, design: .serif))
            ScrollView {
                Text(message)
                    .font(.system(size: 12, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(maxWidth: 620, maxHeight: 220)
            .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Button("Try Again", action: retry).keyboardShortcut(.defaultAction)
                Button("Report a Problem") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/roshanlam/finances/issues")!)
                }
            }
        }
        .padding(32)
    }
}
