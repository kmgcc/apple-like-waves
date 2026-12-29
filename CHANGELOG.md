[简体中文](#变更日志) | [English](#changelog)

# 变更日志

本文件格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本 (SemVer)](https://semver.org/lang/zh-CN/)。

## [Unreleased]

## [1.4.0] - 2026-12-29

### 新增

- **DocC 与隐私清单**：为 `SpectrumCore` 与 `SpectrumUI` 补充完整公共 API 文档注释、`.docc` 文档目录、`PrivacyInfo.xcprivacy` 以及根目录 `.spi.yml`。
- **零分配 `UnsafeBufferPointer` 入口**：Swift `SpectrumAnalyzer.pushSamples(_:)` 新增 `UnsafeBufferPointer<Float>` 重载，便于在 `AVAudioPCMBuffer` 回调中避免逐回调堆分配。
- **工程规范与自动化验证**：新增 GitHub Actions CI（macOS Swift 编译/测试/DocC/消费者冒烟、iOS Simulator 构建与测试、Web 构建/类型检查/测试、Demo 构建检查）。
- **示例与社区文件**：新增 `Examples/ConsumerSmoke` 与 `Examples/WebMinimal`，双语 `CONTRIBUTING.md`、`SECURITY.md`、`CODE_OF_CONDUCT.md` 及 Issue/PR 模板。
- **扩展回归测试**：覆盖静音、突发脉冲、非有限值、44.1 / 48 / 96 kHz、多帧率与大 `dt`、频段数边界、并发读写、`spec/default-tuning.json` 及全部 6 个黄金向量。

### 修复

- **真实线程安全**：Swift `SpectrumAnalyzer`、`SpectrumChain`、`CapsuleSpringFollower` 使用 `OSAllocatedUnfairLock` 同步可变状态；音频线程写入与分析线程 FFT 使用独立锁，避免相互阻塞。
- **热路径逐帧分配**：Swift 与 Web 预分配 FFT、分析缓冲、链式历史环槽及暂停零目标数组，并缓存 `densityScale` 与 `isWholeParentBand` 标记，减少每帧临时数组分配。
- **SwiftUI 状态更新问题**：移除 `CapsuleSpectrumView` 在 `Canvas` 渲染闭包内通过 `DispatchQueue.main.async` 修改 `@State` 的写法，改为内部 `@MainActor` 动画对象同步推进。
- **AppKit 细节修复**：`CapsuleSpectrumHostView` 透传 `tuningProfile.spring.widthExpansion`，在 `isPaused` 切换时主动唤醒 `CADisplayLink`，钳制异常 `dt`，重新挂载时重置计时，并在外观切换时刷新 `barColor`。
- **跨端 `dt` 与边界一致性**：Swift `CapsuleSpringFollower.step` 与 Web 统一将 `dt` 钳制至 `[0, 1/30]` 秒；两端均将 `bandCount < 6` 钳制到 `6` 以保证 `bandCount == step().count`，并对非有限采样、`dt`、`sampleRate`、`binWidth` 和自定义 `TuningProfile` 做安全防御。
- **测试不污染仓库文件**：黄金向量生成测试改为仅在 `UPDATE_GOLDEN_VECTORS=1` 时写入 `spec/golden-vectors/`，并校验全部 6 个向量文件。

### 文档

- 修正默认配色表（SwiftUI `.primary`、AppKit `.white`、Canvas SDK `"#ffffff"`、在线演示 `"#e6c450"`）、更新 SwiftPM 安装版本至 `1.3.0`，并补充线程安全、生命周期、Web 复用数组语义与非 Apple 官方项目声明。

## [1.3.0] - 2026-12-05

- 以自适应低频下限（`BandLayout.adaptiveLowEdge`）替代 1.2.0 的频段折叠方案：段数增加时低频显示下限从 40 Hz 升至最高 60 Hz，保持第一根柱覆盖 81 Hz 以下并响应底鼓基频。
- 移除 `bandMode` 与 `foldBands`；重新生成 36 段黄金测试向量（6 段保持不变）。
- 同步发布 `@apple-like-waves/core@1.3.0` 与 `@apple-like-waves/canvas@1.3.0`，并将在线演示切换至已发布的 npm 包。

## [1.2.0] - 2026-12-05

> 注：该版本已发布到 npm（`@apple-like-waves/core@1.2.0`、`@apple-like-waves/canvas@1.2.0`），对应提交 `58a644f`；Git 仓库历史未创建 `v1.2.0` 标签。

- 在 7–35 段上尝试将 36 段分析结果按均方根折叠（后在 `1.3.0` 中回退为自适应低频下限方案）。

## [1.1.0] - 2026-12-02

- 新增 `inputGain` 参数与 Web Canvas 模糊专辑封面裁剪蒙版（`setArtwork`）。
- 正式发布 npm 包 `@apple-like-waves/core@1.1.0` 与 `@apple-like-waves/canvas@1.1.0`。

## [1.0.0] - 2026-11-25

- 项目更名为 `apple-like-waves`（`alwave`），提供 `SpectrumCore`、`SpectrumUI`、`Alwave` SwiftPM 产物与 Web 实现。
- 新增中英文 README、算法说明、对比动图、在线演示与 GitHub Pages 部署工作流。

---

# Changelog

Format based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versioning follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.4.0] - 2026-12-29

