import Foundation
import JARVISCore

public struct PredictionRecoveryEngine: Sendable {
    public var maxRetries: Int

    public init(maxRetries: Int = 2) {
        self.maxRetries = maxRetries
    }

    public func compare(
        prediction: ActionPrediction,
        observation: ObservationRecord
    ) -> PredictionComparison {
        let expected = prediction.expectedEffects.map(\PredictedEffect.description)
        let observedNotes = observation.notes

        var matched: [String] = []
        var missing: [String] = []
        for effect in expected {
            if observedNotes.contains(where: { $0.localizedCaseInsensitiveContains(effect) || effect.localizedCaseInsensitiveContains($0) }) {
                matched.append(effect)
            } else {
                missing.append(effect)
            }
        }

        let unexpected = observedNotes.filter { note in
            !expected.contains(where: { $0.localizedCaseInsensitiveContains(note) || note.localizedCaseInsensitiveContains($0) })
        }

        let outcome: ObservationOutcome
        if observation.notes.isEmpty && observation.snapshot == nil {
            outcome = .insufficientObservation
        } else if missing.isEmpty && unexpected.isEmpty {
            outcome = .success
        } else if matched.isEmpty && !missing.isEmpty {
            outcome = .failedAction
        } else if !matched.isEmpty && (!missing.isEmpty || !unexpected.isEmpty) {
            outcome = .partialSuccess
        } else if !unexpected.isEmpty {
            outcome = .unexpectedResult
        } else {
            outcome = .uncertain
        }

        return PredictionComparison(
            predictionID: prediction.id,
            observationID: observation.id,
            outcome: outcome,
            matchedEffects: matched,
            missingEffects: missing,
            unexpectedEffects: unexpected
        )
    }

    public func decideRecovery(
        comparison: PredictionComparison,
        retryCount: Int,
        actionWasConsequential: Bool
    ) -> RecoveryDecision {
        switch comparison.outcome {
        case .success:
            return RecoveryDecision(
                comparisonID: comparison.id,
                shouldReplan: false,
                shouldRetry: false,
                retryCount: retryCount,
                maxRetries: maxRetries,
                requireUserConfirmation: false,
                reason: "Outcome matched prediction"
            )
        case .partialSuccess:
            return RecoveryDecision(
                comparisonID: comparison.id,
                shouldReplan: true,
                shouldRetry: false,
                retryCount: retryCount,
                maxRetries: maxRetries,
                requireUserConfirmation: actionWasConsequential,
                reason: "Partial success — replan remaining work"
            )
        case .failedAction, .unexpectedResult:
            let retry = retryCount < maxRetries && !actionWasConsequential
            return RecoveryDecision(
                comparisonID: comparison.id,
                shouldReplan: !retry,
                shouldRetry: retry,
                retryCount: retryCount,
                maxRetries: maxRetries,
                requireUserConfirmation: actionWasConsequential || retryCount >= maxRetries,
                reason: "Action did not match expectations"
            )
        case .insufficientObservation, .uncertain:
            return RecoveryDecision(
                comparisonID: comparison.id,
                shouldReplan: false,
                shouldRetry: false,
                retryCount: retryCount,
                maxRetries: maxRetries,
                requireUserConfirmation: true,
                reason: "Observation insufficient — do not blindly retry"
            )
        }
    }
}
