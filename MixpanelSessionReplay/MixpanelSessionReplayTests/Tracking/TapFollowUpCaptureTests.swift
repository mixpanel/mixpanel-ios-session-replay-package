//
//  TapFollowUpCaptureTests.swift
//  MixpanelSessionReplayTests
//
//  Copyright © 2026 Mixpanel. All rights reserved.
//

import QuartzCore
import UIKit
import XCTest

@testable import MixpanelSessionReplay

final class TapFollowUpCaptureTests: XCTestCase {

    private var followUp: TapFollowUpCapture!
    private var root: CALayer!
    private var captureRequests = 0

    override func setUp() {
        super.setUp()
        root = CALayer()
        root.bounds = CGRect(x: 0, y: 0, width: 390, height: 844)
        let content = CALayer()
        content.frame = root.bounds
        root.addSublayer(content)

        followUp = TapFollowUpCapture()
        followUp.delay = 0.1
        followUp.rootLayerProvider = { [unowned self] in self.root }
        followUp.requestCapture = { [unowned self] in
            self.captureRequests += 1
            // What the real capture path does after rendering.
            self.followUp.noteCaptured(rootLayer: self.root)
        }
    }

    override func tearDown() {
        followUp.cancelPending()
        followUp = nil
        root = nil
        super.tearDown()
    }

