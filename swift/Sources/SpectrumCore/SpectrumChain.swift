import Foundation
import os

/// Per-band spectrum state machine managing dynamic range compression, slow reference
/// envelope tracking, and transient attack boost.
///
/// All mutable state is synchronized internally with `OSAllocatedUnfairLock`, making
/// `SpectrumChain` safe to access from multiple threads.
public final class SpectrumChain: @unchecked Sendable {
    private struct State: Sendable {
        var gain: [Double]
        var exponent: [Double]
        var punch: [Double]
        var history: [[Double]]
        var historyHead: Int
        var slow: [Double]
        var valueBuffer: [Double]
        var smoothedBuffer: [Double]
        var output: [Float]
    }

    /// Number of bands configured when initializing the chain.
    public let bandCount: Int

    /// Frequency layout associated with this chain.
    public let layout: BandLayout

    private let stateLock: OSAllocatedUnfairLock<State>

    /// Current per-band linear gain values interpolated from the tuning profile.
    public var gain: [Double] {
        stateLock.withLock { $0.gain }
    }

    /// Current per-band power-law compression exponents.
    public var exponent: [Double] {
        stateLock.withLock { $0.exponent }
    }

    /// Current per-band transient attack boost weights.
    public var punch: [Double] {
        stateLock.withLock { $0.punch }
    }

    /// Most recent normalized output values in `[0, 1]`.
    public var output: [Float] {
        stateLock.withLock { $0.output }
    }

    /// Creates a spectrum chain for `layout` using calibration vectors from `profile`.
    public init(bandCount: Int, layout: BandLayout, profile: TuningProfile) {
        self.bandCount = bandCount
        self.layout = layout
        let centres = layout.centres
        let gain = centres.map { BandLayout.smoothCal(profile.gains, at: $0, baseEdges: profile.baseEdges) }
        let exponent = centres.map { BandLayout.smoothCal(profile.exponents, at: $0, baseEdges: profile.baseEdges) }
        let punch = centres.map { BandLayout.smoothCal(profile.punch, at: $0, baseEdges: profile.baseEdges) }

        let n = max(1, layout.count)
        let zeros = [Double](repeating: 0.0, count: n)
        self.stateLock = OSAllocatedUnfairLock(
            initialState: State(
                gain: gain,
                exponent: exponent,
                punch: punch,
                history: [zeros, zeros, zeros],
                historyHead: 0,
                slow: zeros,
                valueBuffer: zeros,
                smoothedBuffer: zeros,
                output: [Float](repeating: 0.0, count: n)
            )
        )
    }

    /// Recomputes per-band calibration vectors from `profile`.
    public func updateProfile(_ profile: TuningProfile) {
        let centres = layout.centres
        let newGain = centres.map { BandLayout.smoothCal(profile.gains, at: $0, baseEdges: profile.baseEdges) }
        let newExponent = centres.map { BandLayout.smoothCal(profile.exponents, at: $0, baseEdges: profile.baseEdges) }
        let newPunch = centres.map { BandLayout.smoothCal(profile.punch, at: $0, baseEdges: profile.baseEdges) }

        stateLock.withLock { state in
            state.gain = newGain
            state.exponent = newExponent
            state.punch = newPunch
        }
    }

    /// Consumes one tick of band energy accumulators and advances the chain by `dt` seconds.
    ///
    /// Non-finite inputs are handled safely without poisoning internal envelope state.
    /// `dt` is clamped to `[0.001, 0.2]` seconds.
    ///
    /// - Returns: Normalized band values in `[0, 1]`.
    @discardableResult
    public func step(
        acc: [Double],
        dt: Double,
        reactivity: Double,
        noiseGateScale: Double,
        profile: TuningProfile
    ) -> [Float] {
        stateLock.withLock { state in
            let n = state.output.count
            guard n > 0 else { return [] }

            // 1. Per-band dynamic range normalization
            for i in 0..<n {
                let rawEnergy = (i < acc.count) ? acc[i] : 0.0
                let energy = rawEnergy.isFinite ? max(0.0, rawEnergy) : 0.0
                let g = (i < state.gain.count && state.gain[i].isFinite) ? max(0.0, state.gain[i]) : 0.0
                let e = (i < state.exponent.count && state.exponent[i].isFinite) ? state.exponent[i] : 1.0
                let raw = energy * g
                let compressed = pow(max(0.0, raw), e)
                state.valueBuffer[i] = compressed.isFinite ? min(1.0, max(0.0, compressed)) : 0.0
            }

            // 2. Slow envelope tracking for quiet section detection
            let safeDt = dt.isFinite ? dt : 0.001
            let stepDt = max(0.001, min(0.2, safeDt))
            let slowTau = (profile.slowTau.isFinite && profile.slowTau > 1e-6) ? profile.slowTau : 0.8
            let alpha = 1.0 - exp(-stepDt / slowTau)
            for i in 0..<n {
                state.slow[i] += (state.valueBuffer[i] - state.slow[i]) * alpha
            }

            // 3. Attack boost against 3-tap reference envelope (newest first in ring)
            for i in 0..<n {
                state.smoothedBuffer[i] = 0.0
            }
            for (k, weight) in profile.referenceKernel.enumerated() where weight.isFinite {
                let tap = min(k, 2)
                let idx = (state.historyHead + tap) % 3
                for i in 0..<n {
                    state.smoothedBuffer[i] += weight * state.history[idx][i]
                }
            }

            let safeGateScale = noiseGateScale.isFinite ? max(0.0, noiseGateScale) : 1.0
            let safeReactivity = reactivity.isFinite ? max(0.0, reactivity) : 1.0
            let low = profile.deadbandLow * safeGateScale
            let high = profile.deadbandHigh * safeGateScale
            let gateLow = (profile.gateLow.isFinite && profile.gateLow > 1e-6) ? profile.gateLow : 0.35

            for i in 0..<n {
                let val = state.valueBuffer[i]
                let rise = max(0.0, val - state.smoothedBuffer[i])
                let gate = min(1.0, max(0.0, 1.0 - state.slow[i] / gateLow))
                let p = (i < state.punch.count && state.punch[i].isFinite) ? state.punch[i] : 0.0
                let amount = (p * gate + profile.punchBase) * safeReactivity
                let shape = (high > low) ? min(1.0, max(0.0, (rise - low) / (high - low))) : 1.0
                let boosted = val + amount * rise * shape
                state.output[i] = Float(boosted.isFinite ? min(1.0, max(0.0, boosted)) : 0.0)
            }

            // 4. Rotate preallocated history buffers without allocating (newest slot becomes historyHead)
            let newHead = (state.historyHead + 2) % 3
            for i in 0..<n {
                state.history[newHead][i] = state.valueBuffer[i]
            }
            state.historyHead = newHead

            return state.output
        }
    }

    /// Clears all envelope history and resets output values to zero.
    public func reset() {
        stateLock.withLock { state in
            let n = state.output.count
            for k in 0..<3 {
                for i in 0..<n {
                    state.history[k][i] = 0.0
                }
            }
            state.historyHead = 0
            for i in 0..<n {
                state.slow[i] = 0.0
                state.valueBuffer[i] = 0.0
                state.smoothedBuffer[i] = 0.0
                state.output[i] = 0.0
            }
        }
    }
}
