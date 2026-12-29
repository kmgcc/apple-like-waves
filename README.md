# apple-like-waves

[中文](README.md) · [English](README.en.md)

参考 Apple 系统动画效果制作的独立开源音频频谱可视化组件，支持 Swift（iOS / macOS）与 Web。

![Apple 与 alwave 频谱对比](docs/assets/comparison.gif)

[在线演示](https://kmgcc.github.io/apple-like-waves/) · [算法说明](docs/ALGORITHM.md) · [变更日志](CHANGELOG.md) · [贡献指南](CONTRIBUTING.md) · [安全策略](SECURITY.md)

> 本项目是持续发展的独立开源组件，**并非 Apple 官方产品**，也不代表 Apple 的背书或关联。如果你在使用中发现问题、兼容性差异或有更好的想法，非常欢迎提交 Issue 或 Pull Request。

apple-like-waves（`alwave`）将实时单声道 PCM 音频转换为带阻尼弹簧物理动效的胶囊柱，适用于音乐播放器、录音工具与交互式音频界面。

## 特性

- 参考 Apple 系统音频频谱制作的胶囊柱动效与宽幅形变
- 针对 6 至 36 根频段胶囊调优，并提供基于宽度的 `recommendedBandCount` 计算
- 响应节奏起音与音量强弱变化，内置慢跟随音量门控
- 暂停时平滑过渡并收缩为圆点
- 支持自定义颜色、胶囊宽度、间距、灵敏度与弹簧参数
- 支持 SwiftUI（`CapsuleSpectrumView`）、AppKit（`CapsuleSpectrumHostView`，基于 `CALayer`）与 HTML5 Canvas（`AlwaveCanvasRenderer`）
- Swift 端零第三方依赖，仅依赖系统框架（`Accelerate`、`CoreGraphics`、`SwiftUI` / `AppKit`、`os`）；核心包附带 `PrivacyInfo.xcprivacy`

## 平台与版本兼容性

| 端 | 最低要求 | 产物 / 包名 | 说明 |
|---|---|---|---|
| Swift（iOS） | iOS 16.0+ | `Alwave` / `SpectrumCore` / `SpectrumUI` | SwiftUI `CapsuleSpectrumView` 与 DSP 核心 |
| Swift（macOS） | macOS 14.0+ | `Alwave` / `SpectrumCore` / `SpectrumUI` | 含 AppKit `CapsuleSpectrumHostView`（`CADisplayLink`） |
| Swift 工具链 | Swift 5.9+（`Package.swift` 工具版本 5.9） | `apple-like-waves` | 已在当前 Xcode 工具链验证构建与测试 |
| Web / Node | ES2022 + ESM（Canvas 需要浏览器 `2D` 上下文） | `@apple-like-waves/core`、`@apple-like-waves/canvas` | 纯 TypeScript 零运行时依赖实现 |

> `Alwave` 是同时导出 `SpectrumCore` 与 `SpectrumUI` 的组合 library product；如需单独引入 DSP 或生成 DocC 文档，请使用目标名 `SpectrumCore`、`SpectrumUI`。

## 在线演示

在线 Web 演示包含内置示例音频、本地音频拖拽上传、麦克风实时输入以及调节控件：

[打开在线演示](https://kmgcc.github.io/apple-like-waves/)

## 快速开始

### Swift（Swift Package Manager）

在 `Package.swift` 中添加依赖（当前最新已发布标签为 `v1.3.0`）：

```swift
dependencies: [
    .package(url: "https://github.com/kmgcc/apple-like-waves.git", from: "1.3.0")
]
```

在 Target 中引入 `Alwave`（或按需只引入 `SpectrumCore` / `SpectrumUI`）：

```swift
.target(
    name: "YourApp",
    dependencies: [
        .product(name: "Alwave", package: "apple-like-waves")
    ]
)
```

音频分析与步进调用：

```swift
import SpectrumCore
import SpectrumUI

// 初始化分析器（6–36 段，小于 6 会自动钳制到 6）
let analyzer = SpectrumAnalyzer(bandCount: 6, sampleRate: 48_000)

// 在音频回调中推入单声道 PCM 采样（线程安全，可与 step 并发）：
analyzer.pushSamples(pcmBuffer)
// 对 AVAudioPCMBuffer 回调，推荐直接传入 UnsafeBufferPointer<Float> 避免逐回调分配：
// analyzer.pushSamples(UnsafeBufferPointer(start: channelPtr, count: frameLength))

// 在屏幕刷新回调（如 CADisplayLink / 定时器）中步进，获得 [0, 1] 归一化高度：
let targets = analyzer.step(dt: 1.0 / 60.0)
```

使用 SwiftUI 渲染（iOS 16+ / macOS 14+）：

```swift
CapsuleSpectrumView(values: targets, isPaused: false)
```

使用 AppKit（macOS 14+）渲染：

```swift
let hostView = CapsuleSpectrumHostView(capsuleCount: 6)
hostView.barColor = .labelColor
hostView.update(values: targets)
hostView.isPaused = false
```

根据视图宽度计算建议频段数：

```swift
let bandCount = SpectrumAnalyzer.recommendedBandCount(width: view.bounds.width)
```

完整可运行集成示例见 [Examples/ConsumerSmoke](Examples/ConsumerSmoke/README.md)。

### Web（npm）

安装核心分析包与 Canvas 渲染包：

```bash
npm install @apple-like-waves/core @apple-like-waves/canvas
```

在前端项目中引入：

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
// 可选：使用封面图片作为模糊裁剪蒙版（跨域图片需设置 crossOrigin = "anonymous"）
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

更多说明与最小模板见 [Examples/WebMinimal](Examples/WebMinimal/README.md)。

## 线程安全与生命周期

- **Swift `SpectrumAnalyzer`**：内部通过两把独立的 `OSAllocatedUnfairLock` 分别保护环形缓冲区与 FFT/包络状态。音频线程调用 `pushSamples` 不做堆分配，也不会被 FFT 分析阻塞；`step(dt:)` 复用预分配缓冲完成计算。如需在绝对无锁的硬实时音频线程中使用，请自行评估锁约束。
- **SwiftUI `CapsuleSpectrumView`**：内部通过 `TimelineView(.animation)` 与私有动画对象驱动弹簧，不在渲染闭包内异步写 `@State`；当 `isPaused = true` 时会平滑收缩为圆点。
- **AppKit `CapsuleSpectrumHostView`**：标记为 `@MainActor`，需在主线程调用 `update(values:)`。视图加入窗口时按需启动 `CADisplayLink`，所有弹簧收敛后自动暂停，移出窗口时自动失效并重置计时。
- **Web `analyzer.step(dt)` 与 `RealFFT.computeMagnitudes`**：为减少每帧 GC 分配，返回值会复用内部数组缓冲；如果需要在帧间保留历史快照，请自行拷贝（如 `[...targets]`）。
- **异常输入**：两端均会对非有限值（`NaN`、`±Infinity`）做防御性过滤，`dt` 在弹簧跟随器中钳制到 `[0, 1/30]` 秒（分析链中钳制到 `[0.001, 0.2]` 秒），避免后台切回或异常采样污染状态。

## 调节参数与默认值

| 参数 | 类型 | 默认值 | 说明 |
|---|---|---|---|
| `bandCount` | `Int` / `number` | `6` | 频段数量（建议 6–36；小于 6 会自动钳制到 6） |
| `sampleRate` | `Double` / `number` | `48000` | 输入 PCM 采样率（Hz）；非正或非有限值回退为 `48000` |
| `inputGain` | `Double` / `number` | `1.0` | 分析前输入增益倍率（`>= 0`） |
| `reactivity` | `Double` / `number` | `1.0` | 瞬态起音加成倍率（`>= 0`） |
| `noiseGateScale` | `Double` / `number` | `1.0` | 噪声软死区门限缩放系数（`>= 0`） |
| `capsuleWidth` | `CGFloat` / `number` | `4.0` | 胶囊基础宽度（pt / CSS px） |
| `capsuleSpacing` | `CGFloat` / `number` | `3.0` | 相邻胶囊间距（pt / CSS px） |
| `barColor` / `color` | `Color` / `NSColor` / `string` | `.primary`（SwiftUI）、`.white`（AppKit）、`"#ffffff"`（Canvas SDK） | 胶囊填充颜色（在线演示默认使用 `"#e6c450"`） |
| `artwork` | `CanvasImageSource \| null` | `null` | 模糊专辑封面裁剪蒙版（仅 Web Canvas） |
| `springDuration` | `Double` / `number` | `0.325` | 播放态弹簧特征收敛时长（秒） |
| `springDamping` | `Double` / `number` | `0.83` | 播放态阻尼比 `zeta`（约 0.9% 过冲） |
| `pauseDuration` | `Double` / `number` | `0.60` | 暂停收缩弹簧收敛时长（秒） |
| `pauseDamping` | `Double` / `number` | `1.0` | 暂停收缩阻尼比 `zeta`（临界阻尼） |
| `widthExpansion` | `Double` / `number` | `0.145` | 归一化高度为 `1.0` 时的宽度微增比例 |

## 运行原理

分析器对最近 2048 个单声道 PCM 采样施加 Hann 窗并执行实数 FFT，按对数八度边界映射到频段能量，经非线性幂次压缩后，结合 3 步历史加权包络与慢跟随音量门限施加瞬态起音加成。显示层使用二阶阻尼谐振子解析解驱动胶囊高度与微幅宽扩，在帧率波动时保持平滑稳定。

Swift 与 Web 共享相同的默认参数（[spec/default-tuning.json](spec/default-tuning.json)）并通过共享黄金测试向量（`spec/golden-vectors/`）持续校验跨端一致性。数学推导与细节详见 [docs/ALGORITHM.md](docs/ALGORITHM.md)。

## 开发与验证

```bash
# Swift
swift package dump-package
swift build -Xswiftc -warnings-as-errors
swift test

# Web（Core + Canvas）
cd web && pnpm install --frozen-lockfile && pnpm build && pnpm typecheck && pnpm test
```

## 相关项目

<p>
  <a href="https://player.kmgccc.cn"><img src="demo/src/assets/muci-icon.png" width="24" height="24" alt="Muci 官网" align="middle"></a> <strong>Muci</strong>
  &nbsp; <a href="https://player.kmgccc.cn">官网</a> &nbsp; <a href="https://github.com/kmgcc/Muci"><img src="demo/src/assets/github.svg" width="14" height="14" alt="" align="middle"> GitHub</a><br>
  注重艺术表达的开源 macOS 音乐播放器，使用 apple-like-waves 呈现实时频谱。
</p>

<p>
  <a href="https://github.com/kmgcc/melismakit"><img src="demo/src/assets/melismakit-icon.svg" width="24" height="24" alt="MelismaKit GitHub" align="middle"></a> <strong>MelismaKit</strong>
  &nbsp; <a href="https://github.com/kmgcc/melismakit"><img src="demo/src/assets/github.svg" width="14" height="14" alt="" align="middle"> GitHub</a><br>
  面向 Apple 平台的原生 Swift 音乐 UI 工具包，涵盖逐字歌词渲染、流动封面背景、动画播放控件与多格式歌词处理，支持 macOS、iOS 与 iPadOS。
</p>

## 参与贡献与安全反馈

欢迎在 Issue 或 PR 中交流建议、反馈平台差异或贡献代码，详见 [CONTRIBUTING.md](CONTRIBUTING.md) 与 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。如发现安全问题，请按 [SECURITY.md](SECURITY.md) 私下报告。

## 许可证

本项目基于 [MIT 许可证](LICENSE) 发布。
