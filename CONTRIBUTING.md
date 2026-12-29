[简体中文](#贡献指南) | [English](#contributing)

# 贡献指南

**apple-like-waves**（`alwave`）是一个独立维护的开源音频可视化组件，不是 Apple 官方项目。

Issue、讨论和 PR 都可以用**中文或英文**写。修 bug、补测试、改文档，或者只是反馈某台设备上的效果不对，都可以提。

## 开发与验证

### 环境要求

- **Swift**：macOS 14+、Xcode（含 iOS 16+ Simulator），无第三方包依赖
- **Web**：Node.js 20+、`pnpm`（用于 `web/` 工作区）与 `npm`（用于 `demo/`）

### 本地检查命令

```bash
# Swift
swift package dump-package
swift build -Xswiftc -warnings-as-errors
swift test

# 独立 SwiftPM 消费者冒烟
swift run --package-path Examples/ConsumerSmoke

# Web Core + Canvas
cd web
pnpm install --frozen-lockfile
pnpm build
pnpm typecheck
pnpm test
```

`swift test` 默认只校验 `spec/golden-vectors/`，不会改写仓库文件。只有在你确实打算更新两端算法基准时，才跑 `UPDATE_GOLDEN_VECTORS=1 swift test --filter testGenerateAndExportGoldenVectors`，改完后同步跑一遍 Web 测试。

## 分支、提交与 PR

- 从最新 `main` 切出独立分支（如 `fix/host-view-pause`、`docs/clarify-defaults`）。
- 提交信息和 PR 标题建议用 Conventional Commits（如 `fix:`、`feat:`、`docs:`、`test:`、`chore:`、`ci:`）。
- 涉及行为或视觉改动时附前后截图或录屏；只跑了模拟器没测真机的，如实写明。
- **跨端一致**：改 `SpectrumCore` 默认参数或分析算法时，同步改 `web/packages/core` 与 `spec/default-tuning.json`，并跑完 6 个黄金向量测试。
- **API 兼容与版本**：`1.x` 遵循 SemVer，保持 Swift 与 npm 公开 API 兼容；不要修改或移动已发布的 Git 标签。

## 文档与代码风格

- 中文 `README.md` 是默认入口，英文 `README.en.md` 同步维护；新增或改动公开 API 时顺手更新 DocC / TSDoc 注释与 `CHANGELOG.md`。
- 写得直接、简单些，不在音频回调和每帧渲染路径上做多余的堆分配。
- 可以用 AI 工具协助写代码，前提是你看懂了改动的每一行，并按实际跑过的结果填写 PR 验证说明。

## 许可证与行为准则

本项目使用 [MIT 许可证](LICENSE)，参与协作请遵守 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。涉及安全问题请按 [SECURITY.md](SECURITY.md) 私下反馈。

---

# Contributing

**apple-like-waves** (`alwave`) is an independently maintained open-source audio visualization library, not an official Apple project.

Issues, discussions, and pull requests are welcome in **English or Chinese**—bug fixes, tests, docs, or device feedback all help.

## Development & Verification

### Requirements

- **Swift**: macOS 14+ and Xcode (with an iOS 16+ Simulator); zero third-party Swift dependencies
- **Web**: Node.js 20+, `pnpm` (for `web/`), and `npm` (for `demo/`)

### Local Checks

```bash
# Swift
swift package dump-package
swift build -Xswiftc -warnings-as-errors
swift test

# Standalone SwiftPM consumer smoke
swift run --package-path Examples/ConsumerSmoke

# Web Core + Canvas
cd web
pnpm install --frozen-lockfile
pnpm build
pnpm typecheck
pnpm test
```

`swift test` validates `spec/golden-vectors/` without modifying tracked files. Only regenerate vectors intentionally via `UPDATE_GOLDEN_VECTORS=1 swift test --filter testGenerateAndExportGoldenVectors`, and re-run Web parity tests afterward.

## Branches, Commits, and Pull Requests

- Branch from the latest `main` (e.g., `fix/host-view-pause` or `docs/clarify-defaults`).
- Conventional Commits (`fix:`, `feat:`, `docs:`, `test:`, `chore:`, `ci:`) are preferred for commits and PR titles.
- Attach before/after screenshots or recordings for visual or behavioral changes, and note whether you tested on simulator only or real hardware.
- **Cross-Platform Parity**: When changing `SpectrumCore` defaults or DSP logic, update `web/packages/core` and `spec/default-tuning.json` together and verify all 6 golden vectors.
- **API Compatibility & Versioning**: Follow SemVer across `1.x`. Never delete or move published Git tags.

## Documentation & Style

- `README.md` (Chinese) is the default entry point and `README.en.md` (English) stays in sync. Update DocC/TSDoc comments and `CHANGELOG.md` when public behavior changes.
- Keep code straightforward and avoid unnecessary heap allocations on audio callbacks or per-frame render paths.
- AI coding tools are fine as long as you understand every line you submit and report actual test results honestly.

## License & Conduct

MIT licensed ([LICENSE](LICENSE)). See [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md#code-of-conduct) for community norms.

Report security vulnerabilities privately per [SECURITY.md](SECURITY.md#security-policy).
