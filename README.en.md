# apple-like-waves

[中文](README.md) · [English](README.en.md)

An independent open-source audio spectrum visualizer inspired by Apple's system animations, available for Swift (iOS / macOS) and the web.

![Apple vs alwave comparison](docs/assets/comparison.gif)

[Live Demo](https://kmgcc.github.io/apple-like-waves/) · [Algorithm Spec](docs/ALGORITHM.md) · [Changelog](CHANGELOG.md) · [Contributing](CONTRIBUTING.md#contributing) · [Security](SECURITY.md#security-policy)

> This is an actively evolving independent open-source project. It is **not** an official Apple component, nor is it affiliated with or endorsed by Apple. Feedback, bug reports, and pull requests are warmly welcome.

apple-like-waves (`alwave`) turns real-time mono PCM audio into capsule bars driven by damped spring physics. It is designed for music players, voice recorders, and interactive audio interfaces.

## Features

- Capsule bar motion and subtle width expansion inspired by Apple's system audio spectrum
- Tuned for 6 to 36 frequency bands, with `recommendedBandCount` for width-based layout
- Transient attack boost and slow-tracking quiet-section gating
- Smooth critically damped collapse to dots on pause
- Customizable colors, bar width, spacing, sensitivity, and spring parameters
- Renderers for SwiftUI (`CapsuleSpectrumView`), AppKit (`CapsuleSpectrumHostView`, backed by `CALayer`), and HTML5 Canvas (`AlwaveCanvasRenderer`)
- Zero third-party Swift dependencies (Apple system frameworks only) and bundled `PrivacyInfo.xcprivacy` manifests

## Platform Compatibility

| Platform | Minimum Requirement | Product / Package | Notes |
|---|---|---|---|
| Swift (iOS) | iOS 16.0+ | `Alwave` / `SpectrumCore` / `SpectrumUI` | SwiftUI `CapsuleSpectrumView` and DSP core |
| Swift (macOS) | macOS 14.0+ | `Alwave` / `SpectrumCore` / `SpectrumUI` | Includes AppKit `CapsuleSpectrumHostView` (`CADisplayLink`) |
| Swift Toolchain | Swift 5.9+ (tools-version 5.9) | `apple-like-waves` | Verified on the latest Xcode toolchain |
| Web / Node | ES2022 + ESM (Canvas requires a 2D context) | `@apple-like-waves/core`, `@apple-like-waves/canvas` | Pure TypeScript with zero runtime dependencies |

> `Alwave` is a convenience library product exporting both `SpectrumCore` and `SpectrumUI`. When configuring documentation targets (such as DocC or `.spi.yml`) or importing a single layer, reference the concrete target names `SpectrumCore` and `SpectrumUI`.

## Live Demo

Try the web demo with a built-in track, local audio upload, microphone input, and live parameter controls:

[Open Live Demo](https://kmgcc.github.io/apple-like-waves/)

## Getting Started

### Swift (Swift Package Manager)

Add the dependency to your `Package.swift` (latest published tag: `v1.3.0`):

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/apple-like-waves.git", from: "1.3.0")
]
```

Add `Alwave` (or `SpectrumCore` / `SpectrumUI` individually) to your target:

```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "Alwave", package: "apple-like-waves")
    ]
)
```

Analyze audio and step forward:

```swift
import SpectrumCore
import SpectrumUI

// Initialize the analyzer (tuned for 6–36 bands; values < 6 are clamped to 6)
let analyzer = SpectrumAnalyzer(bandCount: 6, sampleRate: 48_000)

// From your audio callback (thread-safe concurrently with step):
analyzer.pushSamples(pcmBuffer)
// For AVAudioPCMBuffer taps, prefer the allocation-free UnsafeBufferPointer overload:
// analyzer.pushSamples(UnsafeBufferPointer(start: channelPtr, count: frameLength))

// On display refresh (e.g. CADisplayLink), step forward to get normalized [0, 1] targets:
let targets = analyzer.step(dt: 1.0 / 60.0)
```

Render with SwiftUI (iOS 16+ / macOS 14+):

```swift
CapsuleSpectrumView(values: targets, isPaused: false)
```

Render with AppKit (macOS 14+):

```swift
let hostView = CapsuleSpectrumHostView(capsuleCount: 6)
hostView.barColor = .labelColor
hostView.update(values: targets)
hostView.isPaused = false
```

Compute a recommended band count from view width:

```swift
let bandCount = SpectrumAnalyzer.recommendedBandCount(width: view.bounds.width)
```

See [Examples/ConsumerSmoke](Examples/ConsumerSmoke/README.md) for a runnable SwiftPM integration example covering SwiftUI and AppKit.

### Web (npm)

Install the core DSP package and Canvas renderer:

```bash
npm install @apple-like-waves/core @apple-like-waves/canvas
```

Use them in your app:

```typescript
import { createSpectrumAnalyzer, recommendedBandCount } from "@apple-like-waves/core";
import { AlwaveCanvasRenderer } from "@apple-like-waves/canvas";

const bandCount = 6;
const analyzer = createSpectrumAnalyzer({
  bandCount,
  sampleRate: audioCtx.sampleRate,
});

const canvas = document.getElementById("visualizer") as HTMLCanvasElement;
const renderer = new AlwaveCanvasRenderer(canvas, { bandCount });
// Optional: clip blurred cover artwork into the capsules
// (cross-origin images require crossOrigin = "anonymous")
// renderer.setArtwork(coverImage);

const pcmBuffer = new Float32Array(2048);
let lastTime = performance.now();

function render(now: number) {
  const dt = Math.max(0.001, Math.min(1 / 30, (now - lastTime) / 1000));
  lastTime = now;

  analyserNode.getFloatTimeDomainData(pcmBuffer);
  analyzer.pushSamples(pcmBuffer);

  const targets = analyzer.step(dt);
  renderer.render(targets, dt, isPlaying);

  requestAnimationFrame(render);
}
requestAnimationFrame(render);
```

See [Examples/WebMinimal](Examples/WebMinimal/README.md) for a minimal runnable Vite + TypeScript setup.

## Thread Safety & Lifecycle

- **Swift `SpectrumAnalyzer`**: Uses two separate `OSAllocatedUnfairLock` instances—one for the circular ring buffer and one for analysis state and preallocated scratch buffers. Audio callbacks calling `pushSamples` perform zero heap allocations and never wait on FFT analysis. If you require strictly lock-free hard real-time audio callbacks, evaluate whether a short unfair lock meets your budget.
- **SwiftUI `CapsuleSpectrumView`**: Stores spring state in a private main-actor animator inside `TimelineView(.animation)`, avoiding per-frame `@State` mutations during rendering.
- **AppKit `CapsuleSpectrumHostView`**: Isolated to `@MainActor`. Call `update(values:)` on the main thread. Its `CADisplayLink` starts when attached to a window, pauses automatically once all springs settle, and invalidates cleanly when removed from the window.
- **Web `analyzer.step(dt)` & `RealFFT.computeMagnitudes`**: Return reused internal arrays to avoid per-frame GC pressure. Copy the result (`[...targets]`) if you need to retain values across frames.
- **Defensive Input Handling**: Both Swift and Web sanitize non-finite values (`NaN`, `±Infinity`), clamp `dt` to `[0, 1/30]` s in the spring follower and `[0.001, 0.2]` s in the envelope chain, and preserve state integrity across pauses, tab switches, and malformed inputs.

## Parameters & Defaults

| Parameter | Type | Default | Description |
|---|---|---|---|
| `bandCount` | `Int` / `number` | `6` | Number of frequency bands (tuned for 6–36; values < 6 are clamped to 6) |
| `sampleRate` | `Double` / `number` | `48000` | Input PCM sample rate in Hz (non-positive/non-finite falls back to `48000`) |
| `inputGain` | `Double` / `number` | `1.0` | Pre-analysis input gain multiplier (`>= 0`) |
| `reactivity` | `Double` / `number` | `1.0` | Transient attack boost multiplier (`>= 0`) |
| `noiseGateScale` | `Double` / `number` | `1.0` | Soft deadband threshold scaling (`>= 0`) |
| `capsuleWidth` | `CGFloat` / `number` | `4.0` | Base capsule width in pt / CSS px |
| `capsuleSpacing` | `CGFloat` / `number` | `3.0` | Gap between adjacent capsules in pt / CSS px |
| `barColor` / `color` | `Color` / `NSColor` / `string` | `.primary` (SwiftUI), `.white` (AppKit), `"#ffffff"` (Canvas SDK) | Fill color (the live demo defaults to `"#e6c450"`) |
| `artwork` | `CanvasImageSource \| null` | `null` | Blurred cover artwork clipping mask (Web Canvas only) |
| `springDuration` | `Double` / `number` | `0.325` | Characteristic settling duration during playback (seconds) |
| `springDamping` | `Double` / `number` | `0.83` | Damping ratio `zeta` during playback (~0.9% overshoot) |
| `pauseDuration` | `Double` / `number` | `0.60` | Characteristic settling duration while paused (seconds) |
| `pauseDamping` | `Double` / `number` | `1.0` | Damping ratio `zeta` while paused (critically damped) |
| `widthExpansion` | `Double` / `number` | `0.145` | Fractional width expansion at normalized height `1.0` |

## How It Works

The analyzer applies a 2048-point Hann window and real FFT to incoming mono PCM audio, maps bins into logarithmic octave bands, applies power-law dynamic range compression, and adds a transient boost driven by a 3-tap history envelope and a slow-tracking quiet-section gate. Renderers animate height and subtle width expansion using the closed-form solution of a second-order damped harmonic oscillator.

Swift and Web share the same canonical tuning parameters ([spec/default-tuning.json](spec/default-tuning.json)) and are continuously checked against shared golden test vectors (`spec/golden-vectors/`). See [docs/ALGORITHM.md](docs/ALGORITHM.md) for mathematical details.

## Development & Verification

```bash
# Swift
swift package dump-package
swift build -Xswiftc -warnings-as-errors
swift test

# Web (Core + Canvas)
cd web && pnpm install --frozen-lockfile && pnpm build && pnpm typecheck && pnpm test
```

## Related Projects

<p>
  <a href="https://player.kmgccc.cn"><img src="demo/src/assets/muci-icon.png" width="24" height="24" alt="Muci website" align="middle"></a> <strong>Muci</strong>
  &nbsp; <a href="https://player.kmgccc.cn">Website</a> &nbsp; <a href="https://github.com/kmgcc/Muci"><img src="demo/src/assets/github.svg" width="14" height="14" alt="" align="middle"> GitHub</a><br>
  An open-source macOS music player focused on visual expression, with a live spectrum powered by apple-like-waves.
</p>

<p>
  <a href="https://github.com/kmgcc/melismakit"><img src="demo/src/assets/melismakit-icon.svg" width="24" height="24" alt="MelismaKit GitHub" align="middle"></a> <strong>MelismaKit</strong>
  &nbsp; <a href="https://github.com/kmgcc/melismakit"><img src="demo/src/assets/github.svg" width="14" height="14" alt="" align="middle"> GitHub</a><br>
  Native Swift music UI toolkit for macOS, iOS, and iPadOS, providing word-timed lyrics rendering, fluid artwork backdrops, animated transport controls, and multi-format lyric processing.
</p>

## Contributing & Security

Contributions, bug reports, and ideas are welcome in English or Chinese—see [CONTRIBUTING.md](CONTRIBUTING.md#contributing) and [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md#code-of-conduct). Please report security issues privately per [SECURITY.md](SECURITY.md#security-policy).

## License

Released under the [MIT License](LICENSE).
