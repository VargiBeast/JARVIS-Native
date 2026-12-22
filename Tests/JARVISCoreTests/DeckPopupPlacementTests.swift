import Testing
@testable import JARVISCore

@Test func deckPopupPlacementKeepsRoomForCore() {
    let context = DeckPopupPlacement.fit(kind: .context, availableWidth: 1100)
    #expect(context.side == .leading)
    #expect(context.width <= 1100 - 44 - 240 - 18)
    let reply = DeckPopupPlacement.fit(kind: .reply, availableWidth: 1100)
    #expect(reply.side == .trailing)
    let narrowWorkspace = DeckPopupPlacement.fit(kind: .workspace, availableWidth: 760)
    #expect(narrowWorkspace.side == .below)
    #expect(narrowWorkspace.width <= 760 - 44)
    let wide = DeckPopupPlacement.fit(kind: .reply, availableWidth: 1600)
    #expect(wide.keepOppositeColumn)
}

@Test func deckAutoDismissNeverAppliesToApprovalsOrWorkspaces() {
    #expect(!DeckPopupKind.approval.automaticallyDismisses)
    #expect(!DeckPopupKind.workspace.automaticallyDismisses)
    #expect(DeckPopupKind.reply.automaticallyDismisses)
    #expect(DeckPopupKind.reply.readingSeconds(characterCount: 5) == 12)
    #expect(DeckPopupKind.reply.readingSeconds(characterCount: 100_000) == 45)
    #expect(DeckPopupKind.context.readingSeconds(characterCount: 100) == 45)
}
