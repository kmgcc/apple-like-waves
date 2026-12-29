import Foundation
import os
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// High-level spectrum analyzer providing a symmetrical `pushSamples` / `step` DSP pipeline.
///
/// ## Thread Safety
/// `SpectrumAnalyzer` is safe to use across threads:
/// - `pushSamples` overloads acquire only a short unfair lock around the circular ring buffer
///   and perform no heap allocations, so audio callbacks do not wait on FFT work.
/// - ``step(dt:)`` snapshots the ring buffer under that brief lock, then performs FFT analysis
///   and chain updates using preallocated scratch buffers protected by a separate analysis lock.
/// - Mutable parameters (``reactivity``, ``noiseGateScale``, ``inputGain``, ``tuningProfile``)
///   are synchronized under the analysis lock.
public final class SpectrumAnalyzer: @unchecked Sendable {
    private struct AnalysisState: Sendable {
        var reactivity: Double
        var noiseGateScale: Double
        var inputGain: Double
        var tuningProfile: TuningProfile
        var windowBuffer: [Float]
        var fftWorkspace: RealFFT.Workspace
        var magnitudesBuffer: [Float]
        var baseMagsBuffer: [Double]
        var coarseBuffer: [Double]
        var rowsBuffer: [Double]
        var accBuffer: [Double]
        var zeroAccBuffer: [Double]
        var wholeParentFlags: [Bool]
    }

    /// Number of output frequency bands. Values below `6` are clamped to `6` so `bandCount`
    /// always matches the length of the array returned by ``step(dt:)``.
    ///
    /// Visual tuning is calibrated for `6...36` bands.
    public let bandCount: Int

    /// Input PCM sample rate in Hz.
    public let sampleRate: Double

    /// Fixed FFT analysis window size in samples (`2048`).
    public let windowSize: Int = 2048

    /// Multiplier for transient attack boost (non-negative, default `1.0`).
    /// Non-finite assignments are ignored.
    public var reactivity: Double {
        get { stateLock.withLock { $0.reactivity } }
        set {
            guard newValue.isFinite else { return }
            stateLock.withLock { $0.reactivity = max(0.0, newValue) }
        }
    }

    /// Multiplier for the transient boost soft deadband thresholds (non-negative, default `1.0`).
    /// Non-finite assignments are ignored.
    public var noiseGateScale: Double {
        get { stateLock.withLock { $0.noiseGateScale } }
        set {
            guard newValue.isFinite else { return }
            stateLock.withLock { $0.noiseGateScale = max(0.0, newValue) }
        }
    }

    /// Pre-analysis input gain multiplier applied before nonlinear compression (non-negative, default `1.0`).
    /// Non-finite assignments are ignored.
    public var inputGain: Double {
        get { stateLock.withLock { $0.inputGain } }
        set {
            guard newValue.isFinite else { return }
            stateLock.withLock { $0.inputGain = max(0.0, newValue) }
        }
    }

    /// Active tuning profile controlling calibration curves and envelope timing.
    public var tuningProfile: TuningProfile {
        get { stateLock.withLock { $0.tuningProfile } }
        set {
            let baseEdges = newValue.baseEdges.count >= 7 ? newValue.baseEdges : BandLayout.defaultBaseEdges
            let flags = (0..<layout.count).map {
                layout.isWholeParentBand(index: $0, baseEdges: baseEdges)
            }
            stateLock.withLock { state in
                state.tuningProfile = newValue
                state.wholeParentFlags = flags
            }
            chain.updateProfile(newValue)
        }
    }

    private let ringLock: OSAllocatedUnfairLock<CircularBuffer>
    private let stateLock: OSAllocatedUnfairLock<AnalysisState>
    private let fft: RealFFT
    private let layout: BandLayout
    private let baseLayout: BandLayout
    private let cachedDensityScale: [Double]
    private let chain: SpectrumChain

