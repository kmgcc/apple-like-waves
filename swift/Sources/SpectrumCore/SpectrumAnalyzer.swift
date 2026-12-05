import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// How band counts between 7 and 35 are produced.
public enum BandMode: String, Sendable, CaseIterable {
    /// Analyze the 36 fine sub-bands and fold them into the requested count by quadratic mean,
    /// so every bar covers its share of the spectrum and the first bar is never pinned to the
    /// narrowest bass slice (one FFT bin at 44.1 kHz). The default.
    case folded
    /// Split the spectrum into exactly `bandCount` bands (the behavior before 1.2.0).
    case exact
}

/// Folds fine band values into `count` bars: each bar takes the quadratic mean of the source
/// bands its share of the row covers (partly covered ones weighted by overlap), so peaks still
/// read. Returns the values unchanged when there are not more of them than `count`.
public func foldBands(_ values: [Float], count: Int) -> [Float] {
    let target = max(1, count)
    guard values.count > target else { return values }
    let n = Double(values.count)
    let t = Double(target)
    return (0..<target).map { bar in
        let lo = Double(bar) * n / t
        let hi = Double(bar + 1) * n / t
        var sum = 0.0
        var weight = 0.0
        var i = Int(lo)
        while i < values.count, Double(i) < hi {
            let overlap = min(hi, Double(i + 1)) - max(lo, Double(i))
            if overlap > 0 {
                let v = Double(min(1, max(0, values[i])))
                sum += v * v * overlap
                weight += overlap
            }
            i += 1
        }
        return Float(weight > 0 ? (sum / weight).squareRoot() : 0)
    }
}

/// High-level spectrum analyzer providing symmetrical push / step audio visualization DSP.
public final class SpectrumAnalyzer: @unchecked Sendable {
    /// The fine sub-band count that `.folded` mode analyzes.
    public static let foldedSourceBandCount = 36

    public let bandCount: Int
    public let bandMode: BandMode
    public let sampleRate: Double
    public let windowSize: Int = 2048
    /// Bands the chain runs on: 36 when folding, otherwise `bandCount`.
    private let analysisCount: Int

    public var reactivity: Double {
        didSet {
            reactivity = max(0.0, reactivity)
        }
    }

    public var noiseGateScale: Double {
        didSet {
            noiseGateScale = max(0.0, noiseGateScale)
        }
    }

    public var inputGain: Double {
        didSet {
            inputGain = max(0.0, inputGain)
        }
    }

    public var tuningProfile: TuningProfile {
        didSet {
            chain.updateProfile(tuningProfile)
        }
    }

    private var circularBuffer: CircularBuffer
    private let fft: RealFFT
    private let layout: BandLayout
    private let baseLayout: BandLayout
    private let chain: SpectrumChain

    public init(
        bandCount: Int = 6,
        sampleRate: Double = 48000.0,
        tuningProfile: TuningProfile = .default,
        reactivity: Double = 1.0,
        noiseGateScale: Double = 1.0,
        inputGain: Double = 1.0,
        bandMode: BandMode = .folded
    ) {
        let count = max(1, bandCount)
        self.bandCount = count
        self.bandMode = bandMode
        let analysisCount = bandMode == .folded && count > 6 && count < Self.foldedSourceBandCount
            ? Self.foldedSourceBandCount
            : count
        self.analysisCount = analysisCount
        self.sampleRate = max(1.0, sampleRate)
        self.tuningProfile = tuningProfile
        self.reactivity = max(0.0, reactivity)
        self.noiseGateScale = max(0.0, noiseGateScale)
        self.inputGain = max(0.0, inputGain)

        self.circularBuffer = CircularBuffer(capacity: 2048)
        guard let fftInstance = RealFFT(fftSize: 2048) else {
            fatalError("Failed to initialize RealFFT with size 2048")
        }
        self.fft = fftInstance

        let binWidth = self.sampleRate / 2048.0
        self.baseLayout = BandLayout(
            edges: tuningProfile.baseEdges,
            parent: Array(0..<max(0, tuningProfile.baseEdges.count - 1)),
            binWidth: binWidth
        )

        self.layout = BandLayout.make(
            count: analysisCount,
            binWidth: binWidth,
            baseEdges: tuningProfile.baseEdges,
            lowEdge: tuningProfile.multiBandLowEdge
        )

        self.chain = SpectrumChain(
            bandCount: analysisCount,
            layout: self.layout,
            profile: tuningProfile
        )
    }