    private func spin(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    @discardableResult
    private func addPopup() -> CALayer {
        let popup = CALayer()
        popup.frame = CGRect(x: 40, y: 300, width: 310, height: 200)
        popup.backgroundColor = UIColor.white.cgColor
        root.addSublayer(popup)
        return popup
    }

    /// Runs settle checks until the follow-up stops waiting.
    @discardableResult
    private func settle() -> TapFollowUpCapture.Outcome {
        var outcome = followUp.check()
        while outcome == .waiting { outcome = followUp.check() }
        return outcome
    }

    // MARK: - Follow-up decision

    func testCapturesWhenScreenChangedSinceLastCapture() {
        followUp.noteCaptured(rootLayer: root)  // the tap's own frame
        addPopup()  // what the tap opened
        XCTAssertEqual(followUp.check(), .waiting, "first check only samples the screen")
        XCTAssertEqual(followUp.check(), .captured)
        XCTAssertEqual(captureRequests, 1)
    }

    func testSkipsWhenScreenUnchangedSinceLastCapture() {
        followUp.noteCaptured(rootLayer: root)
        XCTAssertEqual(settle(), .unchanged)
        XCTAssertEqual(captureRequests, 0)
    }

    func testCapturesWhenNothingCapturedYet() {
        XCTAssertEqual(settle(), .captured)
    }

    func testSecondFollowUpSkipsOnceFirstSavedTheScreen() {
        followUp.noteCaptured(rootLayer: root)
        addPopup()
        XCTAssertEqual(settle(), .captured)
        XCTAssertEqual(settle(), .unchanged, "the follow-up's own capture saved the new screen")
    }

    func testNoWindowDoesNothing() {
        followUp.rootLayerProvider = { nil }
        XCTAssertEqual(followUp.check(), .noWindow)
    }

    // MARK: - Settle check

    func testWaitsWhileScreenKeepsChanging() {
        followUp.noteCaptured(rootLayer: root)
        let popup = addPopup()
        for step in 1...4 {
            XCTAssertEqual(followUp.check(), .waiting, "step \(step)")
            popup.position.y -= 10  // a SwiftUI animation moves the layer every frame
        }
        XCTAssertEqual(followUp.check(), .waiting, "changed since the last check")
        XCTAssertEqual(followUp.check(), .captured, "unchanged across two checks")
        XCTAssertEqual(captureRequests, 1)
    }

    func testWaitsForFiniteCoreAnimationToEnd() {
        followUp.noteCaptured(rootLayer: root)
        let popup = addPopup()
        let slide = CABasicAnimation(keyPath: "position.y")
        slide.duration = 0.3
        popup.add(slide, forKey: "slide")

        XCTAssertEqual(followUp.check(), .waiting)
        XCTAssertEqual(followUp.check(), .waiting, "tree unchanged, but a UIKit animation is running")
        popup.removeAnimation(forKey: "slide")
        XCTAssertEqual(followUp.check(), .captured)
    }

    func testRepeatingAnimationDoesNotBlock() {
        let spinner = CALayer()
        let spin = CABasicAnimation(keyPath: "transform.rotation")
        spin.duration = 1
        spin.repeatCount = .infinity
        spinner.add(spin, forKey: "spin")
        root.addSublayer(spinner)
        followUp.noteCaptured(rootLayer: root)
        addPopup()
        XCTAssertEqual(settle(), .captured)
    }

    func testGivesUpWithoutCapturingWhenScreenNeverSettles() {
        followUp.maxSettleChecks = 3
        let popup = addPopup()
        var outcomes: [TapFollowUpCapture.Outcome] = []
        for _ in 0..<4 {
            popup.position.x += 1
            outcomes.append(followUp.check())
        }
        XCTAssertEqual(outcomes, [.waiting, .waiting, .waiting, .gaveUp])
        XCTAssertEqual(captureRequests, 0, "never captures a moving screen")
        XCTAssertFalse(followUp.isPending)
    }

    func testIsFiniteAnimation() {
        let finite = CABasicAnimation(keyPath: "opacity")
        finite.duration = 0.3
        XCTAssertTrue(TapFollowUpCapture.isFinite(finite))

        let repeating = CABasicAnimation(keyPath: "opacity")
        repeating.repeatCount = .greatestFiniteMagnitude
        XCTAssertFalse(TapFollowUpCapture.isFinite(repeating))

        let held = CABasicAnimation(keyPath: "opacity")
        held.isRemovedOnCompletion = false
        XCTAssertFalse(TapFollowUpCapture.isFinite(held))
    }

    // MARK: - Timing and debounce

    private func useShortTimings() {
        followUp.delay = 0.1
        followUp.settleInterval = 0.05
    }

    func testCapturesAfterDelayPlusOneSettleCheck() {
        useShortTimings()
        followUp.noteCaptured(rootLayer: root)
        followUp.schedule()
        addPopup()
        XCTAssertTrue(followUp.isPending)
        spin(0.07)
        XCTAssertEqual(captureRequests, 0, "not before the delay")
        spin(0.3)
        XCTAssertEqual(captureRequests, 1)
        XCTAssertFalse(followUp.isPending)
    }

    func testNewTapRestartsTheDelay() {
        useShortTimings()
        followUp.noteCaptured(rootLayer: root)
        addPopup()
        followUp.schedule()
        spin(0.06)
        followUp.schedule()  // second tap inside the window
        spin(0.06)
        XCTAssertEqual(captureRequests, 0, "first follow-up was cancelled")
        spin(0.3)
        XCTAssertEqual(captureRequests, 1, "only one follow-up, after the last tap")
    }

    func testTouchDownCancelsPendingFollowUp() {
        useShortTimings()
        followUp.noteCaptured(rootLayer: root)
        addPopup()
        followUp.schedule()
        followUp.cancelPending()  // next tap's touch began
        spin(0.3)
        XCTAssertEqual(captureRequests, 0)
    }

    func testTouchDownCancelsFollowUpWaitingToSettle() {
        useShortTimings()
        followUp.noteCaptured(rootLayer: root)
        addPopup()
        XCTAssertEqual(followUp.check(), .waiting)
        XCTAssertTrue(followUp.isPending)
        followUp.cancelPending()
        spin(0.2)
        XCTAssertEqual(captureRequests, 0)
    }

    func testResetCancelsAndForgetsLastScreen() {
        useShortTimings()
        followUp.noteCaptured(rootLayer: root)
        followUp.schedule()
        followUp.reset()
        spin(0.3)
        XCTAssertEqual(captureRequests, 0)
        XCTAssertNil(followUp.lastCapturedFingerprint)
    }

    // MARK: - Enable / disable

    func testDisabledDoesNothing() {
        useShortTimings()
        followUp.isEnabled = false
        followUp.noteCaptured(rootLayer: root)
        XCTAssertNil(followUp.lastCapturedFingerprint, "no fingerprinting while disabled")
        followUp.schedule()
        XCTAssertFalse(followUp.isPending)
        XCTAssertEqual(followUp.check(), .disabled)
        spin(0.3)
        XCTAssertEqual(captureRequests, 0)
    }

    func testDisablingCancelsPendingFollowUp() {
        useShortTimings()
        addPopup()
        followUp.schedule()
        followUp.isEnabled = false
        XCTAssertFalse(followUp.isPending)
        spin(0.3)
        XCTAssertEqual(captureRequests, 0)
    }

    // MARK: - Fingerprint

    private func fingerprint() -> UInt64 {
        TapFollowUpCapture.fingerprint(of: root, maxLayers: 3000)
    }

    func testFingerprintIsStableForUnchangedTree() {
        XCTAssertEqual(fingerprint(), fingerprint())
    }

    func testFingerprintChangesForVisibleChanges() {
        let layer = addPopup()
        var last = fingerprint()
        let changes: [(String, () -> Void)] = [
            ("hidden", { layer.isHidden = true }),
            ("shown", { layer.isHidden = false }),
            ("opacity", { layer.opacity = 0.5 }),
            ("moved", { layer.position.x += 1 }),
            ("resized", { layer.bounds.size.width += 1 }),
            ("scrolled", { layer.bounds.origin.y += 10 }),
            ("scaled", { layer.setAffineTransform(CGAffineTransform(scaleX: 0.9, y: 0.9)) }),
            ("background colour", { layer.backgroundColor = UIColor.red.cgColor }),
            (
                "contents",
                {
                    layer.contents =
                        UIGraphicsImageRenderer(size: CGSize(width: 3, height: 3)).image { _ in }.cgImage
                }
            ),
            ("child added", { layer.addSublayer(CALayer()) }),
            ("removed", { layer.removeFromSuperlayer() }),
        ]
        for (name, change) in changes {
            change()
            let next = fingerprint()
            XCTAssertNotEqual(next, last, name)
            last = next
        }
    }

    func testFingerprintChangesWhenLabelTextChanges() {
        let label = UILabel(frame: CGRect(x: 0, y: 0, width: 200, height: 20))
        label.text = "Count: 1"
        root.addSublayer(label.layer)
        let before = fingerprint()
        label.text = "Count: 2"
        XCTAssertNotEqual(fingerprint(), before)
    }

    func testFingerprintIgnoresChangesInsideHiddenSubtree() {
        let container = addPopup()
        let child = CALayer()
        container.addSublayer(child)
        container.isHidden = true
        let before = fingerprint()
        child.position.x += 50
        XCTAssertEqual(fingerprint(), before)
    }

    func testFingerprintIgnoresDebugOverlay() {
        let overlay = DebugMaskOverlayView(frame: root.bounds, colors: DebugOverlayColors())
        root.addSublayer(overlay.layer)
        let before = fingerprint()
        overlay.layer.addSublayer(CALayer())
        overlay.layer.opacity = 0.3
        XCTAssertEqual(fingerprint(), before)
    }

    func testFingerprintWalksFrontMostLayersFirstWhenCapped() {
        let back = root.sublayers![0]
        for _ in 0..<50 { root.addSublayer(CALayer()) }
        let front = root.sublayers!.last!
        let capped = { TapFollowUpCapture.fingerprint(of: self.root, maxLayers: 10) }
        let before = capped()
        back.position.x += 5
        XCTAssertEqual(capped(), before, "back-most layer is past the cap")
        front.position.x += 5
        XCTAssertNotEqual(capped(), before, "front-most layer is within the cap")
    }

    // MARK: - Cost

    /// Logs the fingerprint cost on a ~1000-layer tree; budget is ≤ 1 ms (a render is 7-27 ms).
    func testFingerprintCost() {
        let tree = CALayer()
        var parents = [tree]
        for index in 0..<1000 {
            let layer = CALayer()
            layer.frame = CGRect(x: index % 8 * 10, y: index / 8, width: 40, height: 20)
            parents[index / 8].addSublayer(layer)
            parents.append(layer)
        }
        var samples: [Double] = []
        for _ in 0..<50 {
            let start = CACurrentMediaTime()
            _ = TapFollowUpCapture.fingerprint(of: tree, maxLayers: 3000)
            samples.append((CACurrentMediaTime() - start) * 1000)
        }
        samples.sort()
        let median = samples[samples.count / 2]
        print(String(format: "[TapFollowUpCapture] fingerprint, 1000 layers: %.3f ms median", median))
        XCTAssertLessThan(median, 4.0)
    }
}

/// The public switch on the replay instance drives the shared follow-up capture.
final class ViewUpdateCaptureSettingTests: BaseTests {

