[简体中文](#贡献指南) | [English](#contributing)

# 贡献指南

感谢你关注 **apple-like-waves**（`alwave`）。这是一个小而精、持续发展的独立开源音频可视化组件，并非 Apple 官方项目。

欢迎使用**中文或英文**提交 Issue、讨论或 Pull Request——无论是修复一个小问题、补充边界测试、改善文档，还是反馈某台设备上的观感差异，都非常感谢。

## 开发与验证

### 环境要求

- **Swift**：macOS 14+、Xcode（含 iOS 16+ Simulator），零第三方包依赖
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

> 说明：`swift test` 默认只校验 `spec/golden-vectors/`，不会改写仓库文件。仅当你明确有意更新两端算法基准时，才使用 `UPDATE_GOLDEN_VECTORS=1 swift test --filter testGenerateAndExportGoldenVectors` 并同步更新 Web 测试验证。

## 分支、提交与 PR

- 请从最新 `main` 切出独立分支（如 `fix/host-view-pause`、`docs/clarify-defaults`）。
- 提交信息和 PR 标题推荐使用 Conventional Commits（如 `fix:`、`feat:`、`docs:`、`test:`、`chore:`、`ci:`）。
- 涉及行为或视觉改动时，请附简要说明及对比截图/录屏；如仅在模拟器验证而未真机验证，请如实注明。
- **跨端一致性**：修改 `SpectrumCore` 默认参数或分析算法时，请同步检查 `web/packages/core` 与 `spec/default-tuning.json`，并运行全部黄金向量测试。
- **API 兼容性与版本**：`1.x` 遵循 SemVer，保持 Swift 与 npm 公开 API 兼容；不要修改或移动已发布的 Git 标签。

## 文档与代码风格

- 中文 `README.md` 是默认入口，英文 `README.en.md` 同步维护；新增或修改公开 API 时同步更新 DocC / TSDoc 注释与 `CHANGELOG.md`。
- 保持实现克制、清晰，避免在热路径（尤其是音频回调与每帧渲染循环）引入不必要的堆分配。
- 欢迎使用 AI 工具协助开发，但请确保理解每一行改动并按实际运行结果填写 PR 验证说明。

## 许可证与行为准则

本项目使用 [MIT 许可证](LICENSE)，参与协作请遵守 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。涉及安全问题请按 [SECURITY.md](SECURITY.md) 私下反馈。

---

# Contributing

Thank you for taking an interest in **apple-like-waves** (`alwave`). This is a small, actively evolving independent open-source audio visualization library—not an official Apple project.

Issues, feedback, and pull requests are welcome in **English or Chinese**. Bug fixes, edge-case tests, documentation improvements, and reports of visual/device differences are all appreciated.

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

> Note: `swift test` validates `spec/golden-vectors/` without modifying tracked files. Only regenerate golden vectors intentionally with `UPDATE_GOLDEN_VECTORS=1 swift test --filter testGenerateAndExportGoldenVectors`, and verify Web parity afterward.

## Branches, Commits, and Pull Requests

- Branch from the latest `main` (for example `fix/host-view-pause` or `docs/clarify-defaults`).
- Conventional Commits (`fix:`, `feat:`, `docs:`, `test:`, `chore:`, `ci:`) are encouraged for commit messages and PR titles.
- Include brief notes and before/after screenshots or recordings for visual/behavioral changes, and state honestly what was tested (e.g., simulator vs. physical device).
- **Cross-Platform Parity**: When changing `SpectrumCore` defaults or DSP behavior, update `web/packages/core` and `spec/default-tuning.json` together and verify all golden vectors.
- **API Compatibility & Versioning**: Follow SemVer across `1.x`. Never delete or move published Git tags.

## Documentation & Style

- `README.md` (Chinese) is the default entry point and `README.en.md` (English) is maintained alongside it. Update DocC/TSDoc comments and `CHANGELOG.md` when public behavior changes.
- Keep implementations focused and avoid unnecessary heap allocations on audio callbacks or per-frame render paths.
- AI-assisted contributions are welcome under the same standard: understand your changes and report actual verification results truthfully.

## License & Conduct

Licensed under the [MIT License](LICENSE). Please follow [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md#code-of-conduct), and report security vulnerabilities privately per [SECURITY.md](SECURITY.md#security-policy).