    /// Creates a spectrum analyzer.
    ///
    /// - Parameters:
    ///   - bandCount: Desired number of output bands (clamped to a minimum of `6`; tuned for `6...36`).
    ///   - sampleRate: Input PCM sample rate in Hz. Non-positive or non-finite values fall back to `48000.0`.
    ///   - tuningProfile: Calibration and envelope profile (defaults to ``TuningProfile/default``).
    ///   - reactivity: Initial transient attack boost multiplier (default `1.0`).
    ///   - noiseGateScale: Initial soft deadband scaling factor (default `1.0`).
    ///   - inputGain: Initial pre-analysis input gain multiplier (default `1.0`).
    public init(
        bandCount: Int = 6,
        sampleRate: Double = 48000.0,
        tuningProfile: TuningProfile = .default,
        reactivity: Double = 1.0,
        noiseGateScale: Double = 1.0,
        inputGain: Double = 1.0
    ) {
        let count = max(6, bandCount)
        let safeSampleRate = (sampleRate.isFinite && sampleRate > 0.0) ? sampleRate : 48000.0
        self.bandCount = count
        self.sampleRate = safeSampleRate

        self.ringLock = OSAllocatedUnfairLock(initialState: CircularBuffer(capacity: 2048))
        guard let fftInstance = RealFFT(fftSize: 2048) else {
            fatalError("Failed to initialize RealFFT with size 2048")
        }
        self.fft = fftInstance

        let binWidth = safeSampleRate / 2048.0
        let baseEdges = tuningProfile.baseEdges.count >= 7 ? tuningProfile.baseEdges : BandLayout.defaultBaseEdges
        self.baseLayout = BandLayout(
            edges: baseEdges,
            parent: Array(0..<max(0, baseEdges.count - 1)),
            binWidth: binWidth
        )

        let computedLayout = BandLayout.make(
            count: count,
            binWidth: binWidth,
            baseEdges: baseEdges,
            lowEdge: tuningProfile.multiBandLowEdge
        )
        self.layout = computedLayout

        self.cachedDensityScale = computedLayout.densityScale
        let wholeParentFlags = (0..<computedLayout.count).map {
            computedLayout.isWholeParentBand(index: $0, baseEdges: baseEdges)
        }

        let safeReactivity = reactivity.isFinite ? max(0.0, reactivity) : 1.0
        let safeNoiseGate = noiseGateScale.isFinite ? max(0.0, noiseGateScale) : 1.0
        let safeInputGain = inputGain.isFinite ? max(0.0, inputGain) : 1.0

        self.stateLock = OSAllocatedUnfairLock(
            initialState: AnalysisState(
                reactivity: safeReactivity,
                noiseGateScale: safeNoiseGate,
                inputGain: safeInputGain,
                tuningProfile: tuningProfile,
                windowBuffer: [Float](repeating: 0.0, count: 2048),
                fftWorkspace: RealFFT.Workspace(fftSize: 2048),
                magnitudesBuffer: [Float](repeating: 0.0, count: fftInstance.halfSize),
                baseMagsBuffer: [Double](repeating: 0.0, count: self.baseLayout.count),
                coarseBuffer: [Double](repeating: 0.0, count: min(6, self.baseLayout.count)),
                rowsBuffer: [Double](repeating: 0.0, count: computedLayout.count),
                accBuffer: [Double](repeating: 0.0, count: max(count, computedLayout.count)),
                zeroAccBuffer: [Double](repeating: 0.0, count: max(count, computedLayout.count)),
                wholeParentFlags: wholeParentFlags
            )
        )

        self.chain = SpectrumChain(
            bandCount: count,
            layout: computedLayout,
            profile: tuningProfile
        )
    }

    /// Pushes new mono PCM samples into the circular buffer.
    ///
    /// Safe to call from an audio callback concurrently with ``step(dt:)``.
    /// Non-finite samples (`NaN`, `±Infinity`) are sanitized to `0.0`.
    public func pushSamples(_ pcm: [Float]) {
        guard !pcm.isEmpty else { return }
        ringLock.withLock { $0.push(pcm) }
    }

    /// Convenience labeled overload matching `pushSamples(pcm:)`.
    public func pushSamples(pcm: [Float]) {
        pushSamples(pcm)
    }

    /// Pushes new mono PCM samples directly from a contiguous buffer pointer without allocating.
    ///
    /// Ideal for `AVAudioPCMBuffer.floatChannelData` callbacks where avoiding heap allocations matters.
    public func pushSamples(_ pcm: UnsafeBufferPointer<Float>) {
        guard !pcm.isEmpty else { return }
        ringLock.withLockUnchecked { $0.push(pcm) }
    }

