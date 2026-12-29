import Foundation
import Accelerate

/// Real-valued Fast Fourier Transform analyzer backed by Apple Accelerate `vDSP`.
///
/// The immutable FFT setup and Hann window make `RealFFT` safe to share across threads.
public final class RealFFT: @unchecked Sendable {
    /// Reusable scratch buffers for zero-allocation magnitude computation.
    struct Workspace: Sendable {
        var windowed: [Float]
        var re: [Float]
        var im: [Float]
        var mags: [Float]

        init(fftSize: Int) {
            let half = fftSize / 2
            self.windowed = [Float](repeating: 0.0, count: fftSize)
            self.re = [Float](repeating: 0.0, count: half)
            self.im = [Float](repeating: 0.0, count: half)
            self.mags = [Float](repeating: 0.0, count: half)
        }
    }

    /// FFT window length in samples (always a power of two >= 2).
    public let fftSize: Int

    /// Number of output magnitude bins (`fftSize / 2`).
    public let halfSize: Int

    private let log2n: vDSP_Length
    private let fftSetup: FFTSetup
    private let window: [Float]
    private let magScale: Float

    /// Creates an FFT analyzer for a power-of-two window length.
    ///
    /// Returns `nil` if `fftSize` is less than 2, not a power of two, or if `vDSP` setup fails.
    public init?(fftSize: Int = 2048) {
        guard fftSize >= 2, (fftSize & (fftSize - 1)) == 0 else { return nil }
        self.fftSize = fftSize
        self.halfSize = fftSize / 2
        let log2Val = Int(round(log2(Double(fftSize))))
        self.log2n = vDSP_Length(log2Val)

        guard let setup = vDSP_create_fftsetup(self.log2n, FFTRadix(kFFTRadix2)) else {
            return nil
        }
        self.fftSetup = setup

        // Periodic Hann window: w[n] = 0.5 - 0.5 * cos(2 * pi * n / N)
        var win = [Float](repeating: 0.0, count: fftSize)
        for i in 0..<fftSize {
            win[i] = Float(0.5 - 0.5 * cos(2.0 * Double.pi * Double(i) / Double(fftSize)))
        }
        self.window = win

        // vDSP zvabs produces 2 * |DFT|. Dividing by halfSize scales single-tone peak to 1.0.
        self.magScale = Float(1.0 / Double(self.halfSize))
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
    }

    /// Computes Hann-windowed magnitude spectrum into `output` using a caller-owned workspace.
    /// Returns `true` when computation succeeded.
    @discardableResult
    func computeMagnitudes(
        samples: [Float],
        workspace: inout Workspace,
        into output: inout [Float]
    ) -> Bool {
        guard samples.count >= fftSize else { return false }
        if output.count != halfSize {
            output = [Float](repeating: 0.0, count: halfSize)
        }

        let n = vDSP_Length(fftSize)
        let half = vDSP_Length(halfSize)
        let setup = fftSetup
        let log2n = self.log2n
        var s = magScale

        samples.withUnsafeBufferPointer { src in
            window.withUnsafeBufferPointer { win in
                workspace.windowed.withUnsafeMutableBufferPointer { wp in
                    vDSP_vmul(src.baseAddress!, 1, win.baseAddress!, 1, wp.baseAddress!, 1, n)
                    workspace.re.withUnsafeMutableBufferPointer { rp in
                        workspace.im.withUnsafeMutableBufferPointer { ip in
                            var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                            wp.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: halfSize) { cp in
                                vDSP_ctoz(cp, 2, &split, 1, half)
                                vDSP_fft_zrip(setup, &split, 1, log2n, FFTDirection(FFT_FORWARD))
                            }
                            workspace.mags.withUnsafeMutableBufferPointer { mp in
                                vDSP_zvabs(&split, 1, mp.baseAddress!, 1, half)
                                output.withUnsafeMutableBufferPointer { op in
                                    vDSP_vsmul(mp.baseAddress!, 1, &s, op.baseAddress!, 1, half)
                                }
                            }
                        }
                    }
                }
            }
        }
        return true
    }

    /// Computes the Hann-windowed magnitude spectrum for at least `fftSize` input samples.
    ///
    /// Returns `halfSize` magnitude bins (1024 for the default 2048-point FFT), or an empty
    /// array if `samples.count < fftSize`.
    public func computeMagnitudes(samples: [Float]) -> [Float] {
        guard samples.count >= fftSize else { return [] }
        var workspace = Workspace(fftSize: fftSize)
        var scaled = [Float](repeating: 0.0, count: halfSize)
        computeMagnitudes(samples: samples, workspace: &workspace, into: &scaled)
        return scaled
    }

    /// Accumulates magnitude spectrum bins into `layout` bands inside `row` without allocating.
    static func bands(
        magnitudes mags: [Float],
        binWidth: Double,
        layout: BandLayout,
        cleanAssignment: Bool = false,
        into row: inout [Double]
    ) {
        let count = layout.count
        if row.count != count {
            row = [Double](repeating: 0.0, count: count)
        } else {
            for b in 0..<count {
                row[b] = 0.0
            }
        }
        guard count > 0, !mags.isEmpty, layout.edges.count > count else { return }

        let kFactor = 2.0 * (8.0 / 3.0).squareRoot()
        var band = 0

        for k in 0..<mags.count {
            let f = Double(k) * binWidth
            let m = Double(mags[k])
            if !m.isFinite { continue }

            if cleanAssignment {
                if f < layout.edges[0] || f >= layout.edges[count] { continue }
                while band + 1 < count && f >= layout.edges[band + 1] { band += 1 }
                row[band] += m
                continue
            }

            let lo = layout.edges[band]
            let hi = layout.edges[band + 1]
            if f < lo || f > hi {
                if band + 1 < count && f >= hi {
                    while band + 1 < count && f >= layout.edges[band + 1] { band += 1 }
                }
                let span = hi - lo
                if span > 0 {
                    row[band] += m / span
                }
            } else {
                row[band] += m
            }
        }

        for b in 0..<count {
            row[b] *= kFactor
        }
    }

    /// Accumulates a magnitude spectrum into bands according to `layout`, scaled by `K = 2 * sqrt(8/3)`.
    ///
    /// - Parameters:
    ///   - mags: Linear magnitude bins produced by ``computeMagnitudes(samples:)``.
    ///   - binWidth: Frequency spacing between adjacent bins in Hz.
    ///   - layout: Target frequency band layout.
    ///   - cleanAssignment: When `true`, skips out-of-range bins strictly (used for sub-band splits).
    /// - Returns: Band-accumulated energy values matching `layout.count`.
    public static func bands(
        magnitudes mags: [Float],
        binWidth: Double,
        layout: BandLayout,
        cleanAssignment: Bool = false
    ) -> [Double] {
        var row = [Double](repeating: 0.0, count: layout.count)
        bands(magnitudes: mags, binWidth: binWidth, layout: layout, cleanAssignment: cleanAssignment, into: &row)
        return row
    }
}
