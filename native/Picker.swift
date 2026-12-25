// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit

/// Picks a color from anywhere on the screen with the Mac's own magnifier, which needs no permission.
@MainActor
enum Picker {
    private static var sampler: NSColorSampler?

    static func pick() {
        guard sampler == nil else { return }
        let sampler = NSColorSampler()
        self.sampler = sampler
        sampler.show { color in
            MainActor.assumeIsolated {
                self.sampler = nil
                guard let color, let hex = hex(color) else { return }
                Clipboard.copy(hex)
                App.shared.change(["swatches": keep(hex, in: Store.shared.state["swatches"] as? [String] ?? [])])
            }
        }
    }

    static func hex(_ color: NSColor) -> String? {
        guard let c = color.usingColorSpace(.sRGB) else { return nil }
        let parts = [c.redComponent, c.greenComponent, c.blueComponent].map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", parts[0], parts[1], parts[2])
    }

    static func keep(_ hex: String, in list: [String]) -> [String] { Array(([hex] + list.filter { $0 != hex }).prefix(12)) }
}
