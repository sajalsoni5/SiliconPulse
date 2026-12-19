import Foundation
import IOKit

struct Reading: Equatable {
    let name: String
    let percent: Int?
    let detail: String
    var parts: [Reading] = []
    var value: String { percent.map { "\($0)%" } ?? "—" }

    init(_ name: String, _ percent: Int? = nil, _ detail: String = "Unavailable") {
        self.name = name
        self.percent = percent.map { min(100, max(0, $0)) }
        self.detail = detail
    }

    static func capacity(_ name: String, used: UInt64, total: UInt64) -> Reading {
        guard total > 0 else { return Reading(name) }
        let unit = name == "RAM" ? 1_073_741_824.0 : 1_000_000_000.0
        return Reading(name, Int((100 * Double(used) / Double(total)).rounded()),
                       String(format: "%.1f of %.1f GB used", Double(used)/unit, Double(total)/unit))
    }
}

// Confined to the sampling queue. Retain one Mach port and one GPU service.
final class Sampler {
    var network = NetworkSampler()
    private let host = mach_host_self()
    private var gpuCount: Int?
    private var gpu = io_service_t(0)
    private var previous: [UInt32]?
    private var disk = Reading("SSD")
    private var nextDiskCheck = 0.0

    deinit {
        mach_port_deallocate(mach_task_self_, host)
        if gpu != 0 { IOObjectRelease(gpu) }
    }

    func sample() -> [Reading] {
        let now = ProcessInfo.processInfo.systemUptime
        if now >= nextDiskCheck {
            nextDiskCheck = now + 60
            let home = FileManager.default.homeDirectoryForCurrentUser
            if let volume = try? home.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
               let total = volume.volumeTotalCapacity, let free = volume.volumeAvailableCapacity,
               total > 0, free >= 0, free <= total {
                disk = .capacity("SSD", used: UInt64(total - free), total: UInt64(total))
            } else { disk = Reading("SSD") }
        }
        return [cpuUsage(), gpuUsage(), memory(), disk]
    }

    private func cpuUsage() -> Reading {
        var cores: natural_t = 0
        var buffer: processor_info_array_t?
        var count: mach_msg_type_number_t = 0
        guard host_processor_info(host, PROCESSOR_CPU_LOAD_INFO, &cores, &buffer, &count) == KERN_SUCCESS,
              let buffer else { return Reading("CPU") }
        defer {
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: buffer),
                          vm_size_t(Int(count) * MemoryLayout<integer_t>.stride))
        }
        let width = Int(CPU_STATE_MAX)
        guard cores > 0, Int(count) == Int(cores) * width else { return Reading("CPU") }
        let ticks = UnsafeBufferPointer(start: buffer, count: Int(count)).map { UInt32(bitPattern: $0) }
        defer { previous = ticks }
        guard let previous, previous.count == ticks.count else { return Reading("CPU", nil, "Measuring…") }

        func percent(_ busy: UInt64, _ total: UInt64) -> Int? {
            total == 0 ? nil : Int((busy * 100 + total / 2) / total)
        }
        var allBusy: UInt64 = 0
        var allTicks: UInt64 = 0
        var rows: [Reading] = []
        rows.reserveCapacity(Int(cores))
        for core in 0..<Int(cores) {
            var busy: UInt64 = 0
            var total: UInt64 = 0
            for state in 0..<width {
                let i = core * width + state
                let delta = UInt64(ticks[i] &- previous[i])
                total += delta
                if state != Int(CPU_STATE_IDLE) { busy += delta }
            }
            allBusy += busy
            allTicks += total
            rows.append(Reading("Core \(core + 1)", percent(busy, total), ""))
        }
        var cpu = Reading("CPU", percent(allBusy, allTicks), "\(cores) logical cores")
        cpu.parts = rows
        return cpu
    }

    private func gpuUsage() -> Reading {
        if gpu == 0 {
            gpu = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
            if gpu != 0 {
                gpuCount = (IORegistryEntryCreateCFProperty(gpu, "gpu-core-count" as CFString, nil, 0)?
                    .takeRetainedValue() as? NSNumber)?.intValue
            }
        }
        guard gpu != 0,
              let stats = IORegistryEntryCreateCFProperty(gpu, "PerformanceStatistics" as CFString, nil, 0)?
                .takeRetainedValue() as? NSDictionary,
              let usage = stats["Device Utilization %"] as? NSNumber else {
            return Reading("GPU")
        }
        var device = Reading("GPU", usage.intValue, gpuCount.map { "\($0) GPU cores" } ?? "Device utilization")
        device.parts = ["Renderer", "Tiler"].compactMap { name in
            guard let value = stats[name + " Utilization %"] as? NSNumber else { return nil }
            return Reading(name, value.intValue, "")
        }
        return device
    }

    private func memory() -> Reading {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: vm) / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutableBytes(of: &vm) {
            host_statistics64(host, HOST_VM_INFO64, $0.bindMemory(to: integer_t.self).baseAddress!, &count)
        }
        guard result == KERN_SUCCESS else { return Reading("RAM") }
        let pages = UInt64(vm.internal_page_count - min(vm.internal_page_count, vm.purgeable_count))
            + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)
        return .capacity("RAM", used: pages * UInt64(vm_kernel_page_size),
                         total: ProcessInfo.processInfo.physicalMemory)
    }
}

