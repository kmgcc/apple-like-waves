[简体中文](#安全策略) | [English](#security-policy)

# 安全策略

## 支持范围

安全修复面向最新的 `1.x` 正式版本（SwiftPM 与 npm 同步）。

## 报告安全问题

请不要在公开 Issue 中披露漏洞细节、密钥或可利用样本。请通过 GitHub Security Advisories 私下提交（支持中文或英文）：

<https://github.com/kmgcc/apple-like-waves/security/advisories/new>

报告中尽量包含：

- 受影响的模块（`SpectrumCore`、`SpectrumUI`、`@apple-like-waves/core`、`@apple-like-waves/canvas` 或 `demo`）与版本号/Commit SHA；
- 最小复现步骤或输入；
- 实际影响（如崩溃、越界、数值异常导致的无界循环、跨域风险等）；
- 如有可能，可附带缓解建议。

## 处理说明

维护者会尽快确认并评估影响范围，修复将通过新版本发布（不移动已发布标签）。本项目由个人开源维护，没有固定 SLA 或漏洞赏金计划，感谢理解。

## 隐私与供应链

- Swift 产物零第三方依赖、不发起网络请求、不采集遥测数据，并附带 `PrivacyInfo.xcprivacy`。
- Web 核心与 Canvas 包无运行时第三方依赖；加载外部封面图片时，跨域像素模糊遵循浏览器 CORS 规则。
- CI 工作流中的第三方 GitHub Actions 均锁定到具体 commit SHA。

---

# Security Policy

## Supported Versions

Security fixes target the latest stable `1.x` release across SwiftPM and npm.

## Reporting a Vulnerability

Please do not disclose vulnerability details, credentials, or exploit inputs in public issues. Submit a private report via GitHub Security Advisories (in **English or Chinese**):

<https://github.com/kmgcc/apple-like-waves/security/advisories/new>

Please include:

- affected module(s) (`SpectrumCore`, `SpectrumUI`, `@apple-like-waves/core`, `@apple-like-waves/canvas`, or `demo`) and version or commit SHA;
- minimal reproduction steps or sample input;
- observed impact (crash, out-of-bounds access, infinite loop on malformed input, etc.);
- optional suggested mitigation or fix.

## Response Process

Maintainers will review the report and coordinate a fix released in a new version (published tags are never moved). As an independently maintained open-source project, there is no fixed SLA or bug bounty program.

## Privacy & Supply Chain

- Swift targets have zero third-party dependencies, perform no networking or telemetry, and ship `PrivacyInfo.xcprivacy` manifests.
- Published Web packages have zero runtime dependencies; blurring cross-origin cover images follows standard browser CORS restrictions.
- Third-party GitHub Actions used in CI workflows are pinned to full commit SHAs.
