import Combine
import JARVISCore
import JARVISServices

typealias AssistantState = JARVISCore.AssistantState

@MainActor
final class AppState: ObservableObject {
    @Published var selectedDestination: NavigationDestination = .home
    @Published var isLiveViewExpanded = false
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
            systemMetrics = metrics
            systemMetricsError = nil
        } catch is CancellationError {
            return
        } catch {
            systemMetrics = nil
            systemMetricsError = error.localizedDescription
            logger.error("System metrics refresh failed: \(error.localizedDescription)")
        }
    }
}
