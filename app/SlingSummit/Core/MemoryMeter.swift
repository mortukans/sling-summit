// MemoryMeter.swift
// Sling Summit — tester builds only: how much memory the app really uses on this phone, now and after every ride. On an
// iPhone this number includes the graphics memory (the simulator keeps that in another process).

#if TESTER_MAX || DEBUG
import Foundation
import os

enum MemoryMeter {
    struct Reading { let map: String; let megabytes: Int }
    private(set) static var rides: [Reading] = []

    /// Memory of the app in MB: now and the highest so far. This is the number iOS compares with its limit.
    static func used() -> (now: Int, peak: Int) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) { p in
            p.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        guard ok == KERN_SUCCESS else { return (0, 0) }
        return (Int(info.phys_footprint / 1_048_576), Int(info.ledger_phys_footprint_peak / 1_048_576))
    }

    /// MB the app may still take before iOS closes it (0 in the simulator).
    static var left: Int { Int(os_proc_available_memory() / 1_048_576) }

    /// At the end of a ride.
    static func note(_ map: String) {
        rides.append(Reading(map: map, megabytes: used().now))
        if rides.count > 40 { rides.removeFirst() }
        NSLog("%@", "SlingSummit memory: \(used().now) MB after \(map), peak \(used().peak) MB, \(left) MB left")
    }

    static func text() -> String {
        let u = used()
        let list = rides.enumerated().map { "\($0.offset + 1). \($0.element.map): \($0.element.megabytes) MB" }
        return (["Memory now: \(u.now) MB", "Highest: \(u.peak) MB", "Left before iOS closes the app: \(left) MB", "", "After each ride:"]
                + (list.isEmpty ? ["no ride yet"] : list) + ["", ""]).joined(separator: "\n")
    }
}
#endif
