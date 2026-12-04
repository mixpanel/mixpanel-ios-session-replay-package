//
//  RemoteMaskingRulesTests.swift
//  MixpanelSessionReplayTests
//
//  Copyright © 2026 Mixpanel. All rights reserved.
//

import SwiftUI
import UIKit
import XCTest

@testable import MixpanelSessionReplay

final class RemoteMaskingRulesTests: XCTestCase {

    private var manager: SensitiveViewManager!
    private var window: UIView!

    override func setUp() {
        super.setUp()
        SensitiveViewManager.reset()
        manager = SensitiveViewManager.shared
        manager.wireframeCollectionEnabled = true
        manager.maskAllText = false
        manager.maskAllImages = false
        manager.maskAllWebViews = false
        manager.maskAllMapViews = false
        window = UIView(frame: CGRect(x: 0, y: 0, width: 500, height: 800))
    }

    override func tearDown() {
        SensitiveViewManager.reset()
        window = nil
        super.tearDown()
    }

    private func rule(_ pattern: String, enabled: Bool = true) -> MaskingRule {
        MaskingRule(id: UUID().uuidString, pattern: pattern, enabled: enabled)
    }

    private func makeLabel(identifier: String?, frame: CGRect = CGRect(x: 10, y: 20, width: 200, height: 30))
        -> UILabel
    {
        let label = UILabel(frame: frame)
        label.text = "Card 4111"
        label.accessibilityIdentifier = identifier
        return label
    }

    private func collect(_ views: [UIView]) -> (frames: [HashableRect: MaskDecision], wireframes: [WireframeElement]) {
        let root = UIView(frame: window.bounds)
        for view in views { root.addSubview(view) }
        window.addSubview(root)
        return manager.walkHierarchy(in: root, window: window)
    }

    // MARK: - Masking

    func test_noRules_doesNotMaskIdentifiedView() {
        let result = collect([makeLabel(identifier: "card_number")])
        XCTAssertTrue(result.frames.isEmpty)
    }

    func test_exactRule_masksMatchingAccessibilityIdentifier() {
        manager.remoteMaskingRules = [rule("card_number")]
        let result = collect([makeLabel(identifier: "card_number")])
        XCTAssertEqual(result.frames.count, 1)
        XCTAssertEqual(result.frames.values.first, .mask)
    }

    func test_wildcardRule_masksMatchingViewsOnly() {
        manager.remoteMaskingRules = [rule("card_*")]
        let matching = makeLabel(identifier: "card_expiry", frame: CGRect(x: 0, y: 0, width: 100, height: 20))
        let other = makeLabel(identifier: "title", frame: CGRect(x: 0, y: 40, width: 100, height: 20))
        let result = collect([matching, other])
        XCTAssertEqual(result.frames.count, 1)
        XCTAssertEqual(result.frames.keys.first?.cgRect, CGRect(x: 0, y: 0, width: 100, height: 20))
    }

    func test_disabledRule_doesNotMask() {
        manager.remoteMaskingRules = [rule("card_number", enabled: false)]
        let result = collect([makeLabel(identifier: "card_number")])
        XCTAssertTrue(result.frames.isEmpty)
    }

    func test_viewWithoutIdentifier_isNotMasked() {
        manager.remoteMaskingRules = [rule("*")]
        let result = collect([makeLabel(identifier: nil)])
        XCTAssertTrue(result.frames.isEmpty)
    }

    func test_mpIdentifier_masksAndTakesPrecedenceOverAccessibilityIdentifier() {
        manager.remoteMaskingRules = [rule("secret_*")]
        let label = makeLabel(identifier: "harmless")
        label.mpIdentifier = "secret_note"
        let result = collect([label])
        XCTAssertEqual(result.frames.count, 1)
    }

    func test_remoteRule_overridesDeveloperUnmaskOnTheSameView() {
        manager.remoteMaskingRules = [rule("card_number")]
        let label = makeLabel(identifier: "card_number")
        label.mpReplaySensitive = false
        let result = collect([label])
        XCTAssertEqual(result.frames.values.first, .mask)
    }

    func test_remoteRule_masksInsideDeveloperUnmaskedContainer() {
        manager.remoteMaskingRules = [rule("card_number")]
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        container.mpReplaySensitive = false
        let label = makeLabel(identifier: "card_number", frame: CGRect(x: 10, y: 10, width: 100, height: 20))
        container.addSubview(label)
        let result = collect([container])
        XCTAssertEqual(
            result.frames[HashableRect(CGRect(x: 10, y: 10, width: 100, height: 20))], .mask)
    }

    func test_developerMask_staysWhenNoRuleMatches() {
        manager.remoteMaskingRules = [rule("unrelated")]
        let label = makeLabel(identifier: "card_number")
        label.mpReplaySensitive = true
        let result = collect([label])
        XCTAssertEqual(result.frames.values.first, .mask)
    }

    // MARK: - Wireframe identifiers

