//
//  TapFollowUpCapture.swift
//  MixpanelSessionReplay
//
//  Copyright © 2026 Mixpanel. All rights reserved.
//

import QuartzCore
import UIKit

/// Captures the screen once more, 1 s after a tap, if it changed since the last capture.
///
/// A tap's own frames are taken when the finger goes down and up, before anything the tap
/// opens (a SwiftUI popup, sheet, toast or menu) has animated in (SDK-5). One second later
/// that animation has normally finished, so the follow-up frame shows the result with masks
/// in the right place.
///
/// - A new tap cancels a pending follow-up, so rapid taps produce one follow-up, after the last.
/// - Every capture, from any trigger, saves a fingerprint of the screen. The follow-up only
///   captures when the current fingerprint differs, so a tap that changed nothing costs a
///   layer walk (≈0.1-0.7 ms) instead of a render (≈7-27 ms).
///
/// Main thread only.
final class TapFollowUpCapture {
    static let shared = TapFollowUpCapture()

    /// How long after a tap ends the follow-up runs.
    var delay: TimeInterval = 1.0
    /// Most layers hashed per fingerprint, front-most first. Bounds the cost on huge screens.
    var maxLayers = 3000

    // Overridable in tests.
    var rootLayerProvider: () -> CALayer? = { ViewUtils.getCurrentWindow()?.layer }
    var requestCapture: () -> Void = { MPSessionReplay.getInstance()?.record(nil) }

    private var pending: DispatchWorkItem?
    /// Fingerprint of the screen at the last capture, from any trigger.
    private(set) var lastCapturedFingerprint: UInt64?

    var isPending: Bool { pending != nil }

    /// Called when a tap ends: (re)starts the follow-up timer.
    func schedule() {
        pending?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.fire() }
        pending = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Called when a new tap begins, and when recording stops.
    func cancelPending() {
        pending?.cancel()
        pending = nil
    }

    /// Called when recording stops: forget the pending follow-up and the saved fingerprint.
    func reset() {
        // Recording can be stopped from any thread.
        ThreadUtils.runOnMainThread { [weak self] in
            self?.cancelPending()
            self?.lastCapturedFingerprint = nil
        }
    }

    /// Saves what the screen looked like when a frame was captured.
    func noteCaptured(rootLayer: CALayer) {
        lastCapturedFingerprint = Self.fingerprint(of: rootLayer, maxLayers: maxLayers)
    }

    /// Runs the follow-up. Returns whether a capture was requested.
    @discardableResult
    func fire() -> Bool {
        pending = nil
        guard let root = rootLayerProvider() else { return false }
        let current = Self.fingerprint(of: root, maxLayers: maxLayers)
        guard current != lastCapturedFingerprint else {
            Logger.debug(message: "Tap follow-up skipped: screen unchanged since last capture")
            return false
        }
        requestCapture()
        return true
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
