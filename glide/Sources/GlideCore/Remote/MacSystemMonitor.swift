import Darwin
import Foundation
import IOKit.ps

public enum ProcessSortKey: String, Codable, Sendable {
    case cpu
    case mem
}

public struct CPUMetrics: Codable, Sendable, Equatable {
    public var total: Double
    public var user: Double
    public var sys: Double
    public var cores: [Double]

    public init(total: Double, user: Double, sys: Double, cores: [Double]) {
        self.total = total
        self.user = user
        self.sys = sys
        self.cores = cores
    }
}

public struct MemoryMetrics: Codable, Sendable, Equatable {
    public var total: UInt64
    public var used: UInt64
    public var active: UInt64
    public var wired: UInt64
    public var compressed: UInt64
    public var free: UInt64
    public var swapUsed: UInt64
    public var swapTotal: UInt64

    public init(
        total: UInt64,
        used: UInt64,
        active: UInt64,
        wired: UInt64,
        compressed: UInt64,
        free: UInt64,
        swapUsed: UInt64,
        swapTotal: UInt64
    ) {
        self.total = total
        self.used = used
        self.active = active
        self.wired = wired
        self.compressed = compressed
        self.free = free
        self.swapUsed = swapUsed
        self.swapTotal = swapTotal
    }
}

public struct DiskMetrics: Codable, Sendable, Equatable {
    public var total: UInt64
    public var free: UInt64

    public init(total: UInt64, free: UInt64) {
        self.total = total
        self.free = free
    }
}

public struct NetworkMetrics: Codable, Sendable, Equatable {
    public var rxBps: Double
    public var txBps: Double
    public var tsRxBps: Double
    public var tsTxBps: Double

    public init(rxBps: Double, txBps: Double, tsRxBps: Double, tsTxBps: Double) {
        self.rxBps = rxBps
        self.txBps = txBps
        self.tsRxBps = tsRxBps
        self.tsTxBps = tsTxBps
    }
}

public struct BatteryMetrics: Codable, Sendable, Equatable {
    public var present: Bool
    public var percent: Int?
    public var charging: Bool
    public var minutesLeft: Int?

    public init(present: Bool, percent: Int?, charging: Bool, minutesLeft: Int?) {
        self.present = present
        self.percent = percent
        self.charging = charging
        self.minutesLeft = minutesLeft
    }
}

public struct ProcessEntry: Codable, Sendable, Equatable {
    public var pid: Int32
    public var name: String
    public var cpu: Double
    public var memBytes: UInt64

    public init(pid: Int32, name: String, cpu: Double, memBytes: UInt64) {
        self.pid = pid
        self.name = name
        self.cpu = cpu
        self.memBytes = memBytes
    }
}

public struct MacSystemSnapshot: Codable, Sendable, Equatable {
    public var ts: Int64
    public var hostname: String
    public var osVersion: String
    public var uptimeSec: Int
    public var load: [Double]
    public var thermal: String
    public var cpu: CPUMetrics
    public var mem: MemoryMetrics
    public var disk: DiskMetrics
    public var net: NetworkMetrics
    public var battery: BatteryMetrics
    public var procs: [ProcessEntry]

    public init(
        ts: Int64,
        hostname: String,
        osVersion: String,
        uptimeSec: Int,
        load: [Double],
        thermal: String,
        cpu: CPUMetrics,
        mem: MemoryMetrics,
        disk: DiskMetrics,
        net: NetworkMetrics,
        battery: BatteryMetrics,
        procs: [ProcessEntry]
    ) {
        self.ts = ts
        self.hostname = hostname
        self.osVersion = osVersion
        self.uptimeSec = uptimeSec
        self.load = load
        self.thermal = thermal
        self.cpu = cpu
        self.mem = mem
        self.disk = disk
        self.net = net
        self.battery = battery
        self.procs = procs
    }
}

/// Pure user-space, zero-sudo, zero-subprocess macOS telemetry collector using public Mach, BSD, and IOKit APIs.
public final class MacSystemMonitor: @unchecked Sendable {
    public static let shared = MacSystemMonitor()

    private struct CoreTicks {
        var user: UInt32
        var system: UInt32
        var idle: UInt32
        var nice: UInt32
    }

    private struct NetCounters {
        var enRx: UInt64
        var enTx: UInt64
        var tsRx: UInt64
        var tsTx: UInt64
    }

