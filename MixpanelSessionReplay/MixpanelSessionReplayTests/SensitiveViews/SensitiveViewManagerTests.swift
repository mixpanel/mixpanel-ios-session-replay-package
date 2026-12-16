//
//  SensitiveViewManagerTests.swift
//  MixpanelSessionReplay
//
//  Created by Ketan on 04/03/25.
//  Copyright © 2025 Mixpanel. All rights reserved.
//

import SwiftUI
import WebKit
import XCTest

@testable import MixpanelSessionReplay

class SensitiveViewManagerTests: BaseTests {

    var manager: SensitiveViewManager!

    override func setUpWithError() throws {
        try super.setUpWithError()
        manager = SensitiveViewManager.shared
    }

    override func tearDownWithError() throws {
        manager = nil
        try super.tearDownWithError()
    }

    func testSensitiveViewDetection_TextField() {
        let textField = UITextField()
        let result = manager.isSensitiveView(view: textField)
        XCTAssertEqual(result, .sensitiveTextInput, "UITextField should be detected as sensitiveTextField")
    }

    // MARK: - UITextView is a text input, editable or not

    /// `UITextView` is iOS's multi-line text input, and it is classified by *type*
    /// rather than by `isEditable` — matching Android (`EditText::class.isAssignableFrom`,
    /// with no editability check) and Flutter (`renderObject is RenderEditable`, which
    /// catches a read-only `SelectableText`).
    ///
    /// A read-only `UITextView` very often holds text the user themselves typed — a
    /// saved note, a message body, a bio rendered back for review — so the safe default
    /// is to treat it as an input. Being a text input, it survives both escape hatches:
    /// `maskAllText = false` and an `mpReplaySensitive = false` ancestor.
    func testTextView_editable_isTextInput() {
        let textView = UITextView()
        textView.isEditable = true
        XCTAssertEqual(manager.isSensitiveView(view: textView), .sensitiveTextInput)
    }

    func testTextView_nonEditable_isStillTextInput() {
        let textView = UITextView()
        textView.isEditable = false
        XCTAssertEqual(
            manager.isSensitiveView(view: textView), .sensitiveTextInput,
            "A read-only UITextView still commonly holds user-authored text")
    }

    func testTextView_isNotClassifiedAsALabel() {
        XCTAssertFalse(
            manager.isLabel(view: UITextView()),
            "UITextView is an input, not a label — otherwise maskAllText would gate it")
    }

    func testTextView_maskedEvenWhenMaskAllTextIsOff() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let textView = UITextView(frame: CGRect(x: 10, y: 10, width: 200, height: 60))
        textView.isEditable = false
        textView.text = "user typed this"
        root.addSubview(textView)

        manager.maskAllText = false
        let frames = manager.walkHierarchy(in: root, window: window).frames

