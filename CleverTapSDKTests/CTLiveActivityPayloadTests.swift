//
//  CTLiveActivityPayloadTests.swift
//  CleverTapSDKTests
//
//  Copyright © 2026 CleverTap. All rights reserved.
//

#if canImport(ActivityKit) && os(iOS)
import XCTest
import ActivityKit
@testable import CleverTapSDK

/// Stand-in for an app's `ActivityAttributes`. The SDK only reads it through Codable, so no
/// running activity is needed.
@available(iOS 16.2, *)
private struct TestOrderAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var status: String
        var wzrk_milestoneId: String?
        var wzrk_pid: String?
    }

    struct Wzrk: Codable, Hashable {
        var wzrk_activityId: String?
        var wzrk_activityType: Int?
        var wzrk_id: String?
        var wzrk_acct_id: String?
        var wzrk_milestoneId: String?
        var wzrk_rnv: Bool?

        enum CodingKeys: String, CodingKey {
            case wzrk_activityId, wzrk_activityType, wzrk_id, wzrk_acct_id, wzrk_milestoneId
            case wzrk_rnv = "W$rnv"
        }
    }

    var orderId: String
    var wzrk: Wzrk?
}

/// Locks in the messages the SDK sends for Live Activities today, so broadcast (channel) support
/// can be added without changing the token flow by accident.
@available(iOS 16.2, *)
final class CTLiveActivityPayloadTests: XCTestCase {

    private let wzrk: [String: Any] = [
        "wzrk_activityId": "order-123",
        "wzrk_activityType": 0,
        "wzrk_id": "1784798893_20260916"
    ]

    // MARK: - Token messages

    func testPushToStartRegisterPayload() {
        let payload = CTLiveActivityManager.pushToStartRegisterPayload(tokenHex: "a1f3c21")
        XCTAssertEqual(payload as NSDictionary,
                       ["id": "a1f3c21", "type": "pts", "action": "register"] as NSDictionary)
    }

    func testActivityTokenRegisterPayloadCarriesActivityIds() {
        let payload = CTLiveActivityManager.activityTokenRegisterPayload(tokenHex: "c07e9ab",
                                                                         liveActivityId: "LA-1",
                                                                         wzrk: wzrk)
        XCTAssertEqual(payload as NSDictionary, [
            "id": "c07e9ab",
            "type": "la",
            "action": "register",
            "liveActivityId": "LA-1",
            "activityId": "order-123",
            "activityType": 0
        ] as NSDictionary)
    }

    func testActivityTokenRegisterPayloadWithoutActivityIds() {
        let payload = CTLiveActivityManager.activityTokenRegisterPayload(tokenHex: "c07e9ab",
                                                                         liveActivityId: "LA-1",
                                                                         wzrk: [:])
        XCTAssertEqual(payload as NSDictionary, [
            "id": "c07e9ab",
            "type": "la",
            "action": "register",
            "liveActivityId": "LA-1"
        ] as NSDictionary)
    }

    func testActivityTokenUnregisterPayloadHasNoToken() {
        let payload = CTLiveActivityManager.activityTokenUnregisterPayload(liveActivityId: "LA-1", wzrk: wzrk)
        XCTAssertEqual(payload as NSDictionary, [
            "type": "la",
            "action": "unregister",
            "liveActivityId": "LA-1",
            "activityId": "order-123",
            "activityType": 0
        ] as NSDictionary)
        XCTAssertNil(payload["id"])
    }

    // MARK: - Lifecycle event data

    func testLifecycleEventDataAddsStateAndKeepsWzrk() {
        let data = CTLiveActivityManager.lifecycleEventData(state: "Started", wzrk: wzrk)
        XCTAssertEqual(data["state"] as? String, "Started")
        XCTAssertEqual(data["wzrk_activityId"] as? String, "order-123")
        XCTAssertEqual(data["wzrk_id"] as? String, "1784798893_20260916")
        XCTAssertEqual(data.count, wzrk.count + 1)
    }

    // MARK: - wzrk building

    func testBuildWzrkReadsNestedAttributesAndContentState() {
        let attributes = TestOrderAttributes(orderId: "123456", wzrk: .init(
            wzrk_activityId: "order-123", wzrk_activityType: 0, wzrk_id: "1784798893_20260916",
            wzrk_acct_id: "TEST-ACCT", wzrk_rnv: true))
        let state = TestOrderAttributes.ContentState(status: "Preparing",
                                                     wzrk_milestoneId: "order_preparing",
                                                     wzrk_pid: "1784798893_1789548802")

        let result = CTLiveActivityManager.buildWzrk(attributes: attributes, contentState: state)

        XCTAssertEqual(result["wzrk_activityId"] as? String, "order-123")
        XCTAssertEqual(result["wzrk_activityType"] as? Int, 0)
        XCTAssertEqual(result["wzrk_id"] as? String, "1784798893_20260916")
        XCTAssertEqual(result["wzrk_acct_id"] as? String, "TEST-ACCT")
        XCTAssertEqual(result["wzrk_milestoneId"] as? String, "order_preparing")
        XCTAssertEqual(result["wzrk_pid"] as? String, "1784798893_1789548802")
        // The backend's "W$rnv" key is renamed to the wzrk_ form.
        XCTAssertEqual(result["wzrk_rnv"] as? Bool, true)
        XCTAssertNil(result["W$rnv"])
        // App fields that are not campaign fields are never copied.
        XCTAssertNil(result["status"])
        XCTAssertNil(result["orderId"])
    }

    func testBuildWzrkContentStateWinsOverAttributes() {
        let attributes = TestOrderAttributes(orderId: "123456", wzrk: .init(
            wzrk_activityId: "order-123", wzrk_milestoneId: "order_placed"))
        let state = TestOrderAttributes.ContentState(status: "On the way",
                                                     wzrk_milestoneId: "order_on_the_way")

        let result = CTLiveActivityManager.buildWzrk(attributes: attributes, contentState: state)

        XCTAssertEqual(result["wzrk_milestoneId"] as? String, "order_on_the_way")
        XCTAssertEqual(result["wzrk_activityId"] as? String, "order-123")
    }

    func testNormalizeWzrkKeysKeepsAnExistingWzrkKey() {
        let result = CTLiveActivityManager.normalizeWzrkKeys(["W$rnv": false, "wzrk_rnv": true, "W$pn": "x"])
        XCTAssertEqual(result["wzrk_rnv"] as? Bool, true)
        XCTAssertEqual(result["wzrk_pn"] as? String, "x")
        XCTAssertNil(result["W$rnv"])
        XCTAssertNil(result["W$pn"])
    }
}
#endif
