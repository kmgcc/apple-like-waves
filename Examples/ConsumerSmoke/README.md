# ConsumerSmoke（SwiftPM 独立消费者示例）

本目录是一个独立的 SwiftPM 可执行工程，用于验证下游项目通过 `Alwave` 组合产物集成 `SpectrumCore` 与 `SpectrumUI` 的最小用法，覆盖：

- `SpectrumAnalyzer`（含 `UnsafeBufferPointer<Float>` 回调输入）
- SwiftUI `CapsuleSpectrumView`（iOS 16+ / macOS 14+）
- AppKit `CapsuleSpectrumHostView`（macOS 14+）

在仓库根目录运行：

```bash
swift run --package-path Examples/ConsumerSmoke
```
