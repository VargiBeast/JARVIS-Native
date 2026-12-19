import Darwin
import Foundation
import JARVISCore

public protocol SystemMetricsProviding: Sendable {
    func snapshot() async throws -> SystemMetrics
}

public enum SystemMetricsError: LocalizedError, Sendable {
    case cpuReadFailed(Int32)
    case memoryReadFailed(Int32)
    case invalidMemoryStatistics
    case networkReadFailed(Int32)
    case diskReadFailed(String)

    public var errorDescription: String? {
        switch self {
        case .cpuReadFailed(let result):
            "Unable to read CPU statistics (Mach error \(result))."
        case .memoryReadFailed(let result):
            "Unable to read memory statistics (Mach error \(result))."
        case .invalidMemoryStatistics:
            "Memory statistics are inconsistent with physical memory."
        case .networkReadFailed(let code):
            "Unable to read network statistics (errno \(code))."
        case .diskReadFailed(let reason):
            "Unable to read disk statistics: \(reason)"
        }
    }
}

public actor SystemMetricsService: SystemMetricsProviding {
    private let logger = JARVISLogger(category: .systemMetrics)
    private var previousCPUTicks: (used: UInt64, total: UInt64)?
    private var previousNetworkTotals: (received: UInt64, sent: UInt64, uptime: TimeInterval)?

    public init() {}

    public func snapshot() async throws -> SystemMetrics {
        try Task.checkCancellation()

        let cpuTicks = try readCPUTicks()
        let memory = try readMemoryUsage()
        let disk = try readDiskCapacity()
        let network = try readNetworkTotals()
        let uptime = ProcessInfo.processInfo.systemUptime

        let cpuUsage = previousCPUTicks.flatMap { previous -> Double? in
            let totalDelta = cpuTicks.total.subtractingReportingOverflow(previous.total)
            let usedDelta = cpuTicks.used.subtractingReportingOverflow(previous.used)
            guard !totalDelta.overflow, !usedDelta.overflow, totalDelta.partialValue > 0 else {
                return nil
            }
            return min(1, max(0, Double(usedDelta.partialValue) / Double(totalDelta.partialValue)))
        }

        let networkRates = previousNetworkTotals.flatMap { previous -> (received: Double, sent: Double)? in
            let elapsed = uptime - previous.uptime
            guard elapsed > 0,
                  network.received >= previous.received,
                  network.sent >= previous.sent else {
                return nil
            }
            return (
                Double(network.received - previous.received) / elapsed,
                Double(network.sent - previous.sent) / elapsed
            )
        }

        previousCPUTicks = cpuTicks
        previousNetworkTotals = (network.received, network.sent, uptime)
        logger.debug("Collected a native system metrics snapshot.")

        return SystemMetrics(
            sampledAt: Date(),
            cpuUsageFraction: cpuUsage,
            memoryUsedBytes: memory.used,
            memoryTotalBytes: memory.total,
            diskAvailableBytes: disk.available,
            diskTotalBytes: disk.total,
            networkReceivedBytesPerSecond: networkRates?.received,
            networkSentBytesPerSecond: networkRates?.sent
        )
    }

    private func readCPUTicks() throws -> (used: UInt64, total: UInt64) {
        var statistics = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size
        )
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            throw SystemMetricsError.cpuReadFailed(result)
        }

        let ticks = statistics.cpu_ticks
        let user = UInt64(ticks.0)
        let system = UInt64(ticks.1)
        let idle = UInt64(ticks.2)
        let nice = UInt64(ticks.3)
        return (user + system + nice, user + system + idle + nice)
    }

    private func readMemoryUsage() throws -> (used: UInt64, total: UInt64) {
        var statistics = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )
        let result = withUnsafeMutablePointer(to: &statistics) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            throw SystemMetricsError.memoryReadFailed(result)
        }

        let total = ProcessInfo.processInfo.physicalMemory
        var pageSize: vm_size_t = 0
        let pageSizeResult = host_page_size(mach_host_self(), &pageSize)
        guard pageSizeResult == KERN_SUCCESS else {
            throw SystemMetricsError.memoryReadFailed(pageSizeResult)
        }
        guard pageSize > 0 else {
            throw SystemMetricsError.invalidMemoryStatistics
        }
        // Exclude reclaimable inactive cache; count active, wired, and compressed pages.
        let activeAndWiredPages = UInt64(statistics.active_count)
            .addingReportingOverflow(UInt64(statistics.wire_count))
        let usedPages = activeAndWiredPages.partialValue
            .addingReportingOverflow(UInt64(statistics.compressor_page_count))
        guard !activeAndWiredPages.overflow, !usedPages.overflow else {
            throw SystemMetricsError.invalidMemoryStatistics
        }
        let usedBytes = usedPages.partialValue.multipliedReportingOverflow(by: UInt64(pageSize))
        guard !usedBytes.overflow, usedBytes.partialValue <= total else {
            throw SystemMetricsError.invalidMemoryStatistics
        }
        return (usedBytes.partialValue, total)
    }

    private func readDiskCapacity() throws -> (available: Int64?, total: Int64?) {
        do {
            let homeURL = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
            let values = try homeURL.resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeTotalCapacityKey
            ])
            let available = values.volumeAvailableCapacityForImportantUsage.flatMap {
                Int64(exactly: $0)
            }
            let total = values.volumeTotalCapacity.flatMap { Int64(exactly: $0) }
            return (available, total)
        } catch {
            throw SystemMetricsError.diskReadFailed(error.localizedDescription)
        }
    }

    private func readNetworkTotals() throws -> (received: UInt64, sent: UInt64) {
        var firstInterface: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&firstInterface) == 0 else {
            throw SystemMetricsError.networkReadFailed(errno)
        }
        guard let firstInterface else { return (0, 0) }
        defer { freeifaddrs(firstInterface) }

        var received: UInt64 = 0
        var sent: UInt64 = 0
        var currentInterface: UnsafeMutablePointer<ifaddrs>? = firstInterface

        while let interface = currentInterface?.pointee {
            currentInterface = interface.ifa_next
            guard let address = interface.ifa_addr,
                  Int32(address.pointee.sa_family) == AF_LINK,
                  interface.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  let data = interface.ifa_data else {
                continue
            }

            let statistics = data.assumingMemoryBound(to: if_data.self).pointee
            // Count physical links only, avoiding duplicate traffic on bridge/VPN interfaces.
            guard Int32(statistics.ifi_type) == IFT_ETHER else {
                continue
            }
            received += UInt64(statistics.ifi_ibytes)
            sent += UInt64(statistics.ifi_obytes)
        }

        return (received, sent)
    }
}
