# Vibe Fishing

**vibe coding 间隙摸鱼助手。** AI 在干活时，iPhone 镜像里的竖屏短视频自动播放；AI 完成或需要你确认时，视频自动暂停。

> A macOS menu-bar utility that plays short videos in iPhone Mirroring while your AI agent is working, and pauses them the moment it finishes or needs your input.

<!-- TODO: 在这里放一段 15 秒演示动图 docs/demo.gif -->

## 它做什么

1. 监听 AI 应用的状态：生成中 / 已完成 / 等待你确认。
2. 在 macOS 自带的 **iPhone 镜像**里，替你点击播放和暂停。
3. 把 AI 窗口和镜像并排铺开，镜像上方留一条状态小窗。

你在 AI 输入框里打字时，它会等你按下发送再动手，不会把光标抢走。

## 系统要求

| 项目 | 要求 |
|---|---|
| Mac | macOS 15 及以上，支持 iPhone 镜像的机型 |
| iPhone | iOS 18 及以上，与 Mac 登录同一 Apple 账户并开启双重认证 |
| 地区 | iPhone 镜像在欧盟地区不可用 |
| AI 工具 | ChatGPT、Claude、Gemini 桌面版、Antigravity / Antigravity IDE、豆包工作，或下述兼容应用 |

手机上任何支持竖屏信息流的视频 App 都可以用，建议在 App 内开启「自动连播」。

## 安装

从 [Releases](../../releases) 下载对应版本的安装包。本版提供 Apple 芯片（arm64）ZIP，解压后将 `Vibe Fishing.app` 拖入「应用程序」。升级后如果自动播控不可用，请在「系统设置 → 隐私与安全性 → 辅助功能」重新授权。

首次打开会依次引导你：授权 → 选择 AI 应用 → 连接 iPhone 镜像 → 打开短视频 → 排列窗口。

在第二步选择要连接的 AI 工具。只打开一个受支持的桌面工具时，Vibe Fishing 会自动选中它。连接后可点小窗里的工具名切换窗口。

- **ChatGPT 和 Claude 桌面版**：无需安装插件或配置命令行。授予 macOS 辅助功能权限后，Vibe Fishing 会从桌面客户端识别任务状态。
- **Gemini 桌面版、Antigravity / Antigravity IDE**：应用已安装即可列入候选，无需单独配 Hook。**其他桌面聊天应用**：运行中的应用若在自己的名称中明确标注 AI Chat、AI Assistant 等类型，也会被列入候选。**其他 VS Code 系编辑器**：打开后按应用包中的工作台结构识别，不依赖产品名称或固定 Bundle ID。**独立网页应用**：识别 Chrome / Edge 安装的、带独立应用标识和站点元数据的 Gemini、ChatGPT、Claude；不监听普通浏览器标签页。
- **找到应用 ≠ 已验证状态**：打开对话面板，发一条消息。识别到停止生成控件才判定开工；在新接入的应用中，确认任务结束还需要读到恢复的发送控件。Gemini 桌面版的空输入框可能改为显示「使用麦克风」；只有同一输入区连续恢复可用，且没有生成或等待确认信号时，才判为结束。普通编辑器里的停止调试、下一步等按钮不算 AI 信号。若发完仍显示「待验证任务控件」，可尝试下方本地事件接入。没有可读控件或事件出口的客户端不能自动联动。
- **豆包工作**：首次接入须手动添加插件。在第二步点击「保存插件 ZIP」，到豆包工作左侧「插件·技能·伙伴」，点右上角「+ 添加」→「上传插件」，选择 ZIP（不要解压）。回到 Vibe Fishing 点「我已添加，继续」。未安装插件时，豆包工作任务状态无法与 iPhone 镜像中的短视频播放联动。

在 App 内点击 ⓘ 查看接入原理、隐私与免责声明。

**其他 Agent（可选）**：首页或连接第二步选择「其他 Agent · 本地事件接入」。若 Agent 能通过受支持的接口在本机转发提交和结束事件，可按 App 内说明配置：提交消息时复播，整轮任务结束时暂停。可沿用旧版 Codex CLI / Claude Code Hook 配置，但它们不属于内置桌面支持项。没有可用的事件出口、无法转发任一事件的 Agent，不支持自动联动。

## 需要的权限与用途

| 权限 | 用途 |
|---|---|
| 辅助功能 | 读取 AI 应用界面上的「停止生成」等按钮来判断状态；点击镜像切换播放；移动窗口 |
| 音频读取 | 只读取 iPhone 镜像的**音量数值**，判断视频是否在播放 |

## 隐私

- **不联网**：代码中没有任何网络请求，不上传任何数据。
- **不保存聊天内容**：桌面检测只识别按钮和控件。事件桥接器不保存或转发消息正文、回答或工具输入，只传递任务状态及关联标识。
- **不录音、不截图**：音频只取音量，不保存。
- 运行日志只保存在本机 `~/Library/Application Support/MoyuRelay/`，设置页的「卸载」会一并删除。

## 从源码构建

需要 Xcode Command Line Tools（Swift 6）。

```sh
bash scripts/build-app.sh            # 产物在 dist/Vibe Fishing.app
```

默认使用 ad-hoc 签名，每次重新构建后 macOS 可能要求重新授权。若有自己的签名证书：

```sh
RELAY_SIGNING_IDENTITY="Developer ID Application: Your Name (TEAMID)" bash scripts/build-app.sh
```

运行测试：

```sh
python3 scripts/test-core.py
python3 scripts/test-window-layout.py
python3 scripts/test-launch-flow.py
# 可选：完成上面的源码构建后，直接测试启动器使用的发现逻辑（无需辅助功能权限）
xcrun swiftc -swift-version 5 -parse-as-library -I .build/manual -L .build/manual -lRelayCore Sources/MoyuRelay/DesktopDiscovery.swift Tests/DesktopDiscoveryCheck.swift -o .build/manual/check-discovery
.build/manual/check-discovery
```

## 项目结构

```
Sources/
  RelayCore/     纯逻辑：状态机、播放信号融合、启动流程（有单元测试）
  MoyuRelay/     macOS App：界面、辅助功能探测、镜像控制、窗口排列
  relayctl/      命令行桥接器，把 Codex / Claude Code hooks 转为本地事件
scripts/         构建、hooks 配置生成、测试脚本
Tests/           单元测试与集成测试
docs/            Hooks 接入、快捷键说明
```

## 已知限制

- 状态识别依赖 AI 应用和 iPhone 镜像的界面结构，对方更新界面后可能需要适配。
- 插拔显示器后需手动点小窗上的「重新排列窗口」。

## 参与贡献

欢迎提 Issue 和 PR，特别是：新 AI 应用的状态识别适配、新视频 App 的连播说明、界面变化导致的失效修复。

## 许可证

[GPL-3.0](LICENSE)。你可以自由使用、修改和分发；分发修改版时须同样以 GPL-3.0 开源。

## 声明

本项目为个人开源项目，与 Apple、OpenAI、Anthropic、豆包工作及任何视频平台无关联，也未获得其认可。文中提及的产品名称归各自所有者所有。
