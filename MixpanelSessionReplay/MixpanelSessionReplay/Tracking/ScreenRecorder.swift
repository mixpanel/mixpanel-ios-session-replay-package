//
//  ScreenRecorder.swift
//  MixpanelSessionReplay
//
//  Copyright © 2024 Mixpanel. All rights reserved.
//
import SwiftUI
import UIKit

/// A rendered frame plus the wall-clock instant its pixels came off the renderer.
///
/// The instant is read at the render, not at the trigger that asked for it, so the frame
/// reports **when it was on screen** rather than when something decided to capture it.
/// Mirrors Android's `RenderedFrame.capturedAtMs`; Flutter's equivalent is
/// `captureTimestamp` in `screenshot_capturer.dart`.
struct RenderedFrame {
    let image: UIImage
    let capturedAtMs: Int64
}

/// A compressed frame, still carrying its ``RenderedFrame/capturedAtMs``, so the value
/// survives JPEG compression on its way to `RawScreenshotEvent.timestamp`. Mirrors
/// Android's `CapturedScreenshot`.
struct CapturedScreenshot {
    let data: Data
    let capturedAtMs: Int64
}

class ScreenRecorder {
    static let shared = ScreenRecorder()

    /// Present when wireframes are enabled. Emits an rrweb Custom event with
    /// the current wireframe elements alongside each screenshot capture.
    var wireframeEmitter: WireframeEmitter?

    var mainScreenRendererFormat: UIGraphicsImageRendererFormat
    var presentedScreenRendererFormat: UIGraphicsImageRendererFormat

    /// Renderer for view controller screen capture
    private var mainScreenRenderer: UIGraphicsImageRenderer?
    /// Render for modal view controller screen capture
    private var presentedScreenRenderer: UIGraphicsImageRenderer?
    private var mainScreenRendererCurrentSize: CGSize = .zero
    private var presentedScreenRendererCurrentSize: CGSize = .zero

    private var window: UIWindow?
    let backgroundFillColor = UIColor(red: 203 / 255.0, green: 203 / 255.0, blue: 203 / 255.0, alpha: 1.0)

    private init() {
        mainScreenRendererFormat = UIGraphicsImageRendererFormat()
        mainScreenRendererFormat.scale = 1.0
        mainScreenRendererFormat.opaque = true
        mainScreenRendererFormat.preferredRange = .standard

        presentedScreenRendererFormat = UIGraphicsImageRendererFormat()
        presentedScreenRendererFormat.scale = 1.0
        presentedScreenRendererFormat.opaque = false
        presentedScreenRendererFormat.preferredRange = .standard
    }

    func getRenderer(isPresented: Bool, size: CGSize) -> UIGraphicsImageRenderer? {
        if isPresented {
            if presentedScreenRenderer == nil || size != presentedScreenRendererCurrentSize {
                presentedScreenRenderer = UIGraphicsImageRenderer(size: size, format: presentedScreenRendererFormat)
                presentedScreenRendererCurrentSize = size
            }
            return presentedScreenRenderer
        } else {
            if mainScreenRenderer == nil || size != mainScreenRendererCurrentSize {
                mainScreenRenderer = UIGraphicsImageRenderer(size: size, format: mainScreenRendererFormat)
                mainScreenRendererCurrentSize = size
            }
            return mainScreenRenderer
        }
    }

    func getViewFromUIViewController(vc: UIViewController) -> UIView? {
        // Try the vc.view.superview first, use vc.view as fallback in case superview is found null
        return vc.view?.superview ?? vc.view
    }

    /// The view that draws a popover presentation as a whole: the container view's child
    /// that holds `vc.view` (`_UIPopoverView`), or nil when `vc` isn't shown as a popover.
    ///
    /// A popover's chrome (its glass background, arrow and shadow) is a sibling of the
    /// presented view, not an ancestor. Drawing `vc.view.superview` the usual way leaves
    /// all of it out, and on iOS 26+ the content under the glass doesn't draw on its own
    /// either: a SwiftUI `confirmationDialog` anchored to a button (shown as a popover on
    /// iPhone from iOS 26) came out as an empty gray box on iOS 27, and without its title
    /// and button backgrounds on iOS 26. Drawing the popover view captures it as shown.
    func popoverChromeView(for vc: UIViewController) -> UIView? {
        let presented = presentedController(containing: vc)
        guard presented.presentationController is UIPopoverPresentationController,
            let container = presented.presentationController?.containerView,
            let view = presented.view
        else { return nil }
        return directChild(of: container, containing: view)
    }

    /// The controller UIKit presented to show `vc`: `vc` itself, or the container it's a
    /// child of, such as a navigation controller presented as a popover. A presented
    /// controller is never a child, so it's the top of `vc`'s parent chain.
    ///
    /// Use this, not `vc`, to read the presentation. A child that wasn't presented itself
    /// gets a new, unrelated presentation controller when asked for one, which hid a
    /// popover holding a navigation controller.
    func presentedController(containing vc: UIViewController) -> UIViewController {
        var presented = vc
        while let parent = presented.parent { presented = parent }
        return presented
    }

