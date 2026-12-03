/*
 * @Author: DI JUNKUN
 * @Date: 2026-11-27
 * Copyright (c) 2026 by DI JUNKUN, All Rights Reserved.
 */

#ifndef _HEADLESS_DISPLAY_H_
#define _HEADLESS_DISPLAY_H_

#include <CoreGraphics/CGDirectDisplay.h>

#include <chrono>

namespace crossdesk {

// Owned by the desktop device manager. All operations run on its UI thread.
class MacHeadlessDisplay {
 public:
  MacHeadlessDisplay() = default;
  ~MacHeadlessDisplay();
  MacHeadlessDisplay(const MacHeadlessDisplay&) = delete;
  MacHeadlessDisplay& operator=(const MacHeadlessDisplay&) = delete;

  static const char* NameFor(CGDirectDisplayID id);
  // 兼容旧调用接口：仅控制无头虚拟屏开关
  void Update(bool enabled, bool capturing, int frame_rate = 60);
  // 扩展接口：同时控制无头虚拟屏与 XREAL 32:9 超宽虚拟屏开关
  void Update(bool headless_enabled, bool ultrawide_enabled, bool capturing, int frame_rate = 60);
  void Release();

 private:
  // 安全释放指定的虚拟显示器对象，避免 WindowServer 注册期间竞态
  void ReleaseHandle(CFTypeRef& handle, std::chrono::steady_clock::time_point release_after,
                     const char* label);
  // 原有无头 16:9 虚拟显示器句柄
  CFTypeRef display_ = nullptr;
  // 新增 XREAL 32:9 超宽虚拟显示器句柄
  CFTypeRef ultrawide_display_ = nullptr;
  // 下次检查无头虚拟屏的时间点
  std::chrono::steady_clock::time_point next_check_{};
  // 无头虚拟屏允许释放的最早时间点
  std::chrono::steady_clock::time_point release_after_{};
  // 下次检查超宽虚拟屏的时间点
  std::chrono::steady_clock::time_point next_ultrawide_check_{};
  // 超宽虚拟屏允许释放的最早时间点
  std::chrono::steady_clock::time_point ultrawide_release_after_{};
};

}  // namespace crossdesk

#endif
