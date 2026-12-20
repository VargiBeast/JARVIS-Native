import Foundation
import Testing
import JARVISCore
import JARVISServices

@Test func predictionComparisonDetectsSuccessAndFailure() {
    let engine = PredictionRecoveryEngine(maxRetries: 2)
    let stepID = UUID()
    let prediction = ActionPrediction(stepID: stepID, expectedEffects: [
        PredictedEffect(description: "Window opened")
    ])
    let successObs = ObservationRecord(stepID: stepID, notes: ["Window opened"])
    let success = engine.compare(prediction: prediction, observation: successObs)
    #expect(success.outcome == .success)

    let failObs = ObservationRecord(stepID: stepID, notes: ["Permission denied"])
    let failure = engine.compare(prediction: prediction, observation: failObs)
    #expect(failure.outcome == .failedAction || failure.outcome == .unexpectedResult)

    let decision = engine.decideRecovery(comparison: failure, retryCount: 0, actionWasConsequential: false)
    #expect(decision.shouldRetry || decision.shouldReplan)

    let blocked = engine.decideRecovery(comparison: failure, retryCount: 0, actionWasConsequential: true)
    #expect(blocked.requireUserConfirmation)
}

@Test func insufficientObservationDoesNotRetryBlindly() {
    let engine = PredictionRecoveryEngine()
    let prediction = ActionPrediction(stepID: UUID(), expectedEffects: [PredictedEffect(description: "Saved")])
    let empty = ObservationRecord(stepID: prediction.stepID, notes: [])
    let comparison = engine.compare(prediction: prediction, observation: empty)
    #expect(comparison.outcome == .insufficientObservation)
    let decision = engine.decideRecovery(comparison: comparison, retryCount: 0, actionWasConsequential: false)
    #expect(decision.shouldRetry == false)
}
