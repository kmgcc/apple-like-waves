import { BandLayout } from "./band-layout.js";
import { TuningProfile } from "./tuning.js";

/**
 * Per-band spectrum state machine managing dynamic range, reference envelope, and attack boost.
 */
export class SpectrumChain {
  public readonly bandCount: number;
  public readonly layout: BandLayout;
  public gain: number[];
  public exponent: number[];
  public punch: number[];

  private history: [number[], number[], number[]];
  private historyHead = 0;
  private slow: number[];
  private valueBuf: number[];
  private smoothedBuf: number[];
  public readonly output: number[];

  constructor(bandCount: number, layout: BandLayout, profile: TuningProfile) {
    this.bandCount = bandCount;
    this.layout = layout;
    const centres = layout.centres;
    this.gain = centres.map((f) =>
      BandLayout.smoothCal(profile.gains, f, profile.baseEdges)
    );
    this.exponent = centres.map((f) =>
      BandLayout.smoothCal(profile.exponents, f, profile.baseEdges)
    );
    this.punch = centres.map((f) =>
      BandLayout.smoothCal(profile.punch, f, profile.baseEdges)
    );

    const n = Math.max(1, layout.count);
    this.history = [
      new Array(n).fill(0.0),
      new Array(n).fill(0.0),
      new Array(n).fill(0.0),
    ];
    this.slow = new Array(n).fill(0.0);
    this.valueBuf = new Array(n).fill(0.0);
    this.smoothedBuf = new Array(n).fill(0.0);
    this.output = new Array(n).fill(0.0);
  }

  public updateProfile(profile: TuningProfile): void {
    const centres = this.layout.centres;
    this.gain = centres.map((f) =>
      BandLayout.smoothCal(profile.gains, f, profile.baseEdges)
    );
    this.exponent = centres.map((f) =>
      BandLayout.smoothCal(profile.exponents, f, profile.baseEdges)
    );
    this.punch = centres.map((f) =>
      BandLayout.smoothCal(profile.punch, f, profile.baseEdges)
    );
  }

  /**
   * Consumes one tick of band energy accumulators and advances the chain by `dt` seconds.
   *
   * Note: the returned `output` array is reused across calls to avoid per-frame allocations.
   * Copy it (`[...out]`) if you need to retain a snapshot across frames.
   */
  public step(
    acc: readonly number[],
    dt: number,
    reactivity: number,
    noiseGateScale: number,
    profile: TuningProfile
  ): number[] {
    const n = this.output.length;
    if (n === 0) return [];

    // 1. Per-band dynamic range normalization
    const value = this.valueBuf;
    for (let i = 0; i < n; i++) {
      const rawEnergy = i < acc.length ? acc[i] : 0.0;
      const energy = Number.isFinite(rawEnergy) ? Math.max(0.0, rawEnergy) : 0.0;
      const g = i < this.gain.length && Number.isFinite(this.gain[i]) ? Math.max(0.0, this.gain[i]) : 0.0;
      const e = i < this.exponent.length && Number.isFinite(this.exponent[i]) ? this.exponent[i] : 1.0;
      const raw = energy * g;
      const compressed = Math.pow(Math.max(0.0, raw), e);
      value[i] = Number.isFinite(compressed) ? Math.min(1.0, Math.max(0.0, compressed)) : 0.0;
    }

    // 2. Slow envelope tracking for quiet section detection
    const safeDt = Number.isFinite(dt) ? dt : 0.001;
    const stepDt = Math.max(0.001, Math.min(0.2, safeDt));
    const slowTau = Number.isFinite(profile.slowTau) && profile.slowTau > 1e-6 ? profile.slowTau : 0.8;
    const alpha = 1.0 - Math.exp(-stepDt / slowTau);
    for (let i = 0; i < n; i++) {
      this.slow[i] += (value[i] - this.slow[i]) * alpha;
    }

    // 3. Attack boost against 3-tap reference envelope (newest first in ring)
    const smoothed = this.smoothedBuf;
    smoothed.fill(0.0);
    for (let k = 0; k < profile.referenceKernel.length; k++) {
      const weight = profile.referenceKernel[k];
      if (!Number.isFinite(weight)) continue;
      const idx = (this.historyHead + Math.min(k, 2)) % 3;
      const src = this.history[idx];
      for (let i = 0; i < n; i++) {
        smoothed[i] += weight * src[i];
      }
    }

    const safeGateScale = Number.isFinite(noiseGateScale) ? Math.max(0.0, noiseGateScale) : 1.0;
    const safeReactivity = Number.isFinite(reactivity) ? Math.max(0.0, reactivity) : 1.0;
    const low = profile.deadbandLow * safeGateScale;
    const high = profile.deadbandHigh * safeGateScale;
    const gateLow = Number.isFinite(profile.gateLow) && profile.gateLow > 1e-6 ? profile.gateLow : 0.35;

    for (let i = 0; i < n; i++) {
      const rise = Math.max(0.0, value[i] - smoothed[i]);
      const gate = Math.min(1.0, Math.max(0.0, 1.0 - this.slow[i] / gateLow));
      const p = i < this.punch.length && Number.isFinite(this.punch[i]) ? this.punch[i] : 0.0;
      const amount = (p * gate + profile.punchBase) * safeReactivity;
      const shape = high > low ? Math.min(1.0, Math.max(0.0, (rise - low) / (high - low))) : 1.0;
      const boosted = value[i] + amount * rise * shape;
      this.output[i] = Math.fround(
        Number.isFinite(boosted) ? Math.min(1.0, Math.max(0.0, boosted)) : 0.0
      );
    }

    // 4. Rotate preallocated history buffers without allocating
    const newHead = (this.historyHead + 2) % 3;
    const dest = this.history[newHead];
    for (let i = 0; i < n; i++) {
      dest[i] = value[i];
    }
    this.historyHead = newHead;

    return this.output;
  }

  public reset(): void {
    for (let k = 0; k < 3; k++) {
      this.history[k].fill(0.0);
    }
    this.historyHead = 0;
    this.slow.fill(0.0);
    this.valueBuf.fill(0.0);
    this.smoothedBuf.fill(0.0);
    this.output.fill(0.0);
  }
}
