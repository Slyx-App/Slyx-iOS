// Copyright (C) 2026 YAi. All rights reserved.
import SwiftUI

struct Palette {
    var bg: Color
    var card: Color
    var text: Color
    var secondary: Color
    var accent: Color
    var live: Color
    var border: Color
}

enum Theme {
    static func palette(name: String, dark: Bool) -> Palette {
        switch (name, dark) {
        case ("globus", true): return Palette(bg: c(0x0A1412), card: c(0x111F1D), text: c(0xE2E5EA), secondary: c(0x8A9894), accent: c(0x10A58C), live: c(0x4BC018), border: c(0x243D38))
        case ("globus", false): return Palette(bg: c(0xF7F9FC), card: .white, text: c(0x0A1412), secondary: c(0x5B6865), accent: c(0x0B7563), live: c(0x388E3C), border: c(0xD5E4E0))
        case ("ruby", true): return Palette(bg: c(0x140C0F), card: c(0x1F1217), text: c(0xE2E5EA), secondary: c(0x99878E), accent: c(0xF43F5E), live: c(0x5CF0A5), border: c(0x42232E))
        case ("ruby", false): return Palette(bg: c(0xF7F9FC), card: .white, text: c(0x140C0F), secondary: c(0x68595F), accent: c(0xBE123C), live: c(0x0B7A45), border: c(0xE7D5DB))
        case ("violet", true): return Palette(bg: c(0x120C19), card: c(0x1C1326), text: c(0xE2E5EA), secondary: c(0x9689A3), accent: c(0xA855F7), live: c(0x5CF0A5), border: c(0x3D2758))
        case ("violet", false): return Palette(bg: c(0xF7F9FC), card: .white, text: c(0x120C19), secondary: c(0x645871), accent: c(0x7E22CE), live: c(0x0B7A45), border: c(0xE4D7F0))
        case ("ocean", true): return Palette(bg: c(0x081318), card: c(0x0F1D24), text: c(0xE2E5EA), secondary: c(0x86949C), accent: c(0x06B6D4), live: c(0x5CF0A5), border: c(0x203C4A))
        case ("ocean", false): return Palette(bg: c(0xF7F9FC), card: .white, text: c(0x081318), secondary: c(0x55646C), accent: c(0x0E7490), live: c(0x0B7A45), border: c(0xD3E2E8))
        case ("gold", true): return Palette(bg: c(0x161208), card: c(0x221C0E), text: c(0xE2E5EA), secondary: c(0x9B9384), accent: c(0xF59E0B), live: c(0x5CF0A5), border: c(0x4C3D1E))
        case ("gold", false): return Palette(bg: c(0xF7F9FC), card: .white, text: c(0x161208), secondary: c(0x686255), accent: c(0xB45309), live: c(0x0B7A45), border: c(0xE6DCC4))
        case (_, true): return Palette(bg: c(0x0B1218), card: c(0x12181F), text: c(0xE2E5EA), secondary: c(0x8A94A3), accent: c(0x2179FE), live: c(0x5CF0A5), border: c(0x283548))
        default: return Palette(bg: c(0xF7F9FC), card: .white, text: c(0x0B1218), secondary: c(0x5B6675), accent: c(0x1565C0), live: c(0x0B7A45), border: c(0xD5DEE8))
        }
    }

    private static func c(_ hex: Int) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
}
