import { describe, it, expect } from "vitest";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import {
  DEFAULT_TUNING_PROFILE,
  BandLayout,
  RingBuffer,
  RealFFT,
  SpectrumAnalyzer,
  createSpectrumAnalyzer,
  recommendedBandCount,
} from "@apple-like-waves/core";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const specTuningPath = path.resolve(__dirname, "../../spec/default-tuning.json");

describe("TuningProfile", () => {
  it("has valid default parameters matching canonical spec/default-tuning.json", () => {
    const specJson = JSON.parse(fs.readFileSync(specTuningPath, "utf-8"));
    expect(DEFAULT_TUNING_PROFILE).toEqual(specJson);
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

describe("BandLayout.adaptiveLowEdge", () => {
  it("raises the low edge as bars narrow, capped at 60 Hz", () => {
    expect(BandLayout.adaptiveLowEdge(6, 40)).toBe(40);
    expect(BandLayout.adaptiveLowEdge(7, 40)).toBeCloseTo(40, 0);
    expect(Math.abs(BandLayout.adaptiveLowEdge(12, 40) - 52)).toBeLessThan(1);
    expect(BandLayout.adaptiveLowEdge(18, 40)).toBe(60);
    expect(BandLayout.adaptiveLowEdge(36, 40)).toBe(60);
    for (const count of [7, 9, 12, 18, 21, 36]) {
      const layout = BandLayout.make(count, 44100 / 2048);
      expect(layout.count).toBe(count);
      expect(layout.edges[1]).toBeCloseTo(81, 9);
    }
  });

  it("keeps the first bar on the kick at wide counts", () => {
    const sampleRate = 44100;
    const analyzer = createSpectrumAnalyzer({ bandCount: 21, sampleRate });
    let out: number[] = [];
    let phase = 0;
    for (let s = 0; s < 30; s++) {
      // 70 Hz sat above the old first bar (40–64.6 Hz, one FFT bin) at this count.
      const pcm = Array.from({ length: 735 }, (_, i) =>
        0.3 * Math.sin((2 * Math.PI * 70 * (phase + i)) / sampleRate)
      );
      phase += 735;
      analyzer.pushSamples(pcm);
      out = Array.from(analyzer.step(1 / 60));
    }
    expect(out.length).toBe(21);
    expect(out[0]).toBeGreaterThan(0.3);
  });
});

describe("recommendedBandCount", () => {
  it("calculates layout bands based on width", () => {
    expect(recommendedBandCount(100)).toBe(6);
    expect(recommendedBandCount(168)).toBe(6);
    expect(recommendedBandCount(196)).toBe(7);
    expect(recommendedBandCount(224)).toBe(8);
    expect(SpectrumAnalyzer.recommendedBandCount(252)).toBe(9);
    expect(recommendedBandCount(Number.NaN)).toBe(6);
  });
});

describe("Regression & edge cases", () => {
  it("handles silence and sudden burst cleanly", () => {
    const analyzer = createSpectrumAnalyzer({ bandCount: 12, sampleRate: 48000 });
    const silence = new Float32Array(800);
    for (let i = 0; i < 10; i++) {
      analyzer.pushSamples(silence);
      const out = analyzer.step(1 / 60);
      expect(out.length).toBe(12);
      expect(out.every((v) => v === 0)).toBe(true);
    }

    const burst = new Float32Array(2048);
    for (let i = 0; i < 2048; i++) {
      burst[i] = Math.sin((2 * Math.PI * 440 * i) / 48000);
    }
    analyzer.pushSamples(burst);
    const peak = analyzer.step(1 / 60);
    expect(peak.every((v) => Number.isFinite(v) && v >= 0 && v <= 1)).toBe(true);
    expect(Math.max(...peak)).toBeGreaterThan(0.5);

    let lastMax = Math.max(...peak);
    for (let i = 0; i < 15; i++) {
      analyzer.pushSamples(silence);
      lastMax = Math.max(...analyzer.step(1 / 60));
    }
    expect(lastMax).toBeLessThan(0.01);
  });

  it("sanitizes NaN/Infinity inputs and invalid options", () => {
    const analyzer = createSpectrumAnalyzer({
      bandCount: 2,
      sampleRate: Number.NaN,
      inputGain: Number.NaN,
      reactivity: Number.POSITIVE_INFINITY,
    });
    expect(analyzer.bandCount).toBe(6);
    expect(analyzer.sampleRate).toBe(48000);
    expect(analyzer.inputGain).toBe(1.0);
    expect(analyzer.reactivity).toBe(1.0);

    analyzer.pushSamples([Number.NaN, Number.POSITIVE_INFINITY, Number.NEGATIVE_INFINITY, 0.5]);
    const out = analyzer.step(Number.NaN);
    expect(out.length).toBe(6);
    expect(out.every((v) => Number.isFinite(v) && v >= 0 && v <= 1)).toBe(true);

    const badBinLayout = BandLayout.make(18, 0);
    expect(badBinLayout.count).toBe(6);
    expect(BandLayout.make(18, Number.NaN).count).toBe(6);
  });

  it("supports sample rates, varying dt, and clamped band counts", () => {
    for (const requested of [-3, 0, 1, 4, 6, 7, 12, 18, 24, 36]) {
      for (const sampleRate of [44100, 48000, 96000]) {
        const analyzer = createSpectrumAnalyzer({ bandCount: requested, sampleRate });
        expect(analyzer.bandCount).toBe(Math.max(6, requested));
        const pcm = new Float32Array(1024);
        for (let i = 0; i < pcm.length; i++) {
          pcm[i] = 0.25 * Math.sin((2 * Math.PI * 220 * i) / sampleRate);
        }
        analyzer.pushSamples(pcm);
        for (const dt of [1 / 120, 1 / 60, 1 / 30, 0, -0.5, 10]) {
          const out = analyzer.step(dt);
          expect(out.length).toBe(analyzer.bandCount);
          expect(out.every((v) => Number.isFinite(v) && v >= 0 && v <= 1)).toBe(true);
        }
      }
    }
  });
});
