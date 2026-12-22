import Foundation
import XCTest
@testable import JARVISCore
@testable import JARVISServices

final class DynamicHUDTests: XCTestCase {
    func testSourceBindingAndIndependentLayouts() {
        let snapshot = PhoneBatterySnapshot(deviceID: UUID(), deviceName: "iPhone", percent: 41, charging: false).presentation()
        let facts = HUDSourceFact.collect([snapshot])
        let a = HUDDesign.decode(Data(#"{"title":"Battery","root":{"kind":"ring","ref":"s0.m0"}}"#.utf8), facts: facts, sourceBound: true)
        let b = HUDDesign.decode(Data(#"{"title":"Phone","root":{"kind":"table","refs":["s0.m0","s0.m1"]}}"#.utf8), facts: facts, sourceBound: true)
        XCTAssertNotNil(a)
        XCTAssertNotNil(b)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(facts.first(where: { $0.id == "s0.m0" })?.value, "41%")
        XCTAssertNil(HUDDesign.decode(Data(#"{"title":"Fake","root":{"kind":"metric","text":"100%"}}"#.utf8), facts: facts, sourceBound: true))
        XCTAssertNil(HUDDesign.decode(Data(#"{"title":"Fake","root":{"kind":"ring","ref":"s0.m99"}}"#.utf8), facts: facts, sourceBound: true))
        XCTAssertNil(HUDDesign.decode(Data(#"{"title":"Fake","root":{"kind":"text","ref":"s0.m0","action":"execute"}}"#.utf8), facts: facts, sourceBound: true))
    }
    func testProviderJSONModeIsExplicitAndNormalChatUnchanged() throws {
        let configuration = ModelConfiguration()
        let request = ModelRequest(configuration: configuration, messages: [.init(role: .user, content: "Design a panel")],
                                   options: .init(temperature: 0, numPredict: 128, numContext: 2048), outputFormat: .json)
        let body = try XCTUnwrap(OllamaProvider.makeChatRequest(request).httpBody)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(json["format"] as? String, "json")
        let standard = ModelRequest(configuration: configuration, messages: [], options: .init(temperature: 0, numPredict: 128, numContext: 2048))
        let normalBody = try XCTUnwrap(OllamaProvider.makeChatRequest(standard).httpBody)
        let normalJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: normalBody) as? [String: Any])
        XCTAssertNil(normalJSON["format"])
    }
    func testEnrollmentBindingAndRevocation() {
        let id = UUID()
        var enrollment = DeviceRegistration(name: "Waiting")
        XCTAssertEqual(DeviceRegistration.acceptedIndex(slot: enrollment.id, device: id, in: [enrollment]), 0)
        enrollment.deviceID = id
        XCTAssertNil(DeviceRegistration.acceptedIndex(slot: enrollment.id, device: UUID(), in: [enrollment]))
        XCTAssertNil(DeviceRegistration.acceptedIndex(slot: enrollment.id, device: id, in: []))
    }
}
