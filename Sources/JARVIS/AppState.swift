import Combine
import JARVISCore
import JARVISServices

typealias AssistantState = JARVISCore.AssistantState

@MainActor
final class AppState: ObservableObject {
    @Published var selectedDestination: NavigationDestination = .home
    @Published private(set) var assistantState: AssistantState = .idle
    @Published var backendStatus: BackendStatus = .notConfigured
    @Published var isLiveViewExpanded = false
    @Published var lastError: String?
    @Published private(set) var systemMetrics: SystemMetrics?
    @Published private(set) var systemMetricsError: String?

    private let metricsService: any SystemMetricsProviding
    private let logger = JARVISLogger(category: .application)

    init(metricsService: any SystemMetricsProviding = SystemMetricsService()) {
        self.metricsService = metricsService
    }

    func clearError() {
        lastError = nil
    }

    @discardableResult
    func transitionAssistantState(to nextState: AssistantState) -> Bool {
        guard assistantState.canTransition(to: nextState) else {
            logger.warning(
                "Rejected assistant state transition from \(assistantState.rawValue) to \(nextState.rawValue)."
            )
            return false
        }
        assistantState = nextState
        return true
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
