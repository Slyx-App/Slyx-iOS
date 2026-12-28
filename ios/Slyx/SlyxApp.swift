// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI

@main
struct SlyxApp: App {
    @StateObject private var store: AppStore

    init() {
        if CommandLine.arguments.contains("-slyx-reset") {
            Self.resetStorage()
        }
        _store = StateObject(wrappedValue: AppStore())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .task {
                    if CommandLine.arguments.contains("-slyx-benchmark") {
                        await store.runBenchmark()
                    }
                }
                .environment(\.locale, Locale(identifier: store.language))
                .preferredColorScheme(store.appearance == "light" ? .light : store.appearance == "dark" ? .dark : nil)
        }
    }

    private static func resetStorage() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        for name in ["slyx-state.json", "slyx-catalog.sqlite", "slyx-catalog.sqlite-wal", "slyx-catalog.sqlite-shm"] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
    }
}
