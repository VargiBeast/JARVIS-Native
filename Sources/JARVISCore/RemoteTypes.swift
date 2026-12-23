import Foundation

/// What a paired iPhone or Apple Watch may ask the Mac to do.
public struct RemoteRequest: Codable, Equatable, Sendable {
    public enum Action: String, Codable, Sendable { case status, ask, start, stop, answer, approve, deny, stopAll }
    public var deviceID: UUID
    public var sentAt: Date
    public var action: Action
    public var text: String
    public var target: UUID?
    /// Names the exact step the user saw. A yes to anything else is refused.
    public var token: String?
    public init(deviceID: UUID, action: Action, text: String = "", target: UUID? = nil, token: String? = nil, sentAt: Date = .now) {
        self.deviceID = deviceID; self.sentAt = sentAt; self.action = action
        self.text = text; self.target = target; self.token = token
    }
}

public struct RemoteItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var status: String
    public var detail: String
    /// The step waiting for a yes, in plain words.
    public var step: String?
    public var token: String?
    public init(id: UUID, title: String, status: String, detail: String = "", step: String? = nil, token: String? = nil) {
        self.id = id; self.title = title; self.status = status; self.detail = detail; self.step = step; self.token = token
    }
    public var label: String {
        switch status {
        case "proposed": "Ready to start"
        case "running": "Working"
        case "waiting": "Waiting"
        case "needsApproval": "Needs your yes"
        case "asking": "Has a question"
        case "done": "Done"
        case "failed": "Stuck"
        default: "Stopped"
        }
    }
    public var needsUser: Bool { status == "needsApproval" || status == "asking" }
    public var isOpen: Bool { !["done", "failed", "stopped"].contains(status) }
}

public struct RemoteState: Codable, Equatable, Sendable {
    public var text: String
    public var items: [RemoteItem]
    public var canApprove: Bool
    public var stopped: Bool
    public init(text: String = "", items: [RemoteItem] = [], canApprove: Bool = false, stopped: Bool = false) {
        self.text = text; self.items = items; self.canApprove = canApprove; self.stopped = stopped
    }
}