struct NetworkRates: Equatable {
    var download = "—"
    var upload = "—"

    static func format(_ bytes: UInt64, seconds: Double) -> String {
        var rate = Double(bytes) / seconds
        for unit in ["B", "KB", "MB", "GB", "TB"] {
            if rate < 999.5 || unit == "TB" {
                let number = rate < 10 && unit != "B" ? String(format: "%.1f", rate) : String(Int(rate.rounded()))
                return number + " " + unit + "/s"
            }
            rate /= 1000
        }
        return "—"
    }
}

struct NetworkSampler {
    typealias Counters = [String: (received: UInt64, sent: UInt64)]
    private var previous: Counters = [:]
    private var timestamp = 0.0
    private var buffer = [UInt8](repeating: 0, count: 16384)

    mutating func sample() -> NetworkRates {
        // Use 64-bit link counters. Ignore VPN tunnels, loopback and virtual bridges.
        var mib: [Int32] = [CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFALLDATA, 0, IFDATA_GENERAL]
        var length = buffer.count
        if buffer.withUnsafeMutableBytes({ sysctl(&mib, 6, $0.baseAddress, &length, nil, 0) }) != 0 {
            guard errno == ENOMEM, sysctl(&mib, 6, nil, &length, nil, 0) == 0 else { return NetworkRates() }
            buffer = [UInt8](repeating: 0, count: length)
            guard buffer.withUnsafeMutableBytes({ sysctl(&mib, 6, $0.baseAddress, &length, nil, 0) }) == 0 else { return NetworkRates() }
        }
        let recordSize = MemoryLayout<ifmibdata>.stride
        guard length % recordSize == 0, length <= buffer.count else { return NetworkRates() }
        var current: Counters = [:]
        buffer.withUnsafeBytes { raw in
            for offset in stride(from: 0, to: length, by: recordSize) {
                let info = raw.loadUnaligned(fromByteOffset: offset, as: ifmibdata.self)
                guard info.ifmd_flags & UInt32(IFF_UP) != 0 else { continue }
                let name = withUnsafeBytes(of: info.ifmd_name) {
                    String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
                }
                guard name.hasPrefix("en") else { continue }
                current[name] = (info.ifmd_data.ifi_ibytes, info.ifmd_data.ifi_obytes)
            }
        }
        return rates(current, at: ProcessInfo.processInfo.systemUptime)
    }

    mutating func rates(_ current: Counters, at now: Double) -> NetworkRates {
        defer { previous = current; timestamp = now }
        let elapsed = now - timestamp
        guard elapsed > 0, !previous.isEmpty, !current.isEmpty else { return NetworkRates() }
        var received: UInt64 = 0
        var sent: UInt64 = 0
        for (id, bytes) in current {
            guard let old = previous[id], bytes.received >= old.received, bytes.sent >= old.sent else { continue }
            received += bytes.received - old.received
            sent += bytes.sent - old.sent
        }
        return NetworkRates(download: NetworkRates.format(received, seconds: elapsed), upload: NetworkRates.format(sent, seconds: elapsed))
    }
}

final class GPUReport {
    private static let library = dlopen("/usr/lib/libIOReport.dylib", RTLD_LAZY)
    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        guard let library, let pointer = dlsym(library, "IOReport" + name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }
    typealias Dict = CFDictionary
    typealias Owned = Unmanaged<CFDictionary>
    private static let copyChannelsInGroup = symbol("CopyChannelsInGroup", (@convention(c) (CFString, CFString?, UInt64, UInt64, UInt64) -> Owned?).self)
    private static let createSubscription = symbol("CreateSubscription", (@convention(c) (CFTypeRef?, Dict, UnsafeMutablePointer<Owned?>, UInt64, Dict?) -> Unmanaged<CFTypeRef>?).self)
    private static let createSamples = symbol("CreateSamples", (@convention(c) (CFTypeRef, Dict, Dict?) -> Owned?).self)
    private static let channelGetChannelName = symbol("ChannelGetChannelName", (@convention(c) (Dict) -> Unmanaged<CFString>?).self)
    private static let channelGetUnitLabel = symbol("ChannelGetUnitLabel", (@convention(c) (Dict) -> Unmanaged<CFString>?).self)
    private static let simpleGetIntegerValue = symbol("SimpleGetIntegerValue", (@convention(c) (Dict, Int32) -> Int64).self)
    private static let stateGetNameForIndex = symbol("StateGetNameForIndex", (@convention(c) (Dict, Int32) -> Unmanaged<CFString>?).self)
    private static let stateGetCount = symbol("StateGetCount", (@convention(c) (Dict) -> Int32).self)
    private static let stateGetResidency = symbol("StateGetResidency", (@convention(c) (Dict, Int32) -> Int64).self)

