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

    // MARK: - Follow-up decision

    func testCapturesWhenScreenChangedSinceLastCapture() {
        followUp.noteCaptured(rootLayer: root)  // the tap's own frame
        addPopup()  // what the tap opened
        XCTAssertTrue(followUp.fire())
        XCTAssertEqual(captureRequests, 1)
    }

    func testSkipsWhenScreenUnchangedSinceLastCapture() {
        followUp.noteCaptured(rootLayer: root)
        XCTAssertFalse(followUp.fire())
        XCTAssertEqual(captureRequests, 0)
    }

    func testCapturesWhenNothingCapturedYet() {
        XCTAssertTrue(followUp.fire())
    }

    func testSecondFollowUpSkipsOnceFirstSavedTheScreen() {
        followUp.noteCaptured(rootLayer: root)
        addPopup()
        XCTAssertTrue(followUp.fire())
        XCTAssertFalse(followUp.fire(), "the follow-up's own capture saved the new screen")
    }

    func testNoWindowDoesNothing() {
        followUp.rootLayerProvider = { nil }
        XCTAssertFalse(followUp.fire())
    }

    // MARK: - Timing and debounce

    func testFiresAfterDelay() {
        followUp.noteCaptured(rootLayer: root)
        followUp.schedule()
        addPopup()
        XCTAssertTrue(followUp.isPending)
        spin(0.05)
        XCTAssertEqual(captureRequests, 0, "not before the delay")
        spin(0.15)
        XCTAssertEqual(captureRequests, 1)
        XCTAssertFalse(followUp.isPending)
    }

    func testNewTapRestartsTheDelay() {
        followUp.noteCaptured(rootLayer: root)
        addPopup()
        followUp.schedule()
        spin(0.06)
        followUp.schedule()  // second tap inside the window
        spin(0.06)
        XCTAssertEqual(captureRequests, 0, "first follow-up was cancelled")
        spin(0.1)
        XCTAssertEqual(captureRequests, 1, "only one follow-up, after the last tap")
    }

    func testTouchDownCancelsPendingFollowUp() {
        followUp.noteCaptured(rootLayer: root)
        addPopup()
        followUp.schedule()
        followUp.cancelPending()  // next tap's touch began
        spin(0.2)
        XCTAssertEqual(captureRequests, 0)
    }

    func testResetCancelsAndForgetsLastScreen() {
        followUp.noteCaptured(rootLayer: root)
        followUp.schedule()
        followUp.reset()
        spin(0.2)
        XCTAssertEqual(captureRequests, 0)
        XCTAssertNil(followUp.lastCapturedFingerprint)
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
