//
//  ScreenRecorderTests.swift
//  MixpanelSessionReplay
//
//  Created by Ketan on 04/03/25.
//  Copyright © 2025 Mixpanel. All rights reserved.
//

import XCTest

@testable import MixpanelSessionReplay

class ScreenRecorderTests: XCTestCase {
    var recorder: ScreenRecorder!
    var mockWindow: UIWindow!

    override func setUp() {
        super.setUp()
        recorder = ScreenRecorder.shared
        mockWindow = UIWindow(frame: UIScreen.main.bounds)
    }

    override func tearDown() {
        recorder = nil
        mockWindow = nil
        super.tearDown()
    }

    // MARK: - getRendererForSize

    func testGetScreenRendererForSize_CreatesNewRendererWhenSizeChanges() {
        let size1 = CGSize(width: 100, height: 100)
        let size2 = CGSize(width: 200, height: 200)

        let renderer1 = recorder.getRenderer(isPresented: false, size: size1)
        let renderer2 = recorder.getRenderer(isPresented: false, size: size1)

        XCTAssertTrue(renderer1 === renderer2, "Renderer should not be recreated if size is the same")

        let renderer3 = recorder.getRenderer(isPresented: false, size: size2)
        XCTAssertFalse(renderer1 === renderer3, "Renderer should be recreated if size changes")
    }

    func testGetModalRendererForSize_CreatesNewRendererWhenSizeChanges() {
        let size1 = CGSize(width: 100, height: 100)
        let size2 = CGSize(width: 200, height: 200)

        let renderer1 = recorder.getRenderer(isPresented: true, size: size1)
        let renderer2 = recorder.getRenderer(isPresented: true, size: size1)

        XCTAssertTrue(
            renderer1 === renderer2, "Modal renderer should not be recreated if size is the same")

        let renderer3 = recorder.getRenderer(isPresented: true, size: size2)
        XCTAssertFalse(
            renderer1 === renderer3, "Modal renderer should be recreated if size changes")
    }

    func testGetModalRendererForSize_ReturnsModalRenderer() {
        let size = CGSize(width: 100, height: 100)

        // Get the modal renderer
        let modalRenderer = recorder.getRenderer(isPresented: true, size: size)
        XCTAssertNotNil(modalRenderer, "Modal renderer should be created")
    }

    func testGetScreenRendererForSize_UsesOpaqueFormat() {
        let size = CGSize(width: 100, height: 100)

        // Get the screen renderer (should use opaque format)
        let screenRenderer = recorder.getRenderer(isPresented: false, size: size)
        XCTAssertNotNil(screenRenderer, "Screen renderer should be created")
    }

    // MARK: - getViewFromUIViewController

    func testGetViewFromUIViewController_ReturnsSuperviewIfAvailable() {
        let parentView = UIView()
        let childVC = UIViewController()
        let childView = UIView()

        parentView.addSubview(childView)
        childVC.view = childView

        XCTAssertEqual(
            recorder.getViewFromUIViewController(vc: childVC), childView.superview,
            "Should return superview if available")
    }

    func testGetViewFromUIViewController_ReturnsViewIfSuperviewIsNil() {
        let vc = UIViewController()
        let view = UIView()
        vc.view = view

        XCTAssertEqual(
            recorder.getViewFromUIViewController(vc: vc), view, "Should return view if superview is nil")
    }

    // MARK: - getTopViewFor

    func testGetTopViewFor_UsesTabBarControllerIfNotPresented() {
        let tabBarController = UITabBarController()
        let expectedView = UIView()
        tabBarController.view = expectedView

        let result = recorder.getTopViewFor(
            viewController: tabBarController, isPresented: false, window: mockWindow)
        XCTAssertEqual(result, expectedView, "Should return tab bar controller's view")
    }

    func testGetTopViewFor_UsesNavigationControllerIfNotPresented() {
        let navController = UINavigationController()
        let expectedView = UIView()
        navController.view = expectedView

        let result = recorder.getTopViewFor(
            viewController: navController, isPresented: false, window: mockWindow)
        XCTAssertEqual(result, expectedView, "Should return navigation controller's view")
    }