    override func tearDownWithError() throws {
        instance.isViewUpdateCaptureEnabled = true
        try super.tearDownWithError()
    }

    func testEnabledByDefault() {
        XCTAssertTrue(instance.isViewUpdateCaptureEnabled)
        XCTAssertTrue(TapFollowUpCapture.shared.isEnabled)
    }

    func testSettingTurnsFollowUpCaptureOffAndOn() {
        instance.isViewUpdateCaptureEnabled = false
        XCTAssertFalse(TapFollowUpCapture.shared.isEnabled)
        instance.isViewUpdateCaptureEnabled = true
        XCTAssertTrue(TapFollowUpCapture.shared.isEnabled)
    }
}

/// Records follow-up log lines. Registered once: `Logger` has no way to remove a logger.
private final class FollowUpLogRecorder: Logging {
    static let shared: FollowUpLogRecorder = {
        let recorder = FollowUpLogRecorder()
        Logger.addLogging(recorder)
        return recorder
    }()

    private let lock = NSLock()
    private var lines: [String] = []

    func addMessage(message: LogMessage) {
        guard message.text.hasPrefix("Tap follow-up") || message.text.hasPrefix("View update capture") else {
            return
        }
        lock.withLock { lines.append(message.text) }
    }

    func take() -> [String] {
        lock.withLock {
            defer { lines.removeAll() }
            return lines
        }
    }
}

final class TapFollowUpCaptureLogTests: XCTestCase {

