[简体中文](#安全策略) | [English](#security-policy)

# 安全策略

## 支持范围

安全修复只针对最新的 `1.x` 正式版本（SwiftPM 与 npm 同步）。

## 报告安全问题

不要在公开 Issue 里发漏洞细节、密钥或可利用样本。请走 GitHub Security Advisories 私密提交（中英文都可以）：

<https://github.com/kmgcc/apple-like-waves/security/advisories/new>

尽量带上这些信息：

- 受影响的模块（`SpectrumCore`、`SpectrumUI`、`@apple-like-waves/core`、`@apple-like-waves/canvas` 或 `demo`）与版本号或 Commit SHA；
- 最小复现步骤或输入；
- 实际影响（崩溃、越界、异常输入卡死、跨域风险等）；
- 如果已有缓解办法，一并附上。

## 处理说明

确认后会评估影响范围，修复放进新版本发布，不移动已发布标签。项目由个人业余维护，没有固定响应时限或赏金计划。

## 隐私与供应链

- Swift 产物无第三方依赖，不联网，不采集遥测，附带 `PrivacyInfo.xcprivacy`。
- Web 核心与 Canvas 包无运行时第三方依赖；跨域封面图片的像素模糊受浏览器 CORS 限制。
- CI 工作流里的第三方 GitHub Actions 均锁定到完整 commit SHA。

---

# Security Policy

## Supported Versions

Security fixes target the latest stable `1.x` release across SwiftPM and npm.

## Reporting a Vulnerability

Do not post vulnerability details, credentials, or exploit inputs in public issues. Submit a private report via GitHub Security Advisories (**English or Chinese**):

<https://github.com/kmgcc/apple-like-waves/security/advisories/new>

Please include:

- affected module(s) (`SpectrumCore`, `SpectrumUI`, `@apple-like-waves/core`, `@apple-like-waves/canvas`, or `demo`) and version or commit SHA;
- minimal reproduction steps or sample input;
- observed impact (crash, out-of-bounds access, hang on malformed input, CORS issue, etc.);
- any known mitigation or suggested fix.

## Response Process

Maintainers review reports privately and ship fixes in a new release (published tags are never moved).

This is an independently maintained project with no fixed SLA or bug bounty program.

## Privacy & Supply Chain

- Swift targets have zero third-party dependencies, no networking or telemetry, and ship `PrivacyInfo.xcprivacy` manifests.
- Published Web packages have zero runtime dependencies; blurring cross-origin cover art follows standard browser CORS rules.
- Third-party GitHub Actions in CI workflows are pinned to full commit SHAs.
