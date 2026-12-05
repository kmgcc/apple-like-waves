import { describe, it, expect } from "vitest";
import {
  DEFAULT_TUNING_PROFILE,
  BandLayout,
  RingBuffer,
  RealFFT,
  SpectrumAnalyzer,
  createSpectrumAnalyzer,
  foldBands,
  recommendedBandCount,
} from "@apple-like-waves/core";

describe("TuningProfile", () => {
  it("has valid default parameters matching canonical spec", () => {
    expect(DEFAULT_TUNING_PROFILE.baseEdges.length).toBe(7);
    expect(DEFAULT_TUNING_PROFILE.gains.length).toBe(6);
    expect(DEFAULT_TUNING_PROFILE.exponents.length).toBe(6);
    expect(DEFAULT_TUNING_PROFILE.punch.length).toBe(6);
    expect(DEFAULT_TUNING_PROFILE.referenceKernel.length).toBe(3);
    expect(DEFAULT_TUNING_PROFILE.windowCalibration.length).toBe(6);
    expect(DEFAULT_TUNING_PROFILE.spring.duration).toBeCloseTo(0.325, 6);
    expect(DEFAULT_TUNING_PROFILE.spring.damping).toBeCloseTo(0.83, 6);
  });
});

describe("BandLayout", () => {
  it("generates 6 bands matching base edges", () => {
    const binWidth = 48000.0 / 2048.0;
    const layout6 = BandLayout.make(6, binWidth);
    expect(layout6.count).toBe(6);
    expect(layout6.edges).toEqual(Array.from(DEFAULT_TUNING_PROFILE.baseEdges));
  });

  it("generates 36 dynamic octave bands correctly", () => {
    const binWidth = 48000.0 / 2048.0;
    const layout36 = BandLayout.make(36, binWidth);
    expect(layout36.count).toBe(36);
    expect(layout36.edges[0]).toBeGreaterThanOrEqual(39.0);
    expect(layout36.edges[36]).toBeCloseTo(10000.0, 3);

    for (let i = 0; i < 36; i++) {
      expect(layout36.widths[i]).toBeGreaterThan(0);
      expect(layout36.densityScale[i]).toBeGreaterThan(0);
    }
  });
});

describe("RingBuffer", () => {
  it("buffers samples and snapshots correctly", () => {
    const buf = new RingBuffer(8);
    buf.push([1.0, 2.0, 3.0]);

    const snap1 = new Float32Array(8);
    buf.getLatest(snap1);
    expect(Array.from(snap1)).toEqual([0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 2.0, 3.0]);

    buf.push([4.0, 5.0, 6.0, 7.0, 8.0, 9.0]);
    const snap2 = new Float32Array(8);
    buf.getLatest(snap2);
    expect(Array.from(snap2)).toEqual([2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0]);

    buf.reset();
    const snap3 = new Float32Array(8);
    buf.getLatest(snap3);
    expect(Array.from(snap3)).toEqual([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]);
  });
});

describe("RealFFT", () => {
  it("matches Accelerate vDSP peak bin and amplitude for pure sine wave", () => {
    const fft = new RealFFT(2048);
    const sampleRate = 48000.0;
    const freq = 1171.875; // bin 50: 50 * (48000 / 2048)
    const samples = new Float32Array(2048);
    for (let i = 0; i < 2048; i++) {
      samples[i] = Math.sin((2.0 * Math.PI * freq * i) / sampleRate);
    }

    const mags = fft.computeMagnitudes(samples);
    expect(mags.length).toBe(1024);

    let maxBin = 0;
    let maxMag = 0.0;
    for (let i = 0; i < mags.length; i++) {
      if (mags[i] > maxMag) {
        maxMag = mags[i];
        maxBin = i;
      }
    }

    expect(maxBin).toBe(50);
    expect(maxMag).toBeCloseTo(1.0, 1);
  });
});