    private var followUp: TapFollowUpCapture!
    private var root: CALayer!
    private let logs = FollowUpLogRecorder.shared

    override func setUp() {
        super.setUp()
        Logger.enableLevel(.debug)
        Logger.enableLevel(.info)
        root = CALayer()
        followUp = TapFollowUpCapture()
        followUp.delay = 0.1
        followUp.settleInterval = 0.05
        followUp.rootLayerProvider = { [unowned self] in self.root }
        followUp.requestCapture = {}
        _ = logs.take()
    }

    override func tearDown() {
        followUp.cancelPending()
        followUp = nil
        root = nil
        _ = logs.take()
        super.tearDown()
    }

    func testLogsCancelWhenNewTapStarts() {
        followUp.schedule()
        followUp.cancelPending()
        XCTAssertEqual(logs.take(), ["Tap follow-up cancelled: a new tap started"])
    }

    func testNoCancelLogWhenNothingPending() {
        followUp.cancelPending()
        XCTAssertEqual(logs.take(), [])
    }

    func testLogsCancelWhenRecordingStops() {
        followUp.schedule()
        followUp.reset()
        XCTAssertEqual(logs.take(), ["Tap follow-up cancelled: recording stopped"])
    }

    func testLogsCancelWhenSettingTurnedOff() {
        followUp.schedule()
        followUp.isEnabled = false
        XCTAssertEqual(
            logs.take(), ["View update capture disabled", "Tap follow-up cancelled: view update capture was disabled"])
    }

    func testLogsCapture() {
        followUp.noteCaptured(rootLayer: root)
        root.addSublayer(CALayer())
        followUp.check()
        followUp.check()
        XCTAssertEqual(logs.take(), ["Tap follow-up capturing: screen changed and settled after 2 checks"])
    }

    func testLogsSettingOnceWhenItChangesNotOnEveryTap() {
        followUp.isEnabled = false
        followUp.isEnabled = false  // same value: no second entry
        for _ in 0..<3 {
            followUp.schedule()
            followUp.check()
        }
        followUp.isEnabled = true
        XCTAssertEqual(logs.take(), ["View update capture disabled", "View update capture enabled"])
    }
}
