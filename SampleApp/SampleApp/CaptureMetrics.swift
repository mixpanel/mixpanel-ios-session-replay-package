//
//  CaptureMetrics.swift
//  SampleApp
//
//  Measures, for `ViewUpdateScenarioScreen`, how many of the SDK's captures
//  actually show a marker that a SwiftUI popup opened by a tap puts on
//  screen — the gap this scenario exists to show (SDK-5). Built only on
//  `DebugOptions.wireframeEmitter`, which already fires once per capture
//  (screenshot + wireframe pass) regardless of what triggered it, so this
//  file needs no SDK change and runs unmodified against a build with or
//  without any particular capture trigger.
//
//  Not a general profiler: no main-thread timing, no frame-by-frame image
//  diffing. It only answers "did a capture during this scenario's window
//  contain the marker text, and how long after the tap".
//
//  `wireframeEmitter` only fires when the wireframe payload changes from the
//  last one it published, so this can under-count real captures — e.g. two
//  screenshots a few hundred ms apart with no detectable wireframe change
//  between them report as one entry here. Treat its count as a lower bound;
//  the SDK's own debug log (`enableLogging: true`, below) is the ground
//  truth for how many screenshots a run actually took.
//

import Combine
import Foundation
import MixpanelSessionReplay

final class CaptureMetrics: ObservableObject {
    static let shared = CaptureMetrics()

    struct Entry: Identifiable {
        let id = UUID()
        /// Milliseconds from the scenario's start tap to this capture.
        let offsetMs: Int64
        let elementCount: Int
        let hasMarker: Bool
    }

    /// One run of a scenario: a tap (or the last of a burst of taps), and
    /// every capture seen afterwards until `windowSeconds` has elapsed.
    private struct Scenario {
        let tag: String
        let marker: String
        let startedAtMs: Int64
        let windowMs: Int64
    }

    @Published private(set) var isRunning = false
    @Published private(set) var scenarioTag: String = ""
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var markerFirstSeenAtMs: Int64?
    @Published private(set) var totalCapturesDuringWindow = 0

    private var scenario: Scenario?
    private let queue = DispatchQueue(label: "capture-metrics")

    private init() {}

    /// Starts (or restarts) a measurement window. Call once per tap; a new
    /// call before the previous window ends replaces it, the same way a new
    /// tap replaces a pending follow-up — so a burst of taps on the same
    /// button is measured as one scenario run, from the last tap.
    func beginScenario(tag: String, marker: String, windowSeconds: TimeInterval = 4.0) {
        let now = nowMs()
        queue.async { [weak self] in
            self?.scenario = Scenario(
                tag: tag, marker: marker, startedAtMs: now, windowMs: Int64(windowSeconds * 1000))
        }
        DispatchQueue.main.async {
            self.isRunning = true
            self.scenarioTag = tag
            self.entries = []
            self.markerFirstSeenAtMs = nil
            self.totalCapturesDuringWindow = 0
        }
    }

    /// Called from the SDK's wireframe pass; may fire off the main thread.
    func push(_ snapshot: MPWireframeDebugSnapshot) {
        let now = nowMs()
        queue.async { [weak self] in
            guard let self, let scenario = self.scenario else { return }
            let offset = now - scenario.startedAtMs
            guard offset >= 0, offset <= scenario.windowMs else {
                if offset > scenario.windowMs {
                    self.scenario = nil
                    DispatchQueue.main.async { self.isRunning = false }
                }
                return
            }
            let hasMarker = snapshot.elements.contains { $0.text?.contains(scenario.marker) == true }
            let entry = Entry(offsetMs: offset, elementCount: snapshot.elements.count, hasMarker: hasMarker)
            DispatchQueue.main.async {
                self.entries.append(entry)
                self.totalCapturesDuringWindow += 1
                if hasMarker, self.markerFirstSeenAtMs == nil {
                    self.markerFirstSeenAtMs = offset
                }
            }
        }
    }

    private func nowMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000)
    }
}