    /// The subview of `container` that `view` sits in (`view` itself when it's a direct
    /// child), or nil when `view` isn't inside `container`.
    func directChild(of container: UIView, containing view: UIView) -> UIView? {
        var view = view
        while let parent = view.superview {
            if parent === container { return view }
            view = parent
        }
        return nil
    }

    /// The roots the masking walk starts from for a frame drawn from `root`: `root`, plus
    /// the presented view controller's view when the walk from `root` would never reach it.
    ///
    /// On iOS 27 a popover's content sits inside its glass chrome, under a zero-frame view
    /// that doesn't clip. Its subviews still draw, but the walk skips zero-frame views, so
    /// once the whole popover is captured its text would ship unmasked. Walking the
    /// presented view directly covers it without changing how any other view is walked.
    func walkRoots(for root: UIView, in window: UIWindow) -> [UIView] {
        let visible = ViewUtils.getVisibleViewController(window.rootViewController)
        // Walk the whole presented controller, so a presented navigation controller's
        // bar is covered along with its visible child.
        guard visible.isPresented,
            let content = unreachedContent(
                visible.viewController.map(presentedController(containing:))?.view, under: root)
        else { return [root] }
        return [root, content]
    }

    /// `content` when it draws inside `root` but an ancestor in between stops the walk
    /// because its frame is zero; nil when the walk already reaches it or it isn't drawn.
    /// Mirrors `UIView.isVisible()`: hidden and transparent ancestors hide their subtree,
    /// and a zero-frame one hides it only when it clips.
    func unreachedContent(_ content: UIView?, under root: UIView) -> UIView? {
        guard let content, content !== root, content.isVisible() else { return nil }
        var blockedByZeroFrame = false
        var ancestor = content.superview
        while let view = ancestor, view !== root {
            if view.isHidden || view.alpha == 0 { return nil }
            if view.frame == .zero {
                if view.clipsToBounds { return nil }
                blockedByZeroFrame = true
            }
            ancestor = view.superview
        }
        guard ancestor === root, blockedByZeroFrame else { return nil }
        return content
    }

    func getTopViewFor(viewController: UIViewController?, isPresented: Bool, window: UIWindow)
        -> UIView?
    {
        if !isPresented, let tabBarController = viewController?.tabBarController {
            // Use tab bar controller instead of view controller to capture the tab bar
            return getViewFromUIViewController(vc: tabBarController)
        } else if !isPresented, let navController = viewController?.navigationController {
            // Use navigation controller instead of viewcontroller to capture nav bar
            return getViewFromUIViewController(vc: navController)
        } else if let vc = viewController {
            if isPresented, let popoverView = popoverChromeView(for: vc) {
                return popoverView
            }
            // If the viewController isPresented (modal presentation of vc or alert)
            // or the navigation controller is not found
            return getViewFromUIViewController(vc: vc)
        } else {
            // In case, vc is found nil, use the window as fallback
            Logger.debug(message: "vc is found nil, using window as fallback")
            return window
        }
    }

    /// Whether `view` draws: neither it nor any ancestor is hidden or fully transparent.
    func isShown(_ view: UIView) -> Bool {
        var current: UIView? = view
        while let shown = current {
            if shown.isHidden || shown.alpha == 0 { return false }
            current = shown.superview
        }
        return true
    }

    /// Get the top view for the given window. This will return the view of the top most view controller.
    /// - Parameter window: UIWindow object
    /// - Returns: return the top view and the view bounds with reference to the screen
    func getTopViewFor(window: UIWindow) -> (view: UIView?, viewBounds: CGRect?, isPresented: Bool) {
        // Get the visible top view controller
        let res = ViewUtils.getVisibleViewController(window.rootViewController)
        // Get the topview for the view controller
        guard
            var view: UIView = getTopViewFor(
                viewController: res.viewController, isPresented: res.isPresented, window: window)
        else {
            return (nil, nil, false)
        }
        // A presented controller whose view isn't shown leaves what's on screen elsewhere
        // in the window: a menu's controller sits in a transparent container while the
        // menu itself is drawn in a sibling of it. Capture the window so the menu is in
        // the frame, and masked by the same walk as everything else.
        if res.isPresented, !isShown(view) {
            view = window
        }
        // Get the frame with respect to window, to see if its within the screen bounds
        var viewBounds = view.convert(view.bounds, to: window)

        // If not within the screen bounds or isPresented && modal vc is animating
        if !UIScreen.main.bounds.contains(viewBounds)
            || (res.isPresented
                && (res.viewController?.isBeingPresented == true
                    || res.viewController?.isBeingDismissed == true))
        {
            // This case will mostly happen for the modally presented vcs
            // during the dismiss and present animation the view goes out of the screen
            if res.isPresented {
                // Use the view of presentingViewController i.e. parent vc as fallback here.
                guard
                    let parentView = getTopViewFor(
                        viewController: res.viewController?.presentingViewController, isPresented: false,
                        window: window)
                else {
                    return (nil, nil, res.isPresented)
                }
                view = parentView
                // Recreate the frame
                viewBounds = view.convert(view.bounds, to: window)
                Logger.warn(message: "Ignored blank view, picked parent vc instead")
            } else {
                // Skip taking screenshot if the view is not within screen bounds.
                Logger.debug(message: "view out of bounds")
                return (nil, nil, res.isPresented)
            }
        }
        return (view, viewBounds, res.isPresented)
    }

