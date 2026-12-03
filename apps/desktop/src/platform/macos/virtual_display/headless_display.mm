// Display creation adapted from Snug 2.8.0 (MIT), VirtualDisplayService.swift.
// The private CoreGraphics declarations originate from FreeDisplay via Snug.
// See apps/desktop/resources/macos/Snug-LICENSE.txt.
#import <AppKit/AppKit.h>

#include "headless_display.h"
#include "display_resolution_mac.h"
#include "rd_log.h"

#include <vector>

// Look up the classes at runtime so a macOS change cannot prevent app launch.
@interface CDVirtualDisplayDescriptor : NSObject
@property(copy) NSString* name;
@property CGSize sizeInMillimeters;
@property uint32_t maxPixelsWide, maxPixelsHigh, vendorID, productID, serialNum;
@end

@interface CDVirtualDisplayMode : NSObject
- (instancetype)initWithWidth:(NSUInteger)width height:(NSUInteger)height
                  refreshRate:(double)rate;
@end

@interface CDVirtualDisplaySettings : NSObject
@property BOOL hiDPI;
@property(copy) NSArray* modes;
@end

@interface CDVirtualDisplay : NSObject
- (instancetype)initWithDescriptor:(CDVirtualDisplayDescriptor*)descriptor;
- (BOOL)applySettings:(CDVirtualDisplaySettings*)settings;
@property(readonly) CGDirectDisplayID displayID;
@end

