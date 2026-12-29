import { BandLayout } from "./band-layout.js";
import { RealFFT } from "./fft.js";
import { RingBuffer } from "./ring-buffer.js";
import { SpectrumChain } from "./spectrum-chain.js";
import { DEFAULT_TUNING_PROFILE, TuningProfile } from "./tuning.js";

export interface SpectrumAnalyzerOptions {
  /** Number of output frequency bands (clamped to >= 6; tuned for 6–36). Default: `6`. */
  bandCount?: number;
  /** Input PCM sample rate in Hz. Non-positive or non-finite values fall back to `48000`. */
  sampleRate?: number;
  /** Calibration and envelope tuning profile. Default: `DEFAULT_TUNING_PROFILE`. */
  tuningProfile?: TuningProfile;
  /** Transient attack boost multiplier (>= 0). Default: `1.0`. */
  reactivity?: number;
  /** Soft deadband threshold scaling factor (>= 0). Default: `1.0`. */
  noiseGateScale?: number;
  /** Pre-analysis input gain multiplier (>= 0). Default: `1.0`. */
  inputGain?: number;
}

/**
 * High-level spectrum analyzer providing a symmetrical `pushSamples` / `step` DSP pipeline.
 */
export class SpectrumAnalyzer {
  /** Number of output frequency bands (always matches the array length returned by `step`). */
  public readonly bandCount: number;
  /** Input PCM sample rate in Hz. */
  public readonly sampleRate: number;
  /** Fixed FFT analysis window length in samples (`2048`). */
  public readonly windowSize = 2048;

  private _reactivity: number;
  private _noiseGateScale: number;
  private _inputGain: number;
  private _tuningProfile: TuningProfile;
  private wholeParentFlags: boolean[];

  public get reactivity(): number {
    return this._reactivity;
  }
  public set reactivity(value: number) {
    if (Number.isFinite(value)) {
      this._reactivity = Math.max(0.0, value);
    }
  }

  public get noiseGateScale(): number {
    return this._noiseGateScale;
  }
  public set noiseGateScale(value: number) {
    if (Number.isFinite(value)) {
      this._noiseGateScale = Math.max(0.0, value);
    }
  }

  public get inputGain(): number {
    return this._inputGain;
  }
  public set inputGain(value: number) {
    if (Number.isFinite(value)) {
      this._inputGain = Math.max(0.0, value);
    }
  }

  public get tuningProfile(): TuningProfile {
    return this._tuningProfile;
  }
  public set tuningProfile(profile: TuningProfile) {
    this._tuningProfile = profile;
    const baseEdges = profile.baseEdges.length >= 7 ? profile.baseEdges : BandLayout.defaultBaseEdges;
    this.wholeParentFlags = Array.from({ length: this.layout.count }, (_, i) =>
      this.layout.isWholeParentBand(i, baseEdges)
    );
    this.chain.updateProfile(profile);
  }

  private readonly ringBuffer: RingBuffer;
  private readonly fft: RealFFT;
  private readonly layout: BandLayout;
  private readonly baseLayout: BandLayout;
  private readonly cachedDensityScale: number[];
  private readonly chain: SpectrumChain;
  private readonly windowBuf: Float32Array;
  private readonly baseMagsBuf: number[];
  private readonly coarseBuf: number[];
  private readonly rowsBuf: number[];
  private readonly accBuf: number[];
  private readonly zeroAccBuf: number[];

  constructor(options: SpectrumAnalyzerOptions = {}) {
    const rawCount = options.bandCount ?? 6;
    const bandCount = Math.max(6, Math.floor(Number.isFinite(rawCount) ? rawCount : 6));
    const rawSampleRate = options.sampleRate ?? 48000.0;
    const sampleRate = Number.isFinite(rawSampleRate) && rawSampleRate > 0.0 ? rawSampleRate : 48000.0;
    const tuningProfile = options.tuningProfile ?? DEFAULT_TUNING_PROFILE;

    this.bandCount = bandCount;
    this.sampleRate = sampleRate;
    this._tuningProfile = tuningProfile;
    this._reactivity =
      options.reactivity !== undefined && Number.isFinite(options.reactivity)
        ? Math.max(0.0, options.reactivity)
        : 1.0;
    this._noiseGateScale =
      options.noiseGateScale !== undefined && Number.isFinite(options.noiseGateScale)
        ? Math.max(0.0, options.noiseGateScale)
        : 1.0;
    this._inputGain =
      options.inputGain !== undefined && Number.isFinite(options.inputGain)
        ? Math.max(0.0, options.inputGain)
        : 1.0;

    this.ringBuffer = new RingBuffer(2048);
    this.fft = new RealFFT(2048);
    this.windowBuf = new Float32Array(2048);

    const binWidth = this.sampleRate / 2048.0;
    const baseEdges =
      tuningProfile.baseEdges.length >= 7
        ? tuningProfile.baseEdges
        : BandLayout.defaultBaseEdges;

    this.baseLayout = new BandLayout(
      Array.from(baseEdges),
      Array.from({ length: Math.max(0, baseEdges.length - 1) }, (_, i) => i),
      binWidth
    );

    this.layout = BandLayout.make(
      bandCount,
      binWidth,
      baseEdges,
      tuningProfile.multiBandLowEdge
    );

    this.cachedDensityScale = this.layout.densityScale;
    this.wholeParentFlags = Array.from({ length: this.layout.count }, (_, i) =>
      this.layout.isWholeParentBand(i, baseEdges)
    );

    this.baseMagsBuf = new Array(this.baseLayout.count).fill(0.0);
    this.coarseBuf = new Array(Math.min(6, this.baseLayout.count)).fill(0.0);
    this.rowsBuf = new Array(this.layout.count).fill(0.0);
    this.accBuf = new Array(Math.max(bandCount, this.layout.count)).fill(0.0);
    this.zeroAccBuf = new Array(Math.max(bandCount, this.layout.count)).fill(0.0);

    this.chain = new SpectrumChain(bandCount, this.layout, tuningProfile);
  }

