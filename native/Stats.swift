// Sill: make your Mac yours. Copyright (C) 2026 ethanyen-nthu and contributors. SPDX-License-Identifier: GPL-3.0-or-later
import AppKit
import IOKit.ps

/// Processor, memory, disk and battery readings for the "This Mac" gadget.
@MainActor
enum Stats {
    private static var lastBusy = 0.0
    private static var lastTotal = 0.0
    private static var lastCPU = 0.0
    private static var lastRead = Date.distantPast

    static func read() -> [String: Any] {
        var out: [String: Any] = ["cpu": cpu(), "memory": memory(), "disk": disk()]
        if let power = battery() { out["battery"] = power.0; out["charging"] = power.1 }
        return out
    }

    private static func cpu() -> Double {
        // Several gadgets can ask at once. A tiny interval would give a meaningless number.
        guard Date().timeIntervalSince(lastRead) > 1 else { return lastCPU }
        lastRead = Date()
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return lastCPU }
        let ticks = info.cpu_ticks
        let busy = Double(ticks.0) + Double(ticks.1) + Double(ticks.3)
        let total = busy + Double(ticks.2)
        if total > lastTotal { lastCPU = min(1, max(0, (busy - lastBusy) / (total - lastTotal))) }
        lastBusy = busy
        lastTotal = total
        return lastCPU
    }

    private static func memory() -> Double {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        let pages = Double(info.active_count) + Double(info.wire_count) + Double(info.compressor_page_count)
        return min(1, pages * Double(getpagesize()) / Double(ProcessInfo.processInfo.physicalMemory))
    }

    private static func disk() -> Double {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: keys),
              let total = values.volumeTotalCapacity, total > 0,
              let free = values.volumeAvailableCapacityForImportantUsage else { return 0 }
        return 1 - Double(free) / Double(total)
    }

    private static func battery() -> (Double, Bool)? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  let now = info["Current Capacity"] as? NSNumber, let full = info["Max Capacity"] as? NSNumber,
                  full.doubleValue > 0 else { continue }
            return (now.doubleValue / full.doubleValue, info["Power Source State"] as? String == "AC Power")
        }
        return nil
    }
}
