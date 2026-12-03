//
//  MaskingRulesDecodingTests.swift
//  MixpanelSessionReplayTests
//
//  Copyright © 2026 Mixpanel. All rights reserved.
//

import XCTest

@testable import MixpanelSessionReplay

final class MaskingRulesDecodingTests: XCTestCase {

    private func decodeSettings(_ json: String) throws -> SettingsResponse {
        try JSONDecoder().decode(SettingsResponse.self, from: Data(json.utf8))
    }

    func test_decodesMaskingRulesFromSdkConfig() throws {
        let settings = try decodeSettings(
            """
            {"sdk_config": {"config": {"record_sessions_percent": 50,
              "masking_rules": [{"id": "r1", "pattern": "card_*", "enabled": true},
                                {"id": "r2", "pattern": "ssn", "enabled": false}]}}}
            """)
        let config = try XCTUnwrap(settings.sdkConfig?.config)
        XCTAssertEqual(config.recordSessionsPercent, 50)
        XCTAssertEqual(
            config.maskingRules,
            [
                MaskingRule(id: "r1", pattern: "card_*", enabled: true),
                MaskingRule(id: "r2", pattern: "ssn", enabled: false),
            ])
    }

    func test_missingMaskingRules_decodesAsNil() throws {
        let settings = try decodeSettings(
            #"{"sdk_config": {"config": {"record_sessions_percent": 10}}}"#)
        XCTAssertNil(settings.sdkConfig?.config?.maskingRules)
    }

    func test_malformedRule_isSkippedWithoutLosingOthersOrTheRestOfTheConfig() throws {
        let settings = try decodeSettings(
            """
            {"sdk_config": {"config": {"record_sessions_percent": 25,
              "masking_rules": [{"id": "r1", "pattern": "card_*", "enabled": true},
                                {"id": "r2", "enabled": true},
                                "not a rule",
                                {"id": "r3", "pattern": "ssn", "enabled": true}]}}}
            """)
        let config = try XCTUnwrap(settings.sdkConfig?.config)
        XCTAssertEqual(config.recordSessionsPercent, 25)
        XCTAssertEqual(config.maskingRules?.map { $0.id }, ["r1", "r3"])
    }

    func test_maskingRulesOfTheWrongType_doNotBreakTheConfig() throws {
        let settings = try decodeSettings(
            #"{"sdk_config": {"config": {"record_sessions_percent": 40, "masking_rules": "oops"}}}"#)
        let config = try XCTUnwrap(settings.sdkConfig?.config)
        XCTAssertEqual(config.recordSessionsPercent, 40)
        XCTAssertNil(config.maskingRules)
    }

    func test_rulesSurviveTheCacheRoundTrip() throws {
        let original = SettingsResponse(
            sdkConfig: SDKConfigWrapper(
                config: SDKConfig(
                    recordSessionsPercent: 30, recordingEventTriggers: nil,
                    maskingRules: [MaskingRule(id: "r1", pattern: "card_*", enabled: true)]),
                error: nil),
            recording: .default)
        let data = try JSONEncoder().encode(original)
        let restored = try JSONDecoder().decode(SettingsResponse.self, from: data)
        XCTAssertEqual(restored.sdkConfig?.config?.maskingRules, original.sdkConfig?.config?.maskingRules)
        XCTAssertEqual(restored.sdkConfig?.config?.recordSessionsPercent, 30)
    }

    func test_wireframeJson_omitsIdWhenAbsent_andIncludesItWhenPresent() throws {
        let withoutId = WireframeElementJson(role: "text", text: "Hi", bounds: [1, 2, 3, 4], id: nil)
        let withId = WireframeElementJson(role: "text", text: "Hi", bounds: [1, 2, 3, 4], id: "welcome_title")
        let encoder = JSONEncoder()
        let withoutIdJson = String(decoding: try encoder.encode(withoutId), as: UTF8.self)
        let withIdJson = String(decoding: try encoder.encode(withId), as: UTF8.self)
        XCTAssertFalse(withoutIdJson.contains("\"id\""))
        XCTAssertTrue(withIdJson.contains("\"id\":\"welcome_title\""))
    }
}
