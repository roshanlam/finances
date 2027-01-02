import SwiftUI
import UIKit

@main
struct FinancesApp: App {
    @State private var store = Store()

    init() {
        // The same soft serif in the bars the system draws.
        let title = UIFont(name: Cut.semibold.rawValue, size: 17) ?? .boldSystemFont(ofSize: 17)
        UINavigationBar.appearance().titleTextAttributes = [.font: title]
        let tab = UIFont(name: Cut.medium.rawValue, size: 11) ?? .systemFont(ofSize: 11)
        UITabBarItem.appearance().setTitleTextAttributes([.font: tab], for: .normal)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(Theme.accent)
        }
    }
}

struct RootView: View {
    @Environment(Store.self) private var store
    @Environment(\.scenePhase) private var phase
    @State private var tab = RootView.firstTab

    /// `-tab 2` at launch opens on that tab (debug builds), for screenshots.
    private static var firstTab: Int {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-tab"), args.indices.contains(i + 1), let n = Int(args[i + 1]) { return n }
        #endif
        return 0
    }

    var body: some View {
        Group {
            if store.connection == nil || store.refused {
                ConnectView()
            } else {
                TabView(selection: $tab) {
                    OverviewView()
                        .tabItem { Label("Overview", systemImage: "square.grid.2x2") }.tag(0)
                    TransactionsView()
                        .tabItem { Label("Transactions", systemImage: "list.bullet.rectangle") }.tag(1)
                    SubscriptionsView()
                        .tabItem { Label("Subscriptions", systemImage: "repeat") }.tag(2)
                    WhatIfView()
                        .tabItem { Label("What if", systemImage: "flask") }.tag(3)
                }
            }
        }
        .task {
            #if DEBUG
            // A simulator has no camera: `-link <url>` at launch stands in for the scan.
            let args = ProcessInfo.processInfo.arguments
            if let i = args.firstIndex(of: "-link"), args.indices.contains(i + 1) {
                if let problem = await store.connect(link: args[i + 1]) { print("finances -link:", problem) }
                return
            }
            if args.contains("-demo") { await store.startDemo(); return }
            #endif
            await store.load()
        }
        .onChange(of: phase) { _, now in
            // Coming back to the app: the statements may have moved on.
            if now == .active { Task { await store.load() } }
        }
    }
}

/// The frame every tab shares: mist behind, the large title, pull to refresh.
struct Screen<Content: View>: View {
    @Environment(Store.self) private var store
    let title: String
    var meta: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ScreenHeader(title: title, meta: meta)
                if let error = store.error {
                    Notice(text: error)
                }
                if store.connection?.isDemo == true {
                    DemoNotice()
                }
                content
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Mist())
        .refreshable { await store.load() }
    }
}

/// Said on every screen while the made-up data is showing.
struct DemoNotice: View {
    @Environment(Store.self) private var store
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles").foregroundStyle(Theme.accentText)
            Text("Made-up data. These are not your numbers.").font(.label).foregroundStyle(Theme.ink)
            Spacer(minLength: 8)
            Button("Leave") { store.disconnect() }.font(.label.weight(.semibold))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct Notice: View {
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Theme.serious)
            Text(text).font(.label).foregroundStyle(Theme.ink)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.warning.opacity(0.16), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