namespace crossdesk {
namespace {

constexpr char kDisplayName[] = "CrossDesk Virtual Display";
// 超宽虚拟显示器名称，便于在 macOS 系统与 XREAL 控制端快速识别
constexpr char kUltrawideDisplayName[] = "CrossDesk Ultrawide Display";
constexpr uint32_t kVendor = 0x4352;
constexpr uint32_t kProduct = 1;
// 超宽虚拟显示器独立产品 ID 与序列号，避免与无头 16:9 虚拟屏冲突
constexpr uint32_t kUltrawideProduct = 2;
constexpr uint32_t kUltrawideSerial = 2;
constexpr uint32_t kMaxDisplayWidth = 3840;
// 超宽虚拟显示器最大宽度，兼容硬件编解码器 4096px 上限
constexpr uint32_t kUltrawideMaxWidth = 4096;
// 超宽虚拟显示器最大高度
constexpr uint32_t kUltrawideMaxHeight = 1200;

CDVirtualDisplay* CreateDisplay() {
  Class descriptor_class = NSClassFromString(@"CGVirtualDisplayDescriptor");
  Class mode_class = NSClassFromString(@"CGVirtualDisplayMode");
  Class settings_class = NSClassFromString(@"CGVirtualDisplaySettings");
  Class display_class = NSClassFromString(@"CGVirtualDisplay");
  if (!descriptor_class || !mode_class || !settings_class || !display_class)
    return nil;

  @try {
    CDVirtualDisplayDescriptor* descriptor = [[descriptor_class alloc] init];
    descriptor.name = @(kDisplayName);
    descriptor.maxPixelsWide = kMaxDisplayWidth;
    descriptor.maxPixelsHigh = kMaxDisplayWidth * 9 / 16;
    descriptor.sizeInMillimeters = CGSizeMake(509, 286);
    // Stable identity, distinct from standalone Snug screens.
    descriptor.vendorID = kVendor;
    descriptor.productID = kProduct;
    descriptor.serialNum = 1;

    CDVirtualDisplay* screen = [(CDVirtualDisplay*)[display_class alloc]
        initWithDescriptor:descriptor];
    if (!screen) return nil;
    CDVirtualDisplaySettings* settings = [[settings_class alloc] init];
    settings.hiDPI = NO;
    NSMutableArray* modes = [NSMutableArray array];
    NSMutableArray* standardModes = [NSMutableArray array];
    // Keep 1080p60 first as the preferred mode.
    for (NSUInteger width : {1920u, kMaxDisplayWidth, 2560u, 1600u, 1280u}) {
      for (int refresh : {60, 120, 144}) {
        CDVirtualDisplayMode* mode = [(CDVirtualDisplayMode*)[mode_class alloc]
            initWithWidth:width height:width * 9 / 16 refreshRate:refresh];
        if (mode) {
          [modes addObject:mode];
          if (refresh == 60) [standardModes addObject:mode];
        }
      }
    }
    settings.modes = modes;
    if ([screen applySettings:settings]) return screen;
    settings.modes = standardModes;
    return [screen applySettings:settings] ? screen : nil;
  } @catch (NSException* exception) {
    LOG_WARN("macOS virtual display API failed: {}", exception.name.UTF8String);
    return nil;
  }
}

// 创建面向 XREAL 眼镜的 32:9 超宽虚拟显示器（首选 3840x1080@60Hz）
CDVirtualDisplay* CreateUltrawideDisplay() {
  // 运行时动态获取 CoreGraphics 私有虚拟显示器类，避免系统版本差异导致启动失败
  Class descriptor_class = NSClassFromString(@"CGVirtualDisplayDescriptor");
  Class mode_class = NSClassFromString(@"CGVirtualDisplayMode");
  Class settings_class = NSClassFromString(@"CGVirtualDisplaySettings");
  Class display_class = NSClassFromString(@"CGVirtualDisplay");
  if (!descriptor_class || !mode_class || !settings_class || !display_class)
    return nil;

  @try {
    // 配置超宽虚拟显示器描述符
    CDVirtualDisplayDescriptor* descriptor = [[descriptor_class alloc] init];
    descriptor.name = @(kUltrawideDisplayName);
    descriptor.maxPixelsWide = kUltrawideMaxWidth;
    descriptor.maxPixelsHigh = kUltrawideMaxHeight;
    // 设置近似 49 寸 32:9 物理尺寸（毫米），确保 macOS 正确识别宽高比
    descriptor.sizeInMillimeters = CGSizeMake(1193, 336);
    // 使用独立的产品 ID 与序列号，避免与无头 16:9 虚拟屏冲突
    descriptor.vendorID = kVendor;
    descriptor.productID = kUltrawideProduct;
    descriptor.serialNum = kUltrawideSerial;

    // 向 WindowServer 注册超宽虚拟显示器实例
    CDVirtualDisplay* screen = [(CDVirtualDisplay*)[display_class alloc]
        initWithDescriptor:descriptor];
    if (!screen) return nil;

    // 构建超宽分辨率模式列表：首位固定为 3840x1080@60Hz 作为默认模式
    CDVirtualDisplaySettings* settings = [[settings_class alloc] init];
    settings.hiDPI = NO;
    NSMutableArray* modes = [NSMutableArray array];
    NSMutableArray* standardModes = [NSMutableArray array];
    struct UltrawideSize {
      NSUInteger width;
      NSUInteger height;
    };
    const UltrawideSize kSizes[] = {
        {3840u, 1080u},  // XREAL One Pro 32:9 原生超宽三连屏档位
        {3840u, 1200u},  // 32:10 可选超宽档位
        {4096u, 1080u},  // 4096 宽硬件编解码上限档位
        {2560u, 1080u},  // 21:9 兼容回退档位
    };
    for (const auto& size : kSizes) {
      for (int refresh : {60, 120}) {
        CDVirtualDisplayMode* mode = [(CDVirtualDisplayMode*)[mode_class alloc]
            initWithWidth:size.width height:size.height refreshRate:refresh];
        if (mode) {
          [modes addObject:mode];
          if (refresh == 60) [standardModes addObject:mode];
        }
      }
    }
    settings.modes = modes;
    if ([screen applySettings:settings]) return screen;
    // 若系统拒绝高刷模式，回退到仅包含 60Hz 的标准超宽模式列表
    settings.modes = standardModes;
    return [screen applySettings:settings] ? screen : nil;
  } @catch (NSException* exception) {
    LOG_WARN("macOS ultrawide virtual display API failed: {}", exception.name.UTF8String);
    return nil;
  }
}

// A monitorless Mac can report a 1080p synthetic output instead of an empty
// list. Leave all other outputs (including sleeping panels and Snug) alone.
bool IsSystemPlaceholder(CGDirectDisplayID id) {
  return !CGDisplayIsBuiltin(id) && CGDisplayVendorNumber(id) == 0x756e6b6e &&
         CGDisplayModelNumber(id) == 0x76697274;  // 'unkn' / 'virt'
}

}  // namespace

MacHeadlessDisplay::~MacHeadlessDisplay() { Release(); }

const char* MacHeadlessDisplay::NameFor(CGDirectDisplayID id) {
  // 识别原有无头虚拟显示器
  if (CGDisplayVendorNumber(id) == kVendor && CGDisplayModelNumber(id) == kProduct &&
      CGDisplaySerialNumber(id) == 1) {
    return kDisplayName;
  }
  // 识别新增 XREAL 超宽虚拟显示器
  if (CGDisplayVendorNumber(id) == kVendor && CGDisplayModelNumber(id) == kUltrawideProduct &&
      CGDisplaySerialNumber(id) == kUltrawideSerial) {
    return kUltrawideDisplayName;
  }
  return nullptr;
}

void MacHeadlessDisplay::ReleaseHandle(CFTypeRef& handle,
                                       std::chrono::steady_clock::time_point release_after,
                                       const char* label) {
  if (!handle) return;
  // 至少等待创建后 2.5 秒再释放，防止 WindowServer 注册未完成时触发异常
  CFTypeRef retiring = handle;
  handle = nullptr;
  const auto delay = std::chrono::duration_cast<std::chrono::nanoseconds>(
      release_after - std::chrono::steady_clock::now());
  if (delay.count() > 0) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay.count()),
                   dispatch_get_main_queue(), ^{ CFRelease(retiring); });
  } else {
    CFRelease(retiring);
  }
  LOG_INFO("Retiring macOS {} virtual display", label);
}

