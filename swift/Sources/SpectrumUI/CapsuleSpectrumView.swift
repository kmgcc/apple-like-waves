import SwiftUI
import SpectrumCore

/// Holds mutable animation state across `TimelineView` frames without triggering
/// SwiftUI `@State` mutations during rendering.
@MainActor
private final class SpectrumViewAnimator {
    var follower: CapsuleSpringFollower?
    var lastTimestamp: TimeInterval?
    var targets: [Double] = []
    var playSolver: CapsuleSpringSolver?
    var pauseSolver: CapsuleSpringSolver?
    var cachedSpring: TuningProfile.SpringSettings?

    func ensureSolvers(for spring: TuningProfile.SpringSettings) -> (play: CapsuleSpringSolver, pause: CapsuleSpringSolver) {
        if cachedSpring != spring || playSolver == nil || pauseSolver == nil {
            cachedSpring = spring
            playSolver = .fromDuration(spring.duration, dampingFraction: spring.damping)
            pauseSolver = .fromDuration(spring.pauseDuration, dampingFraction: spring.pauseDamping)
        }
        return (playSolver!, pauseSolver!)
    }

    func step(
        values: [Float],
        isPaused: Bool,
        spring: TuningProfile.SpringSettings,
        timestamp: TimeInterval
    ) -> (positions: [Double], count: Int) {
        let count = max(1, values.count)
        let solvers = ensureSolvers(for: spring)
        let activeSolver = isPaused ? solvers.pause : solvers.play

        let activeFollower: CapsuleSpringFollower
        if let existing = follower, existing.count == count {
            activeFollower = existing
        } else {
            let newFollower = CapsuleSpringFollower(count: count, solver: activeSolver)
            follower = newFollower
            activeFollower = newFollower
        }

        let dt: Double
        if let prev = lastTimestamp {
            let rawDt = timestamp - prev
            dt = rawDt.isFinite ? min(1.0 / 30.0, max(0.0, rawDt)) : 0.0
        } else {
            dt = 1.0 / 60.0
        }
        lastTimestamp = timestamp

        activeFollower.solver = activeSolver

        if targets.count != count {
            targets = [Double](repeating: 0.0, count: count)
        }

        if isPaused {
            for i in 0..<count {
                targets[i] = 0.0
            }
        } else {
            for i in 0..<count {
                let raw = i < values.count ? Double(values[i]) : 0.0
                targets[i] = raw.isFinite ? min(1.0, max(0.0, raw)) : 0.0
            }
        }

        let positions = activeFollower.step(targets: targets, dt: dt)
        return (positions, count)
    }
}

/// SwiftUI view that renders spectrum capsules with second-order spring dynamics
/// and a smooth collapse transition when paused.
///
/// Pass normalized target values in `[0, 1]` produced by `SpectrumAnalyzer.step(dt:)`.
/// Spring state lives in an internal animator object updated on the main actor inside
/// `TimelineView(.animation)`, avoiding per-frame `@State` invalidation of parent views.
public struct CapsuleSpectrumView: View {
    /// Normalized target heights in `[0, 1]`, one per capsule bar.
    public let values: [Float]

    /// When `true`, capsules collapse smoothly toward circular dots using the pause spring settings.
    public let isPaused: Bool

    /// Base capsule width in points (default `4.0`).
    public let capsuleWidth: CGFloat

    /// Horizontal gap between adjacent capsules in points (default `3.0`).
    public let capsuleSpacing: CGFloat

    /// Capsule fill color (default `.primary` so bars stay visible in light and dark appearances).
    public let barColor: Color

    /// Tuning profile supplying spring duration, damping, and width expansion parameters.
    public let tuningProfile: TuningProfile

    @State private var animator = SpectrumViewAnimator()

    /// Creates a capsule spectrum view.
    ///
    /// - Parameters:
    ///   - values: Normalized target heights in `[0, 1]`.
    ///   - isPaused: Whether playback is paused (default `false`).
    ///   - capsuleWidth: Base capsule width in points (default `4.0`).
    ///   - capsuleSpacing: Horizontal gap between capsules in points (default `3.0`).
    ///   - barColor: Capsule fill color (default `.primary`).
    ///   - tuningProfile: Tuning profile supplying spring settings (default `.default`).
    public init(
        values: [Float],
        isPaused: Bool = false,
        capsuleWidth: CGFloat = 4.0,
        capsuleSpacing: CGFloat = 3.0,
        barColor: Color = .primary,
        tuningProfile: TuningProfile = .default
    ) {
        self.values = values
        self.isPaused = isPaused
        self.capsuleWidth = capsuleWidth
        self.capsuleSpacing = capsuleSpacing
        self.barColor = barColor
        self.tuningProfile = tuningProfile
    }

    public var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let result = animator.step(
                    values: values,
                    isPaused: isPaused,
                    spring: tuningProfile.spring,
                    timestamp: timeline.date.timeIntervalSinceReferenceDate
                )

                let metrics = CapsuleMetrics.centered(
                    bounds: CGRect(origin: .zero, size: size),
                    count: result.count,
                    capsuleWidth: capsuleWidth,
                    capsuleSpacing: capsuleSpacing,
                    widthExpansion: CGFloat(tuningProfile.spring.widthExpansion)
                )

                for i in 0..<result.count {
                    let rect = metrics.frame(for: i, normalizedHeight: CGFloat(result.positions[i]))
                    let path = Path(roundedRect: rect, cornerRadius: rect.width * 0.5)
                    context.fill(path, with: .color(barColor))
                }
            }
        }
    }
}

/// Naming alias for ``CapsuleSpectrumView``.
public typealias AlwaveSpectrumView = CapsuleSpectrumView