    private struct RawProcSample {
        var pid: Int32
        var cpuTicks: UInt64
        var memBytes: UInt64
    }

    private let lock = NSLock()
    private var prevCoreTicks: [CoreTicks]?
    private var prevNetCounters: NetCounters?
    private var prevNetNs: UInt64?
    private var prevProcTicks: [Int32: UInt64]?
    private var prevProcNs: UInt64?

    private let hostname: String
    private let osVersion: String
    private let physicalMemory: UInt64
    private let timebaseNumer: UInt64
    private let timebaseDenom: UInt64

    public init() {
        var hostBuf = [CChar](repeating: 0, count: Int(MAXHOSTNAMELEN) + 1)
        if gethostname(&hostBuf, hostBuf.count - 1) == 0 {
            let len = strnlen(hostBuf, hostBuf.count - 1)
            let bytes = hostBuf[0..<len].map { UInt8(bitPattern: $0) }
            self.hostname = String(decoding: bytes, as: UTF8.self)
        } else {
            self.hostname = "mac"
        }

        let v = ProcessInfo.processInfo.operatingSystemVersion
        self.osVersion = "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        self.physicalMemory = ProcessInfo.processInfo.physicalMemory

        var tb = mach_timebase_info_data_t()
        if mach_timebase_info(&tb) == KERN_SUCCESS, tb.denom > 0 {
            self.timebaseNumer = UInt64(tb.numer)
            self.timebaseDenom = UInt64(tb.denom)
        } else {
            self.timebaseNumer = 1
            self.timebaseDenom = 1
        }
    }

    /// Clears all delta baselines so the next sample initializes cleanly without stale spikes.
    public func resetDeltas() {
        lock.withLock {
            prevCoreTicks = nil
            prevNetCounters = nil
            prevNetNs = nil
            prevProcTicks = nil
            prevProcNs = nil
        }
    }