void MacHeadlessDisplay::Release() {
  // 同步释放无头虚拟屏与超宽虚拟屏
  ReleaseHandle(display_, release_after_, "headless");
  ReleaseHandle(ultrawide_display_, ultrawide_release_after_, "ultrawide");
  next_check_ = {};
  next_ultrawide_check_ = {};
}

void MacHeadlessDisplay::Update(bool enabled, bool capturing, int frame_rate) {
  // 保持旧接口兼容：默认不启用超宽虚拟屏
  Update(enabled, false, capturing, frame_rate);
}

void MacHeadlessDisplay::Update(bool headless_enabled, bool ultrawide_enabled,
                                bool capturing, int frame_rate) {
  const auto now = std::chrono::steady_clock::now();

  // 第一部分：按需管理 XREAL 32:9 超宽虚拟屏（有物理显示器时也允许独立存在）
  if (!ultrawide_enabled) {
    if (!capturing) {
      ReleaseHandle(ultrawide_display_, ultrawide_release_after_, "ultrawide");
      next_ultrawide_check_ = {};
    }
  } else if (now >= next_ultrawide_check_) {
    next_ultrawide_check_ = now + std::chrono::seconds(2);
    uint32_t uw_count = 0;
    if (CGGetOnlineDisplayList(0, nullptr, &uw_count) == kCGErrorSuccess) {
      std::vector<CGDirectDisplayID> uw_ids(uw_count);
      if (!uw_count || CGGetOnlineDisplayList(uw_count, uw_ids.data(), &uw_count) == kCGErrorSuccess) {
        uw_ids.resize(uw_count);
        CDVirtualDisplay* uw_owned = (__bridge CDVirtualDisplay*)ultrawide_display_;
        const CGDirectDisplayID uw_id = uw_owned ? uw_owned.displayID : kCGNullDirectDisplay;
        bool uw_online = false;
        for (auto id : uw_ids) {
          if (id == uw_id && uw_id != kCGNullDirectDisplay) {
            uw_online = true;
            break;
          }
        }
        if (uw_online) {
          // 保持当前超宽屏分辨率，仅按需同步采集帧率（限制在 60/120Hz 范围）
          const int refresh = frame_rate >= 120 ? 120 : 60;
          CGDisplayModeRef current = CGDisplayCopyDisplayMode(uw_id);
          if (current) {
            const bool needs_change = std::abs(CGDisplayModeGetRefreshRate(current) - refresh) >= 0.5;
            CGDisplayModeRelease(current);
            if (needs_change) {
              MacResolutionModes modes(uw_id);
              if (const auto mode = modes.AtRefreshRate(refresh))
                CGDisplaySetDisplayMode(uw_id, mode, nullptr);
            }
          }
        } else {
          // 超宽虚拟屏尚未在线，创建并向 WindowServer 注册
          if (uw_owned) ReleaseHandle(ultrawide_display_, ultrawide_release_after_, "ultrawide");
          @autoreleasepool {
            CDVirtualDisplay* screen = CreateUltrawideDisplay();
            if (screen) {
              ultrawide_display_ = CFBridgingRetain(screen);
              ultrawide_release_after_ =
                  std::chrono::steady_clock::now() + std::chrono::milliseconds(2500);
              LOG_INFO("Created macOS ultrawide virtual display: id={}", screen.displayID);
            } else {
              LOG_WARN("Could not create macOS ultrawide virtual display");
            }
          }
          next_ultrawide_check_ = now + std::chrono::seconds(8);
        }
      }
    }
  }

  // 第二部分：保留原有无头虚拟屏逻辑（仅在无物理显示器且未启用超宽虚拟屏时创建）
  if (!headless_enabled || ultrawide_enabled) {
    if (!capturing) {
      ReleaseHandle(display_, release_after_, "headless");
      next_check_ = {};
    }
    return;
  }
  if (now < next_check_) return;
  next_check_ = now + std::chrono::seconds(2);

  uint32_t count = 0;
  if (CGGetOnlineDisplayList(0, nullptr, &count) != kCGErrorSuccess) return;
  std::vector<CGDirectDisplayID> ids(count);
  if (count && CGGetOnlineDisplayList(count, ids.data(), &count) != kCGErrorSuccess) return;
  ids.resize(count);
  CDVirtualDisplay* owned = (__bridge CDVirtualDisplay*)display_;
  const CGDirectDisplayID owned_id = owned ? owned.displayID : kCGNullDirectDisplay;
  CDVirtualDisplay* uw_owned = (__bridge CDVirtualDisplay*)ultrawide_display_;
  const CGDirectDisplayID uw_id = uw_owned ? uw_owned.displayID : kCGNullDirectDisplay;
  bool owned_online = false;
  for (auto id : ids) {
    if (id == owned_id) {
      owned_online = true;
    } else if (id != uw_id && !IsSystemPlaceholder(id)) {
      // Retain the negotiated stream until the final controller disconnects.
      if (owned && !capturing) ReleaseHandle(display_, release_after_, "headless");
      return;
    }
  }
  if (owned_online) {
    const int refresh = std::max(60, frame_rate);
    CGDisplayModeRef current = CGDisplayCopyDisplayMode(owned_id);
    if (current) {
      const bool needs_change = std::abs(CGDisplayModeGetRefreshRate(current) - refresh) >= 0.5;
      CGDisplayModeRelease(current);
      if (!needs_change) return;
      MacResolutionModes modes(owned_id);
      if (const auto mode = modes.AtRefreshRate(refresh))
        CGDisplaySetDisplayMode(owned_id, mode, nullptr);
    }
    return;
  }
  if (owned) ReleaseHandle(display_, release_after_, "headless");
  @autoreleasepool {
    CDVirtualDisplay* screen = CreateDisplay();
    if (screen) {
      display_ = CFBridgingRetain(screen);
      release_after_ = std::chrono::steady_clock::now() + std::chrono::milliseconds(2500);
      LOG_INFO("Created macOS headless virtual display: id={}", screen.displayID);
    } else {
      LOG_WARN("Could not create macOS headless virtual display; keeping system output");
    }
  }
  // Allow WindowServer to publish the new screen; rate-limit failed attempts.
  next_check_ = now + std::chrono::seconds(8);
}

}  // namespace crossdesk
