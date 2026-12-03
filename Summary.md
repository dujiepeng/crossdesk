# CrossDesk 项目学习总结

> 本文档为对当前仓库 `/Users/dujiepeng/Project/crossdesk` 的结构、技术栈、架构设计与研发规范的系统性梳理，便于后续开发、调试与维护。

---

## 1. 项目概述

**CrossDesk** 是一款轻量级、跨平台的开源远程桌面软件（GPL-3.0 协议），底层音视频与数据传输基于自研子模块 **MiniRTC**（[kunkundi/minirtc](https://github.com/kunkundi/minirtc)），支持官方服务与自托管服务端（独立仓库 [crossdesk-server](https://github.com/kunkundi/crossdesk-server)）。

### 核心特性
- **全平台覆盖**：支持 Windows、macOS、Linux 桌面互控；支持原生 iOS、Android、Web 浏览器控制；鸿蒙 PC（控制/被控）与鸿蒙手机/平板（控制）处于开发验收阶段。
- **双连接模式**：支持 **9 位设备 ID 连接**（经信令协商，P2P 打洞或 TURN 中继）与 **局域网 IP 直连**（无需云端信令，基于本地 WSS/TLS 1.3 协商 + HostOnly ICE UDP 直连）。
- **多形态扩展**：提供 **DeskHub 桌面墙**（多设备实时预览、分组、群控与批量分发文件）、**终端 CLI**（`crossdesk-cli`，支持 ANSI / Kitty / Sixel 渲染及 Pi 扩展）、**Agent / MCP**（让 Codex / DeepSeek Harness 观察与操控远端电脑）。
- **音视频与协作**：默认优先 H.265（支持 H.264 / AV1 及硬编硬解），最高 144 FPS；支持远端音频与麦克风转发、远端显示器分辨率切换、多显示器切换、文本剪贴板同步、双栏文件/文件夹传输、隐私屏、虚拟显示器、Windows 登录前服务与 Linux 无头运行。
- **安全机制**：Ed25519 设备签名登录、DTLS/SRTP 媒体与数据加密、Argon2id 局域网密码校验与限流、可选的**可信设备（Trusted Devices）**离线公钥配对鉴权。

### 当前仓库版本与分支状态
- **当前 Git 分支**：`mcp`（最新提交：`048686cf`，桌面端麦克风转发功能）
- **组件版本**（由 `scripts/version.py` 统一管理）：
  - 客户端分组（`desktop` / `android` / `ios` / `harmony`）：`1.7.8`（构建号：Android `7`、iOS `8`、HarmonyOS `10003`）
  - 工具分组（`cli` / `mcp` / DSH 插件）：`0.2.0`
  - Pi 扩展（`pi`）：`0.1.0`

---

## 2. 仓库目录结构

```text
crossdesk/
├── apps/                        # 各端应用程序
│   ├── desktop/                 # 跨平台桌面客户端（C++17 + Slint UI + SDL3）
│   │   ├── src/                 # 核心源码（GUI、网络、采集、输入、平台适配等）
│   │   ├── xmake/               # 桌面端 Xmake 构建选项、规则、平台与目标定义
│   │   ├── resources/           # 图标、安装包资源、release-notes.json、虚拟显示驱动等
│   │   ├── scripts/             # 打包与辅助脚本
│   │   └── tests/               # C++/Lua/Python 单元与渲染冒烟测试
│   ├── android/                 # 原生 Android 控制端（Java + JNI + MiniRTC，Gradle 构建）
│   ├── ios/                     # 原生 iOS/iPadOS 控制端（Swift/ObjC++ + MiniRTC，Xcode 工程）
│   ├── harmony/                 # 鸿蒙端：PC（共享 Slint 桌面内核）与手机/平板（独立 ArkUI）
│   ├── cli/                     # 终端主控客户端（C++ + npm 多平台分发包装）
│   └── mcp/                     # 本地 MCP 服务与 DSH/Codex 侧栏集成（TypeScript / Node.js 22+）
├── libs/                        # 多端共享核心静态库
│   ├── wire/                    # 跨端线上协议契约（crossdesk_wire，无 OS/GUI 依赖）
│   ├── controller/              # 控制端共享逻辑（文件浏览/传输核心、移动端直连/信任/游戏布局等）
│   └── terminal/                # 终端画面渲染库（ANSI / Kitty / Sixel）
├── deps/                        # 外部依赖
│   ├── submodules/minirtc/      # 核心音视频/ICE/SRTP 传输引擎（Git 子模块）
│   └── thirdparty/              # 定制第三方 Xmake 包配方（Slint、SDL3、OpenSSL、httplib、Rust 等）
├── localization/                # 12 种语言统一本地化中心（catalog.json + generate.py）
├── docs/                        # 架构、构建、使用、自托管、版本管理等完整文档
├── docker/linux-build/          # Linux glibc 2.31 基线构建镜像与校验脚本
├── scripts/version.py           # 全仓组件版本检查与同步迭代工具
├── .github/workflows/           # 各平台构建、签名、版本检查与发布 CI/CD 流水线
└── xmake.lua                    # 顶层 Xmake 构建入口
```

---

## 3. 核心架构设计

### 3.1 桌面端分层架构（`apps/desktop/src`）

桌面端采用清晰的单向分层架构：**公开入口 → 应用外壳 → 运行时协调层 → 独立功能模块 → 底层库与平台适配**。

| 目录 / 模块 | 核心职责 |
| --- | --- |
| `gui/render.h(.cpp)` | 对外稳定入口 `Render`，隔离 GUI 内部实现 |
| `gui/application/` | `GuiApplication`（Slint 窗口生命周期、事件循环、定时器、SDL 集成、UI 回调转发） |
| `gui/ui/` | Slint 声明式界面（`main_window.slint`、`stream_window.slint`、`gallery_view.slint`、`file_browser.slint`、`server_window.slint` 等） |
| `gui/rendering/` | `SlintVideoPresenter`，衔接 Slint 与原生视频渲染器（macOS Metal / Win & Linux OpenGL） |
| `gui/runtime/` | `GuiRuntime`、`RemoteSession`、`PeerEventHandler`、连接/LAN/可信设备/设备登录运行时逻辑 |
| `gui/features/` | 按业务解耦的功能模块：`about`、`clipboard`、`devices`、`feedback`、`file_transfer`、`gallery`（桌面墙）、`input`、`settings` |
| `network/lan/` | 局域网 IP 直连的 WSS 传输层、会话管理、Argon2id 密码验证、本地身份凭据与限流器 |
| `platform/<os>/` | 平台专属实现（`windows` / `macos` / `linux` / `harmony` / `common`）：屏幕采集、扬声器/虚拟麦克风、键鼠输入、隐私屏、虚拟显示器、托盘、自动更新、Windows 无人值守服务、Linux 无头支持 |
| `config_center/`、`path_manager/`、`log/`、`updater/` | 配置持久化、便携/标准路径管理、spdlog 日志、Ed25519 校验自动更新 |

**状态隔离原则**：
- `ApplicationState`：窗口交互、生命周期与共享 UI 状态；
- `RuntimeState`：配置、常驻 Peer、连接表、在线探测缓存与平台运行时状态；
- `RemoteSession`：单条远端会话独占的 Peer、媒体、输入、文件传输状态（ID 模式以设备 ID 索引，IP 模式以 `lan/<随机值>` 索引）。

### 3.2 跨端共享库（`libs/`）
- **`libs/wire`（`crossdesk_wire`）**：所有客户端（桌面、iOS、Android、HarmonyOS、CLI）共享的线上协议定义，涵盖远控动作（`remote_action.h`）、光标形状、显示流 ID、数据通道名称、文件传输格式、预览订阅、分辨率偏好、Web 剪贴板协议等，严格禁止引入桌面或 OS 私有头文件。
- **`libs/controller`**：封装控制端通用逻辑，包括 `file_browser`、`file_transfer_core`、移动端直连与可信设备鉴权（`mobile_device_trust`、`mobile_direct_connection`）、触屏游戏模式输入与布局（`mobile_game_input`、`mobile_game_layout`）。
- **`libs/terminal`**：为 CLI 提供终端像素/字符渲染能力（`terminal_renderer`）。

### 3.3 网络连接与安全架构

| 维度 | ID 连接模式 | 局域网 IP 直连模式 |
| --- | --- | --- |
| **寻址方式** | 9 位设备 ID，通过官方/自建 WSS 信令服务发现 | `IPv4/IPv6/域名:端口`（默认 `52888`，支持 `.local` mDNS 回退） |
| **信令与验证** | 控制端会话 Peer（`C-<本机ID>`）向信令服务提交 Join 验证目标密码 | 控制端直连被控端 TLS 1.3 WSS（`/crossdesk/lan/v2`），被控端本地 Argon2id 验证 6 位密码 |
| **ICE 与数据路径** | `ManagedServers`（STUN 打洞 P2P，必要时 TURN 中继） | `HostOnly`（限定双方 WSS 对应 IP，纯 UDP 直连，无 TURN 回退） |
| **加密要求** | 默认请求 DTLS/SRTP，保留旧端兼容分支 | 强制视频、音频及数据全链路 DTLS/SRTP，未就绪不放行业务数据 |
| **身份与防爆破** | Ed25519 挑战签名登录（`crossdesk.device-login.v1`），按控制端隔离限流 | 按来源 IP（20 次）与目标（5 次）900 秒滑窗冷却，支持域名公钥绑定 |

- **可选可信设备认证（`crossdesk.device-trust.v1`）**：在应用层通过可靠数据通道执行 32 字节随机挑战 + Ed25519 签名验证，核对本地 `trusted-devices/devices.json` 公钥白名单，支持离线复制粘贴配对信息。桌面端与新版 iOS/Android/HarmonyOS 均已支持；CLI 与 MCP 暂未接入。

### 3.4 CLI 与 MCP 架构
- **CLI（`apps/cli`）**：独立于桌面 GUI 编译的原生 C++ 控制端，通过 MiniRTC 建立 ID 会话，默认只读静音，提供 `automation_protocol` 供自动化与外部桥接，并通过 `@chunkdash/crossdesk-cli` npm 入口包 + 5 个平台原生可选依赖包分发。
- **MCP（`apps/mcp`）**：基于 Node.js 22+ 与 `@modelcontextprotocol/*` 构建的 TypeScript 本地服务，底层驱动 `crossdesk-cli` 与远端建立会话，向上为 Codex / DeepSeek Harness 提供远端截屏、键鼠操作、剪贴板、文件工具及内置浏览器/侧栏实时监看与人工接管能力。

---

## 4. 构建、本地化与工程规范

### 4.1 构建系统
- **桌面端 & CLI**：采用 **Xmake 3.1.1+**，C++17（`crossdesk_file_browser` 使用 C++20），Windows 统一静态 CRT（`MT`）。
  - 关键编译选项：`CROSSDESK_BUILD_DESKTOP`、`CROSSDESK_BUILD_CLI`、`USE_CUDA`、`USE_WAYLAND`、`USE_DRM`、`CROSSDESK_PORTABLE`、`CROSSDESK_VERSION`。
  - 主要第三方依赖：Slint `1.17.1`、SDL3 `3.2.26`、OpenSSL `3.3.2`、spdlog `1.14.1`、nlohmann_json `3.11.3`、cpp-httplib `v0.26.0`、tinyfiledialogs `3.15.1`。
- **移动端**：
  - Android：Gradle + NDK（arm64-v8a）+ Xmake 构建原生库；
  - iOS：Xcode 16+ + Xmake 构建静态归档（禁用 UPnP）；
  - HarmonyOS：DevEco Studio + `apps/harmony/scripts/build.py`（PC 端复用 Slint + Rust runtime，移动端为 ArkUI）。
- **MCP**：TypeScript + esbuild，执行 `npm run build` / `npm run check`。

### 4.2 统一本地化（`localization/`）
- 支持 12 种语言（简体中文、英文、俄文、繁体中文、日文、韩文、德文、法文、西班牙文、巴西葡萄牙文、土耳其文、希伯来文）。
- `localization/catalog.json` 为唯一真源，通过 `python3 localization/generate.py` 生成桌面 C++、Android、iOS、HarmonyOS 四端资源，CI 使用 `--check` 校验一致性。

### 4.3 版本管理与测试
- **版本同步**：所有版本变更均通过 `python3 scripts/version.py` 执行（支持 `show` / `check` / `set` / `bump` 及 `--dry-run`），避免多平台版本漂移。
- **测试体系**：
  - `libs/wire/tests/`：协议线格式与键盘状态单元测试；
  - `apps/desktop/tests/`：覆盖 Slint UI/弹窗/串流渲染冒烟测试、连接状态协议、更新检查、macOS/Windows 键鼠与服务安全策略、Linux X11/CUDA 恢复等 25+ 测试文件；
  - CI（`.github/workflows/`）：覆盖版本校验、桌面多平台构建、Android/iOS 构建与签名、CLI/MCP 构建与 npm 发布。

---

## 5. 当前本地环境状态与子模块

1. **MiniRTC 子模块已就绪**：`deps/submodules/minirtc` 已初始化并检出至提交 `3eff9f0f739b5ee453b071d1a676098a8ecd9497`（`lan-direct-95-g3eff9f0`）。其内部 `src/` 包含核心传输与媒体模块：`api`、`pc`（PeerConnection / DirectPeer）、`ice`、`transport`、`srtp`、`rtp`、`rtcp`、`fec`、`qos`、`media`、`frame`、`ws`（信令 WebSocket）、`statistics` 等。
2. **文档入口**：详细构建与操作文档均位于 `docs/`（如 `docs/BUILD.md`、`docs/connection-architecture.md`、`docs/gui-architecture.md`、`docs/VERSIONING.md`）。
