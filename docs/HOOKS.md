# 接入 AI 事件（Hooks）

## 豆包工作：首次接入

1. 在 Vibe Fishing 连接第二步或「设置 → 豆包工作接入」点「保存插件 ZIP」。
2. 在豆包工作「插件·技能·伙伴」选择「+ 添加 → 上传插件」，用该 ZIP 导入或更新「Vibe Fishing 状态接力」（功能包 0.2.1）。若当前会话未触发事件，可尝试选择功能插件。
3. 在 Vibe Fishing 选择豆包并完成连接。提交新消息（UserPromptSubmit）请求复播；主 Agent 结束本轮（Stop）请求暂停。收到同轮两个事件只代表事件传递通过，视频是否实际响应仍要单独核实。

功能插件从包内运行 Python 3 处理器，不再依赖启动 Vibe Fishing 内的命令。事件只包含去标识化的会话/轮次、状态、时间和去重 ID，没有正文。优先在插件私有数据目录（PLUGIN_DATA）下保存 VibeFishingEvents，并尝试同步写入应用现有的 inbox。若后者不可写，可在「收不到事件？」中选择插件生成的 VibeFishingEvents 文件夹作为只读备用来源。未收到 Hook 不等于安装失败；不通过模拟 Hook 将连接标为成功。

## 命令行 Agent

桌面版 ChatGPT 和 Claude 通过辅助功能识别状态，不需要配置 Hooks。
**Codex CLI** 或 **Claude Code** 可保留旧版官方 Hooks 配置，在 App 的「其他 Agent · 本地事件接入」填写对应来源 `codex` 或 `claude`。

其他 Agent 需要受支持的提交和结束回调。在本机的回调里分别运行 `relayctl emit --source my-agent --state running --session SESSION --turn TURN` 和 `relayctl emit --source my-agent --state completed --session SESSION --turn TURN`。同一轮须用同一会话和轮次 ID，新一轮须换轮次 ID。来源用小写字母、数字、连字符或下划线，不能用保留的 `doubao` 或 `demo`。App 接到同轮开始和结束才显示已验证；这不代替实际镜像播控验收。

`relayctl` 是 App 内附带的桥接程序：把 hooks 事件转成本机状态文件。它**不读取聊天内容、不联网、不做任何审批决定**。

官方文档：[OpenAI Codex Hooks](https://learn.chatgpt.com/docs/hooks)、[Claude Code Hooks](https://code.claude.com/docs/en/hooks)

## 适用范围

- 仅限在本机运行的 Agent 会话。云端、远程开发机或虚拟机里的会话无法访问本机收件目录。
- 以下是可选的命令行 Hook 手动配置，桌面版 ChatGPT 和 Claude 不需要执行。

## 1. 生成配置预览

```sh
RELAYCTL="/Applications/Vibe Fishing.app/Contents/MacOS/relayctl"

python3 scripts/generate-hook-config.py --source codex  --relayctl "$RELAYCTL"
python3 scripts/generate-hook-config.py --source claude --relayctl "$RELAYCTL"
```

不加 `--output` / `--install` 时只打印 JSON，不改任何文件。路径中的空格和中文会正确转义。

## 2. 安装

```sh
python3 scripts/generate-hook-config.py --source codex  --relayctl "$RELAYCTL" --install "$HOME/.codex/hooks.json"
python3 scripts/generate-hook-config.py --source claude --relayctl "$RELAYCTL" --install "$HOME/.claude/settings.json"
```

- 安装前自动在目标旁创建带时间戳的备份。
- 只更新带 `# MoyuRelay` 标记的处理器，保留你的其他 hooks 和设置；重复安装不会叠加。
- 不修改全局信任、审批模式或安全策略。

## 3. 在客户端里信任

- **Codex**：在终端运行 `codex`，输入 `/hooks`，审阅并信任这些处理器；或在桌面版 Settings → Coding → Hooks 中操作（需要本地 Codex 权限才会显示）。
- **Claude Code**：输入 `/hooks` 检查配置，遵循工作区信任流程。

未信任时客户端会跳过执行。本工具不会写入信任数据库或绕过信任。

## 4. 验证

连接完成后，在 Agent 中**新发一条消息**。App 只接受开启监听之后的新事件，旧轮次不会被追认。

## 事件映射

| 官方事件 | 状态 | 说明 |
| --- | --- | --- |
| UserPromptSubmit | running | 开始一轮 |
| PermissionRequest | needsInput | 仅 Codex；不返回同意或拒绝 |
| PostToolUse | running | 仅在等待确认之后恢复 |
| Notification | needsInput | 仅 Claude Code，等待你输入或授权 |
| Stop | completed | 同轮重复事件只投递一次 |
| Interrupt | cancelled | 仅 Codex |
| SessionEnd | cancelled | 已结束的轮次忽略 |

子任务（Subagent）事件会被忽略，不影响主会话状态。

## 事件格式

每条事件是收件目录里的一个 JSON 文件：

```json
{
  "id": "C65C26A5-BFD2-47D5-A67A-B48EF32C18CF",
  "source": "codex",
  "session_id": "session-example",
  "turn_id": "turn-example",
  "state": "completed",
  "timestamp": 1793808000.125
}
```

状态取值：`idle / running / needsInput / completed / failed / cancelled / unknown`。

## 存储与安全

- 默认收件目录：`~/Library/Application Support/MoyuRelay/inbox`，可用环境变量 `MOYU_RELAY_INBOX` 修改。
- 目录权限 0700，文件 0600，原子写入。
- 不保存 prompt、transcript 路径、工具输入或回答。
- 标准输入上限 1 MiB；非法、过大或未知事件直接丢弃。
- 命令行 Agent 的 Hook 返回 `{}`，豆包 Hook 保持标准输出为空；两者均以 0 退出，不阻断 Agent。

## 开发自测

```sh
MOYU_RELAY_INBOX="$PWD/test-inbox" .build/manual/relayctl emit --source demo --state running   --session test --turn t1
MOYU_RELAY_INBOX="$PWD/test-inbox" .build/manual/relayctl emit --source demo --state completed --session test --turn t1
RELAYCTL_BIN="$PWD/.build/manual/relayctl" python3 Tests/HookBridgeTests.py
```

集成测试只使用临时目录，不修改你的 Agent 配置。