    private func fold(_ values: [Float]) -> [Float] {
        analysisCount == bandCount ? values : foldBands(values, count: bandCount)
    }

    /// Pushes new mono PCM samples into the circular buffer.
    public func pushSamples(_ pcm: [Float]) {
        circularBuffer.push(pcm)
    }

    /// Symmetrical convenience overload.
    public func pushSamples(pcm: [Float]) {
        pushSamples(pcm)
    }

    /// Analyzes the current buffer and advances dynamic simulation by `dt` seconds.
    /// Returns normalized band values in [0, 1].
    public func step(dt: Double) -> [Float] {
        let window = circularBuffer.snapshot()
        let mags = fft.computeMagnitudes(samples: window)

        guard !mags.isEmpty else {
            return fold(chain.step(
                acc: [Double](repeating: 0.0, count: analysisCount),
                dt: dt,
                reactivity: reactivity,
                noiseGateScale: noiseGateScale,
                profile: tuningProfile
            ))
        }

        let binWidth = sampleRate / 2048.0

        // Coarse 6-band baseline calculation
        let baseMags = RealFFT.bands(
            magnitudes: mags,
            binWidth: binWidth,
            layout: baseLayout,
            cleanAssignment: false
        )

        let coarse = (0..<min(6, baseMags.count)).map {
            baseMags[$0] / tuningProfile.windowCalibration[$0]
        }

        var acc: [Double]
        if analysisCount <= 6 {
            acc = coarse
        } else {
            let rows = RealFFT.bands(
                magnitudes: mags,
                binWidth: binWidth,
                layout: layout,
                cleanAssignment: true
            )
            let weights = layout.densityScale
            acc = [Double](repeating: 0.0, count: layout.count)
            for i in 0..<layout.count {
                let p = min(max(layout.parent[i], 0), 5)
                let scale = tuningProfile.windowCalibration[p]
                if layout.isWholeParentBand(index: i, baseEdges: tuningProfile.baseEdges) {
                    acc[i] = coarse[p]
                } else {
                    acc[i] = rows[i] * weights[i] / scale * tuningProfile.subBandTrim
                }
            }
        }

        if inputGain != 1.0 {
            let g = max(0.0, inputGain)
            for i in 0..<acc.count {
                acc[i] *= g
            }
        }

        return fold(chain.step(
            acc: acc,
            dt: dt,
            reactivity: reactivity,
            noiseGateScale: noiseGateScale,
            profile: tuningProfile
        ))
    }

    /// Resets all buffers, histories, and envelope states.
    public func reset() {
        circularBuffer.clear()
        chain.reset()
    }

    /// UI layout helper: calculates recommended band count for a given display width.
    /// Follows baseline 6 bars with +1 bar per 28 pt of additional width beyond 168 pt.
    #if canImport(CoreGraphics)
    public static func recommendedBandCount(
        width: CGFloat,
        baseline: Int = 6,
        baseWidth: CGFloat = 168.0,
        step: CGFloat = 28.0
    ) -> Int {
        guard width > baseWidth, step > 0 else { return baseline }
        let extra = Int(floor((width - baseWidth) / step))
        return baseline + max(0, extra)
    }
    #else
    public static func recommendedBandCount(
        width: Double,
        baseline: Int = 6,
        baseWidth: Double = 168.0,
        step: Double = 28.0
    ) -> Int {
        guard width > baseWidth, step > 0 else { return baseline }
        let extra = Int(floor((width - baseWidth) / step))
        return baseline + max(0, extra)
    }
    #endif
}
