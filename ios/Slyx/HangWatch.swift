// Copyright (C) 2026 YAi. All rights reserved.
#if DEBUG
import Darwin
import Foundation

private var hangFile: Int32 = -1

/// Только отладочная сборка и только с ключом -slyx-hangwatch: если экран не отвечает, пишет стек главного потока в tmp/hang.txt.
enum HangWatch {
    static func start() {
        guard CommandLine.arguments.contains("-slyx-hangwatch") else { return }
        hangFile = open(NSTemporaryDirectory() + "hang.txt", O_WRONLY | O_CREAT | O_APPEND, 0o644)
        let main = pthread_self()
        signal(SIGUSR2) { _ in
            var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 70)
            let count = backtrace(&frames, 70)
            backtrace_symbols_fd(&frames, count, hangFile)
        }
        note("start " + CommandLine.arguments.dropFirst().joined(separator: " "))
        Thread.detachNewThread {
            while true {
                Thread.sleep(forTimeInterval: 0.5)
                let answered = DispatchSemaphore(value: 0)
                let asked = Date()
                DispatchQueue.main.async { answered.signal() }
                var shots = 0
                while answered.wait(timeout: .now() + 2) == .timedOut {
                    guard shots < 3 else { continue }
                    shots += 1
                    note("HANG " + String(format: "%.1f", Date().timeIntervalSince(asked)))
                    pthread_kill(main, SIGUSR2)
                }
                let lag = Date().timeIntervalSince(asked)
                if lag > 1 { note("LAG " + String(format: "%.1f", lag)) }
            }
        }
    }

    private static func note(_ text: String) {
        let line = "\n" + ISO8601DateFormatter().string(from: Date()) + " " + text + "\n"
        _ = line.withCString { write(hangFile, $0, strlen($0)) }
    }
}
#endif
