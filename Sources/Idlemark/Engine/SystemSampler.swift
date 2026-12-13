import Darwin
import Foundation
import IdlemarkCore
import IOKit
import IOKit.pwr_mgt

struct SystemSnapshot: Sendable {
    var memory = MemoryStats()
    /// Share of all cores in use, 0...1.
    var cpu = 0.0
    var groups: [ProcessGroup] = []
    /// Processes asking macOS to stay awake: playing media, in a call, downloading.
    var awakePIDs: Set<Int32> = []
}

/// Reads memory, CPU and disk figures straight from the kernel. All state lives on one serial queue.
final class SystemSampler: @unchecked Sendable {
    private struct Counter {
        var startKey: UInt64
        var cpuTime: UInt64
        var diskReads: UInt64
        var diskWrites: UInt64
        var time: UInt64
        var cpu = 0.0
        var readRate = 0.0
        var writeRate = 0.0
    }

    private let queue = DispatchQueue(label: "dev.satheez.idlemark.sampler", qos: .utility)
    private let ownUID = getuid()
    private let host = mach_host_self()
    private let pageSize: UInt64
    /// Converts the kernel's CPU-time ticks to nanoseconds. They differ on Apple silicon.
    private let nanosecondsPerTick: Double

    private var counters: [Int32: Counter] = [:]
    private var identities: [String: (name: String, script: String)] = [:]
    private var cpuTicks: (busy: UInt64, total: UInt64)?
    private var lastCPU = 0.0
    private var systemSamples: [ProcessSample] = []
    private var systemSampledAt: UInt64 = 0

    init() {
        var size: vm_size_t = 0
        host_page_size(mach_host_self(), &size)
        pageSize = UInt64(size)
        var timebase = mach_timebase_info_data_t()
        mach_timebase_info(&timebase)
        nanosecondsPerTick = timebase.denom == 0 ? 1 : Double(timebase.numer) / Double(timebase.denom)
    }

