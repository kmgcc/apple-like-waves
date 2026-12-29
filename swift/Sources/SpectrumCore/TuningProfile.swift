import Foundation

/// Canonical tuning parameters for the spectrum analysis chain and capsule spring model.
///
/// The default values mirror `spec/default-tuning.json` and are shared between the Swift
/// and Web implementations so both produce consistent motion across platforms.
public struct TuningProfile: Codable, Sendable, Equatable {
    /// Semantic version of the tuning parameter schema.
    public var version: String

    /// Seven parent band edge frequencies in Hz defining the 6 reference bands.
    public var baseEdges: [Double]

    /// Six per-band linear gain factors applied before nonlinear compression.
    public var gains: [Double]

    /// Six per-band power-law exponents for dynamic range compression.
    public var exponents: [Double]

    /// Six per-band transient attack boost weights applied during quiet passages.
    public var punch: [Double]

    /// Three-tap history weights (`[t-1, t-2, t-3]`) forming the attack reference envelope.
    public var referenceKernel: [Double]

    /// Constant attack boost baseline added regardless of the quiet-section gate.
    public var punchBase: Double

    /// Slow-envelope level at which the quiet-section gate reaches zero.
    public var gateLow: Double

    /// Time constant (in seconds) of the single-pole slow energy envelope filter.
    public var slowTau: Double

    /// Lower rise threshold for the transient boost soft deadband.
    public var deadbandLow: Double

    /// Upper rise threshold where the transient boost soft deadband reaches `1.0`.
    public var deadbandHigh: Double

    /// Floor for the display low edge in Hz when splitting into more than 6 bands.
    public var multiBandLowEdge: Double

    /// Six per-band Hann-window calibration divisors normalizing coarse band energies.
    public var windowCalibration: [Double]

    /// Trim multiplier applied to sub-band densities when `bandCount > 6`.
    public var subBandTrim: Double

    /// Default spring physics parameters consumed by UI renderers.
    public var spring: SpringSettings

    /// Damped second-order spring settings for playback and pause transitions.
    public struct SpringSettings: Codable, Sendable, Equatable {
        /// Characteristic settling duration in seconds during playback (default `0.325`).
        public var duration: Double

        /// Damping ratio `zeta` during playback (default `0.83`, ~0.9% overshoot).
        public var damping: Double

        /// Fractional capsule width expansion at normalized height `1.0` (default `0.145`).
        public var widthExpansion: Double

        /// Characteristic settling duration in seconds while collapsing on pause (default `0.60`).
        public var pauseDuration: Double

        /// Damping ratio `zeta` while collapsing on pause (default `1.0`, critically damped).
        public var pauseDamping: Double

        /// Creates spring settings with optional overrides.
        public init(
            duration: Double = 0.325,
            damping: Double = 0.83,
            widthExpansion: Double = 0.145,
            pauseDuration: Double = 0.60,
            pauseDamping: Double = 1.0
        ) {
            self.duration = duration
            self.damping = damping
            self.widthExpansion = widthExpansion
            self.pauseDuration = pauseDuration
            self.pauseDamping = pauseDamping
        }
    }

    /// Creates a tuning profile using the canonical alwave defaults for omitted fields.
    public init(
        version: String = "1.0.0",
        baseEdges: [Double] = [20.0, 81.0, 170.0, 527.0, 1500.0, 4500.0, 10000.0],
        gains: [Double] = [0.706, 0.706, 0.433, 0.433, 0.339, 0.300],
        exponents: [Double] = [1.15, 0.85, 0.75, 0.85, 0.70, 0.75],
        punch: [Double] = [3.45, 2.07, 3.45, 11.5, 1.38, 1.38],
        referenceKernel: [Double] = [0.5, 0.3, 0.2],
        punchBase: Double = 1.05,
        gateLow: Double = 0.35,
        slowTau: Double = 0.8,
        deadbandLow: Double = 0.01,
        deadbandHigh: Double = 0.06,
        multiBandLowEdge: Double = 40.0,
        windowCalibration: [Double] = [1.828, 1.765, 1.324, 1.351, 1.369, 1.424],
        subBandTrim: Double = 0.85,
        spring: SpringSettings = SpringSettings()
    ) {
        self.version = version
        self.baseEdges = baseEdges
        self.gains = gains
        self.exponents = exponents
        self.punch = punch
        self.referenceKernel = referenceKernel
        self.punchBase = punchBase
        self.gateLow = gateLow
        self.slowTau = slowTau
        self.deadbandLow = deadbandLow
        self.deadbandHigh = deadbandHigh
        self.multiBandLowEdge = multiBandLowEdge
        self.windowCalibration = windowCalibration
        self.subBandTrim = subBandTrim
        self.spring = spring
    }

    /// Default canonical tuning profile matching `spec/default-tuning.json`.
    public static let `default` = TuningProfile()

    /// Decodes a tuning profile from UTF-8 JSON data.
    public static func load(from data: Data) throws -> TuningProfile {
        let decoder = JSONDecoder()
        return try decoder.decode(TuningProfile.self, from: data)
    }

    /// Decodes a tuning profile from a local file URL.
    public static func load(from url: URL) throws -> TuningProfile {
        let data = try Data(contentsOf: url)
        return try load(from: data)
    }

    /// Decodes a tuning profile from a JSON string.
    public static func load(fromJson jsonString: String) throws -> TuningProfile {
        guard let data = jsonString.data(using: .utf8) else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: [], debugDescription: "Invalid UTF-8 string")
            )
        }
        return try load(from: data)
    }
}
