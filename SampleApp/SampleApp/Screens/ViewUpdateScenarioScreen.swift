//
//  ViewUpdateScenarioScreen.swift
//  SampleApp
//
//  Measures the gap SDK-5 describes: a SwiftUI popup, opened by a tap, that
//  animates in after the tap's own frames are taken. Three scenarios, each
//  putting a distinct marker string on screen so `CaptureMetrics` can tell,
//  from the SDK's own wireframe pass, whether and when a capture actually
//  saw it — no private API, no modification to the SDK.
//
//  Run this screen against a build with the tap follow-up capture and
//  against one without (e.g. origin/main) to compare "Marker captured"
//  and "First seen at" across the same taps.
//
//  "Captures in window" is a lower bound, not a capture count: the wireframe
//  pass this reads dedups against the last payload it published, and a
//  SwiftUI popup does not always change what that pass sees even once it is
//  on screen. Cross-check against the SDK's own debug log
//  (`enableLogging: true`, below) for the true number of screenshots taken.
//

import MixpanelSessionReplay
import SwiftUI

struct ViewUpdateScenarioScreen: View {
    @State private var showA = false
    @State private var showB = false
    @State private var showC = false
    @State private var tapCountA = 0
    @State private var tapCountB = 0
    @State private var rapidTapWork: [DispatchWorkItem] = []

    @ObservedObject private var metrics = CaptureMetrics.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("View Update Capture Scenario").font(.headline)
                Text(
                    "Each button opens a SwiftUI popup that animates in with no further "
                        + "tap. The panel below shows whether a capture caught it, from "
                        + "the SDK's own wireframe pass."
                )
                .font(.caption)
                .foregroundStyle(.secondary)

                Divider()

                Text("1. Single tap").font(.subheadline.bold())
                Button("Show popup (stays 2.5s)") {
                    tapCountA += 1
                    showA = false
                    metrics.beginScenario(tag: "A-tap\(tapCountA)", marker: "POPUP-A-MARKER")
                    withAnimation(.easeInOut(duration: 0.4)) { showA = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                        withAnimation(.easeInOut(duration: 0.3)) { showA = false }
                    }
                }
                .buttonStyle(.borderedProminent)

                Divider()

                Text("2. Rapid taps (debounce)").font(.subheadline.bold())
                Text("Tap 3 times quickly — expect one follow-up, after the last tap.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Tap me 3x fast") {
                    tapCountB += 1
                    if tapCountB == 1 {
                        metrics.beginScenario(tag: "B-burst", marker: "POPUP-B-MARKER", windowSeconds: 5)
                    }
                    showB = false
                    withAnimation(.easeInOut(duration: 0.3)) { showB = true }
                    rapidTapWork.forEach { $0.cancel() }
                    rapidTapWork.removeAll()
                    let dismiss = DispatchWorkItem {
                        withAnimation(.easeInOut(duration: 0.3)) { showB = false }
                        tapCountB = 0
                    }
                    rapidTapWork.append(dismiss)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.5, execute: dismiss)
                }
                .buttonStyle(.borderedProminent)

                Divider()

                Text("3. Delayed, tap-less popup (known gap)").font(.subheadline.bold())
                Text(
                    "Tap starts a timer; the popup appears 3s later with no tap in "
                        + "between. The follow-up's settle window has already closed by then."
                )
                .font(.caption).foregroundStyle(.secondary)
                Button("Start 3s timer") {
                    metrics.beginScenario(tag: "C-delayed", marker: "POPUP-C-MARKER", windowSeconds: 6)
                    showC = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
                        withAnimation(.easeInOut(duration: 0.3)) { showC = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                            withAnimation(.easeInOut(duration: 0.3)) { showC = false }
                        }
                    }
                }
                .buttonStyle(.bordered)

                Divider()

                metricsPanel
            }
            .padding()
        }
        .overlay(alignment: .center) {
            if showA { popup("POPUP-A-MARKER", "Opened by a single tap.") }
            if showB { popup("POPUP-B-MARKER", "Opened by the last of several quick taps.") }
            if showC { popup("POPUP-C-MARKER", "Opened 3s after the tap that started this.") }
        }
    }

    private func popup(_ marker: String, _ subtitle: String) -> some View {
        VStack(spacing: 8) {
            // Declared so the wireframe pass reports this text rather than a
            // nil-text shell; see the file-level note above on why that
            // alone does not guarantee the debug emitter fires for it.
            Text(marker).font(.title3.bold()).mpWireframeText(marker)
            Text(subtitle).font(.caption).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: 280)
        .background(Color.yellow)
        .cornerRadius(16)
        .shadow(radius: 8)
        .transition(.scale.combined(with: .opacity))
    }

    private var metricsPanel: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Measurement").font(.subheadline.bold())
            Text("Scenario: \(metrics.scenarioTag.isEmpty ? "—" : metrics.scenarioTag)")
            Text("Captures in window: \(metrics.totalCapturesDuringWindow)")
            if let firstSeen = metrics.markerFirstSeenAtMs {
                Text("Marker captured: YES, first seen at +\(firstSeen) ms")
                    .foregroundStyle(.green)
            } else {
                Text(metrics.isRunning ? "Marker captured: not yet…" : "Marker captured: NO")
                    .foregroundStyle(metrics.isRunning ? Color.secondary : Color.red)
            }
            ForEach(metrics.entries) { entry in
                Text("  +\(entry.offsetMs) ms — \(entry.elementCount) elements" + (entry.hasMarker ? "  ← marker" : ""))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(entry.hasMarker ? .green : .primary)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(10)
    }
}
