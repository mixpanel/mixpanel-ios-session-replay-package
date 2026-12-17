//
//  SampleAppApp.swift
//  SampleApp
//
//  Interactive test bed for MixpanelSessionReplay wireframes. Boots the SDK
//  with wireframes on + `DebugOptions.wireframeEmitter`, which streams each
//  frame's collected elements to WireframeConsole for live inspection.
//
//  Note the split: `wireframesOptions` is what turns capture *on*, while
//  `debugOptions.wireframeEmitter` only *observes* it. Setting the emitter
//  without `wireframesOptions` is harmless but never calls back.
//

import MixpanelSessionReplay
import SwiftUI

@main
struct SampleAppApp: App {
    init() {
        // Line-buffer stdout so `Logger` output (and anything else printed) shows up
        // promptly in a redirected console instead of sitting in a full buffer.
        setvbuf(stdout, nil, _IOLBF, 0)

        let config = MPSessionReplayConfig(
            autoMaskedViews: [],
            enableLogging: true,
            // `overlayColors: nil` keeps the mask overlay off — this test bed reads
            // the wireframe payload in the console, not the grayed rectangles.
            debugOptions: DebugOptions(
                overlayColors: nil,
                wireframeEmitter: { snapshot in
                    WireframeConsole.shared.push(snapshot)
                    CaptureMetrics.shared.push(snapshot)
                }
            ),
            wireframesOptions: MPWireframesOptions(sensitiveRules: [])
        )

        MPSessionReplay.initialize(
            token: "YOUR_PROJECT_TOKEN",
            distinctId: "ios_wireframe",
            config: config
        )
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}
