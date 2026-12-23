import Foundation
import Network
import Testing
@testable import JARVISCore

@Test func remoteMessagesOnlyOpenWithTheirKeyAndChallenge() throws {
    let secret = try DevicePairing.newSecret(), challenge = try DevicePairing.challenge(), other = try DevicePairing.challenge()
    let request = RemoteRequest(deviceID: UUID(), action: .approve, target: UUID(), token: "t")
    let sealed = try RemoteCrypto.sealRequest(request, challenge: challenge, secret: secret)
    #expect(try RemoteCrypto.openRequest(sealed, challenge: challenge, secret: secret).token == "t")
    #expect(throws: (any Error).self) { try RemoteCrypto.openRequest(sealed, challenge: other, secret: secret) }
    #expect(throws: (any Error).self) { try RemoteCrypto.openRequest(sealed, challenge: challenge, secret: DevicePairing.newSecret()) }
    #expect(throws: (any Error).self) { try EverywhereProtocol.openRequest(sealed, challenge: challenge, secret: secret) }
    #expect(throws: (any Error).self) { try RemoteCrypto.openState(sealed, challenge: challenge, secret: secret) }
}

@Test func anOldYesCannotApproveANewStep() {
    var run = AgentRunState(request: "clean up", prompt: "")
    #expect(run.stepToken == nil)
    run.status = .needsApproval
    run.queue = [AgentStep(tool: .shell, arguments: ["command": "rm a"])]
    let first = run.stepToken
    #expect(first != nil && first == run.stepToken)
    run.queue = [AgentStep(tool: .shell, arguments: ["command": "rm b"])]
    #expect(run.stepToken != first)
    run.queue = [AgentStep(tool: .shell, arguments: ["command": "rm a"])]
    run.rounds += 1
    #expect(run.stepToken != first)
}

@Test func theFixedPortIsNotRandom() { #expect(NWEndpoint.Port(rawValue: RemoteWire.port) != nil) }
