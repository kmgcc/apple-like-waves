import Foundation

/// Defines frequency band division and FFT bin mapping for spectrum analysis.
public struct BandLayout: Sendable, Equatable {
    /// Monotonically increasing band edge frequencies in Hz (`count + 1` elements).
    public let edges: [Double]

    /// Maps each sub-band index to its parent band index in `0..<6`.
    public let parent: [Int]

    /// Frequency spacing between adjacent FFT bins in Hz (`sampleRate / fftSize`).
    public let binWidth: Double

    /// Creates a band layout from explicit edge frequencies.
    ///
    /// - Parameters:
    ///   - edges: Band edge frequencies in Hz. A layout with `N` bands has `N + 1` edges.
    ///   - parent: Optional parent band index for each band. Defaults to `0..<count`.
    ///   - binWidth: FFT bin width in Hz. Pass `0` when bin snapping is not used.
    public init(edges: [Double], parent: [Int]? = nil, binWidth: Double = 0) {
        self.edges = edges
        self.parent = parent ?? Array(0..<max(0, edges.count - 1))
        self.binWidth = (binWidth.isFinite && binWidth > 0) ? binWidth : 0
    }

    /// Number of frequency bands represented by this layout.
    public var count: Int {
        max(0, edges.count - 1)
    }

    /// Geometric center frequency of each band in Hz.
    public var centres: [Double] {
        (0..<count).map { (max(0, edges[$0]) * max(0, edges[$0 + 1])).squareRoot() }
    }

    /// Linear frequency width of each band in Hz.
    public var widths: [Double] {
        (0..<count).map { edges[$0 + 1] - edges[$0] }
    }

    /// Octave span of each band (`log2(upper / lower)`).
    public var octaves: [Double] {
        (0..<count).map { log2(max(1e-9, edges[$0 + 1]) / max(1e-9, edges[$0])) }
    }

    /// Scale factors converting each sub-band's bin density back to its parent band's scale.
    public var densityScale: [Double] {
        (0..<count).map { i in
            let p = i < parent.count ? min(max(parent[i], 0), 5) : min(max(i, 0), 5)
            guard binWidth > 0 else {
                let pw = BandLayout.defaultBaseEdges[p + 1] - BandLayout.defaultBaseEdges[p]
                let w = max(1e-9, widths[i])
                return pw / w
            }
            let selfBins = binCount(from: edges[i], to: edges[i + 1])
            let parentBins = binCount(
                from: p == 0 ? edges[0] : BandLayout.defaultBaseEdges[p],
                to: BandLayout.defaultBaseEdges[p + 1]
            )
            return parentBins / selfBins
        }
    }

    /// Returns the number of FFT bins falling in `(lo, hi]`, clamped to at least `1.0`.
    public func binCount(from lo: Double, to hi: Double) -> Double {
        guard binWidth > 0, binWidth.isFinite else { return 1.0 }
        let first = (lo / binWidth).rounded(.up)
        let last = (hi / binWidth).rounded(.up)
        return max(1.0, last - first)
    }

    /// Default 6-band frequency edges in Hz (`[20, 81, 170, 527, 1500, 4500, 10000]`).
    public static let defaultBaseEdges: [Double] = [20.0, 81.0, 170.0, 527.0, 1500.0, 4500.0, 10000.0]

    /// Smoothstep-interpolates a 6-element calibration vector across logarithmic anchor frequencies.
    ///
    /// - Parameters:
    ///   - v: Calibration values for the 6 parent bands.
    ///   - f: Query frequency in Hz.
    ///   - baseEdges: 7 parent edge frequencies in Hz defining the anchor bands.
    /// - Returns: Interpolated calibration value, clamped at the outer anchors.
    public static func smoothCal(_ v: [Double], at f: Double, baseEdges: [Double] = defaultBaseEdges) -> Double {
        guard v.count >= 6, baseEdges.count >= 7 else { return v.first ?? 0 }
        let anchors = (0..<6).map { log2((max(1e-9, baseEdges[$0]) * max(1e-9, baseEdges[$0 + 1])).squareRoot()) }
        let safeF = f.isFinite ? max(f, 1e-9) : 1e-9
        let x = log2(safeF)
        if x <= anchors[0] { return v[0] }
        if x >= anchors[5] { return v[5] }
        for i in 0..<5 where x < anchors[i + 1] {
            let span = anchors[i + 1] - anchors[i]
            guard span > 0 else { return v[i] }
            let t = (x - anchors[i]) / span
            let s = t * t * (3.0 - 2.0 * t)
            return v[i] + (v[i + 1] - v[i]) * s
        }
        return v[5]
    }

    /// Highest display low edge that adaptive scaling can push to (60 Hz).
    ///
    /// Keeping the first bar spanning up to 81 Hz preserves an FFT bin on the kick-drum fundamental.
    public static let adaptiveLowEdgeCeiling: Double = 60.0