  /**
   * Pushes new mono PCM samples into the circular buffer.
   * Non-finite values (`NaN`, `±Infinity`) are sanitized to `0.0`.
   */
  public pushSamples(pcm: Float32Array | number[]): void {
    this.ringBuffer.push(pcm);
  }

  /**
   * Analyzes the current buffer and advances dynamic simulation by `dt` seconds.
   * Returns normalized band values in `[0, 1]`.
   *
   * Note: the returned array is reused across `step()` calls to avoid per-frame allocations.
   * Copy it (`[...targets]`) if you need to retain values across frames.
   */
  public step(dt: number): number[] {
    this.ringBuffer.getLatest(this.windowBuf);
    const mags = this.fft.computeMagnitudes(this.windowBuf);

    const profile = this._tuningProfile;
    if (mags.length === 0) {
      return this.chain.step(
        this.zeroAccBuf,
        dt,
        this._reactivity,
        this._noiseGateScale,
        profile
      );
    }

    const binWidth = this.sampleRate / 2048.0;

    // Coarse 6-band baseline calculation
    RealFFT.bands(mags, binWidth, this.baseLayout, false, this.baseMagsBuf);
    const coarseCount = this.coarseBuf.length;
    for (let i = 0; i < coarseCount; i++) {
      const cal = i < profile.windowCalibration.length ? profile.windowCalibration[i] : 1.0;
      const safeCal = Number.isFinite(cal) && cal > 1e-9 ? cal : 1.0;
      this.coarseBuf[i] = this.baseMagsBuf[i] / safeCal;
    }

    let accCount: number;
    if (this.bandCount <= 6) {
      accCount = coarseCount;
      for (let i = 0; i < coarseCount; i++) {
        this.accBuf[i] = this.coarseBuf[i];
      }
    } else {
      RealFFT.bands(mags, binWidth, this.layout, true, this.rowsBuf);
      accCount = this.layout.count;
      for (let i = 0; i < accCount; i++) {
        const p = i < this.layout.parent.length ? Math.min(Math.max(this.layout.parent[i], 0), 5) : 0;
        const cal = p < profile.windowCalibration.length ? profile.windowCalibration[p] : 1.0;
        const safeCal = Number.isFinite(cal) && cal > 1e-9 ? cal : 1.0;
        if (this.wholeParentFlags[i]) {
          this.accBuf[i] = p < coarseCount ? this.coarseBuf[p] : 0.0;
        } else {
          const weight = i < this.cachedDensityScale.length ? this.cachedDensityScale[i] : 1.0;
          this.accBuf[i] = (this.rowsBuf[i] * weight) / safeCal * profile.subBandTrim;
        }
      }
    }

    if (this._inputGain !== 1.0) {
      const g = Math.max(0.0, this._inputGain);
      for (let i = 0; i < accCount; i++) {
        this.accBuf[i] *= g;
      }
    }

    return this.chain.step(
      this.accBuf,
      dt,
      this._reactivity,
      this._noiseGateScale,
      profile
    );
  }

  /**
   * Resets internal ring buffer, envelope states, and history.
   */
  public reset(): void {
    this.ringBuffer.reset();
    this.chain.reset();
  }

  /**
   * UI layout helper: calculates recommended band count for a given display width.
   * Follows baseline 6 bars with +1 bar per 28 px of additional width beyond 168 px.
   */
  public static recommendedBandCount(
    width: number,
    baseline = 6,
    baseWidth = 168.0,
    step = 28.0
  ): number {
    if (!Number.isFinite(width) || !Number.isFinite(baseWidth) || !Number.isFinite(step)) {
      return baseline;
    }
    if (width <= baseWidth || step <= 0) return baseline;
    const extra = Math.floor((width - baseWidth) / step);
    return baseline + Math.max(0, extra);
  }
}

/**
 * Creates a new SpectrumAnalyzer instance.
 */
export function createSpectrumAnalyzer(
  options?: SpectrumAnalyzerOptions
): SpectrumAnalyzer {
  return new SpectrumAnalyzer(options);
}

/**
 * UI layout helper: calculates recommended band count for a given display width.
 */
export function recommendedBandCount(
  width: number,
  baseline = 6,
  baseWidth = 168.0,
  step = 28.0
): number {
  return SpectrumAnalyzer.recommendedBandCount(width, baseline, baseWidth, step);
}
