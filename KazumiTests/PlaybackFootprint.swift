#if targetEnvironment(simulator) || os(macOS)
import Darwin
import Foundation

/// Physical memory charged to this task, including compressed memory. A high-water
/// mark alone cannot tell us whether retiring players gives any memory back.
struct PlaybackFootprint {
    private(set) var samples: [Int?] = []

    static func currentKiB() -> Int? {
        var info = task_vm_info_data_t()
        let capacity = MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
        var count = mach_msg_type_number_t(capacity)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard result == KERN_SUCCESS, let offset = MemoryLayout<task_vm_info_data_t>.offset(of: \.phys_footprint),
            Int(count) * MemoryLayout<integer_t>.size >= offset + MemoryLayout.size(ofValue: info.phys_footprint)
        else { return nil }
        return Int(info.phys_footprint / 1024)
    }

    mutating func sample() { samples.append(Self.currentKiB()) }

    // Preserve the sample numbers. Omitting missing samples would distort the slope.
    var summary: String {
        let series = samples.map { $0.map(String.init) ?? "NA" }.joined(separator: ",")
        let unavailable = "footprintKiB=[\(series)] netKiB=NA slopeKiB=NA"
        guard samples.count >= 2, let first = samples[0], let last = samples[samples.count - 1] else {
            return unavailable
        }
        let half = (samples.count - 1) / 2
        var x = 0.0, y = 0.0, xy = 0.0, xx = 0.0, n = 0.0
        for index in half..<samples.count {
            guard let value = samples[index] else { continue }
            let a = Double(index - half), b = Double(value)
            x += a
            y += b
            xy += a * b
            xx += a * a
            n += 1
        }
        let denominator = n * xx - x * x
        let slope = denominator > 0 ? String(Int(((n * xy - x * y) / denominator).rounded())) : "NA"
        return "footprintKiB=[\(series)] netKiB=\(last - first) slopeKiB=\(slope)"
    }
}
#endif