    /// Computes the display low edge in Hz for `n` bands.
    ///
    /// When `n <= 6`, returns `floor`. As `n` grows, the low edge rises so the first bar spans
    /// roughly as many octaves as an average bar (~40 Hz at 7 bands, ~52 Hz at 12, capped at
    /// ``adaptiveLowEdgeCeiling`` from 18 onward).
    public static func adaptiveLowEdge(
        count n: Int,
        floor: Double,
        baseEdges: [Double] = defaultBaseEdges
    ) -> Double {
        guard n > 6, baseEdges.count >= 7, floor.isFinite else { return floor }
        let ceiling = max(floor, adaptiveLowEdgeCeiling)
        var low = max(1e-3, floor)
        // The edge and the total octave span depend on each other; a few passes converge.
        for _ in 0..<8 {
            let width = log2(baseEdges[6] / low) / Double(n)
            low = min(ceiling, max(floor, baseEdges[1] / pow(2.0, width)))
        }
        return low
    }

    /// Builds a band layout for an arbitrary band count `n`.
    ///
    /// - Parameters:
    ///   - n: Desired number of frequency bands. When `n <= 6`, returns `baseEdges` directly.
    ///   - binWidth: FFT bin width in Hz (`sampleRate / fftSize`). If non-positive or non-finite,
    ///     returns the unsplit `baseEdges` layout safely.
    ///   - baseEdges: 7 parent edge frequencies in Hz.
    ///   - lowEdge: Lower bound for the display low edge in Hz (default `40.0`).
    /// - Returns: A bin-snapped ``BandLayout`` covering `[lowEdge, baseEdges[6]]`.
    public static func make(
        count n: Int,
        binWidth: Double,
        baseEdges: [Double] = defaultBaseEdges,
        lowEdge: Double = 40.0
    ) -> BandLayout {
        let base = baseEdges
        guard n > 6, base.count >= 7, binWidth.isFinite, binWidth > 0 else {
            return BandLayout(edges: base, parent: Array(0..<max(0, base.count - 1)), binWidth: binWidth)
        }

        let safeLowEdge = lowEdge.isFinite ? lowEdge : 40.0
        let lo0 = min(max(adaptiveLowEdge(count: n, floor: safeLowEdge, baseEdges: base), 20.0), base[1] * 0.9)
        let lows = (0..<6).map { $0 == 0 ? lo0 : base[$0] }

        func firstBin(_ p: Int) -> Int { Int(ceil(lows[p] / binWidth - 1e-9)) }
        func lastBin(_ p: Int) -> Int { Int(ceil(base[p + 1] / binWidth - 1e-9)) }

        let avail = (0..<6).map { max(1, lastBin($0) - firstBin($0)) }
        let oct = (0..<6).map { log2(base[$0 + 1] / lows[$0]) }
        let totalOct = oct.reduce(0.0, +)

        let ideal = oct.map { Double(n) * $0 / totalOct }
        var alloc = (0..<6).map { min(max(1, Int(ideal[$0])), avail[$0]) }
        var carry = (0..<6).map { ideal[$0] - Double(Int(ideal[$0])) }
        var delta = n - alloc.reduce(0, +)

        while delta > 0 {
            let candidates = (0..<6).filter { alloc[$0] < avail[$0] }
            guard let pick = candidates.max(by: { carry[$0] < carry[$1] }) else { break }
            alloc[pick] += 1
            carry[pick] -= 1
            delta -= 1
        }
        while delta < 0 {
            let candidates = (0..<6).filter { alloc[$0] > 1 }
            guard let pick = candidates.min(by: { carry[$0] < carry[$1] }) else { break }
            alloc[pick] -= 1
            carry[pick] += 1
            delta += 1
        }
        while delta > 0 {
            let pick = (0..<6).max { oct[$0] / Double(alloc[$0]) < oct[$1] / Double(alloc[$1]) }
            guard let pick else { break }
            alloc[pick] += 1
            delta -= 1
        }

        var edges: [Double] = []
        var parent: [Int] = []
        for p in 0..<6 {
            let lo = lows[p]
            let hi = base[p + 1]
            let b0 = firstBin(p)
            let b1 = lastBin(p)
            let m = max(1, min(alloc[p], max(1, b1 - b0)))
            var bounds: [Int] = [b0]
            for j in 1..<m {
                let hz = lo * pow(hi / lo, Double(j) / Double(m))
                var b = Int(ceil(hz / binWidth - 1e-9))
                b = max(b, (bounds.last ?? b0) + 1)
                b = min(b, b1 - (m - j))
                bounds.append(b)
            }
            bounds.append(b1)
            for j in 0..<m {
                let e: Double = (j == 0) ? lo : Double(bounds[j]) * binWidth
                edges.append(min(max(e, lo), hi))
                parent.append(p)
            }
        }
        edges.append(base[6])
        return BandLayout(edges: edges, parent: parent, binWidth: binWidth)
    }

    /// Returns whether the band at `index` spans an entire parent band unchanged.
    public func isWholeParentBand(index: Int, baseEdges: [Double] = defaultBaseEdges) -> Bool {
        guard index >= 0, index < parent.count, index + 1 < edges.count, baseEdges.count >= 7 else {
            return false
        }
        let p = min(max(parent[index], 0), 5)
        return abs(edges[index] - baseEdges[p]) < 0.01 && abs(edges[index + 1] - baseEdges[p + 1]) < 0.01
    }
}