### Added

- **DocC & Privacy Manifests**: Public API documentation comments, `.docc` catalogs, and `PrivacyInfo.xcprivacy` manifests for `SpectrumCore` and `SpectrumUI`, plus root `.spi.yml`.
- **Allocation-Free `UnsafeBufferPointer` Overload**: Added `SpectrumAnalyzer.pushSamples(_:)` for `UnsafeBufferPointer<Float>` to avoid heap allocations in `AVAudioPCMBuffer` callbacks.
- **Engineering Foundations & CI**: Added GitHub Actions CI (macOS Swift build/test/DocC/consumer smoke, iOS Simulator build and tests, Web build/typecheck/test, demo build check).
- **Examples & Community Docs**: Added `Examples/ConsumerSmoke`, `Examples/WebMinimal`, bilingual `CONTRIBUTING.md` / `SECURITY.md` / `CODE_OF_CONDUCT.md`, and Issue/PR templates.
- **Expanded Regression Tests**: Covered silence, transient bursts, non-finite inputs, 44.1 / 48 / 96 kHz, varying/huge `dt`, band count clamping, concurrent `pushSamples`/`step`, `spec/default-tuning.json`, and all 6 golden vectors.

### Fixed

- **Real Thread Safety**: Synchronized mutable state in Swift `SpectrumAnalyzer`, `SpectrumChain`, and `CapsuleSpringFollower` with `OSAllocatedUnfairLock`, keeping the ring buffer lock separate from the FFT/analysis lock.
- **Per-Frame Allocations**: Preallocated scratch buffers, history ring slots, and paused zero-target arrays in Swift and Web, and cached `densityScale` / `isWholeParentBand`.
- **SwiftUI Render-Pass State Mutation**: Replaced `DispatchQueue.main.async` `@State` mutations inside `CapsuleSpectrumView` with an internal `@MainActor` animator object.
- **AppKit View Lifecycle & Parity**: Propagated `tuningProfile.spring.widthExpansion` in `CapsuleSpectrumHostView`, woke `CADisplayLink` when `isPaused` toggles, clamped `dt`, reset timing on re-attachment, and refreshed `barColor` on effective appearance changes.
- **Cross-Platform `dt` & Edge-Case Guards**: Clamped Swift `CapsuleSpringFollower.step` `dt` to `[0, 1/30]` s to match Web; clamped `bandCount < 6` to `6` on both platforms so `bandCount == step().count`; guarded non-finite samples, `dt`, `sampleRate`, `binWidth`, and short custom `TuningProfile` vectors.
- **Non-Destructive Golden Vector Test**: Gated writing `spec/golden-vectors/` behind `UPDATE_GOLDEN_VECTORS=1` and verified all 6 golden vector files.

### Documentation

- Corrected color defaults (`.primary` SwiftUI, `.white` AppKit, `"#ffffff"` Canvas SDK, `"#e6c450"` demo) and bumped SwiftPM install snippet to `1.3.0`.
- Documented threading, lifecycle, Web reused-array semantics, and non-Apple-affiliation status.

## [1.3.0] - 2026-12-05

- Replaced 1.2.0 band folding with `BandLayout.adaptiveLowEdge`, raising the display low edge from 40 Hz up to 60 Hz as bar count grows so the first bar keeps covering the kick-drum fundamental under 81 Hz.
- Removed `bandMode` and `foldBands`; regenerated the 36-band golden vectors (6-band vectors unchanged).
- Published `@apple-like-waves/core@1.3.0` and `@apple-like-waves/canvas@1.3.0` and updated the Pages demo to consume the published npm packages.

## [1.2.0] - 2026-12-05

> Note: Published on npm (`@apple-like-waves/core@1.2.0`, `@apple-like-waves/canvas@1.2.0`) from commit `58a644f`; no `v1.2.0` Git tag exists in repository history.

- Attempted quadratic-mean folding of 36-band analysis into 7–35 bands (superseded by adaptive low edge in `1.3.0`).

## [1.1.0] - 2026-12-02

- Added `inputGain` and blurred album artwork capsule masking (`setArtwork`) in Web Canvas.
- Published `@apple-like-waves/core@1.1.0` and `@apple-like-waves/canvas@1.1.0` to npm.

## [1.0.0] - 2026-11-25

- Renamed project to `apple-like-waves` (`alwave`) with `SpectrumCore`, `SpectrumUI`, `Alwave` SwiftPM products and Web implementation.
- Added bilingual READMEs, algorithm spec, comparison GIF, live demo, and GitHub Pages workflow.

[Unreleased]: https://github.com/kmgcc/apple-like-waves/compare/v1.4.0...HEAD
[1.4.0]: https://github.com/kmgcc/apple-like-waves/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/kmgcc/apple-like-waves/compare/v1.1.0...v1.3.0
[1.1.0]: https://github.com/kmgcc/apple-like-waves/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/kmgcc/apple-like-waves/releases/tag/v1.0.0