        XCTAssertEqual(
            frames[HashableRect(textView.frame)], .textInput,
            "maskAllText = false must not expose a text input")
    }

    func testTextView_maskedInsideUnmaskedAncestor() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let safeContainer = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        safeContainer.mpReplaySensitive = false
        let textView = UITextView(frame: CGRect(x: 10, y: 10, width: 200, height: 60))
        textView.isEditable = false
        textView.text = "user typed this"
        safeContainer.addSubview(textView)
        root.addSubview(safeContainer)

        let frames = manager.walkHierarchy(in: root, window: window).frames

        XCTAssertEqual(
            frames[HashableRect(textView.convert(textView.bounds, to: window))], .textInput,
            "An unmasked ancestor must not expose a text input")
    }

    func testTextView_maskedWhenNestedDeeplyInsideUnmaskedAncestor() {
        let root = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let safeContainer = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        safeContainer.mpReplaySensitive = false
        let mid = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let inner = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let textView = UITextView(frame: CGRect(x: 10, y: 10, width: 200, height: 60))
        textView.isEditable = false
        inner.addSubview(textView)
        mid.addSubview(inner)
        safeContainer.addSubview(mid)
        root.addSubview(safeContainer)

        let frames = manager.walkHierarchy(in: root, window: window).frames

        XCTAssertEqual(
            frames[HashableRect(textView.convert(textView.bounds, to: window))], .textInput,
            "Depth must not matter — the walk records the input wherever it sits")
    }

    func testTextView_wireframeRoleIsInputAndTextIsNeverScraped() {
        let editable = UITextView()
        editable.isEditable = true
        editable.text = "typed secret"
        let readOnly = UITextView()
        readOnly.isEditable = false
        readOnly.text = "saved note"

        XCTAssertEqual(manager.wireframeClassifier.role(for: editable), .input)
        XCTAssertEqual(manager.wireframeClassifier.role(for: readOnly), .input)
        XCTAssertNil(
            manager.wireframeClassifier.text(for: editable, role: .input),
            "An input's text is never scraped")
        XCTAssertNil(
            manager.wireframeClassifier.text(for: readOnly, role: .input),
            "An input's text is never scraped, editable or not")
    }

    func testSensitiveViewDetection_Label() {
        let label = UILabel()
        let result = manager.isSensitiveView(view: label)
        XCTAssertEqual(
            result, .sensitive, "UILabel should be detected as sensitive when maskAllText is enabled")
    }

    func testSensitiveViewDetection_ImageView() {
        let imageView = UIImageView()
        let result = manager.isSensitiveView(view: imageView)
        XCTAssertEqual(
            result, .sensitive,
            "UIImageView should be detected as sensitive when maskAllImages is enabled")
    }

    func testSensitiveViewDetection_WebView() {
        let webView = WKWebView()
        let result = manager.isSensitiveView(view: webView)
        XCTAssertEqual(
            result, .sensitive,
            "WKWebView should be detected as sensitive when maskAllWebViews is enabled")
    }

    func testNotSensitiveViewDetection_Label() {
        manager.maskAllText = false
        let label = UILabel()
        let result = manager.isSensitiveView(view: label)
        XCTAssertEqual(
            result, .unknown, "UILabel should be detected as sensitive when maskAllText is enabled")
    }

    func testNotSensitiveViewDetection_ImageView() {
        manager.maskAllImages = false
        let imageView = UIImageView()
        let result = manager.isSensitiveView(view: imageView)
        XCTAssertEqual(
            result, .unknown, "UIImageView should be detected as sensitive when maskAllImages is enabled")
    }

    func testNotSensitiveViewDetection_WebView() {
        manager.maskAllWebViews = false
        let webView = WKWebView()
        let result = manager.isSensitiveView(view: webView)
        XCTAssertEqual(
            result, .unknown, "WKWebView should be detected as sensitive when maskAllWebViews is enabled")
    }

    func testSensitiveViewDetection_SafeView() {
        let view = UIView()
        view.mpReplaySensitive = false
        let result = manager.isSensitiveView(view: view)
        XCTAssertEqual(result, .safe, "View explicitly marked as safe should return .safe")
    }

    func testAddingAndRemovingSensitiveClasses() {
        class CustomSensitiveView: UIView {}

        manager.addSensitiveClass(CustomSensitiveView.self)
        let view = CustomSensitiveView()
        XCTAssertEqual(
            manager.isSensitiveView(view: view), .sensitive,
            "CustomSensitiveView should be detected as sensitive")
        XCTAssertEqual(SensitiveViewManager.shared.sensitiveClasses.count, 1)

        manager.addSensitiveClass(CustomSensitiveView.self)
        XCTAssertEqual(
            SensitiveViewManager.shared.sensitiveClasses.count, 1, "Should not add duplicate classes")

        manager.removeSensitiveClass(CustomSensitiveView.self)
        XCTAssertEqual(SensitiveViewManager.shared.sensitiveClasses.count, 0)
        XCTAssertEqual(
            manager.isSensitiveView(view: view), .unknown,
            "CustomSensitiveView should be unknown after removal")
    }

    func testWeakViewsMap_InsertAndContains() {
        let view = UIView()
        let weakViewsMap = WeakViewsMap.weakToWeakObjects()

        weakViewsMap.insert(view)
        XCTAssertTrue(weakViewsMap.contains(view), "View should be in the weak map")

        weakViewsMap.remove(view)
        XCTAssertFalse(weakViewsMap.contains(view), "View should be removed from the weak map")
    }

    func testGetSensitiveFrames() {
        let rootView = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))

        let textField = UITextField(frame: CGRect(x: 10, y: 10, width: 50, height: 20))
        rootView.addSubview(textField)

        let sensitiveFrames = manager.walkHierarchy(in: rootView, window: window).frames
        XCTAssertEqual(
            sensitiveFrames[HashableRect(textField.frame)], .textInput,
            "Text field frame should be in sensitive frames as textInput")
    }

    func testSensitiveViewDetection_MarkedAsSensitive() {
        let view = UIView()
        view.mpReplaySensitive = true  // Explicitly marked as sensitive
        let result = manager.isSensitiveView(view: view)
        XCTAssertEqual(
            result, .sensitive, "View explicitly marked as sensitive should return .sensitive")
    }

    func testSensitiveViewDetection_InSensitiveMaps() {
        let view = UIView()

        manager.knownSensitiveViews.insert(view)
        XCTAssertEqual(
            manager.isSensitiveView(view: view), .sensitive,
            "View in knownSensitiveViews should return .sensitive")

        manager.knownSensitiveViews.remove(view)
        manager.sensitiveClassViews.insert(view)
        XCTAssertEqual(
            manager.isSensitiveView(view: view), .sensitive,
            "View in sensitiveClassViews should return .sensitive")
    }

    // MARK: - Cache Management Tests

    func testClearCache() {
        // Add views to all three caches
        let label = UILabel()
        let customView = UIView()
        let textField = UITextField()

        manager.knownSensitiveViews.insert(label)
        manager.sensitiveClassViews.insert(customView)
        manager.sensitiveTextInputViews.insert(textField)

        XCTAssertTrue(manager.knownSensitiveViews.contains(label))
        XCTAssertTrue(manager.sensitiveClassViews.contains(customView))
        XCTAssertTrue(manager.sensitiveTextInputViews.contains(textField))

        // Clear cache
        manager.clearCache()

        // Verify all caches are cleared
        XCTAssertFalse(manager.knownSensitiveViews.contains(label))
        XCTAssertFalse(manager.sensitiveClassViews.contains(customView))
        XCTAssertFalse(manager.sensitiveTextInputViews.contains(textField))
    }

    func testSensitiveViewDetection_TextField_ReturnsSensitiveTextField() {
        let textField = UITextField()
        let result = manager.isSensitiveView(view: textField)
        XCTAssertEqual(
            result, .sensitiveTextInput,
            "UITextField should return .sensitiveTextInput enum case")
    }

    func testSensitiveViewDetection_TextField_ConsistentOnMultipleChecks() {
        let textField = UITextField()

        // First check - not in cache
        let firstResult = manager.isSensitiveView(view: textField)
        XCTAssertEqual(
            firstResult, .sensitiveTextInput,
            "UITextField should return .sensitiveTextInput on first check")

        // Second check - now in cache
        let secondResult = manager.isSensitiveView(view: textField)
        XCTAssertEqual(
            secondResult, .sensitiveTextInput,
            "UITextField should still return .sensitiveTextInput on subsequent checks (cached)")

        // Third check - verify consistency
        let thirdResult = manager.isSensitiveView(view: textField)
        XCTAssertEqual(
            thirdResult, .sensitiveTextInput,
            "UITextField should consistently return .sensitiveTextInput")
    }

    func testGetSensitiveFrames_TextFieldsSeparatelyTracked() {
        let rootView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))

        // Add a text field
        let textField = UITextField(frame: CGRect(x: 10, y: 10, width: 50, height: 20))
        rootView.addSubview(textField)

        // Add a regular label
        let label = UILabel(frame: CGRect(x: 70, y: 10, width: 50, height: 20))
        rootView.addSubview(label)

        manager.maskAllText = true
        let sensitiveFrames = manager.walkHierarchy(in: rootView, window: window).frames

        // Both should be in sensitive frames with correct types
        XCTAssertEqual(
            sensitiveFrames[HashableRect(textField.frame)], .textInput,
            "Text field should be marked as textInput")
        XCTAssertEqual(
            sensitiveFrames[HashableRect(label.frame)], .auto,
            "Label should be marked as auto")
    }

    // MARK: - HashableRect Tests

    func testHashableRect_Contains() {
        let outerRect = HashableRect(CGRect(x: 0, y: 0, width: 100, height: 100))
        let innerRect = HashableRect(CGRect(x: 10, y: 10, width: 50, height: 50))
        let nonContainedRect = HashableRect(CGRect(x: 50, y: 50, width: 100, height: 100))

        XCTAssertTrue(outerRect.contains(innerRect), "Outer rect should contain inner rect")
        XCTAssertFalse(
            outerRect.contains(nonContainedRect), "Outer rect should not contain overlapping rect")
        XCTAssertFalse(innerRect.contains(outerRect), "Inner rect should not contain outer rect")
    }

    func testHashableRect_ContainsSameRect() {
        let rect = HashableRect(CGRect(x: 10, y: 10, width: 50, height: 50))
        XCTAssertTrue(rect.contains(rect), "Rect should contain itself")
    }

    // MARK: - CALayer Extension Tests

    func testCALayer_IsVisible_WhenVisible() {
        let layer = CALayer()
        layer.isHidden = false
        layer.opacity = 1.0
        layer.bounds = CGRect(x: 0, y: 0, width: 100, height: 100)

        XCTAssertTrue(layer.isVisible(), "Layer should be visible")
    }

    func testCALayer_IsVisible_WhenHidden() {
        let layer = CALayer()
        layer.isHidden = true
        layer.opacity = 1.0
        layer.bounds = CGRect(x: 0, y: 0, width: 100, height: 100)

        XCTAssertFalse(layer.isVisible(), "Hidden layer should not be visible")
    }

    func testCALayer_IsVisible_WhenZeroOpacity() {
        let layer = CALayer()
        layer.isHidden = false
        layer.opacity = 0.0
        layer.bounds = CGRect(x: 0, y: 0, width: 100, height: 100)

        XCTAssertFalse(layer.isVisible(), "Layer with zero opacity should not be visible")
    }

    // MARK: - iOS 26+ Layer Detection Tests

    @available(iOS 26.0, *)
    func testIsImageLayer_WithoutContents() {
        manager.maskAllImages = true

        // Create a layer with UIImageView as delegate
        let layer = CALayer()
        let imageView = UIImageView()
        layer.delegate = imageView

        let isImage = manager.isImageLayer(layer)
        XCTAssertFalse(
            isImage, "Layer with UIImageView delegate should not be detected as contents are empty")
    }

    @available(iOS 26.0, *)
    func testIsImageLayer_WithContents() {
        manager.maskAllImages = true

        // Create a layer with UIImageView as delegate
        let layer = CALayer()
        let imageView = UIImageView()
        layer.delegate = imageView
        let image = UIImage(systemName: "star.fill")
        layer.contents = image?.cgImage
        let isImage = manager.isImageLayer(layer)
        XCTAssertTrue(
            isImage, "Layer with UIImageView delegate should not be detected as contents are empty")
    }

    @available(iOS 26.0, *)
    func testIsImageLayer_WithoutDelegate() {
        manager.maskAllImages = true

        let layer = CALayer()
        layer.delegate = nil

        XCTAssertFalse(
            manager.isImageLayer(layer), "Layer without delegate should not be detected as image layer")
    }

    // MARK: - Layer Frame Detection Tests

    func testGetFrame_ForVisibleLayer() {
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        layer.position = CGPoint(x: 50, y: 50)
        layer.isHidden = false
        layer.opacity = 1.0

        // Add layer to window's layer
        window.layer.addSublayer(layer)

        let frame = manager.getFrame(for: layer, in: window)
        XCTAssertNotNil(frame, "Frame should be detected for visible layer")
        XCTAssertTrue(
            frame!.width > 1 && frame!.height > 1, "Frame should have valid dimensions")
    }

    func testGetFrame_ForLayerOutOfBounds() {
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 100, height: 100)
        layer.position = CGPoint(x: 1000, y: 1000)  // Way outside window
        layer.isHidden = false
        layer.opacity = 1.0

        let frame = manager.getFrame(for: layer, in: window)
        XCTAssertNil(frame, "Frame should be nil for layer outside window bounds")
    }

    func testGetFrame_ForTinyLayer() {
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 667))
        let layer = CALayer()
        layer.bounds = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)  // Tiny layer
        layer.position = CGPoint(x: 50, y: 50)
        layer.isHidden = false
        layer.opacity = 1.0

        window.layer.addSublayer(layer)

        let frame = manager.getFrame(for: layer, in: window)
        XCTAssertNil(frame, "Frame should be nil for layers smaller than 1x1")
    }

    // MARK: - Safe Frame Filtering Tests

    func testGetSensitiveFrames_WithSafeFrameFiltering() {
        let rootView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))

        // Create a container marked as safe
        let safeContainer = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        safeContainer.mpReplaySensitive = false
        rootView.addSubview(safeContainer)

        // Add sensitive view inside safe container
        let labelInsideSafe = UILabel(frame: CGRect(x: 10, y: 10, width: 50, height: 20))
        safeContainer.addSubview(labelInsideSafe)

        // Add sensitive view outside safe container
        let labelOutsideSafe = UILabel(frame: CGRect(x: 120, y: 10, width: 50, height: 20))
        rootView.addSubview(labelOutsideSafe)

        manager.maskAllText = true
        let sensitiveFrames = manager.walkHierarchy(in: rootView, window: window).frames

        // The label inside the safe container should be filtered out
        // The return value should only contain mask entries (no unmask)
        XCTAssertEqual(
            sensitiveFrames.count, 1,
            "Only label outside safe container should be in return value")
        XCTAssertEqual(
            sensitiveFrames[HashableRect(labelOutsideSafe.frame)], .auto,
            "Label outside safe container should appear as auto")
        XCTAssertNil(
            sensitiveFrames[HashableRect(labelInsideSafe.frame)],
            "Label inside safe container should be filtered out")
        // Safe container should not appear in the return value (unmask is debug-only)
        XCTAssertNil(
            sensitiveFrames[HashableRect(safeContainer.frame)],
            "Safe container should not be in production return value")
    }

    func testGetSensitiveFrames_ListenerReceivesUnmaskEntries() {
        let rootView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))

        // Create a container marked as safe
        let safeContainer = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        safeContainer.mpReplaySensitive = false
        rootView.addSubview(safeContainer)

        // Add sensitive view outside safe container
        let label = UILabel(frame: CGRect(x: 120, y: 10, width: 50, height: 20))
        rootView.addSubview(label)

        manager.maskAllText = true

        // Set up listener to capture what it receives
        var listenerDecisions: [HashableRect: MaskDecision]?
        manager.maskRegionsListener = { (decisions, _) in
            listenerDecisions = decisions
        }

        let returnValue = manager.walkHierarchy(in: rootView, window: window).frames

        // Return value should NOT contain unmask
        XCTAssertNil(
            returnValue[HashableRect(safeContainer.frame)],
            "Return value should not contain unmask entries")
        XCTAssertEqual(returnValue.count, 1)

        // Listener should receive unmask entries
        XCTAssertNotNil(listenerDecisions)
        XCTAssertEqual(
            listenerDecisions?[HashableRect(safeContainer.frame)], .unmask,
            "Listener should receive unmask entry for safe container")
        XCTAssertEqual(
            listenerDecisions?[HashableRect(label.frame)], .auto,
            "Listener should receive auto entry for label")
        XCTAssertEqual(listenerDecisions?.count, 2)

        // Clean up
        manager.maskRegionsListener = nil
    }

    func testGetSensitiveFrames_InvisibleViewsExcluded() {
        let rootView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))

        // Visible label
        let visibleLabel = UILabel(frame: CGRect(x: 10, y: 10, width: 50, height: 20))
        visibleLabel.isHidden = false
        rootView.addSubview(visibleLabel)

        // Hidden label
        let hiddenLabel = UILabel(frame: CGRect(x: 70, y: 10, width: 50, height: 20))
        hiddenLabel.isHidden = true
        rootView.addSubview(hiddenLabel)

        // Zero alpha label
        let invisibleLabel = UILabel(frame: CGRect(x: 130, y: 10, width: 50, height: 20))
        invisibleLabel.alpha = 0
        rootView.addSubview(invisibleLabel)

        manager.maskAllText = true
        let sensitiveFrames = manager.walkHierarchy(in: rootView, window: window).frames

        XCTAssertEqual(sensitiveFrames.count, 1, "Only visible label should be in sensitive frames")
        XCTAssertEqual(
            sensitiveFrames[HashableRect(visibleLabel.frame)], .auto,
            "Visible label should be marked as auto")
    }

    @available(iOS 26.0, *)
    /// Scoped to iOS 26+, matching what it builds. The standalone `CALayer` with a
    /// `UIImageView` delegate is the shape SwiftUI produces from iOS 26 (see the
    /// comment below), and the only thing that can detect it is `traverseLayer`, which
    /// is `@available(iOS 26.0, *)`. Below 26 the walk is views-only and that layer is
    /// unreachable by design, so the test asserted something impossible and failed --
    /// it had simply never been run on an older runtime, because CI only ran 26.2.
    func testGetSensitiveFrames_WithLayerHierarchy() throws {
        guard #available(iOS 26.0, *) else {
            throw XCTSkip("Layer-based detection is iOS 26+; the walk is views-only below it.")
        }
        let rootView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))

        // Create a view with sublayers
        let containerView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        rootView.addSubview(containerView)

        // Add a layer with UIImageView delegate (simulating iOS 26 SwiftUI Image)
        let imageLayer = CALayer()
        imageLayer.bounds = CGRect(x: 0, y: 0, width: 50, height: 50)
        imageLayer.position = CGPoint(x: 50, y: 50)
        imageLayer.isHidden = false
        imageLayer.opacity = 1.0
        let image = UIImage(systemName: "star.fill")
        let imageView = UIImageView()
        imageLayer.delegate = imageView
        imageLayer.contents = image?.cgImage
        containerView.layer.addSublayer(imageLayer)

        manager.maskAllImages = true
        let sensitiveFrames = manager.walkHierarchy(in: rootView, window: window).frames

        XCTAssertTrue(
            sensitiveFrames.count >= 1,
            "Should detect image layer with UIImageView delegate")
        // Verify auto-detected layers are marked as .auto
        let autoEntries = sensitiveFrames.filter { $0.value == .auto }
        XCTAssertTrue(autoEntries.count >= 1, "Image layer should be marked as auto")
    }

    func test_decodedCharCodes_matchExpectedMangledName() {
        let decoded = SwiftUIRenderClasses.drawingLayerCodes.decodedString() ?? nil
        XCTAssertEqual(
            decoded,
            "_TtC7SwiftUIP33_863CCF9D49B535DAEB1C7D61BEE53B5914CGDrawingLayer",
            "Decoded byte array no longer matches the real SwiftUI private class name. "
                + "If this fails, either the byte array was edited incorrectly, or Apple has "
                + "renamed/re-mangled the class in a newer SwiftUI — re-derive the codes."
        )
    }

    func test_decodedName_resolvesToARealClass() throws {
        try XCTSkipUnless(
            {
                if #available(iOS 26.0, *) { return true }
                return false
            }(),
            "CGDrawingLayer only exists on iOS 26+"
        )

        let resolvedClass: AnyClass? = ObfuscatedClassLookup.resolveClass(
            from: SwiftUIRenderClasses.drawingLayerCodes)

        XCTAssertNotNil(
            resolvedClass,
            "NSClassFromString failed to resolve the decoded name to an actual class on this OS. "
                + "SwiftUI may have renamed/removed CGDrawingLayer in this iOS version — "
        )
    }
    // MARK: - PR 49 scenario: text field inside an explicitly-safe container

    /// The leak PR 49 set out to fix: a container marked `mpReplaySensitive = false`
    /// containing a `UITextField`. Stopping traversal at the safe container never
    /// visited the field, so the characters the user typed shipped unmasked.
    func testPR49_textFieldInsideSafeContainer_isStillMasked() {
        let rootView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))

        let safeContainer = UIView(frame: CGRect(x: 0, y: 0, width: 150, height: 150))
        safeContainer.mpReplaySensitive = false
        rootView.addSubview(safeContainer)

        // Nested one level deeper than PR 49's fixture, to prove the walk recurses.
        let inner = UIView(frame: CGRect(x: 5, y: 5, width: 140, height: 100))
        safeContainer.addSubview(inner)

        let field = UITextField(frame: CGRect(x: 10, y: 10, width: 100, height: 30))
        inner.addSubview(field)

        let frames = manager.walkHierarchy(in: rootView, window: window).frames

        XCTAssertEqual(
            frames[HashableRect(CGRect(x: 15, y: 15, width: 100, height: 30))], .textInput,
            "Text field inside a safe container must still be masked as text input")
    }

    /// The half of PR 49's scenario its fixture does not cover: an *explicit*
    /// `mpReplaySensitive = true` nested inside a safe container. PR 49's
    /// descendant scan only looks for text fields, so this stays unmasked there.
    func testPR49_explicitMaskInsideSafeContainer_isStillMasked() {
        let rootView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))

        let safeContainer = UIView(frame: CGRect(x: 0, y: 0, width: 150, height: 150))
        safeContainer.mpReplaySensitive = false
        rootView.addSubview(safeContainer)

        let secret = UIView(frame: CGRect(x: 10, y: 10, width: 60, height: 20))
        secret.mpReplaySensitive = true
        safeContainer.addSubview(secret)

        let frames = manager.walkHierarchy(in: rootView, window: window).frames

        XCTAssertEqual(
            frames[HashableRect(secret.frame)], .mask,
            "An explicit mask nested inside a safe container must survive")
    }

    /// The SwiftUI shape of the same scenario, which is *structurally* different:
    /// `.mpReplaySensitive(false)` plants an `MPReplayWrapper` as a `.background`,
    /// so the flag sits on a childless *sibling* of the content, not an ancestor.
    /// The text field is therefore reached by ordinary recursion (never "inside" a
    /// safe subtree at all) and masked; the safe rect exempts only what it
    /// geometrically contains, and `.textInput` is exempt from that sweep.
    ///
    /// This is what PR 49's parent-marking would replace with a structural
    /// relationship — worth a golden either way, since the two models protect the
    /// field for entirely different reasons.
    func testPR49_swiftUIShape_siblingUnmaskWrapper_textFieldStillMasked() {
        let rootView = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let window = UIView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))

        // SwiftUI container holding [background wrapper, content] at equal bounds.
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 150, height: 150))
        rootView.addSubview(container)

        let wrapper = MPReplayWrapper(frame: container.bounds)
        wrapper.mpReplaySensitive = false
        container.addSubview(wrapper)

        let content = UIView(frame: container.bounds)
        container.addSubview(content)

        let field = UITextField(frame: CGRect(x: 10, y: 10, width: 100, height: 30))
        content.addSubview(field)

        let frames = manager.walkHierarchy(in: rootView, window: window).frames

        XCTAssertEqual(
            frames[HashableRect(field.frame)], .textInput,
            "Text field under a sibling unmask wrapper must still be masked")
    }

    // MARK: - Several roots in one walk

    /// The iOS 27 popover shape: the presented content sits under a zero-frame view
    /// inside the popover chrome, so a walk from the chrome alone never reaches it.
    private func contentUnderZeroFrame() -> (window: UIWindow, root: UIView, content: UIView, label: UILabel) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        let root = UIView(frame: CGRect(x: 80, y: 250, width: 240, height: 220))
        let zero = UIView(frame: .zero)
        let content = UIView(frame: CGRect(x: 0, y: 0, width: 240, height: 208))
        let label = UILabel(frame: CGRect(x: 20, y: 20, width: 180, height: 20))
        label.text = "Showing ActionSheet"
        content.addSubview(label)
        zero.addSubview(content)
        root.addSubview(zero)
        window.addSubview(root)
        window.isHidden = false
        return (window, root, content, label)
    }

    func testWalkHierarchy_secondRootMasksContentUnderZeroFrameView() {
        let (window, root, content, label) = contentUnderZeroFrame()
        manager.maskAllText = true
        let labelRect = HashableRect(label.convert(label.bounds, to: window))

        XCTAssertNil(
            manager.walkHierarchy(in: root, window: window).frames[labelRect],
            "Premise: the walk from the chrome alone skips the zero-frame view")
        XCTAssertEqual(manager.walkHierarchy(in: [root, content], window: window).frames[labelRect], .auto)
    }

    func testWalkHierarchy_unmaskInOneRootOverridesAutoMaskFromAnother() {
        let (window, root, content, label) = contentUnderZeroFrame()
        manager.maskAllText = true
        let safe = UIView(frame: root.bounds)
        safe.mpReplaySensitive = false
        root.insertSubview(safe, at: 0)
        let labelRect = HashableRect(label.convert(label.bounds, to: window))

        XCTAssertNil(
            manager.walkHierarchy(in: [root, content], window: window).frames[labelRect],
            "Both roots share one walk, so the unmask sweep covers the second root too")
    }

    func testWalkHierarchy_explicitMaskInSecondRootSurvivesUnmask() {
        let (window, root, content, label) = contentUnderZeroFrame()
        let safe = UIView(frame: root.bounds)
        safe.mpReplaySensitive = false
        root.insertSubview(safe, at: 0)
        label.mpReplaySensitive = true
        let labelRect = HashableRect(label.convert(label.bounds, to: window))

        XCTAssertEqual(manager.walkHierarchy(in: [root, content], window: window).frames[labelRect], .mask)
    }
}
