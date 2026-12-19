# Zhihu++ Swift · iOS 27.3 原生液态玻璃客户端

[![Build iOS 27.3 IPA](https://github.com/iCandyat/zhihu-plus-plus-swift/actions/workflows/ios-swift-ipa.yml/badge.svg)](https://github.com/iCandyat/zhihu-plus-plus-swift/actions/workflows/ios-swift-ipa.yml)
[![License: AGPL-3.0-only](https://img.shields.io/badge/license-AGPL--3.0--only-blue)](LICENSE)
![Platform](https://img.shields.io/badge/iOS%20SDK-27.3%20%7C%20Swift%206%20%7C%20Liquid%20Glass-0A84FF)

本项目 Fork 自 [zly2006/zhihu-plus-plus](https://github.com/zly2006/zhihu-plus-plus)，针对 **iOS 26.0+ / iOS 27.3 SDK** 使用 **纯原生 Swift 6 & SwiftUI** 重构 `iosApp` 客户端，全面采用 Apple **Liquid Glass（液态玻璃）** 设计语言，不依赖 Kotlin Multiplatform / Compose / CocoaPods 或任何第三方二进制框架。

---

## 核心特性

### 1. 原生 iOS 27.3 Liquid Glass（液态玻璃）交互
- **悬浮液态导航栏**：基于原生 `TabView` + `.tabBarMinimizeBehavior(.onScrollDown)`，下滑阅读自动收缩为灵动胶囊，上滑恢复。
- **底部瞬态融合搜索**：采用 `Tab(role: .search)` 原生分离式液态玻璃搜索入口，支持热搜榜单、历史记录与知乎 URL 直达解析。
- **形态融合浮层控件**：首页「推荐 / 热榜」胶囊切换器与阅读页底部悬浮交互坞均基于 `GlassEffectContainer` + `.glassEffect()` + `.glassEffectID` 构建，支持自定义液态玻璃折射色调。
- **全局悬浮朗读迷你条**：利用 `.tabViewBottomAccessory(isEnabled:)` 在底栏上方悬浮展示全文语音朗读进度，随标签栏收缩自动内联过渡。

### 2. 去广告 · 去盐选 · 隐私防茧房
- **纯 Swift `x-zse-96` v2 签名引擎**：完整移植知乎 `2.0_` 请求签名与匿名设备 `d_c0` 自动初始化，**免登录**即可畅享首页推荐、全站热榜、知乎日报、搜索与评论区。
- **三级推荐流切换**：支持「混合推荐」「网页账号推荐」与「防茧房匿名游客推荐」一键切换。
- **全方位本地净化**：自动过滤信息流广告、屏蔽知乎盐选付费内容、低赞质量门槛过滤、支持 `re:` 正则屏蔽词、长按卡片利用 `NLTokenizer` 智能抽词屏蔽、支持 JSON 导入/导出屏蔽列表。

### 3. 沉浸阅读与 AI 大模型总结
- **AI 总结双引擎**：支持接入任意 OpenAI 兼容大模型接口（DeepSeek / Qwen / GPT 等，API Key 加密存储于系统 Keychain）；未配置 API Key 时自动回退 Apple `NaturalLanguage` 端侧离线抽取式摘要。
- **无水印高清原图 & Markdown 导出**：自动解析 `data-original` 高清无水印图源，支持手势缩放、一键保存原图至系统相册，以及一键复制全文 Markdown。

---

## 使用 GitHub CLI (`gh`) 构建与下载未签名 IPA

仓库内置 GitHub Actions 工作流 [`.github/workflows/ios-swift-ipa.yml`](.github/workflows/ios-swift-ipa.yml)，使用 `xcode-27` Apple Silicon Runner 与 **Xcode 27.3 (`iphoneos27.3` SDK)** 自动编译并打包未签名 `arm64` Release `.ipa`（适用于 SideStore / AltStore / Sideloadly / TrollStore 自签安装）。

```bash
# 1. 手动触发云端构建（可选发布到 GitHub Releases）
gh workflow run ios-swift-ipa.yml -f publish_release=true

# 2. 查看构建进度
gh run watch

# 3. 下载最新构建出的未签名 IPA 制品到本地
gh run download --name ZhihuPlusPlus-Swift-iOS27.3-LiquidGlass-IPA
```

### 本地 macOS 构建 IPA

```bash
chmod +x iosApp/scripts/build-ipa.sh
./iosApp/scripts/build-ipa.sh
# 输出产物：build/ios/ZhihuPlusPlus-Swift-iOS27.3-LiquidGlass-arm64-unsigned.ipa
```

---

## 致谢与开源许可

- 上游项目：[zly2006/zhihu-plus-plus](https://github.com/zly2006/zhihu-plus-plus)（感谢原作者 **zly2006** 及所有社区贡献者对知乎协议、去广告过滤体系与产品设计的开创性工作）。
- 开源许可证：遵循上游 **[GNU Affero General Public License v3.0 only (AGPL-3.0-only)](LICENSE)**。