    private let channels: Dict
    private let subscription: CFTypeRef
    private let read: @convention(c) (CFTypeRef, Dict, Dict?) -> Owned?
    init?(_ group: String, _ subgroup: String?) {
        guard let copy = Self.copyChannelsInGroup,
              let subscribe = Self.createSubscription,
              let sample = Self.createSamples,
              let requested = copy(group as CFString, subgroup as CFString?, 0, 0, 0)?.takeRetainedValue() else { return nil }
        var subscribed: Owned?
        guard let token = subscribe(nil, requested, &subscribed, 0, nil)?.takeRetainedValue() else { return nil }
        channels = subscribed?.takeRetainedValue() ?? requested
        subscription = token
        read = sample
    }
    func channel(_ wanted: String) -> (Dict, String)? {
        guard let raw = read(subscription, channels, nil)?.takeRetainedValue(),
              let rows = (raw as NSDictionary)["IOReportChannels"] as? [NSDictionary],
              let name = Self.channelGetChannelName,
              let unit = Self.channelGetUnitLabel else { return nil }
        for row in rows {
            let c = row as CFDictionary
            if name(c)?.takeUnretainedValue() as String? == wanted {
                return (c, unit(c)?.takeUnretainedValue() as String? ?? "")
            }
        }
        return nil
    }

    func joules() -> Double? {
        let scales = ["nJ": 1e-9, "uJ": 1e-6, "µJ": 1e-6, "mJ": 1e-3, "J": 1.0]
        guard let (c, unit) = channel("GPU Energy"), let scale = scales[unit],
              let value = Self.simpleGetIntegerValue else { return nil }
        let raw = value(c, 0)
        return raw >= 0 ? Double(raw) * scale : nil
    }

    func residency(_ frequencies: [Double]) -> [Int64]? {
        guard !frequencies.isEmpty, let (c, _) = channel("GPUPH"),
              let state = Self.stateGetNameForIndex,
              let count = Self.stateGetCount,
              let time = Self.stateGetResidency else { return nil }
        let stateCount = count(c)
        guard stateCount >= frequencies.count else { return nil }
        var result: [Int64] = []
        result.reserveCapacity(frequencies.count)
        for i in 0..<stateCount {
            let label = state(c,i)?.takeUnretainedValue() as String?
            let ticks = time(c,i)
            guard ticks >= 0, label == (i == 0 ? "OFF" : "P\(i)") else { return nil }
            if i >= frequencies.count && ticks > 0 { return nil }
            if i < frequencies.count { result.append(ticks) }
        }
        return result
    }
}

struct GPUValues: Equatable {
    var power = "—"
    var clock = "—"
}

final class GPUTelemetry {
    private let energy = GPUReport("Energy Model", nil)
    private let states = GPUReport("GPU Stats", "GPU Performance States")
    private let frequencies = GPUTelemetry.readFrequencies()
    private static func readFrequencies() -> [Double] {
        let pmgr = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/arm-io/pmgr")
        guard pmgr != 0 else { return [] }
        defer { IOObjectRelease(pmgr) }
        guard let data = IORegistryEntryCreateCFProperty(pmgr, "voltage-states9" as CFString, nil, 0)?
            .takeRetainedValue() as? Data, data.count >= 16, data.count % 8 == 0 else { return [] }
        var mhz: [Double] = []
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            for offset in stride(from: 0, to: data.count, by: 8) {
                let hz = raw.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
                mhz.append(Double(hz) / 1e6)
            }
        }
        guard mhz.first == 0, mhz[1] >= 10, zip(mhz, mhz.dropFirst()).allSatisfy({ $0 < $1 }) else { return [] }
        return mhz
    }
    private var lastTime = 0.0
    private var lastEnergy: Double?
    private var lastTicks: [Int64]?

    func sample() -> GPUValues {
        let now = ProcessInfo.processInfo.systemUptime
        let joules = energy?.joules()
        let ticks = states?.residency(frequencies)
        defer { lastTime = now; lastEnergy = joules; lastTicks = ticks }
        var values = GPUValues()
        if let joules, let lastEnergy, joules >= lastEnergy, now > lastTime {
            values.power = String(format: "%.2f W", (joules - lastEnergy) / (now - lastTime))
        }
        if let ticks, let lastTicks {
            let delta: [Int64] = zip(ticks, lastTicks).map { $0 - $1 }
            guard delta.allSatisfy({ $0 >= 0 }) else { return values }
            let active = delta.dropFirst().reduce(0, +)
            var weighted = 0.0
            for i in delta.indices { weighted += Double(delta[i]) * frequencies[i] }
            if active > 0 { values.clock = String(format: "%.0f MHz", weighted / Double(active)) }
            else if delta[0] > 0 { values.clock = "Idle" }
        }
        return values
    }
}