    /// Renders `window` and stamps the result with the instant the pixels came off the
    /// renderer, which is also the instant handed to the wireframe emitter — so the
    /// `mp_wireframe` event and the screenshot event describing one frame agree, and both
    /// report when the screen was actually shown.
    ///
    /// The clock is deliberately read **here** rather than accepted from the caller. The
    /// caller's trigger time is earlier by the render duration (a full-window
    /// `drawHierarchy` plus the whole wireframe walk run inside the renderer block), and on
    /// a touch-triggered capture it is the touch's own timestamp — which would make the
    /// frame tie exactly with the touch event that produced it. The service's sampler is
    /// touch-gated, so a tie leaves "which screen did this tap act on" to be resolved by
    /// sort stability rather than by the data. Stamping at the render puts the frame
    /// strictly after its touch, matching Android and Flutter.
    func renderViewHierarchyAsImage(window: UIWindow) -> RenderedFrame? {
        let (view, viewBounds, isPresented) = getTopViewFor(window: window)

        guard let renderer = getRenderer(isPresented: isPresented, size: window.bounds.size) else {
            Logger.error(message: "Failed to get renderer")
            return nil
        }

        guard let view, let viewBounds else {
            Logger.warn(message: "Skipped screenshot: view is out of screen")
            return nil
        }

        guard view.isVisible() else {
            Logger.warn(message: "Skipped screenshot: view found is not visible")
            return nil
        }

        let emitter = wireframeEmitter
        var wireframes: [WireframeElement] = []
        var sensitiveFrames: [HashableRect: MaskDecision] = [:]

        let image = renderer.image { context in
            context.cgContext.interpolationQuality = .none

            if isPresented {
                // Fill entire canvas with BLACK (hides everything outside modal)
                context.cgContext.setFillColor(UIColor.black.cgColor)
                context.cgContext.fill(CGRect(origin: .zero, size: window.bounds.size))

                // Fill the modal view area with Grey (iOS blur background color) to create opaque background.
                context.cgContext.setFillColor(backgroundFillColor.cgColor)
                context.cgContext.fill(viewBounds)
            }

            let (frames, elements) = SensitiveViewManager.shared.walkHierarchy(
                in: walkRoots(for: view, in: window), window: window)
            sensitiveFrames = frames
            wireframes = elements

            view.drawHierarchy(in: viewBounds, afterScreenUpdates: false)

            // Apply masking to sensitive frames with LIGHT GRAY
            context.cgContext.setFillColor(UIColor.lightGray.cgColor)
            for (hashableRect, _) in sensitiveFrames {
                context.cgContext.fill(hashableRect.cgRect)
            }
        }

        // Read immediately after the render block, the way Android reads it straight after
        // `createBitmapFromView`. Everything above — the walk and the draw — is the work
        // that separates the trigger from the pixels.
        let capturedAtMs = TimestampUtils.timestamp()

        // Emitted whenever collection is on, including for a frame that produced no
        // elements. An empty `elements` array is meaningful — it says the frame was
        // described and had nothing readable on it, which is different from no
        // wireframe at all. Suppressing it would leave a screenshot the summarizer
        // can't distinguish from one we simply failed to describe. Matches Android.
        if let emitter {
            emitter.emit(
                elements: wireframes,
                viewport: (Int(window.bounds.width), Int(window.bounds.height)),
                maskBounds: Set(sensitiveFrames.keys),
                capturedAtMs: capturedAtMs)
        }

        return RenderedFrame(image: image, capturedAtMs: capturedAtMs)
    }

    /// Renders and compresses the current window, carrying the frame's capture instant
    /// through compression so the screenshot event can be stamped with it.
    func captureScreenshot() -> CapturedScreenshot? {
        guard let currentWindow = ViewUtils.getCurrentWindow() else { return nil }

        if let frame = renderViewHierarchyAsImage(window: currentWindow) {
            if let compressedData = frame.image.jpegData(
                compressionQuality: ImageSettings.jpegCompressionRate)
            {
                return CapturedScreenshot(data: compressedData, capturedAtMs: frame.capturedAtMs)
            }
            Logger.warn(message: "Failed to compress image to jpeg")
            return nil
        }
        Logger.warn(message: "Failed to render window as image")
        return nil
    }
}
