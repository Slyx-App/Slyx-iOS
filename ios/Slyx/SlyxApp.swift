// Copyright (C) 2026 YAi. All rights reserved.
import Darwin
import SwiftUI
import UserNotifications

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
        #if DEBUG
        if CommandLine.arguments.contains("-slyx-reset") { Self.resetStorage() }
        #endif
        #if DEBUG
        HangWatch.start()
        #endif
        UNUserNotificationCenter.current().delegate = ReminderCenter.shared
        _store = StateObject(wrappedValue: AppStore())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .onReceive(ReminderCenter.shared.$target) { target in
                    guard let target else { return }
                    ReminderCenter.shared.target = nil
                    store.showSettings = false
                    store.openReminder(target)
                }
                .task {
                    #if DEBUG
                    LaunchMeter.markReady()
                    if let locale = ProcessInfo.processInfo.environment["SLYX_TEST_LOCALE"], ["en","de","uk","ru"].contains(locale) { store.language = locale }
                    if CommandLine.arguments.contains("-fixture-library"),
                       let video = Bundle.main.url(forResource: "sample.mkv", withExtension: "bin", subdirectory: "Fixtures"),
                       let dir = try? DeviceMedia.folder() {
                        let target = dir.appendingPathComponent("SlyX Test.mkv")
                        if !FileManager.default.fileExists(atPath: target.path) {
                            try? FileManager.default.copyItem(at: video, to: target)
                        }
                    }
                    for ext in ["ts", "mkv", "legacy.ts"] where CommandLine.arguments.contains("-fixture-" + ext) {
                        guard let file = Bundle.main.url(forResource: "sample." + ext, withExtension: "bin", subdirectory: "Fixtures") else { continue }
                        let target = FileManager.default.temporaryDirectory.appendingPathComponent("sample." + ext)
                        try? FileManager.default.removeItem(at: target)
                        try? FileManager.default.copyItem(at: file, to: target)
                        if let guest = store.profiles.first { store.select(guest) }
                        store.playingMovie = MovieItem(id: "fixture-" + ext, name: "SlyX · " + ext, group: "", url: target.absoluteString, poster: "", plot: "", series: false, watched: false, position: 0)
                    }
                    if CommandLine.arguments.contains("-slyx-benchmark") {
                        await store.runBenchmark()
                    }
                    #endif
                }
                .environment(\.locale, Locale(identifier: store.language))
                .preferredColorScheme(store.appearance == "light" ? .light : store.appearance == "dark" ? .dark : nil)
        }
    }

    private static func resetStorage() {
        if let domain = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: domain) }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        for name in ["episodes.json", "slyx-state.json", "slyx-catalog.sqlite", "slyx-catalog.sqlite-wal", "slyx-catalog.sqlite-shm"] {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(name))
        }
    }
}