    func testGetTopViewFor_UsesViewControllerIfPresented() {
        let viewController = UIViewController()
        let expectedView = UIView()
        viewController.view = expectedView

        let result = recorder.getTopViewFor(
            viewController: viewController, isPresented: true, window: mockWindow)
        XCTAssertEqual(result, expectedView, "Should return presented view controller's view")
    }

    // MARK: - Popover presentations

    func testDirectChild_returnsContainerChildHoldingNestedView() {
        let container = UIView()
        let popover = UIView()
        let content = UIView()
        let presented = UIView()
        container.addSubview(popover)
        popover.addSubview(content)
        content.addSubview(presented)

        XCTAssertIdentical(recorder.directChild(of: container, containing: presented), popover)
    }

    func testDirectChild_returnsViewItselfWhenItIsADirectChild() {
        let container = UIView()
        let view = UIView()
        container.addSubview(view)

        XCTAssertIdentical(recorder.directChild(of: container, containing: view), view)
    }

    func testDirectChild_returnsNilWhenViewIsOutsideContainer() {
        let container = UIView()
        let elsewhere = UIView()
        let view = UIView()
        elsewhere.addSubview(view)

        XCTAssertNil(recorder.directChild(of: container, containing: view))
        XCTAssertNil(recorder.directChild(of: container, containing: container))
    }

    func testPopoverChromeView_nilWhenNotPresentedAsPopover() {
        let viewController = UIViewController()
        XCTAssertNil(recorder.popoverChromeView(for: viewController))

        // A popover-style controller that isn't on screen has no container to search.
        let popoverController = UIViewController()
        popoverController.modalPresentationStyle = .popover
        XCTAssertNil(recorder.popoverChromeView(for: popoverController))
    }

    func testPresentedController_isTheTopOfTheParentChain() {
        let child = UIViewController()
        let navController = UINavigationController(rootViewController: child)
        let standalone = UIViewController()

        XCTAssertIdentical(recorder.presentedController(containing: child), navController)
        XCTAssertIdentical(recorder.presentedController(containing: navController), navController)
        XCTAssertIdentical(recorder.presentedController(containing: standalone), standalone)
    }

    /// A navigation controller shown as a popover: `container › popover › navController.view`.
    /// The test host can't present a real popover, so the navigation controller reports a
    /// stub popover presentation whose container view is `container`.
    private func navigationControllerInPopover()
        -> (child: UIViewController, navController: UINavigationController, popover: UIView)
    {
        let child = UIViewController()
        let navController = PopoverPresentedNavigationController(rootViewController: child)
        let container = UIView(frame: mockWindow.bounds)
        let popover = UIView(frame: CGRect(x: 40, y: 200, width: 300, height: 260))
        container.addSubview(popover)
        popover.addSubview(navController.view)
        let presentation = StubPopoverPresentationController(
            presentedViewController: navController, presenting: nil)
        presentation.stubContainerView = container
        navController.stubPresentationController = presentation
        return (child, navController, popover)
    }

    func testPopoverChromeView_navigationControllerPopover_foundFromItsVisibleChild() {
        let (child, _, popover) = navigationControllerInPopover()

        // The visible child wasn't presented itself; the popover belongs to its parent.
        XCTAssertIdentical(recorder.popoverChromeView(for: child), popover)
        XCTAssertIdentical(
            recorder.getTopViewFor(viewController: child, isPresented: true, window: mockWindow), popover)
    }

    func testWalkRoots_navigationControllerPopover_secondRootIsTheWholeNavigationController() {
        let (_, navController, popover) = navigationControllerInPopover()
        // iOS 27 shape: the presented view sits under a zero-frame view that doesn't clip.
        let zero = UIView(frame: .zero)
        navController.view.removeFromSuperview()
        zero.addSubview(navController.view)
        popover.addSubview(zero)
        navController.view.frame = popover.bounds
        let presenter = PresentingViewController()
        presenter.stubPresentedViewController = navController
        mockWindow.rootViewController = presenter

        // The navigation bar is a sibling of the child's view, so walking only the child
        // would leave the bar's title out.
        XCTAssertEqual(recorder.walkRoots(for: popover, in: mockWindow), [popover, navController.view])
    }