    /// Collects a full system snapshot using Mach, BSD, and IOKit APIs with zero subprocesses.
    public func sample(sort: ProcessSortKey = .cpu, topCount: Int = 8) -> MacSystemSnapshot {
        let nowNs = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
        let limit = min(max(topCount, 0), 8)

        // Gather raw OS metrics outside the lock.
        let uptimeSec = max(0, Int(ProcessInfo.processInfo.systemUptime.rounded(.down)))
        let load = Self.readLoadAverage()
        let thermal = Self.readThermalState()
        let rawCores = Self.readCoreTicks()
        let mem = Self.readMemory(totalBytes: physicalMemory)
        let disk = Self.readDisk()
        let rawNet = Self.readNetworkCounters()
        let battery = Self.readBattery()
        let rawProcs = limit > 0 ? Self.readRawProcesses() : []

        let coreCount = max(1, rawCores.count)
        let maxProcCPU = Double(coreCount) * 100.0
        let tbNumer = Double(timebaseNumer)
        let tbDenom = Double(timebaseDenom)

        // Compute deltas under a brief lock.
        let (cpu, net, rankedProcs): (CPUMetrics, NetworkMetrics, [(pid: Int32, cpu: Double, memBytes: UInt64)]) = lock.withLock {
            let cpuMetrics = Self.computeCPU(current: rawCores, previous: prevCoreTicks)
            prevCoreTicks = rawCores

            let netMetrics: NetworkMetrics
            if let prevNet = prevNetCounters, let prevNs = prevNetNs, nowNs > prevNs {
                let elapsedSec = Double(nowNs - prevNs) / 1_000_000_000.0
                if elapsedSec > 0 {
                    netMetrics = NetworkMetrics(
                        rxBps: Self.safeRate(cur: rawNet.enRx, prev: prevNet.enRx, elapsedSec: elapsedSec),
                        txBps: Self.safeRate(cur: rawNet.enTx, prev: prevNet.enTx, elapsedSec: elapsedSec),
                        tsRxBps: Self.safeRate(cur: rawNet.tsRx, prev: prevNet.tsRx, elapsedSec: elapsedSec),
                        tsTxBps: Self.safeRate(cur: rawNet.tsTx, prev: prevNet.tsTx, elapsedSec: elapsedSec)
                    )
                } else {
                    netMetrics = NetworkMetrics(rxBps: 0, txBps: 0, tsRxBps: 0, tsTxBps: 0)
                }
            } else {
                netMetrics = NetworkMetrics(rxBps: 0, txBps: 0, tsRxBps: 0, tsTxBps: 0)
            }
            prevNetCounters = rawNet
            prevNetNs = nowNs

            var ranked: [(pid: Int32, cpu: Double, memBytes: UInt64)] = []
            if limit > 0 {
                let hasPrev = prevProcTicks != nil && prevProcNs != nil && nowNs > (prevProcNs ?? 0)
                let elapsedNs = hasPrev ? Double(nowNs - (prevProcNs ?? nowNs)) : 0
                let prevMap = prevProcTicks
                var nextMap = [Int32: UInt64](minimumCapacity: rawProcs.count)
                ranked.reserveCapacity(rawProcs.count)

                for p in rawProcs {
                    if nextMap[p.pid] != nil { continue }
                    nextMap[p.pid] = p.cpuTicks
                    var pct = 0.0
                    if hasPrev, elapsedNs > 0, let prevTicks = prevMap?[p.pid], p.cpuTicks >= prevTicks {
                        let deltaTicks = Double(p.cpuTicks - prevTicks)
                        let deltaCPUns = (deltaTicks * tbNumer) / tbDenom
                        pct = Self.clamp((deltaCPUns / elapsedNs) * 100.0, min: 0.0, max: maxProcCPU)
                    }
                    ranked.append((pid: p.pid, cpu: pct, memBytes: p.memBytes))
                }
                prevProcTicks = nextMap
                prevProcNs = nowNs
            } else {
                prevProcTicks = nil
                prevProcNs = nil
            }

            return (cpuMetrics, netMetrics, ranked)
        }

        // Sort and resolve process names outside the lock for only the top entries.
        let topEntries: [ProcessEntry]
        if limit > 0, !rankedProcs.isEmpty {
            let sorted: [(pid: Int32, cpu: Double, memBytes: UInt64)]
            switch sort {
            case .cpu:
                sorted = rankedProcs.sorted { a, b in
                    if a.cpu != b.cpu { return a.cpu > b.cpu }
                    if a.memBytes != b.memBytes { return a.memBytes > b.memBytes }
                    return a.pid < b.pid
                }
            case .mem:
                sorted = rankedProcs.sorted { a, b in
                    if a.memBytes != b.memBytes { return a.memBytes > b.memBytes }
                    if a.cpu != b.cpu { return a.cpu > b.cpu }
                    return a.pid < b.pid
                }
            }
            topEntries = sorted.prefix(limit).map { item in
                ProcessEntry(
                    pid: item.pid,
                    name: Self.readProcessName(pid: item.pid),
                    cpu: item.cpu,
                    memBytes: item.memBytes
                )
            }
        } else {
            topEntries = []
        }

        return MacSystemSnapshot(
            ts: nowMs,
            hostname: hostname,
            osVersion: osVersion,
            uptimeSec: uptimeSec,
            load: load,
            thermal: thermal,
            cpu: cpu,
            mem: mem,
            disk: disk,
            net: net,
            battery: battery,
            procs: topEntries
        )
    }

    // MARK: - Helpers

    @inline(__always)
    private static func clamp(_ value: Double, min lo: Double, max hi: Double) -> Double {
        guard value.isFinite else { return lo }
        if value < lo { return lo }
        if value > hi { return hi }
        return value
    }

    @inline(__always)
    private static func safeRate(cur: UInt64, prev: UInt64, elapsedSec: Double) -> Double {
        guard elapsedSec > 0, elapsedSec.isFinite, cur >= prev else { return 0 }
        let rate = Double(cur - prev) / elapsedSec
        return (rate.isFinite && rate >= 0) ? rate : 0
    }

    private static func readLoadAverage() -> [Double] {
        var loads = [Double](repeating: 0, count: 3)
        let rc = getloadavg(&loads, 3)
        if rc <= 0 {
            return [0, 0, 0]
        }
        return loads.map { ($0.isFinite && $0 >= 0) ? $0 : 0 }
    }

