import Foundation
#if canImport(CoreGraphics)
import CoreGraphics

/// Geometric metrics for laying out and rendering capsule bars inside a bounding rectangle.
public struct CapsuleMetrics: Sendable, Equatable {
    /// Base capsule width in points when normalized height is `0`.
    public var barWidth: CGFloat

    /// Horizontal gap between adjacent capsules in points.
    public var spacing: CGFloat

    /// Minimum capsule height in points (defaults to `barWidth`, forming a circle when idle).
    public var minHeight: CGFloat

    /// Maximum capsule height in points when normalized height is `1`.
    public var maxBarHeight: CGFloat

    /// Leading X coordinate of the first capsule slot in points.
    public var originX: CGFloat

    /// Vertical centerline Y coordinate in points.
    public var centerY: CGFloat

    /// Base corner radius in points (`barWidth * 0.5`).
    public var cornerRadius: CGFloat

    /// Fractional width expansion applied at normalized height `1.0` (default `0.145`).
    public var widthExpansion: CGFloat

    /// Creates capsule layout metrics from explicit geometry parameters.
    public init(
        barWidth: CGFloat,
        spacing: CGFloat,
        minHeight: CGFloat,
        maxBarHeight: CGFloat,
        originX: CGFloat,
        centerY: CGFloat,
        cornerRadius: CGFloat,
        widthExpansion: CGFloat = 0.145
    ) {
        self.barWidth = barWidth
        self.spacing = spacing
        self.minHeight = minHeight
        self.maxBarHeight = maxBarHeight
        self.originX = originX
        self.centerY = centerY
        self.cornerRadius = cornerRadius
        self.widthExpansion = widthExpansion
    }

    /// Computes centered layout metrics for a bounding rectangle.
    ///
    /// - Parameters:
    ///   - bounds: Available drawing rectangle in points.
    ///   - count: Number of capsule bars (clamped to at least `1`).
    ///   - capsuleWidth: Base capsule width in points (default `4.0`).
    ///   - capsuleSpacing: Horizontal gap between adjacent capsules in points (default `3.0`).
    ///   - maxHeightRatio: Fraction of `bounds.height` used at normalized height `1.0` (default `0.90`).
    ///   - widthExpansion: Fractional width expansion at normalized height `1.0` (default `0.145`).
    public static func centered(
        bounds: CGRect,
        count: Int,
        capsuleWidth: CGFloat = 4.0,
        capsuleSpacing: CGFloat = 3.0,
        maxHeightRatio: CGFloat = 0.90,
        widthExpansion: CGFloat = 0.145
    ) -> CapsuleMetrics {
        let n = max(1, count)
        let safeWidth = capsuleWidth.isFinite ? max(0.0, capsuleWidth) : 4.0
        let safeSpacing = capsuleSpacing.isFinite ? max(0.0, capsuleSpacing) : 3.0
        let safeRatio = maxHeightRatio.isFinite ? max(0.0, maxHeightRatio) : 0.90
        let safeExpansion = widthExpansion.isFinite ? widthExpansion : 0.145
        let totalWidth = CGFloat(n) * safeWidth + CGFloat(max(0, n - 1)) * safeSpacing
        return CapsuleMetrics(
            barWidth: safeWidth,
            spacing: safeSpacing,
            minHeight: safeWidth,
            maxBarHeight: bounds.height * safeRatio,
            originX: (bounds.width - totalWidth) * 0.5,
            centerY: bounds.height * 0.5,
            cornerRadius: safeWidth * 0.5,
            widthExpansion: safeExpansion
        )
    }

    /// Computes the frame of bar `index` given its normalized height in `[0, 1]`.
    ///
    /// Non-finite heights are treated as `0.0`.
    public func frame(for index: Int, normalizedHeight: CGFloat) -> CGRect {
        let value = normalizedHeight.isFinite ? min(1.0, max(0.0, normalizedHeight)) : 0.0
        let height = minHeight + (maxBarHeight - minHeight) * value
        let width = barWidth * (1.0 + widthExpansion * value)
        let centerX = originX + CGFloat(index) * (barWidth + spacing) + barWidth * 0.5
        return CGRect(
            x: centerX - width * 0.5,
            y: centerY - height * 0.5,
            width: width,
            height: height
        )
    }
}
#endif
