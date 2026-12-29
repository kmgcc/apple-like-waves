import XCTest
@testable import SpectrumCore
@testable import SpectrumUI
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#endif

final class SpectrumCoreTests: XCTestCase {

    private func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // SpectrumCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // swift
            .deletingLastPathComponent() // apple-like-waves
    }

    func testDefaultTuningProfileMatchesSpecJSON() throws {
        let profile = TuningProfile.default
        XCTAssertEqual(profile.baseEdges.count, 7)
        XCTAssertEqual(profile.gains.count, 6)
        XCTAssertEqual(profile.exponents.count, 6)
        XCTAssertEqual(profile.punch.count, 6)
        XCTAssertEqual(profile.referenceKernel.count, 3)
        XCTAssertEqual(profile.windowCalibration.count, 6)
        XCTAssertEqual(profile.spring.duration, 0.325, accuracy: 1e-6)
        XCTAssertEqual(profile.spring.damping, 0.83, accuracy: 1e-6)

        // Compare against canonical spec/default-tuning.json
        let specURL = repoRootURL().appendingPathComponent("spec/default-tuning.json")
        let specProfile = try TuningProfile.load(from: specURL)
        XCTAssertEqual(profile, specProfile)

        // Verify JSON round-trip
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(profile)
        let decoded = try JSONDecoder().decode(TuningProfile.self, from: data)
        XCTAssertEqual(profile, decoded)
    }

    func testBandLayout() {
        let binWidth = 48000.0 / 2048.0
        let layout6 = BandLayout.make(count: 6, binWidth: binWidth)
        XCTAssertEqual(layout6.count, 6)
        XCTAssertEqual(layout6.edges, TuningProfile.default.baseEdges)

        let layout36 = BandLayout.make(count: 36, binWidth: binWidth)
        XCTAssertEqual(layout36.count, 36)
        XCTAssertGreaterThanOrEqual(layout36.edges.first ?? 0, 39.0)
        XCTAssertEqual(layout36.edges.last ?? 0, 10000.0, accuracy: 1e-3)

        for i in 0..<36 {
            XCTAssertGreaterThan(layout36.widths[i], 0)
            XCTAssertGreaterThan(layout36.densityScale[i], 0)
        }

        // Non-positive or non-finite binWidth falls back safely to baseEdges
        let badBinLayout = BandLayout.make(count: 18, binWidth: 0)
        XCTAssertEqual(badBinLayout.count, 6)
        let nanBinLayout = BandLayout.make(count: 18, binWidth: .nan)
        XCTAssertEqual(nanBinLayout.count, 6)
    }

    func testCircularBuffer() {
        var buffer = CircularBuffer(capacity: 8)
        buffer.push([1.0, 2.0, 3.0])
        XCTAssertEqual(buffer.snapshot(), [0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 2.0, 3.0])

        buffer.push([4.0, 5.0, 6.0, 7.0, 8.0, 9.0])
        XCTAssertEqual(buffer.snapshot(), [2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0])

        // Non-finite values are sanitized to 0
        buffer.push([.nan, .infinity, -.infinity, 1.0])
        XCTAssertEqual(buffer.snapshot(), [6.0, 7.0, 8.0, 9.0, 0.0, 0.0, 0.0, 1.0])

        // Oversized push keeps the last `capacity` samples
        let oversized = Array(stride(from: Float(1), through: Float(20), by: 1))
        buffer.push(oversized)
        XCTAssertEqual(buffer.snapshot(), [13, 14, 15, 16, 17, 18, 19, 20])

        buffer.clear()
        XCTAssertEqual(buffer.snapshot(), [Float](repeating: 0.0, count: 8))
    }

    func testRealFFTSineWavePeak() {
        guard let fft = RealFFT(fftSize: 2048) else {
            XCTFail("RealFFT init failed")
            return
        }

        let sampleRate = 48000.0
        let freq = 1171.875 // 50 * (48000 / 2048) => bin 50
        var samples = [Float](repeating: 0.0, count: 2048)
        for i in 0..<2048 {
            samples[i] = Float(sin(2.0 * Double.pi * freq * Double(i) / sampleRate))
        }

        let mags = fft.computeMagnitudes(samples: samples)
        XCTAssertEqual(mags.count, 1024)

        var maxBin = 0
        var maxMag: Float = 0.0
        for (i, m) in mags.enumerated() where m > maxMag {
            maxMag = m
            maxBin = i
        }
        XCTAssertEqual(maxBin, 50)
        XCTAssertEqual(Double(maxMag), 1.0, accuracy: 0.05)
    }

    func testSpringSolverAndFollowerClamping() {
        let solver = CapsuleSpringSolver.fromDuration(0.325, dampingFraction: 0.83)
        var pos = 0.0
        var vel = 0.0
        let target = 1.0
        let omega = 2.0 * Double.pi / solver.response
        let zeta = solver.dampingFraction

        var maxPos = 0.0
        for _ in 0..<120 {
            let res = CapsuleSpringSolver.step(
                position: pos,
                velocity: vel,
                target: target,
                omega: omega,
                zeta: zeta,
                dt: 1.0 / 120.0
            )
            pos = res.position
            vel = res.velocity
            maxPos = max(maxPos, pos)
        }

        XCTAssertGreaterThan(maxPos, 1.0)
        XCTAssertLessThan(maxPos, 1.03)
        XCTAssertEqual(pos, 1.0, accuracy: 0.01)

        // Follower clamps huge dt to 1/30s (matching Web) and ignores non-finite dt
        let follower = CapsuleSpringFollower(count: 6)
        follower.step(targets: Array(repeating: 1.0, count: 6), dt: 100.0)
        XCTAssertGreaterThan(follower.positions[0], 0.0)
        XCTAssertLessThan(follower.positions[0], 0.8)

        let prevPos = follower.positions[0]
        follower.step(targets: Array(repeating: 1.0, count: 6), dt: .nan)
        XCTAssertEqual(follower.positions[0], prevPos)
        follower.step(targets: Array(repeating: .infinity, count: 6), dt: 1.0 / 60.0)
        XCTAssertTrue(follower.positions.allSatisfy { $0.isFinite })
        XCTAssertTrue(follower.velocities.allSatisfy { $0.isFinite })
    }

    func testCapsuleMetricsSanitizesNonFiniteHeight() {
        let metrics = CapsuleMetrics.centered(bounds: CGRect(x: 0, y: 0, width: 200, height: 100), count: 6)
        let nanFrame = metrics.frame(for: 0, normalizedHeight: .nan)
        XCTAssertEqual(nanFrame.height, metrics.minHeight)
        XCTAssertEqual(nanFrame.width, metrics.barWidth)
    }

    func testRecommendedBandCount() {
        XCTAssertEqual(SpectrumAnalyzer.recommendedBandCount(width: 100), 6)
        XCTAssertEqual(SpectrumAnalyzer.recommendedBandCount(width: 168), 6)
        XCTAssertEqual(SpectrumAnalyzer.recommendedBandCount(width: 195), 6)
        XCTAssertEqual(SpectrumAnalyzer.recommendedBandCount(width: 196), 7)
        XCTAssertEqual(SpectrumAnalyzer.recommendedBandCount(width: 224), 8)
        XCTAssertEqual(SpectrumAnalyzer.recommendedBandCount(width: 252), 9)
        XCTAssertEqual(SpectrumAnalyzer.recommendedBandCount(width: .nan), 6)
    }

    func testInputGain() {
        let sampleRate = 48000.0
        let freq = 1000.0
        var pcm = [Float](repeating: 0.0, count: 2048)
        for i in 0..<2048 {
            pcm[i] = Float(sin(2.0 * Double.pi * freq * Double(i) / sampleRate)) * 0.02
        }

        let analyzer1 = SpectrumAnalyzer(bandCount: 6, sampleRate: sampleRate, inputGain: 1.0)
        analyzer1.pushSamples(pcm)
        let out1 = analyzer1.step(dt: 1.0 / 60.0)

        let analyzer0 = SpectrumAnalyzer(bandCount: 6, sampleRate: sampleRate, inputGain: 0.0)
        analyzer0.pushSamples(pcm)
        let out0 = analyzer0.step(dt: 1.0 / 60.0)
        for val in out0 {
            XCTAssertEqual(val, 0.0, accuracy: 1e-6)
        }

        let analyzer2 = SpectrumAnalyzer(bandCount: 6, sampleRate: sampleRate, inputGain: 2.0)
        analyzer2.pushSamples(pcm)
        let out2 = analyzer2.step(dt: 1.0 / 60.0)

        XCTAssertGreaterThan(out1[3], 0.0)
        XCTAssertGreaterThan(out2[3], out1[3])
    }

    func testSilenceAndSuddenBurstRegression() {
        let analyzer = SpectrumAnalyzer(bandCount: 12, sampleRate: 48_000)
        let silence = [Float](repeating: 0.0, count: 800)

        for _ in 0..<10 {
            analyzer.pushSamples(silence)
            let out = analyzer.step(dt: 1.0 / 60.0)
            XCTAssertEqual(out.count, 12)
            XCTAssertTrue(out.allSatisfy { $0 == 0.0 })
        }

        // Sudden full-scale burst
        let burst = (0..<2048).map { i in
            Float(sin(2.0 * Double.pi * 440.0 * Double(i) / 48_000.0))
        }
        analyzer.pushSamples(burst)
        let peakOut = analyzer.step(dt: 1.0 / 60.0)
        XCTAssertTrue(peakOut.allSatisfy { $0.isFinite && $0 >= 0.0 && $0 <= 1.0 })
        XCTAssertGreaterThan(peakOut.max() ?? 0.0, 0.5)

        // Return to silence decays smoothly back to 0
        var lastMax: Float = peakOut.max() ?? 0.0
        for _ in 0..<15 {
            analyzer.pushSamples(silence)
            let out = analyzer.step(dt: 1.0 / 60.0)
            XCTAssertTrue(out.allSatisfy { $0.isFinite && $0 >= 0.0 && $0 <= 1.0 })
            lastMax = out.max() ?? 0.0
        }
        XCTAssertLessThan(lastMax, 0.01)
    }

    func testNonFiniteInputsAndMalformedProfile() {
        let shortProfile = TuningProfile(
            baseEdges: [20, 100],
            gains: [1.0],
            exponents: [1.0],
            punch: [1.0],
            windowCalibration: [1.0]
        )
        let malformedAnalyzer = SpectrumAnalyzer(bandCount: 10, sampleRate: .nan, tuningProfile: shortProfile)
        XCTAssertEqual(malformedAnalyzer.sampleRate, 48_000.0)
        XCTAssertEqual(malformedAnalyzer.bandCount, 10)
        malformedAnalyzer.pushSamples([.nan, .infinity, -.infinity, 0.5])
        let safeOut = malformedAnalyzer.step(dt: .nan)
        XCTAssertEqual(safeOut.count, 10)
        XCTAssertTrue(safeOut.allSatisfy { $0.isFinite && $0 >= 0.0 && $0 <= 1.0 })

        let analyzer = SpectrumAnalyzer(bandCount: 6, sampleRate: -44_100, reactivity: .infinity, inputGain: .nan)
        XCTAssertEqual(analyzer.sampleRate, 48_000.0)
        XCTAssertEqual(analyzer.inputGain, 1.0)
        XCTAssertEqual(analyzer.reactivity, 1.0)
        analyzer.inputGain = Double.nan
        XCTAssertEqual(analyzer.inputGain, 1.0)
        analyzer.pushSamples([Float](repeating: .nan, count: 2048))
        let out = analyzer.step(dt: 1.0 / 60.0)
        XCTAssertTrue(out.allSatisfy { $0 == 0.0 })
    }

    func testBandCountsSampleRatesAndFrameRates() {
        // Values < 6 are clamped to 6 so analyzer.bandCount == output.count always holds
        for requested in [-3, 0, 1, 4, 6, 7, 12, 18, 24, 36] {
            for sampleRate in [44_100.0, 48_000.0, 96_000.0] {
                let analyzer = SpectrumAnalyzer(bandCount: requested, sampleRate: sampleRate)
                XCTAssertEqual(analyzer.bandCount, max(6, requested))
                let pcm = (0..<1024).map { i in
                    Float(0.25 * sin(2.0 * Double.pi * 220.0 * Double(i) / sampleRate))
                }
                analyzer.pushSamples(pcm)
                for dt in [1.0 / 120.0, 1.0 / 60.0, 1.0 / 30.0, 0.0, -0.5, 10.0] {
                    let out = analyzer.step(dt: dt)
                    XCTAssertEqual(out.count, analyzer.bandCount)
                    XCTAssertTrue(out.allSatisfy { $0.isFinite && $0 >= 0.0 && $0 <= 1.0 })
                }
            }
        }
    }

    func testUnsafeBufferPointerOverloadMatchesArray() {
        let pcm = (0..<2048).map { i in
            Float(0.4 * sin(2.0 * Double.pi * 660.0 * Double(i) / 48_000.0))
        }
        let a = SpectrumAnalyzer(bandCount: 12, sampleRate: 48_000)
        let b = SpectrumAnalyzer(bandCount: 12, sampleRate: 48_000)

        a.pushSamples(pcm)
        pcm.withUnsafeBufferPointer { b.pushSamples($0) }

        let outA = a.step(dt: 1.0 / 60.0)
        let outB = b.step(dt: 1.0 / 60.0)
        XCTAssertEqual(outA, outB)
    }

    func testConcurrentPushAndStepSafety() {
        let analyzer = SpectrumAnalyzer(bandCount: 18, sampleRate: 48_000)
        let done = expectation(description: "Concurrent audio and UI loops finish")
        done.expectedFulfillmentCount = 2

        let chunk = (0..<512).map { i in
            Float(0.3 * sin(2.0 * Double.pi * 330.0 * Double(i) / 48_000.0))
        }

        DispatchQueue.global(qos: .userInteractive).async {
            for i in 0..<250 {
                if i % 2 == 0 {
                    chunk.withUnsafeBufferPointer { analyzer.pushSamples($0) }
                } else {
                    analyzer.pushSamples(chunk)
                }
            }
            done.fulfill()
        }

        DispatchQueue.global(qos: .userInitiated).async {
            for i in 0..<250 {
                analyzer.inputGain = (i % 2 == 0) ? 1.0 : 1.2
                let out = analyzer.step(dt: 1.0 / 60.0)
                XCTAssertEqual(out.count, 18)
                XCTAssertTrue(out.allSatisfy { $0.isFinite && $0 >= 0.0 && $0 <= 1.0 })
            }
            done.fulfill()
        }

        wait(for: [done], timeout: 10.0)
    }

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    @MainActor
    func testHostViewLifecycleAndPause() {
        let profile = TuningProfile(spring: .init(widthExpansion: 0.2))
        let view = CapsuleSpectrumHostView(capsuleCount: 6, tuningProfile: profile)
        view.frame = CGRect(x: 0, y: 0, width: 120, height: 60)
        view.layout()
        view.update(values: [0.2, 0.8, 1.0, .nan, 0.5, 0.1])
        view.isPaused = true
        view.isPaused = false
        XCTAssertEqual(view.capsuleCount, 6)
    }
    #endif

    func testAdaptiveLowEdge() {
        XCTAssertEqual(BandLayout.adaptiveLowEdge(count: 6, floor: 40), 40)
        XCTAssertEqual(BandLayout.adaptiveLowEdge(count: 7, floor: 40), 40, accuracy: 1)
        XCTAssertEqual(BandLayout.adaptiveLowEdge(count: 12, floor: 40), 52, accuracy: 1)
        XCTAssertEqual(BandLayout.adaptiveLowEdge(count: 18, floor: 40), 60)
        XCTAssertEqual(BandLayout.adaptiveLowEdge(count: 36, floor: 40), 60)
        for count in [7, 9, 12, 18, 21, 36] {
            let layout = BandLayout.make(count: count, binWidth: 44100.0 / 2048.0)
            XCTAssertEqual(layout.count, count)
            XCTAssertEqual(layout.edges[1], 81, accuracy: 1e-9)
        }
    }

    func testFirstBarFollowsKickAtWideCounts() {
        let sampleRate = 44100.0
        let analyzer = SpectrumAnalyzer(bandCount: 21, sampleRate: sampleRate)
        var out: [Float] = []
        var phase = 0
        for _ in 0..<30 {
            let pcm = (0..<735).map { i in
                Float(0.3 * sin(2.0 * Double.pi * 70.0 * Double(phase + i) / sampleRate))
            }
            phase += 735
            analyzer.pushSamples(pcm)
            out = analyzer.step(dt: 1.0 / 60.0)
        }
        XCTAssertEqual(out.count, 21)
        XCTAssertGreaterThan(out[0], 0.3)
    }

    struct GoldenVectorStep: Codable {
        let stepIndex: Int
        let pcm: [Float]
        let output: [Float]
    }

    struct GoldenVectorFile: Codable {
        let name: String
        let signal: String
        let bandCount: Int
        let sampleRate: Double
        let dt: Double
        let stepCount: Int
        let steps: [GoldenVectorStep]
    }

    func testGenerateAndExportGoldenVectors() throws {
        guard ProcessInfo.processInfo.environment["UPDATE_GOLDEN_VECTORS"] == "1" else {
            throw XCTSkip("Set UPDATE_GOLDEN_VECTORS=1 to regenerate committed golden vectors")
        }

        let sampleRate = 48000.0
        let dt = 1.0 / 60.0
        let stepCount = 60
        let chunkSize = Int(round(sampleRate * dt))

        let signals: [(name: String, pcm: [Float])] = [
            ("log_chirp", SyntheticSignals.logChirp(sampleRate: sampleRate, duration: 1.0)),
            ("short_pulse", SyntheticSignals.periodicPulses(sampleRate: sampleRate, duration: 1.0)),
            ("pink_noise", SyntheticSignals.pinkNoiseWithFadeout(sampleRate: sampleRate, duration: 1.0))
        ]

        let bandCounts = [6, 36]
        let outputDir = repoRootURL().appendingPathComponent("spec/golden-vectors")
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]

        for (sigName, pcm) in signals {
            for count in bandCounts {
                let analyzer = SpectrumAnalyzer(
                    bandCount: count,
                    sampleRate: sampleRate,
                    tuningProfile: .default
                )

                var steps: [GoldenVectorStep] = []
                steps.reserveCapacity(stepCount)

                for stepIdx in 0..<stepCount {
                    let start = stepIdx * chunkSize
                    let end = min(pcm.count, start + chunkSize)
                    let chunk = Array(pcm[start..<end])

                    analyzer.pushSamples(chunk)
                    let out = analyzer.step(dt: dt)

                    XCTAssertEqual(out.count, count)
                    for val in out {
                        XCTAssertGreaterThanOrEqual(val, 0.0)
                        XCTAssertLessThanOrEqual(val, 1.0001)
                    }

                    steps.append(GoldenVectorStep(
                        stepIndex: stepIdx,
                        pcm: chunk,
                        output: out
                    ))
                }

                let vectorFile = GoldenVectorFile(
                    name: "\(sigName)_\(count)bands",
                    signal: sigName,
                    bandCount: count,
                    sampleRate: sampleRate,
                    dt: dt,
                    stepCount: stepCount,
                    steps: steps
                )

                let fileURL = outputDir.appendingPathComponent("\(sigName)_\(count)bands.json")
                let data = try encoder.encode(vectorFile)
                try data.write(to: fileURL)
                XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path))
            }
        }
    }

    func testVerifyGoldenVectorsConsistency() throws {
        let vectorsDir = repoRootURL().appendingPathComponent("spec/golden-vectors")
        let decoder = JSONDecoder()
        let files = [
            "log_chirp_6bands.json",
            "log_chirp_36bands.json",
            "pink_noise_6bands.json",
            "pink_noise_36bands.json",
            "short_pulse_6bands.json",
            "short_pulse_36bands.json"
        ]

        for fileName in files {
            let fileURL = vectorsDir.appendingPathComponent(fileName)
            XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.path), "Missing golden vector: \(fileName)")
            let data = try Data(contentsOf: fileURL)
            let file = try decoder.decode(GoldenVectorFile.self, from: data)

            let analyzer = SpectrumAnalyzer(
                bandCount: file.bandCount,
                sampleRate: file.sampleRate,
                tuningProfile: .default
            )

            for step in file.steps {
                analyzer.pushSamples(step.pcm)
                let actual = analyzer.step(dt: file.dt)
                XCTAssertEqual(actual.count, step.output.count)
                for (a, e) in zip(actual, step.output) {
                    XCTAssertEqual(a, e, accuracy: 1e-6)
                }
            }
        }
    }
}
