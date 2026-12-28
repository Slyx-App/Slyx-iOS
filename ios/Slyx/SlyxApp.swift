// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI

@main
struct SlyxApp: App {
    @StateObject private var store = AppStore()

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
}
