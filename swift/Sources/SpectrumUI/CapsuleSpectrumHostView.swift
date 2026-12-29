import Foundation
import SpectrumCore
#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
import QuartzCore

/// `CALayer`-backed `NSView` for rendering responsive spectrum capsule bars on macOS.
///
/// ## Thread Safety & Lifecycle
/// `CapsuleSpectrumHostView` is isolated to `@MainActor`. Call ``update(values:)`` from the
/// main thread. Its internal `CADisplayLink` starts automatically when attached to a window,
/// pauses itself once all springs settle, and is invalidated when removed from its window.
@available(macOS 14.0, *)
@MainActor
public final class CapsuleSpectrumHostView: NSView {
    /// Number of rendered capsule layers.
    public let capsuleCount: Int

    /// Base capsule width in points (default `4.0`).
    public var capsuleWidth: CGFloat = 4.0 { didSet { refreshGeometry() } }

    /// Horizontal gap between adjacent capsules in points (default `3.0`).
    public var capsuleSpacing: CGFloat = 3.0 { didSet { refreshGeometry() } }

    /// Fill color applied to every capsule layer (default `.white`).
    public var barColor: NSColor = .white { didSet { applyColors() } }

    /// When `true`, capsules collapse smoothly toward circular dots using pause spring settings.
    public var isPaused: Bool = false {
        didSet {
            if isPaused != oldValue {
                activeSolver = isPaused ? pauseSolver : playSolver
                wakeLink()
            }
        }
    }

    private let widthExpansion: CGFloat
    private let zeroTargets: [Double]
    private let rootLayer = CALayer()
    private var capsuleLayers: [CALayer] = []
    private var follower: CapsuleSpringFollower
    private var targets: [Double]

    private let playSolver: CapsuleSpringSolver
    private let pauseSolver: CapsuleSpringSolver
    private var activeSolver: CapsuleSpringSolver {
        didSet {
            follower.solver = activeSolver
        }
    }

    private var frameLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0
    private var metrics: CapsuleMetrics?

    /// Creates a capsule spectrum host view.
    ///
    /// - Parameters:
    ///   - capsuleCount: Number of capsule bars (clamped to at least `1`).
    ///   - tuningProfile: Tuning profile supplying spring and width-expansion settings.
    public init(
        capsuleCount: Int = 6,
        tuningProfile: TuningProfile = .default
    ) {
        let count = max(1, capsuleCount)
        self.capsuleCount = count
        self.widthExpansion = CGFloat(tuningProfile.spring.widthExpansion)
        self.zeroTargets = [Double](repeating: 0.0, count: count)
        self.playSolver = .fromDuration(
            tuningProfile.spring.duration,
            dampingFraction: tuningProfile.spring.damping
        )
        self.pauseSolver = .fromDuration(
            tuningProfile.spring.pauseDuration,
            dampingFraction: tuningProfile.spring.pauseDamping
        )
        self.activeSolver = self.playSolver
        self.follower = CapsuleSpringFollower(count: count, solver: self.playSolver)
        self.targets = [Double](repeating: 0.0, count: count)

        super.init(frame: .zero)

        wantsLayer = true
        layer = CALayer()
        layer?.masksToBounds = false
        rootLayer.masksToBounds = false
        layer?.addSublayer(rootLayer)

        buildLayers()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                frameLink?.invalidate()
                frameLink = nil
            }
        }
    }

    /// Updates target spectrum heights (normalized in `[0, 1]`) and wakes the display link.
    public func update(values: [Float]) {
        for i in 0..<min(capsuleCount, values.count) {
            let raw = values[i]
            targets[i] = raw.isFinite ? Double(min(1.0, max(0.0, raw))) : 0.0
        }
        wakeLink()
    }

    private func buildLayers() {
        capsuleLayers.forEach { $0.removeFromSuperlayer() }
        capsuleLayers = (0..<capsuleCount).map { _ in
            let l = CALayer()
            l.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            l.actions = [
                "bounds": NSNull(),
                "position": NSNull(),
                "frame": NSNull(),
                "backgroundColor": NSNull(),
                "cornerRadius": NSNull()
            ]
            rootLayer.addSublayer(l)
            return l
        }
        applyColors()
        refreshGeometry()
    }

    private func applyColors() {
        let cg = barColor.cgColor
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for l in capsuleLayers {
            l.backgroundColor = cg
        }
        CATransaction.commit()
    }

    public override func layout() {
        super.layout()
        updateBackingScale()
        refreshGeometry()
        renderHeights()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateBackingScale()
        refreshGeometry()
        if window != nil {
            lastTick = 0
            wakeLink()
        } else {
            frameLink?.invalidate()
            frameLink = nil
            lastTick = 0
        }
    }

    private func updateBackingScale() {
        let dpr = window?.backingScaleFactor ?? 2.0
        rootLayer.contentsScale = dpr
        for l in capsuleLayers {
            l.contentsScale = dpr
        }
    }

    private func refreshGeometry() {
        guard bounds.width > 0, bounds.height > 0, !capsuleLayers.isEmpty else { return }
        let m = CapsuleMetrics.centered(
            bounds: bounds,
            count: capsuleCount,
            capsuleWidth: capsuleWidth,
            capsuleSpacing: capsuleSpacing,
            widthExpansion: widthExpansion
        )
        metrics = m
        rootLayer.frame = bounds

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<capsuleCount {
            let f = m.frame(for: i, normalizedHeight: 0)
            let layer = capsuleLayers[i]
            layer.position = CGPoint(x: f.midX, y: f.midY)
            layer.bounds = CGRect(x: 0, y: 0, width: f.width, height: f.height)
            layer.cornerRadius = f.width * 0.5
        }
        CATransaction.commit()
    }

    private func renderHeights() {
        guard let m = metrics, !capsuleLayers.isEmpty else { return }
        let positions = follower.positions

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in 0..<capsuleCount {
            let f = m.frame(for: i, normalizedHeight: CGFloat(positions[i]))
            let layer = capsuleLayers[i]
            layer.bounds = CGRect(x: 0, y: 0, width: f.width, height: f.height)
            layer.cornerRadius = f.width * 0.5
        }
        CATransaction.commit()
    }

    private func wakeLink() {
        if frameLink == nil, window != nil {
            let link = displayLink(target: self, selector: #selector(handleFrame(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .current, forMode: .common)
            frameLink = link
        }
        frameLink?.isPaused = false
    }

    @objc private func handleFrame(_ link: CADisplayLink) {
        let now = link.timestamp
        let rawDt = (lastTick > 0) ? (now - lastTick) : (1.0 / 60.0)
        lastTick = now
        let dt = rawDt.isFinite ? max(0.0, min(rawDt, 1.0 / 30.0)) : (1.0 / 60.0)

        let effectiveTargets = isPaused ? zeroTargets : targets
        follower.step(targets: effectiveTargets, dt: dt)
        renderHeights()

        if follower.isSettled(targets: effectiveTargets) {
            frameLink?.isPaused = true
            lastTick = 0
        }
    }
}

/// Naming alias for ``CapsuleSpectrumHostView``.
@available(macOS 14.0, *)
public typealias AlwaveSpectrumHostView = CapsuleSpectrumHostView
#endif
