# ``SpectrumCore``

Real-time audio spectrum analysis DSP powered by Apple Accelerate `vDSP`.

## Overview

`SpectrumCore` is the audio-analysis module of **apple-like-waves** (`alwave`), an independent open-source audio visualization project (not affiliated with Apple).

It converts mono PCM audio samples into normalized `[0, 1]` capsule targets using a 2048-point Hann-windowed real FFT, logarithmic octave band mapping, power-law compression, a slow quiet-section gate, and a 3-tap transient attack boost.

### Minimal Usage

```swift
import SpectrumCore

let analyzer = SpectrumAnalyzer(bandCount: 6, sampleRate: 48_000)

// Audio callback (safe to call concurrently with step(dt:)):
analyzer.pushSamples(pcmBuffer)

// Display refresh callback (e.g. CADisplayLink):
let targets = analyzer.step(dt: 1.0 / 60.0)
```

For real-time `AVAudioPCMBuffer` taps, use the `UnsafeBufferPointer<Float>` overload of `pushSamples(_:)` to avoid heap allocations in the audio callback.

## Topics

### Analysis Pipeline

- ``SpectrumAnalyzer``
- ``SpectrumChain``
- ``RealFFT``
- ``CircularBuffer``

### Band Layout & Tuning

- ``BandLayout``
- ``TuningProfile``
