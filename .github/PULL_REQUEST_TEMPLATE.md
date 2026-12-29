## Summary / 变更摘要

<!-- 简要说明本次改动解决了什么问题，以及涉及的模块（Swift / Web / Docs / CI）。 -->

## Checklist / 检查清单

- [ ] **API Compatibility / API 兼容性**：保持 `1.x` 源码与导出兼容（或已明确说明破坏性变更）
- [ ] **Cross-Platform Parity / 跨端一致性**：若涉及算法或默认参数，已同步 Swift 与 Web 及 `spec/default-tuning.json`
- [ ] **Docs & Changelog / 文档与变更日志**：已同步更新中英文 README、DocC/TSDoc 或 `CHANGELOG.md`（如适用）
- [ ] **Performance / 热路径分配**：未在音频回调或每帧渲染路径引入不必要的堆分配

## Verification / 验证记录

<!-- 如实填写实际执行的命令、环境与结果，以及未覆盖范围（例如是否完成真机验收）。 -->

- Environment:
- Commands & results:
  - [ ] `swift package dump-package && swift build -Xswiftc -warnings-as-errors && swift test`
  - [ ] iOS Simulator build / tests
  - [ ] `Examples/ConsumerSmoke`
  - [ ] `web`: `pnpm build && pnpm typecheck && pnpm test`
  - [ ] `demo`: `npm run build`
- Unverified / Real-device pending:
