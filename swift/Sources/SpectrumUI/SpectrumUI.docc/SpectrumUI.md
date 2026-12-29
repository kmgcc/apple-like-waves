# ``SpectrumUI``

Spring-animated capsule bar views and geometry helpers for SwiftUI and AppKit.

## Overview

`SpectrumUI` renders normalized `[0, 1]` band values produced by `SpectrumCore` using a damped second-order harmonic oscillator model with smooth width expansion and pause collapse transitions.

- **SwiftUI (iOS 16+ / macOS 14+)**: ``CapsuleSpectrumView`` (alias ``AlwaveSpectrumView``)
- **AppKit (macOS 14+)**: ``CapsuleSpectrumHostView`` (alias ``AlwaveSpectrumHostView``)

### SwiftUI

```swift
import SpectrumUI

CapsuleSpectrumView(values: targets, isPaused: false)
```

### AppKit

```swift
import SpectrumUI

let hostView = CapsuleSpectrumHostView(capsuleCount: 6)
hostView.update(values: targets)
hostView.isPaused = false
```

## Topics

### Views

- ``CapsuleSpectrumView``
- ``AlwaveSpectrumView``
- ``CapsuleSpectrumHostView``
- ``AlwaveSpectrumHostView``

### Physics & Geometry

- ``CapsuleSpringSolver``
- ``CapsuleSpringFollower``
- ``CapsuleMetrics``
