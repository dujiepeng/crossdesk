# 变更日志（Changelog）

本文档记录 `crossdesk`（XREAL 三连屏定制分支 `dev`）的版本与重要变更。

---

## [1.7.9] - 2026-12-03

- **修改版本**：`1.7.9`（Android Build `8`，CI 优化）
- **修改时间**：2026-12-03
- **修改人**：dujiepeng
- **修改内容**：
  1. **macOS 超宽虚拟屏支持**：扩展 `MacHeadlessDisplay`，支持在存在物理显示器时按需创建独立的 `CrossDesk Ultrawide Display`（默认首选 `3840×1080@60Hz`，兼容 `120Hz`、`3840×1200`、`4096×1080` 与 `2560×1080`），并在 `ConfigCenter` 与桌面设置界面新增持久化开关 **“XREAL 超宽虚拟屏 (3840×1080)”**。
  2. **Android XREAL One Pro 投屏与省电触控板模式**：新增 `XrealExternalDisplay`（监听 USB-C DP Alt Mode 外接屏并通过 `Presentation` 无黑边全屏直出），改造 `RemoteVideoView` 在眼镜投屏时将手机屏幕自动切为纯黑省电触控板；优化 `RemoteVideoSettings`，检测到超宽外接屏时自动升级推荐 `High + 60fps` 画质；在 `SessionControls` 控制栏新增 **“XREAL投屏 / 退出眼镜”** 一键切换按钮。
  3. **GitHub Actions 自动构建与发布 Release**：新增 `.github/workflows/release-xreal.yml`，支持在推送 `dev` 分支、`xreal-v*` 标签或手动触发时，自动构建 **Android arm64 APK** 与 **macOS Apple Silicon arm64 `.pkg`**（切换为 `macos-latest` 并支持任一端成功即容错发布）并直接上传至 GitHub Releases 供下载。
