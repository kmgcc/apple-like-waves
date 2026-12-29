import Foundation
import os

/// Second-order damped harmonic oscillator physics solver.
public struct CapsuleSpringSolver: Sendable, Equatable {
    /// Undamped natural period `2 * pi / omega` in seconds (default `0.2282`).
    public var response: Double

    /// Damping ratio `zeta` (`< 1` underdamped, `1` critically damped, `> 1` overdamped).
    public var dampingFraction: Double

    /// Creates a spring solver from response period and damping ratio.
    public init(response: Double = 0.2282, dampingFraction: Double = 0.83) {
        self.response = response.isFinite ? max(0.001, response) : 0.2282
        self.dampingFraction = dampingFraction.isFinite ? max(0.0, dampingFraction) : 0.83
    }

    /// Convenience factory using characteristic settling duration and damping fraction.
    ///
    /// Maps settling duration to natural angular frequency using `omega = 8.95 / duration`.
    public static func fromDuration(_ duration: Double = 0.325, dampingFraction: Double = 0.83) -> CapsuleSpringSolver {
        let safeDuration = duration.isFinite ? max(0.01, duration) : 0.325
        let omega = 8.95 / safeDuration
        let response = (2.0 * Double.pi) / omega
        return CapsuleSpringSolver(response: response, dampingFraction: dampingFraction)
    }

    /// Evaluates the exact closed-form solution of `d'' + 2ζω·d' + ω²·d = 0` over time step `dt`.
    ///
    /// Returns the unchanged `(position, velocity)` pair if `omega <= 0`, `dt <= 0`, or any input is non-finite.
    public static func step(
        position: Double,
        velocity: Double,
        target: Double,
        omega: Double,
        zeta: Double,
        dt: Double
    ) -> (position: Double, velocity: Double) {
        guard position.isFinite, velocity.isFinite, target.isFinite,
              omega.isFinite, zeta.isFinite, dt.isFinite,
              omega > 0.0, dt > 0.0 else {
            let safePos = position.isFinite ? position : (target.isFinite ? target : 0.0)
            let safeVel = velocity.isFinite ? velocity : 0.0
            return (safePos, safeVel)
        }
        let d0 = position - target
        let v0 = velocity
        let edge: Double = 0.0001

        if zeta < 1.0 - edge {
            // Underdamped regime (organic bounce & overshoot)
            let omegaD = omega * sqrt(max(0.0, 1.0 - zeta * zeta))
            let e = exp(-zeta * omega * dt)
            let cosw = cos(omegaD * dt)
            let sinw = sin(omegaD * dt)
            let a = d0
            let b = (v0 + zeta * omega * d0) / max(1e-12, omegaD)
            let d = e * (a * cosw + b * sinw)
            let v = e * (-zeta * omega * (a * cosw + b * sinw) + omegaD * (-a * sinw + b * cosw))
            return (target + d, v)
        } else if zeta <= 1.0 + edge {
            // Critically damped regime
            let e = exp(-omega * dt)
            let a = d0
            let b = v0 + omega * d0
            let d = (a + b * dt) * e
            let v = (b - omega * (a + b * dt)) * e
            return (target + d, v)
        } else {
            // Overdamped regime (two distinct real roots)
            let s = sqrt(max(0.0, zeta * zeta - 1.0))
            let r1 = -omega * (zeta - s)
            let r2 = -omega * (zeta + s)
            let denom = r2 - r1
            let c2 = (abs(denom) > 1e-12) ? (v0 - r1 * d0) / denom : 0.0
            let c1 = d0 - c2
            let e1 = exp(r1 * dt)
            let e2 = exp(r2 * dt)
            let d = c1 * e1 + c2 * e2
            let v = c1 * r1 * e1 + c2 * r2 * e2
            return (target + d, v)
        }
    }
}

/// Multi-bar stateful spring dynamics follower with `dt` clamping (`dt <= 1/30 s`).
///
/// Mutable state is synchronized internally with `OSAllocatedUnfairLock`, making
/// `CapsuleSpringFollower` safe to access from multiple threads.
public final class CapsuleSpringFollower: @unchecked Sendable {
    private struct State: Sendable {
        var solver: CapsuleSpringSolver
        var positions: [Double]
        var velocities: [Double]
    }

    /// Number of tracked capsule bars.
    public let count: Int

    private let stateLock: OSAllocatedUnfairLock<State>

    /// Active spring solver parameters.
    public var solver: CapsuleSpringSolver {
        get { stateLock.withLock { $0.solver } }
        set { stateLock.withLock { $0.solver = newValue } }
    }

    /// Current simulated capsule positions.
    public var positions: [Double] {
        stateLock.withLock { $0.positions }
    }

    /// Current simulated capsule velocities.
    public var velocities: [Double] {
        stateLock.withLock { $0.velocities }
    }

    /// Creates a follower tracking `count` capsule bars.
    public init(count: Int = 6, solver: CapsuleSpringSolver = .fromDuration(0.325, dampingFraction: 0.83)) {
        let clampedCount = max(1, count)
        self.count = clampedCount
        self.stateLock = OSAllocatedUnfairLock(
            initialState: State(
                solver: solver,
                positions: [Double](repeating: 0.0, count: clampedCount),
                velocities: [Double](repeating: 0.0, count: clampedCount)
            )
        )
    }

    /// Advances the followers toward `targets` over elapsed duration `dt`.
    ///
    /// Clamps `dt` to `[0, 1/30]` seconds (matching the Web implementation) and sub-steps
    /// at up to 120 Hz (`dt <= 1/120 s`) for numerical stability after lag spikes or backgrounding.
    @discardableResult
    public func step(targets: [Double], dt rawDt: Double) -> [Double] {
        stateLock.withLock { state in
            guard rawDt.isFinite else { return state.positions }
            let dt = max(0.0, min(rawDt, 1.0 / 30.0))
            guard dt > 0.0 else { return state.positions }

            let omega = (2.0 * Double.pi) / max(0.001, state.solver.response)
            let zeta = state.solver.dampingFraction
            let maxStep: Double = 1.0 / 120.0
            let limit = min(count, targets.count)
            var remaining = dt

            while remaining > 0.0 {
                let stepDt = min(remaining, maxStep)
                for i in 0..<limit {
                    let target = targets[i].isFinite ? targets[i] : 0.0
                    let (newPos, newVel) = CapsuleSpringSolver.step(
                        position: state.positions[i],
                        velocity: state.velocities[i],
                        target: target,
                        omega: omega,
                        zeta: zeta,
                        dt: stepDt
                    )
                    state.positions[i] = newPos
                    state.velocities[i] = newVel
                }
                remaining -= stepDt
            }

            return state.positions
        }
    }

    /// Returns whether all compared bars have converged within the given position and velocity tolerances.
    public func isSettled(
        targets: [Double],
        positionEpsilon: Double = 0.0008,
        velocityEpsilon: Double = 0.0016
    ) -> Bool {
        stateLock.withLock { state in
            let limit = min(count, targets.count)
            for i in 0..<limit {
                let target = targets[i].isFinite ? targets[i] : 0.0
                if abs(target - state.positions[i]) > positionEpsilon { return false }
                if abs(state.velocities[i]) > velocityEpsilon { return false }
            }
            return true
        }
    }

    /// Resets all capsule positions to `initialValue` and velocities to `0.0`.
    public func reset(to initialValue: Double = 0.0) {
        let safeValue = initialValue.isFinite ? initialValue : 0.0
        stateLock.withLock { state in
            for i in 0..<count {
                state.positions[i] = safeValue
                state.velocities[i] = 0.0
            }
        }
    }
}
