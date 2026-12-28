// Copyright (C) 2026 YAi. All rights reserved.
import Darwin
import SwiftUI

enum LaunchMeter {
    static let started = Date()

    static func markReady() {
        let ms = Int(Date().timeIntervalSince(started) * 1000)
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("slyx-launch.txt")
        let text = "launchToFirstScreenMs=\(ms)\nmemoryMB=\(memoryMB())\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func memoryMB() -> Int {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size) / 4
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return -1 }
        return Int(info.resident_size / 1_048_576)
    }
}

@main
struct SlyxApp: App {
    @StateObject private var store: AppStore

    init() {
        _ = LaunchMeter.started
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
                    LaunchMeter.markReady()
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