    func test_wireframeElement_carriesAccessibilityIdentifier() {
        let result = collect([makeLabel(identifier: "welcome_title")])
        XCTAssertEqual(result.wireframes.first?.id, "welcome_title")
    }

    func test_wireframeElement_withoutIdentifier_hasNoId() {
        let result = collect([makeLabel(identifier: nil)])
        XCTAssertNil(result.wireframes.first?.id)
    }

    func test_maskedElement_keepsIdentifierButDropsText() {
        manager.remoteMaskingRules = [rule("card_number")]
        let result = collect([makeLabel(identifier: "card_number")])
        XCTAssertEqual(result.wireframes.first?.id, "card_number")
        XCTAssertNil(result.wireframes.first?.text)
    }

    func test_longIdentifier_isCappedOnTheWire() {
        let long = String(repeating: "x", count: MPIdentifier.maxLength + 20)
        let result = collect([makeLabel(identifier: long)])
        XCTAssertEqual(result.wireframes.first?.id?.count, MPIdentifier.maxLength)
    }

    // MARK: - SwiftUI marker

    private func hostSwiftUI<Content: View>(_ content: Content) -> UIView {
        let hostWindow = UIWindow(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        let host = UIHostingController(rootView: content)
        hostWindow.rootViewController = host
        hostWindow.makeKeyAndVisible()
        host.view.frame = hostWindow.bounds
        for _ in 0..<10 {
            host.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        retainedWindows.append(hostWindow)
        return hostWindow
    }

    private var retainedWindows: [UIWindow] = []

    func test_swiftUIMarker_withMatchingRule_masksTheContentBounds() {
        manager.remoteMaskingRules = [rule("card_number")]
        let hostWindow = hostSwiftUI(Text("4111 1111").mpIdentifier("card_number"))
        let result = manager.walkHierarchy(in: hostWindow, window: hostWindow)
        XCTAssertFalse(result.frames.isEmpty)
        XCTAssertTrue(result.frames.values.contains(.mask))
    }

    func test_swiftUIMarker_withoutRule_doesNotMask() {
        let hostWindow = hostSwiftUI(Text("4111 1111").mpIdentifier("card_number"))
        let result = manager.walkHierarchy(in: hostWindow, window: hostWindow)
        XCTAssertFalse(result.frames.values.contains(.mask))
    }

    func test_swiftUIMarker_identifierReachesTheWireframeElement() {
        let hostWindow = hostSwiftUI(
            Button("Continue") {}.mpIdentifier("continue_button"))
        let result = manager.walkHierarchy(in: hostWindow, window: hostWindow)
        XCTAssertTrue(
            result.wireframes.contains { $0.id == "continue_button" },
            "wireframe elements: \(result.wireframes)")
    }

    func test_swiftUIMarker_attachedToAnElement_addsNoGroup() {
        let hostWindow = hostSwiftUI(
            Button("Continue") {}.mpIdentifier("continue_button"))
        let result = manager.walkHierarchy(in: hostWindow, window: hostWindow)
        XCTAssertFalse(
            result.wireframes.contains { $0.role == .group },
            "wireframe elements: \(result.wireframes)")
    }

    func test_swiftUIMarker_onPaddedContainer_becomesGroupElement() {
        let hostWindow = hostSwiftUI(
            HStack {
                Text("Email")
                Spacer()
                Text("someone@example.com")
            }
            .padding(24)
            .mpIdentifier("account_email"))
        let result = manager.walkHierarchy(in: hostWindow, window: hostWindow)

        let groups = result.wireframes.filter { $0.id == "account_email" }
        XCTAssertEqual(groups.count, 1, "wireframe elements: \(result.wireframes)")
        XCTAssertEqual(groups.first?.role, .group)
        XCTAssertNil(groups.first?.text)
        XCTAssertGreaterThan(groups.first?.w ?? 0, 0)
        // The texts inside keep their own elements; the group only adds the name.
        XCTAssertGreaterThanOrEqual(result.wireframes.filter { $0.role == .text }.count, 2)
    }

    func test_swiftUIMarker_onScreenRoot_becomesGroupElement() {
        let hostWindow = hostSwiftUI(
            VStack {
                Text("Title")
                Text("Body")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .mpIdentifier("screen_home"))
        let result = manager.walkHierarchy(in: hostWindow, window: hostWindow)
        let screen = result.wireframes.first { $0.id == "screen_home" }
        XCTAssertEqual(screen?.role, .group, "wireframe elements: \(result.wireframes)")
        XCTAssertEqual(screen?.w, 320)
    }

    func test_swiftUIMarker_masksOverDeveloperUnmask() {
        manager.remoteMaskingRules = [rule("card_number")]
        let hostWindow = hostSwiftUI(
            Text("4111").mpReplaySensitive(false).mpIdentifier("card_number"))
        let result = manager.walkHierarchy(in: hostWindow, window: hostWindow)
        XCTAssertTrue(result.frames.values.contains(.mask))
    }
}