    private static func readThermalState() -> String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "nominal"
        }
    }

    private static func readCoreTicks() -> [CoreTicks] {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let kr = host_processor_info(
            host,
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )
        guard kr == KERN_SUCCESS, let info = cpuInfo else {
            return []
        }
        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        let cpuCount = Int(numCPUs)
        let stride = Int(CPU_STATE_MAX)
        guard Int(numCPUInfo) >= cpuCount * stride else {
            return []
        }

        var result = [CoreTicks]()
        result.reserveCapacity(cpuCount)
        for i in 0..<cpuCount {
            let base = i * stride
            let user = UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])
            let system = UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])
            let idle = UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])
            let nice = UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])
            result.append(CoreTicks(user: user, system: system, idle: idle, nice: nice))
        }
        return result
    }

    private static func computeCPU(current: [CoreTicks], previous: [CoreTicks]?) -> CPUMetrics {
        guard let prev = previous, prev.count == current.count, !current.isEmpty else {
            return CPUMetrics(
                total: 0,
                user: 0,
                sys: 0,
                cores: [Double](repeating: 0, count: current.count)
            )
        }

        var totalUser: UInt64 = 0
        var totalSys: UInt64 = 0
        var totalIdle: UInt64 = 0
        var corePcts = [Double]()
        corePcts.reserveCapacity(current.count)

        for i in 0..<current.count {
            let dUser = UInt64(current[i].user &- prev[i].user)
            let dNice = UInt64(current[i].nice &- prev[i].nice)
            let dSys = UInt64(current[i].system &- prev[i].system)
            let dIdle = UInt64(current[i].idle &- prev[i].idle)

            let userCombined = dUser + dNice
            let coreTotal = userCombined + dSys + dIdle
            if coreTotal > 0 {
                let pct = Double(userCombined + dSys) / Double(coreTotal) * 100.0
                corePcts.append(clamp(pct, min: 0, max: 100))
            } else {
                corePcts.append(0)
            }

            totalUser += userCombined
            totalSys += dSys
            totalIdle += dIdle
        }

        let grandTotal = totalUser + totalSys + totalIdle
        guard grandTotal > 0 else {
            return CPUMetrics(total: 0, user: 0, sys: 0, cores: corePcts)
        }

        let userPct = clamp(Double(totalUser) / Double(grandTotal) * 100.0, min: 0, max: 100)
        let sysPct = clamp(Double(totalSys) / Double(grandTotal) * 100.0, min: 0, max: 100)
        let totalPct = clamp(Double(totalUser + totalSys) / Double(grandTotal) * 100.0, min: 0, max: 100)

        return CPUMetrics(total: totalPct, user: userPct, sys: sysPct, cores: corePcts)
    }

    private static func readMemory(totalBytes: UInt64) -> MemoryMetrics {
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }

        var pageSize: vm_size_t = 0
        if host_page_size(host, &pageSize) != KERN_SUCCESS || pageSize == 0 {
            pageSize = 4096
        }
        let ps = UInt64(pageSize)

        var vmStats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride
        )
        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(host, HOST_VM_INFO64, intPtr, &count)
            }
        }

        var active: UInt64 = 0
        var wired: UInt64 = 0
        var compressed: UInt64 = 0
        var free: UInt64 = 0
        if kr == KERN_SUCCESS {
            active = UInt64(vmStats.active_count) &* ps
            wired = UInt64(vmStats.wire_count) &* ps
            compressed = UInt64(vmStats.compressor_page_count) &* ps
            free = UInt64(vmStats.free_count) &* ps
        }

        let (sumAW, ov1) = active.addingReportingOverflow(wired)
        let (sumAll, ov2) = sumAW.addingReportingOverflow(compressed)
        let used = (ov1 || ov2) ? totalBytes : min(totalBytes, sumAll)

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.stride
        var swapUsed: UInt64 = 0
        var swapTotal: UInt64 = 0
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            swapUsed = swap.xsu_used
            swapTotal = swap.xsu_total
        }

        return MemoryMetrics(
            total: totalBytes,
            used: used,
            active: active,
            wired: wired,
            compressed: compressed,
            free: free,
            swapUsed: swapUsed,
            swapTotal: swapTotal
        )
    }

    private static func readDisk() -> DiskMetrics {
        var st = statfs()
        guard statfs("/", &st) == 0 else {
            return DiskMetrics(total: 0, free: 0)
        }
        let bsize = UInt64(st.f_bsize)
        let total = st.f_blocks &* bsize
        let avail = st.f_bavail &* bsize
        return DiskMetrics(total: total, free: min(total, avail))
    }

    private static func readNetworkCounters() -> NetCounters {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else {
            return NetCounters(enRx: 0, enTx: 0, tsRx: 0, tsTx: 0)
        }
        defer { freeifaddrs(first) }

        var enRx: UInt64 = 0
        var enTx: UInt64 = 0
        var tsRx: UInt64 = 0
        var tsTx: UInt64 = 0

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            defer { cursor = current.pointee.ifa_next }
            guard let addr = current.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_LINK),
                  let rawData = current.pointee.ifa_data,
                  let namePtr = current.pointee.ifa_name else {
                continue
            }

            let name = String(cString: namePtr)
            let isEn = name.hasPrefix("en")
            let isUtun = name.hasPrefix("utun")
            guard isEn || isUtun else { continue }

            let data = rawData.assumingMemoryBound(to: if_data.self).pointee
            let rx = UInt64(data.ifi_ibytes)
            let tx = UInt64(data.ifi_obytes)
            if isEn {
                enRx &+= rx
                enTx &+= tx
            } else if isUtun {
                tsRx &+= rx
                tsTx &+= tx
            }
        }

        return NetCounters(enRx: enRx, enTx: enTx, tsRx: tsRx, tsTx: tsTx)
    }

    private static func readBattery() -> BatteryMetrics {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return BatteryMetrics(present: false, percent: nil, charging: false, minutesLeft: nil)
        }

        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  let type = desc[kIOPSTypeKey] as? String,
                  type == kIOPSInternalBatteryType else {
                continue
            }

            var percent: Int?
            if let cur = desc[kIOPSCurrentCapacityKey] as? Int,
               let maxCap = desc[kIOPSMaxCapacityKey] as? Int,
               maxCap > 0 {
                let raw = (Double(cur) / Double(maxCap) * 100.0).rounded()
                percent = Int(clamp(raw, min: 0, max: 100))
            }

            let isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
            let timeKey = isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            var minutesLeft: Int?
            if let rawMin = desc[timeKey] as? Int, rawMin > 0, rawMin < 10_000 {
                minutesLeft = rawMin
            }

            return BatteryMetrics(
                present: true,
                percent: percent,
                charging: isCharging,
                minutesLeft: minutesLeft
            )
        }

        return BatteryMetrics(present: false, percent: nil, charging: false, minutesLeft: nil)
    }

    private static func readRawProcesses() -> [RawProcSample] {
        let estimatedBytes = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard estimatedBytes > 0 else { return [] }

        let pidStride = Int32(MemoryLayout<pid_t>.stride)
        let capacity = Int((estimatedBytes / pidStride) + 64)
        var pids = [pid_t](repeating: 0, count: capacity)
        let byteCapacity = Int32(capacity * MemoryLayout<pid_t>.stride)

        let bytesFilled = pids.withUnsafeMutableBytes { rawBuf -> Int32 in
            guard let base = rawBuf.baseAddress else { return 0 }
            return proc_listpids(UInt32(PROC_ALL_PIDS), 0, base, byteCapacity)
        }
        guard bytesFilled > 0 else { return [] }

        let count = Int(bytesFilled / pidStride)
        var samples = [RawProcSample]()
        samples.reserveCapacity(count)

        let infoSize = Int32(MemoryLayout<proc_taskinfo>.stride)
        for i in 0..<count {
            let pid = pids[i]
            if pid <= 0 { continue }

            var taskInfo = proc_taskinfo()
            let rc = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, infoSize)
            if rc != infoSize {
                // Skip EPERM or exited processes silently.
                continue
            }

            let totalTicks = taskInfo.pti_total_user &+ taskInfo.pti_total_system
            samples.append(RawProcSample(pid: pid, cpuTicks: totalTicks, memBytes: taskInfo.pti_resident_size))
        }
        return samples
    }

    private static func readProcessName(pid: Int32) -> String {
        var nameBuf = [CChar](repeating: 0, count: Int(MAXCOMLEN) * 2 + 1)
        let len = proc_name(pid, &nameBuf, UInt32(nameBuf.count))
        if len > 0 {
            let bytes = nameBuf[0..<Int(len)].map { UInt8(bitPattern: $0) }
            let name = String(decoding: bytes, as: UTF8.self)
            if !name.isEmpty { return name }
        }
        return "pid-\(pid)"
    }
}