    /// - Parameter includeSystem: also read macOS's own processes, which needs a short run of `ps`.
    ///   Left out while nobody is looking.
    func sample(apps: [RunningApp], includeSystem: Bool) async -> SystemSnapshot {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: self.takeSample(apps: apps, includeSystem: includeSystem))
            }
        }
    }

    /// Just the whole-Mac figures. Takes microseconds, so it can run every second.
    func sampleTotals() async -> (memory: MemoryStats, cpu: Double) {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: (self.readMemory(), self.readCPU()))
            }
        }
    }

    private func takeSample(apps: [RunningApp], includeSystem: Bool) -> SystemSnapshot {
        var samples = readOwnProcesses()
        if includeSystem {
            refreshSystemProcesses()
            samples += systemSamples
        }
        return SystemSnapshot(
            memory: readMemory(),
            cpu: readCPU(),
            groups: Grouping.group(samples, apps: apps),
            awakePIDs: readAwakePIDs()
        )
    }

    // MARK: - The user's own processes

    private func readOwnProcesses() -> [ProcessSample] {
        let expected = proc_listallpids(nil, 0)
        guard expected > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(expected) + 64)
        let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        guard filled > 0 else { return [] }

        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        var samples: [ProcessSample] = []
        var nextCounters: [Int32: Counter] = [:]
        var nextIdentities: [String: (name: String, script: String)] = [:]

        for pid in pids.prefix(min(Int(filled), pids.count)) where pid > 0 {
            guard let info = Self.basicInfo(of: pid), info.pbi_uid == ownUID,
                  let usage = Self.usage(of: pid) else { continue }

            let startKey = Self.startKey(of: info)
            let counter = advance(
                counters[pid], startKey: startKey,
                cpuTime: usage.ri_user_time &+ usage.ri_system_time,
                diskReads: usage.ri_diskio_bytesread,
                diskWrites: usage.ri_diskio_byteswritten,
                now: now
            )
            nextCounters[pid] = counter

            let path = Self.path(of: pid)
            let baseName = path.isEmpty ? Self.shortName(of: pid) : ProcessNamer.displayName(path: path)
            var identity = (name: baseName, script: "")
            if ArgumentParser.isInterpreter(baseName) {
                // Reading arguments is the costly part, so do it once per process.
                let key = "\(pid)-\(startKey)-\(path)"
                identity = identities[key]
                    ?? Self.identify(pid: pid, name: baseName)
                nextIdentities[key] = identity
            }

            samples.append(ProcessSample(
                pid: pid,
                parentPID: Int32(bitPattern: info.pbi_ppid),
                responsiblePID: Self.responsiblePID(for: pid),
                name: identity.name,
                path: path,
                script: identity.script,
                startKey: startKey,
                memory: usage.ri_phys_footprint,
                cpu: counter.cpu,
                disk: counter.readRate + counter.writeRate,
                diskWrites: counter.writeRate
            ))
        }
        counters = nextCounters
        identities = nextIdentities
        return samples
    }

    private func advance(
        _ previous: Counter?, startKey: UInt64, cpuTime: UInt64, diskReads: UInt64, diskWrites: UInt64, now: UInt64
    ) -> Counter {
        var counter = Counter(
            startKey: startKey, cpuTime: cpuTime, diskReads: diskReads, diskWrites: diskWrites, time: now)
        guard let previous, previous.startKey == startKey, cpuTime >= previous.cpuTime,
              diskReads >= previous.diskReads, diskWrites >= previous.diskWrites else { return counter }
        let elapsed = Double(now &- previous.time)
        // Two readings close together give wild percentages, so keep the last one.
        guard elapsed > 500_000_000 else { return previous }
        let seconds = elapsed / 1_000_000_000
        counter.cpu = Double(cpuTime - previous.cpuTime) * nanosecondsPerTick / elapsed * 100
        counter.readRate = Double(diskReads - previous.diskReads) / seconds
        counter.writeRate = Double(diskWrites - previous.diskWrites) / seconds
        return counter
    }

    // MARK: - macOS's processes

    private func refreshSystemProcesses() {
        let now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        guard systemSamples.isEmpty || now &- systemSampledAt > 30_000_000_000 else { return }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axww", "-o", "pid,ppid,uid,rss,%cpu,comm"]
        process.environment = ["LC_ALL": "C"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let psPID = process.processIdentifier
        systemSamples = PSParser.parse(String(decoding: data, as: UTF8.self), excludingUID: ownUID)
            .filter { $0.pid != psPID }
        systemSampledAt = now
    }

    // MARK: - Whole Mac

    private func readMemory() -> MemoryStats {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        let total = ProcessInfo.processInfo.physicalMemory
        guard result == KERN_SUCCESS else { return MemoryStats(total: total) }

        let anonymous = UInt64(stats.internal_page_count)
        let purgeable = UInt64(stats.purgeable_count)
        return MemoryStats(
            total: total,
            apps: (anonymous - min(anonymous, purgeable)) * pageSize,
            wired: UInt64(stats.wire_count) * pageSize,
            compressed: UInt64(stats.compressor_page_count) * pageSize,
            cached: (UInt64(stats.external_page_count) + purgeable) * pageSize,
            swapUsed: Self.swapUsed(),
            pressure: Self.pressure()
        )
    }

    private func readCPU() -> Double {
        var load = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &load) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return lastCPU }
        // Order: user, system, idle, nice.
        let busy = UInt64(load.cpu_ticks.0) + UInt64(load.cpu_ticks.1) + UInt64(load.cpu_ticks.3)
        let total = busy + UInt64(load.cpu_ticks.2)
        if let previous = cpuTicks, total > previous.total, busy >= previous.busy {
            // Skip readings taken too close together to mean anything.
            guard total - previous.total > 20 else { return lastCPU }
            lastCPU = min(1, Double(busy - previous.busy) / Double(total - previous.total))
        }
        cpuTicks = (busy, total)
        return lastCPU
    }

    private static func swapUsed() -> UInt64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        return sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 ? usage.xsu_used : 0
    }

    private static func pressure() -> MemoryPressure {
        var level: Int32 = 1
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return .normal }
        return MemoryPressure(rawValue: Int(level)) ?? .normal
    }

    private func readAwakePIDs() -> Set<Int32> {
        var reference: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&reference) == kIOReturnSuccess,
              let dictionary = reference?.takeRetainedValue() else { return [] }
        var pids: Set<Int32> = []
        for (key, value) in dictionary as NSDictionary {
            guard let pid = (key as? NSNumber)?.int32Value,
                  let assertions = value as? [[String: Any]] else { continue }
            for assertion in assertions {
                let type = assertion["AssertType"] as? String ?? ""
                guard type.hasPrefix("Prevent") || type.hasPrefix("NoIdle") || type.hasPrefix("NoDisplay") else {
                    continue
                }
                pids.insert(pid)
                // Audio playback is registered by a macOS service on the app's behalf.
                if let client = (assertion["AssertionOnBehalfOfPID"] as? NSNumber)?.int32Value {
                    pids.insert(client)
                }
            }
        }
        return pids
    }

    // MARK: - One process

    private static func basicInfo(of pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.stride)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    private static func startKey(of info: proc_bsdinfo) -> UInt64 {
        info.pbi_start_tvsec &* 1_000_000 &+ info.pbi_start_tvusec
    }

    /// Nil once the process has exited. Compare it with a sample's key before sending a signal,
    /// because macOS reuses pids.
    static func startKey(of pid: pid_t) -> UInt64? {
        basicInfo(of: pid).map { startKey(of: $0) }
    }

    private static func usage(of pid: pid_t) -> rusage_info_v4? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return result == 0 ? info : nil
    }

    private static func path(of pid: pid_t) -> String {
        var buffer = [UInt8](repeating: 0, count: 4096)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : ""
    }

    private static func shortName(of pid: pid_t) -> String {
        var buffer = [UInt8](repeating: 0, count: 256)
        let length = proc_name(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : "Process \(pid)"
    }

    private static func arguments(of pid: pid_t) -> [String] {
        var query: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&query, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&query, 3, &buffer, &size, nil, 0) == 0 else { return [] }
        return ArgumentParser.parse(Array(buffer.prefix(size)))
    }

    /// Names a script by its full path, so two projects' `index.js` don't look like the same thing.
    private static func identify(pid: pid_t, name: String) -> (name: String, script: String) {
        let identity = ProcessNamer.identify(name: name, arguments: arguments(of: pid))
        guard !identity.script.isEmpty, !identity.script.hasPrefix("/"), !identity.script.contains(" "),
              let folder = workingFolder(of: pid) else { return identity }
        return ProcessNamer.identify(name: name, arguments: [name, folder + "/" + identity.script])
    }

    private static func workingFolder(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { bytes in
            String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    private typealias ResponsibleFunction = @convention(c) (pid_t) -> pid_t

    /// Ties Safari's web pages to Safari, and so on. The function isn't in the public headers, so look it
    /// up at run time; if a future macOS drops it, grouping falls back to bundle paths and parents.
    private static let responsibleFunction: ResponsibleFunction? = {
        let everywhere = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let symbol = dlsym(everywhere, "responsibility_get_pid_responsible_for_pid") else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleFunction.self)
    }()

    private static func responsiblePID(for pid: pid_t) -> pid_t {
        guard let function = responsibleFunction else { return pid }
        let responsible = function(pid)
        return responsible > 0 ? responsible : pid
    }
}
