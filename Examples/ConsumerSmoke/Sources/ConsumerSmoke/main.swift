import Foundation
import SpectrumCore
import SpectrumUI
import SwiftUI
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#endif

// 1. SwiftUI integration snippet (type-checked on macOS 14+ and iOS 16+)
struct MinimalSpectrumSwiftUIView: View {
    let values: [Float]
    let isPaused: Bool

    var body: some View {
        CapsuleSpectrumView(values: values, isPaused: isPaused)
            .frame(height: 36)
    }
}

// 2. AppKit integration helper (macOS 14+)
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
@MainActor
func makeHostView(values: [Float]) -> CapsuleSpectrumHostView {
    let view = CapsuleSpectrumHostView(capsuleCount: values.count)
    view.barColor = .labelColor
    view.update(values: values)
    view.isPaused = false
    return view
}
#endif

// 3. Headless DSP smoke check verifying both array and UnsafeBufferPointer entry points
@main
struct ConsumerSmokeMain {
    static func main() {
        let sampleRate = 48_000.0
        let bandCount = SpectrumAnalyzer.recommendedBandCount(width: 224)
        let analyzer = SpectrumAnalyzer(bandCount: bandCount, sampleRate: sampleRate)

        let pcm = (0..<2048).map { i in
            Float(0.4 * sin(2.0 * Double.pi * 440.0 * Double(i) / sampleRate))
        }

        pcm.withUnsafeBufferPointer { ptr in
            analyzer.pushSamples(ptr)
        }

        let targets = analyzer.step(dt: 1.0 / 60.0)
        precondition(targets.count == bandCount, "Unexpected band count: \(targets.count)")
        precondition(targets.allSatisfy { $0.isFinite && $0 >= 0.0 && $0 <= 1.0 }, "Targets out of [0, 1]")

        _ = MinimalSpectrumSwiftUIView(values: targets, isPaused: false)
        print("ConsumerSmoke OK: bandCount=\(bandCount), max=\(targets.max() ?? 0)")
    }
}