describe("SpectrumAnalyzer inputGain", () => {
  it("scales input level correctly across 0.0, 1.0, and 2.0", () => {
    const sampleRate = 48000;
    const freq = 1000;
    const sine = new Float32Array(2048);
    for (let i = 0; i < 2048; i++) {
      sine[i] = 0.008 * Math.sin((2.0 * Math.PI * freq * i) / sampleRate);
    }

    // Zero gain
    const zeroAnalyzer = createSpectrumAnalyzer({ bandCount: 6, sampleRate, inputGain: 0.0 });
    zeroAnalyzer.pushSamples(sine);
    const zeroOut = zeroAnalyzer.step(1 / 60);
    for (const v of zeroOut) {
      expect(v).toBe(0.0);
    }

    // Baseline gain (1.0)
    const baseAnalyzer = createSpectrumAnalyzer({ bandCount: 6, sampleRate, inputGain: 1.0 });
    baseAnalyzer.pushSamples(sine);
    const baseOut = baseAnalyzer.step(1 / 60);
    const baseMax = Math.max(...baseOut);
    expect(baseMax).toBeGreaterThan(0.0);

    // Boosted gain (2.0)
    const boostAnalyzer = createSpectrumAnalyzer({ bandCount: 6, sampleRate, inputGain: 2.0 });
    boostAnalyzer.pushSamples(sine);
    const boostOut = boostAnalyzer.step(1 / 60);
    const boostMax = Math.max(...boostOut);
    expect(boostMax).toBeGreaterThan(baseMax);

    // Dynamic property modification
    baseAnalyzer.inputGain = 0.0;
    expect(baseAnalyzer.inputGain).toBe(0.0);
    const mutedOut = baseAnalyzer.step(1 / 60);
    // Since envelope decays smoothly towards 0
    expect(Math.max(...mutedOut)).toBeLessThan(baseMax);
  });
});

describe("foldBands", () => {
  it("takes the quadratic mean of the covered source bands", () => {
    expect(foldBands([0.3, 0.4], 1)[0]).toBeCloseTo(Math.sqrt((0.09 + 0.16) / 2), 9);
    // 3 -> 2: bar 0 covers band 0 fully and half of band 1
    const out = foldBands([1.0, 0.0, 0.5], 2);
    expect(out[0]).toBeCloseTo(Math.sqrt(1.0 / 1.5), 9);
    expect(out[1]).toBeCloseTo(Math.sqrt((0.25 * 1.0) / 1.5), 9);
  });

  it("returns values unchanged when there are not more of them than count", () => {
    expect(foldBands([0.1, 0.2], 2)).toEqual([0.1, 0.2]);
    expect(foldBands([0.1, 0.2], 5)).toEqual([0.1, 0.2]);
  });
});

describe("SpectrumAnalyzer bandMode", () => {
  const sampleRate = 44100;
  const run = (options: Parameters<typeof createSpectrumAnalyzer>[0]): number[] => {
    const analyzer = createSpectrumAnalyzer({ sampleRate, ...options });
    let out: number[] = [];
    let phase = 0;
    for (let s = 0; s < 30; s++) {
      const pcm = new Float32Array(735);
      for (let i = 0; i < pcm.length; i++) {
        // 70 Hz sits just above the exact layout's first band (40–64.6 Hz, one FFT bin)
        pcm[i] = 0.3 * Math.sin((2.0 * Math.PI * 70 * (phase + i)) / sampleRate);
      }
      phase += pcm.length;
      analyzer.pushSamples(pcm);
      out = analyzer.step(1 / 60);
    }
    return out;
  };

  it("defaults to folded and returns the requested count", () => {
    const analyzer = createSpectrumAnalyzer({ bandCount: 21 });
    expect(analyzer.bandMode).toBe("folded");
    expect(run({ bandCount: 21 }).length).toBe(21);
    expect(run({ bandCount: 21, bandMode: "exact" }).length).toBe(21);
  });

  it("lets bass just above the narrowest band still lift the first bar", () => {
    const folded = run({ bandCount: 21 });
    const exact = run({ bandCount: 21, bandMode: "exact" });
    expect(folded[0]).toBeGreaterThan(exact[0] * 2);
    expect(folded[0]).toBeGreaterThan(0.3);
  });

  it("leaves 6 and 36 bands identical in both modes", () => {
    for (const bandCount of [6, 36]) {
      expect(run({ bandCount })).toEqual(run({ bandCount, bandMode: "exact" }));
    }
  });
});

describe("recommendedBandCount", () => {
  it("calculates layout bands based on width", () => {
    expect(recommendedBandCount(100)).toBe(6);
    expect(recommendedBandCount(168)).toBe(6);
    expect(recommendedBandCount(196)).toBe(7);
    expect(recommendedBandCount(224)).toBe(8);
    expect(SpectrumAnalyzer.recommendedBandCount(252)).toBe(9);
  });
});