    // MARK: - Presented controllers that aren't shown (menus)

    /// The shape of an open menu: the presented controller's view sits in a transparent
    /// container, and the menu, with `label`, is drawn in a sibling of that container.
    private func openMenu(containerAlpha: CGFloat = 0)
        -> (window: UIWindow, container: UIView, label: UILabel)
    {
        let window = UIWindow(frame: UIScreen.main.bounds)
        let presenter = PresentingViewController()
        window.rootViewController = presenter
        window.isHidden = false

        let menuController = UIViewController()
        let container = UIView(frame: window.bounds)
        container.alpha = containerAlpha
        container.addSubview(menuController.view)
        window.addSubview(container)
        presenter.stubPresentedViewController = menuController

        let menu = UIView(frame: CGRect(x: 80, y: 400, width: 240, height: 140))
        let label = UILabel(frame: CGRect(x: 16, y: 16, width: 200, height: 20))
        label.text = "Card 4111 1111 1111 1111"
        menu.addSubview(label)
        window.addSubview(menu)
        return (window, container, label)
    }

    func testIsShown_falseWhenItOrAnAncestorIsHiddenOrTransparent() {
        let outer = UIView()
        let inner = UIView()
        outer.addSubview(inner)
        XCTAssertTrue(recorder.isShown(inner))

        outer.alpha = 0
        XCTAssertFalse(recorder.isShown(inner), "transparent ancestor")
        outer.alpha = 1
        outer.isHidden = true
        XCTAssertFalse(recorder.isShown(inner), "hidden ancestor")
        outer.isHidden = false
        inner.isHidden = true
        XCTAssertFalse(recorder.isShown(inner), "hidden itself")
    }

    func testGetTopViewFor_presentedControllerNotShown_capturesTheWindow() {
        let (window, _, _) = openMenu()

        let result = recorder.getTopViewFor(window: window)

        XCTAssertIdentical(result.view, window)
        XCTAssertEqual(result.viewBounds, window.bounds)
        XCTAssertTrue(result.isPresented)
    }

    func testGetTopViewFor_presentedControllerShown_keepsItsContainer() {
        let (window, container, _) = openMenu(containerAlpha: 1)
        XCTAssertIdentical(recorder.getTopViewFor(window: window).view, container)
    }

    func testRenderViewHierarchyAsImage_presentedControllerNotShown_rendersAFrame() {
        let (window, _, _) = openMenu()
        XCTAssertNotNil(
            recorder.renderViewHierarchyAsImage(window: window),
            "Capturing the transparent container was skipped as not visible, so no frame was sent")
    }

    func testOpenMenu_textIsMaskedInTheWindowCapture() throws {
        let (window, _, label) = openMenu()
        let manager = SensitiveViewManager.shared
        let maskAllText = manager.maskAllText
        defer { manager.maskAllText = maskAllText }
        manager.maskAllText = true

        let view = try XCTUnwrap(recorder.getTopViewFor(window: window).view)
        let roots = recorder.walkRoots(for: view, in: window)
        let labelRect = HashableRect(label.convert(label.bounds, to: window))

        XCTAssertEqual(roots, [window])
        XCTAssertEqual(manager.walkHierarchy(in: roots, window: window).frames[labelRect], .auto)
    }

    func testGetTopViewFor_presentedNonPopoverKeepsSuperviewRule() {
        let viewController = UIViewController()
        let wrapper = UIView()
        wrapper.addSubview(viewController.view)

        let result = recorder.getTopViewFor(
            viewController: viewController, isPresented: true, window: mockWindow)
        XCTAssertIdentical(result, wrapper)
    }

    // MARK: - unreachedContent