    /// Analyzes the latest PCM window and advances envelope dynamics by `dt` seconds.
    ///
    /// - Parameter dt: Elapsed time since the previous call in seconds. Non-finite values
    ///   fall back safely inside the chain; values are clamped to `[0.001, 0.2]`.
    /// - Returns: Normalized band heights in `[0, 1]` with length equal to ``bandCount``.
    public func step(dt: Double) -> [Float] {
        stateLock.withLock { state in
            // Copy out the latest window quickly so the audio callback is never blocked by FFT work.
            ringLock.withLockUnchecked { $0.copyLatest(into: &state.windowBuffer) }

            let ok = fft.computeMagnitudes(
                samples: state.windowBuffer,
                workspace: &state.fftWorkspace,
                into: &state.magnitudesBuffer
            )

            let profile = state.tuningProfile
            guard ok else {
                return chain.step(
                    acc: state.zeroAccBuffer,
                    dt: dt,
                    reactivity: state.reactivity,
                    noiseGateScale: state.noiseGateScale,
                    profile: profile
                )
            }

            let binWidth = sampleRate / 2048.0

            // Coarse 6-band baseline calculation
            RealFFT.bands(
                magnitudes: state.magnitudesBuffer,
                binWidth: binWidth,
                layout: baseLayout,
                cleanAssignment: false,
                into: &state.baseMagsBuffer
            )

            let coarseCount = min(6, state.baseMagsBuffer.count)
            for i in 0..<coarseCount {
                let cal = i < profile.windowCalibration.count ? profile.windowCalibration[i] : 1.0
                let safeCal = (cal.isFinite && cal > 1e-9) ? cal : 1.0
                state.coarseBuffer[i] = state.baseMagsBuffer[i] / safeCal
            }

            let accCount: Int
            if bandCount <= 6 {
                accCount = coarseCount
                for i in 0..<coarseCount {
                    state.accBuffer[i] = state.coarseBuffer[i]
                }
            } else {
                RealFFT.bands(
                    magnitudes: state.magnitudesBuffer,
                    binWidth: binWidth,
                    layout: layout,
                    cleanAssignment: true,
                    into: &state.rowsBuffer
                )
                accCount = layout.count
                for i in 0..<accCount {
                    let p = i < layout.parent.count ? min(max(layout.parent[i], 0), 5) : 0
                    let cal = p < profile.windowCalibration.count ? profile.windowCalibration[p] : 1.0
                    let safeCal = (cal.isFinite && cal > 1e-9) ? cal : 1.0
                    if i < state.wholeParentFlags.count && state.wholeParentFlags[i] {
                        state.accBuffer[i] = p < coarseCount ? state.coarseBuffer[p] : 0.0
                    } else {
                        let weight = i < cachedDensityScale.count ? cachedDensityScale[i] : 1.0
                        state.accBuffer[i] = state.rowsBuffer[i] * weight / safeCal * profile.subBandTrim
                    }
                }
            }

            if state.inputGain != 1.0 {
                let g = max(0.0, state.inputGain)
                for i in 0..<accCount {
                    state.accBuffer[i] *= g
                }
            }

            return chain.step(
                acc: state.accBuffer,
                dt: dt,
                reactivity: state.reactivity,
                noiseGateScale: state.noiseGateScale,
                profile: profile
            )
        }
    }

    /// Resets the ring buffer, envelope history, and output values to zeroes.
    public func reset() {
        ringLock.withLock { $0.clear() }
        chain.reset()
    }

    /// Calculates a recommended capsule count for a given display width.
    ///
    /// Uses `baseline` bars up to `baseWidth`, then adds 1 bar per `step` points of extra width.
    #if canImport(CoreGraphics)
    public static func recommendedBandCount(
        width: CGFloat,
        baseline: Int = 6,
        baseWidth: CGFloat = 168.0,
        step: CGFloat = 28.0
    ) -> Int {
        guard width.isFinite, baseWidth.isFinite, step.isFinite, width > baseWidth, step > 0 else {
            return baseline
        }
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
        guard width.isFinite, baseWidth.isFinite, step.isFinite, width > baseWidth, step > 0 else {
            return baseline
        }
        let extra = Int(floor((width - baseWidth) / step))
        return baseline + max(0, extra)
    }
    #endif
}
