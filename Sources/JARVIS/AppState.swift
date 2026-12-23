import Combine
import JARVISCore
import JARVISServices

@MainActor
final class AppState: ObservableObject {
    @Published var selectedDestination: NavigationDestination = .home
    // Session-scoped: reopening the main window must not replay the intro.
    @Published var hasPresentedLaunch = false
    @Published private(set) var systemMetrics: SystemMetrics?
    @Published private(set) var systemMetricsError: String?

    private let metricsService: any SystemMetricsProviding
    private let logger = JARVISLogger(category: .application)

    init(metricsService: any SystemMetricsProviding = SystemMetricsService()) {
        self.metricsService = metricsService
    }

    func monitorSystemMetrics() async {
        while !Task.isCancelled {
            await refreshSystemMetrics()

            do {
                try await Task.sleep(for: .seconds(5))
            } catch is CancellationError {
                return
            } catch {
                logger.error("System metrics monitor stopped: \(error.localizedDescription)")
                return
            }
        }
    }

    func refreshSystemMetrics() async {
        do {
            let metrics = try await metricsService.snapshot()
            try Task.checkCancellation()
            if systemMetrics != metrics { systemMetrics = metrics }
            if systemMetricsError != nil { systemMetricsError = nil }
        } catch is CancellationError {
            return
        } catch {
            if systemMetrics != nil { systemMetrics = nil }
            let message = error.localizedDescription
            if systemMetricsError != message { systemMetricsError = message }
            logger.error("System metrics refresh failed: \(message)")
        }
    }
}