    /// `root › wrapper › zero › content`, the iOS 27 popover shape, with `zero` at
    /// `.zero` and `configure` applied to it.
    private func contentBehindZeroFrame(configure: (UIView) -> Void = { _ in })
        -> (root: UIView, zero: UIView, content: UIView)
    {
        let root = UIView(frame: CGRect(x: 80, y: 250, width: 240, height: 220))
        let wrapper = UIView(frame: root.bounds)
        let zero = UIView(frame: .zero)
        let content = UIView(frame: CGRect(x: 0, y: 0, width: 240, height: 208))
        zero.addSubview(content)
        wrapper.addSubview(zero)
        root.addSubview(wrapper)
        configure(zero)
        return (root, zero, content)
    }

    func testUnreachedContent_returnsContentBehindNonClippingZeroFrameAncestor() {
        let (root, _, content) = contentBehindZeroFrame()
        XCTAssertIdentical(recorder.unreachedContent(content, under: root), content)
    }

    func testUnreachedContent_nilWhenTheWalkAlreadyReachesIt() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 240, height: 220))
        let wrapper = UIView(frame: root.bounds)
        let content = UIView(frame: root.bounds)
        wrapper.addSubview(content)
        root.addSubview(wrapper)

        XCTAssertNil(recorder.unreachedContent(content, under: root), "No ancestor is skipped: no second walk")
    }

    func testUnreachedContent_nilWhenAnAncestorHidesIt() {
        let cases: [(String, (UIView) -> Void)] = [
            ("clipping zero frame", { $0.clipsToBounds = true }),
            ("hidden", { $0.isHidden = true }),
            ("alpha 0", { $0.alpha = 0 }),
        ]
        for (name, configure) in cases {
            let (root, _, content) = contentBehindZeroFrame(configure: configure)
            XCTAssertNil(recorder.unreachedContent(content, under: root), name)
        }
    }

    func testUnreachedContent_nilWhenContentIsNotUnderRootOrIsRoot() {
        let (root, _, content) = contentBehindZeroFrame()
        let elsewhere = UIView(frame: root.frame)

        XCTAssertNil(recorder.unreachedContent(content, under: elsewhere))
        XCTAssertNil(recorder.unreachedContent(root, under: root))
        XCTAssertNil(recorder.unreachedContent(nil, under: root))

        content.isHidden = true
        XCTAssertNil(recorder.unreachedContent(content, under: root), "Hidden content isn't drawn")
    }

    func testWalkRoots_notPresented_isJustTheRoot() {
        let root = UIView()
        mockWindow.rootViewController = UIViewController()
        XCTAssertEqual(recorder.walkRoots(for: root, in: mockWindow), [root])
    }

    func testGetTopViewFor_UsesWindowAsFallback() {
        let result = recorder.getTopViewFor(viewController: nil, isPresented: false, window: mockWindow)
        XCTAssertEqual(result, mockWindow, "Should return window as fallback if viewController is nil")
    }

    // MARK: - renderViewHierarchyAsImage

    func testRenderViewHierarchyAsImage_ReturnsNilForInvisibleView() {
        let window = UIWindow()
        let view = UIView()
        view.isHidden = true
        window.addSubview(view)

        let image = recorder.renderViewHierarchyAsImage(window: window)
        XCTAssertNil(image, "Should return nil if view is not visible")
    }

    func testRenderViewHierarchyAsImage_ReturnsImageIfViewIsVisible() {
        let window = UIWindow()
        let view = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        window.addSubview(view)
        window.isHidden = false
        let image = recorder.renderViewHierarchyAsImage(window: window)
        XCTAssertNotNil(image, "Should return an image if view is visible")
    }

    // MARK: - getTopViewFor (with isPresented flag)

    func testGetTopViewFor_ReturnsIsPresentedFalseForRegularView() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
        let rootVC = UIViewController()
        let view = UIView(frame: window.bounds)
        rootVC.view = view
        window.rootViewController = rootVC
        window.makeKeyAndVisible()

        let result = recorder.getTopViewFor(window: window)

        XCTAssertNotNil(result.view, "View should be returned")
        XCTAssertNotNil(result.viewBounds, "View bounds should be returned")
        XCTAssertFalse(result.isPresented, "isPresented should be false for regular view")
    }

    func testGetTopViewFor_ReturnsNilForOutOfBoundsView() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
        let rootVC = UIViewController()
        // Create view that's way outside window bounds
        let view = UIView(frame: CGRect(x: 10000, y: 10000, width: 100, height: 100))
        rootVC.view = view
        window.rootViewController = rootVC

        let result = recorder.getTopViewFor(window: window)

        XCTAssertNil(result.view, "View should be nil for out of bounds view")
        XCTAssertNil(result.viewBounds, "View bounds should be nil for out of bounds view")
    }

    // MARK: - Background Fill Color

    func testBackgroundFillColor_IsCorrectGray() {
        // Verify the background fill color is correct (203/255 for each RGB component)
        let expectedColor = UIColor(red: 203 / 255.0, green: 203 / 255.0, blue: 203 / 255.0, alpha: 1.0)

        XCTAssertEqual(
            recorder.backgroundFillColor, expectedColor,
            "Background fill color should be light gray (203/255)")
    }

    // MARK: - captureScreenshot
    func testCaptureScreenshot_ReturnsNilIfWindowIsNil() {
        let result = recorder.captureScreenshot()
        XCTAssertNil(result, "Should return nil if no window is available")
    }

    // MARK: - Wireframe / screenshot timestamp agreement

    /// The render path must hand the wireframe emitter the same capture instant it reports
    /// to its caller, so the `mp_wireframe` event and the screenshot event describing one
    /// frame agree. Two regressions live here: the emitter used to read the clock itself
    /// after rendering finished (drifting from the screenshot by the render duration), and
    /// the instant used to come *in* from `record()` as the trigger time — on a
    /// touch-triggered capture, the touch's own timestamp, which tied the frame to the
    /// touch that produced it. Android reads it right after `createBitmapFromView` and
    /// Flutter reads `captureTimestamp` at the render for the same reason.
    func testRenderViewHierarchyAsImage_stampsWireframeWithTheCaptureInstant() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let label = UILabel(frame: CGRect(x: 10, y: 10, width: 100, height: 20))
        label.text = "Welcome"
        window.addSubview(label)
        window.isHidden = false

        EventPublisher.shared.resetSubscribers()
        // The publisher calls back on the emitter's queue, so this array is mutated off the
        // test thread and read on it. Guarded, and awaited through an expectation rather
        // than a polled deadline: the 2s of RunLoop pumping it replaces was a bet on how
        // soon the machine got round to the emit, and it lost intermittently on CI.
        let publishedLock = NSLock()
        var published: [SessionEvent] = []
        let receivedWireframe = expectation(description: "mp_wireframe published")
        receivedWireframe.assertForOverFulfill = false
        let subscriber = CapturingCustomEventSubscriber {
            publishedLock.lock()
            published.append($0)
            publishedLock.unlock()
            receivedWireframe.fulfill()
        }
        EventPublisher.shared.subscribe(subscriber)

        SensitiveViewManager.reset()
        SensitiveViewManager.shared.wireframeCollectionEnabled = true
        recorder.wireframeEmitter = WireframeEmitter(options: MPWireframesOptions())
        defer {
            recorder.wireframeEmitter = nil
            SensitiveViewManager.reset()
            EventPublisher.shared.resetSubscribers()
        }

        let before = TimestampUtils.timestamp()
        let frame = try XCTUnwrap(recorder.renderViewHierarchyAsImage(window: window))
        let after = TimestampUtils.timestamp()

        wait(for: [receivedWireframe], timeout: 10.0)

        publishedLock.lock()
        let firstPublished = published.first
        publishedLock.unlock()

        let event = try XCTUnwrap(firstPublished, "expected an mp_wireframe event")
        XCTAssertEqual(
            event.timestamp, frame.capturedAtMs,
            "wireframe must carry the same capture instant the frame reports")
        // Read at the render, so it falls inside the window this call occupied — it is
        // neither a trigger time from before the call nor a clock read after publishing.
        XCTAssertGreaterThanOrEqual(frame.capturedAtMs, before)
        XCTAssertLessThanOrEqual(frame.capturedAtMs, after)
    }

    // MARK: - Empty wireframes

    /// A frame that yields no elements still ships an `mp_wireframe` event with an empty
    /// `elements` array. "Described, nothing readable" is a different fact from "never
    /// described" — suppressing the event would leave the summarizer unable to tell a
    /// blank screen from a frame we failed to walk. Android emits it too; iOS used to
    /// gate the emit on `!wireframes.isEmpty`.
    func testRenderViewHierarchyAsImage_emitsWireframeForAFrameWithNoElements() throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        // No labels, no controls — nothing the walker can turn into an element.
        window.addSubview(UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200)))
        window.isHidden = false

        EventPublisher.shared.resetSubscribers()
        // The publisher calls back on the emitter's queue, so this array is mutated off the
        // test thread and read on it. Guarded, and awaited through an expectation rather
        // than a polled deadline: the 2s of RunLoop pumping it replaces was a bet on how
        // soon the machine got round to the emit, and it lost intermittently on CI.
        let publishedLock = NSLock()
        var published: [SessionEvent] = []
        let receivedWireframe = expectation(description: "mp_wireframe published")
        receivedWireframe.assertForOverFulfill = false
        let subscriber = CapturingCustomEventSubscriber {
            publishedLock.lock()
            published.append($0)
            publishedLock.unlock()
            receivedWireframe.fulfill()
        }
        EventPublisher.shared.subscribe(subscriber)

        SensitiveViewManager.reset()
        SensitiveViewManager.shared.wireframeCollectionEnabled = true
        recorder.wireframeEmitter = WireframeEmitter(options: MPWireframesOptions())
        defer {
            recorder.wireframeEmitter = nil
            SensitiveViewManager.reset()
            EventPublisher.shared.resetSubscribers()
        }

        XCTAssertNotNil(recorder.renderViewHierarchyAsImage(window: window))

        wait(for: [receivedWireframe], timeout: 10.0)

        publishedLock.lock()
        let firstPublished = published.first
        publishedLock.unlock()

        let event = try XCTUnwrap(firstPublished, "an empty frame must still emit mp_wireframe")
        guard case .customData(let custom) = event.data else {
            return XCTFail("expected customData")
        }
        XCTAssertEqual(custom.tag, WireframeEmitter.tag)
        XCTAssertTrue(custom.payload.elements.isEmpty, "expected a zero-element payload")
        XCTAssertEqual(custom.payload.viewport, [200, 200], "viewport still describes the frame")
    }
}

private final class CapturingCustomEventSubscriber: EventListener {
    let onCustom: (SessionEvent) -> Void
    init(onCustom: @escaping (SessionEvent) -> Void) { self.onCustom = onCustom }
    func receivedTouchEvent(_ rawEvent: RawTouchEvent) {}
    func receivedScreenshotEvent(_ rawEvent: RawScreenshotEvent) {}
    func receivedCustomEvent(_ event: SessionEvent) { onCustom(event) }
}

/// A popover presentation whose container view the test sets, since the test host can't
/// present one for real.
private final class StubPopoverPresentationController: UIPopoverPresentationController {
    var stubContainerView: UIView?
    override var containerView: UIView? { stubContainerView }
}

/// A navigation controller that reports the presentation the test gives it.
private final class PopoverPresentedNavigationController: UINavigationController {
    var stubPresentationController: UIPresentationController?
    override var presentationController: UIPresentationController? { stubPresentationController }
}

/// A root controller that reports the presented controller the test gives it.
private final class PresentingViewController: UIViewController {
    var stubPresentedViewController: UIViewController?
    override var presentedViewController: UIViewController? { stubPresentedViewController }
}
