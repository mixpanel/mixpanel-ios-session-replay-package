//
//  TapFollowUpCapture.swift
//  MixpanelSessionReplay
//
//  Copyright © 2026 Mixpanel. All rights reserved.
//

import QuartzCore
import UIKit

/// Captures the screen once more after a tap, once it has settled, if it changed since the
/// last capture.
///
/// A tap's own frames are taken when the finger goes down and up, before anything the tap
/// opens (a SwiftUI popup, sheet, toast or menu) has animated in (SDK-5).
///
/// - 1 s after the tap ends, the follow-up starts checking. It captures only once the screen
///   has **settled**: no finite Core Animation running (UIKit, system and implicit animations;
///   repeating ones such as spinners are ignored) and the layer tree unchanged across two
///   checks `settleInterval` apart (SwiftUI animations change layer values every frame). If
///   the screen is still moving after `maxSettleChecks` checks (≈2 s), the follow-up is
///   dropped rather than capture a moving screen.
/// - A new tap cancels a pending follow-up, so rapid taps produce one follow-up, after the last.
/// - Every capture, from any trigger, saves a fingerprint of the screen. The follow-up only
///   captures when the settled screen differs from it, so a tap that changed nothing costs a
///   few layer walks (≈0.2 ms each) instead of a render (≈7-27 ms).
///
/// Main thread only.
final class TapFollowUpCapture {
    static let shared = TapFollowUpCapture()

    enum Outcome: Equatable {
        case disabled
        case noWindow
        /// Still moving; another check is scheduled.
        case waiting
        /// Still moving after `maxSettleChecks`; dropped.
        case gaveUp
        case unchanged
        case captured
    }

    /// Set from `MPSessionReplayInstance.isViewUpdateCaptureEnabled`. Turning it off cancels
    /// a pending follow-up and stops fingerprinting captures.
    var isEnabled = true {
        didSet {
            // Logged once per change, not on every tap the setting blocks.
            guard isEnabled != oldValue else { return }
            Logger.info(message: "View update capture \(isEnabled ? "enabled" : "disabled")")
            if !isEnabled { reset(reason: "view update capture was disabled") }
        }
    }
    /// How long after a tap ends the first settle check runs.
    var delay: TimeInterval = 1.0
    /// Gap between settle checks.
    var settleInterval: TimeInterval = 0.2
    /// Settle checks before giving up on a screen that keeps moving (10 × 0.2 s ≈ 2 s).
    var maxSettleChecks = 10
    /// Most layers hashed per fingerprint, front-most first. Bounds the cost on huge screens.
    var maxLayers = 3000

    // Overridable in tests.
    var rootLayerProvider: () -> CALayer? = { ViewUtils.getCurrentWindow()?.layer }
    var requestCapture: () -> Void = { MPSessionReplay.getInstance()?.record(nil) }

    private var pending: DispatchWorkItem?
    /// Fingerprint of the screen at the last capture, from any trigger.
    private(set) var lastCapturedFingerprint: UInt64?
    /// Fingerprint from the previous settle check of the current follow-up.
    private var previousCheck: UInt64?
    private var checksDone = 0

    var isPending: Bool { pending != nil }

    /// Called when a tap ends: (re)starts the follow-up.
    func schedule() {
        guard isEnabled else { return }
        cancelPending(reason: "a newer tap ended")
        enqueue(after: delay)
    }

    /// Called when a new tap begins, and when recording stops or the setting is turned off.
    func cancelPending(reason: String = "a new tap started") {
        if pending != nil {
            Logger.debug(message: "Tap follow-up cancelled: \(reason)")
        }
        clearPending()
    }

    /// Called when recording stops: forget the pending follow-up and the saved fingerprint.
    func reset(reason: String = "recording stopped") {
        // Recording can be stopped from any thread.
        ThreadUtils.runOnMainThread { [weak self] in
            self?.cancelPending(reason: reason)
            self?.lastCapturedFingerprint = nil
        }
    }

    /// Ends the current follow-up without logging: it finished, or is being replaced.
    private func clearPending() {
        pending?.cancel()
        pending = nil
        previousCheck = nil
        checksDone = 0
    }

    /// Saves what the screen looked like when a frame was captured.
    func noteCaptured(rootLayer: CALayer) {
        guard isEnabled else { return }
        lastCapturedFingerprint = Self.fingerprint(of: rootLayer, maxLayers: maxLayers)
    }

    private func enqueue(after interval: TimeInterval) {
        let item = DispatchWorkItem { [weak self] in self?.check() }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: item)
    }

    /// One settle check. Captures, waits for another check, or gives up.
    @discardableResult
    func check() -> Outcome {
        pending = nil
        guard isEnabled else {
            clearPending()
            return .disabled
        }
        guard let root = rootLayerProvider() else {
            Logger.debug(message: "Tap follow-up skipped: no window to capture")
            clearPending()
            return .noWindow
        }
        let current = Self.fingerprint(of: root, maxLayers: maxLayers)
        let moving = current != previousCheck || Self.hasFiniteAnimation(in: root, maxLayers: maxLayers)
        if moving {
            checksDone += 1
            guard checksDone <= maxSettleChecks else {
                Logger.debug(
                    message: "Tap follow-up dropped: screen still animating after \(maxSettleChecks) settle checks")
                clearPending()
                return .gaveUp
            }
            previousCheck = current
            enqueue(after: settleInterval)
            return .waiting
        }
        let settleChecks = checksDone + 1
        clearPending()
        guard current != lastCapturedFingerprint else {
            Logger.debug(message: "Tap follow-up skipped: screen unchanged since last capture")
            return .unchanged
        }
        Logger.debug(message: "Tap follow-up capturing: screen changed and settled after \(settleChecks) checks")
        requestCapture()
        return .captured
    }

    // MARK: - Animation check

    /// Whether a finite animation is attached anywhere under `root` (visible subtrees only).
    /// Repeating ones (spinners, shimmer, the text caret) never end and are ignored, as are
    /// ones kept after completion (`isRemovedOnCompletion == false`), which hold a value.
    static func hasFiniteAnimation(in root: CALayer, maxLayers: Int) -> Bool {
        var count = 0
        var stack: [CALayer] = [root]
        while count < maxLayers, let layer = stack.popLast() {
            count += 1
            if let keys = layer.animationKeys() {
                for key in keys {
                    if let animation = layer.animation(forKey: key), isFinite(animation) { return true }
                }
            }
            guard !layer.isHidden, let sublayers = layer.sublayers else { continue }
            stack.append(contentsOf: sublayers)
        }
        return false
    }

    static func isFinite(_ animation: CAAnimation) -> Bool {
        guard animation.isRemovedOnCompletion else { return false }
        let neverEnds: Float = 1e6
        if animation.repeatCount.isInfinite || animation.repeatCount >= neverEnds { return false }
        if animation.repeatDuration.isInfinite || animation.repeatDuration >= Double(neverEnds) { return false }
        return !animation.duration.isInfinite
    }

    // MARK: - Fingerprint

    /// Render-free hash of what the window's model layer tree draws: identity, geometry,
    /// transform, visibility, background colour, `contents` identity, child count, and the
    /// text of labels (a label can change text without changing size or backing store).
    ///
    /// Front-most layers are hashed first, so when the cap is hit it is content at the back
    /// that goes unchecked. Hidden and transparent subtrees are skipped, and so is the SDK's
    /// own debug mask overlay.
    static func fingerprint(of root: CALayer, maxLayers: Int) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        var count = 0
        var stack: [CALayer] = [root]
        stack.reserveCapacity(128)

        while count < maxLayers, let layer = stack.popLast() {
            count += 1
            mix(&hash, UInt64(UInt(bitPattern: ObjectIdentifier(layer).hashValue)))
            let bounds = layer.bounds
            mix(&hash, Double(bounds.origin.x).bitPattern)
            mix(&hash, Double(bounds.origin.y).bitPattern)
            mix(&hash, Double(bounds.size.width).bitPattern)
            mix(&hash, Double(bounds.size.height).bitPattern)
            let position = layer.position
            mix(&hash, Double(position.x).bitPattern)
            mix(&hash, Double(position.y).bitPattern)
            let transform = layer.affineTransform()
            if !transform.isIdentity {
                mix(&hash, Double(transform.a).bitPattern)
                mix(&hash, Double(transform.d).bitPattern)
                mix(&hash, Double(transform.tx).bitPattern)
                mix(&hash, Double(transform.ty).bitPattern)
            }
            mix(&hash, UInt64(layer.opacity.bitPattern))
            mix(&hash, layer.isHidden ? 1 : 0)
            if let color = layer.backgroundColor {
                mix(&hash, UInt64(UInt(bitPattern: Int(CFHash(color)))))
            }
            if let contents = layer.contents {
                mix(&hash, UInt64(UInt(bitPattern: ObjectIdentifier(contents as AnyObject).hashValue)))
            }
            if let label = layer.delegate as? UILabel, let text = label.text {
                mix(&hash, UInt64(UInt(bitPattern: text.hashValue)))
            }

            guard !layer.isHidden, layer.opacity > 0.01, let sublayers = layer.sublayers else {
                continue
            }
            mix(&hash, UInt64(sublayers.count))
            if layer === root {
                for sublayer in sublayers where !(sublayer.delegate is DebugMaskOverlayView) {
                    stack.append(sublayer)
                }
            } else {
                // Appended back-to-front so the front-most layer is popped first.
                stack.append(contentsOf: sublayers)
            }
        }
        return hash
    }

    @inline(__always)
    private static func mix(_ hash: inout UInt64, _ value: UInt64) {
        hash = (hash ^ value) &* 0x0000_0100_0000_01B3
        hash ^= hash >> 31
    }
}
