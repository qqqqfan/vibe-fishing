import AppKit
import SwiftUI
import RelayCore

// Resolve the property wrapper explicitly; the latest SDK also exports a
// same-named macro whose plugin is not shipped in Command Line Tools.
typealias RelayViewState<Value> = SwiftUI.State<Value>

/// Kept for call sites that predate the brand tokens.
let relayTeal = VFTheme.accent

struct RelayMainView: View {
    @ObservedObject var store: RelayStore
    @RelayViewState private var settingsPresented = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                VFFishMark().foregroundStyle(VFTheme.accent).frame(width: 18, height: 18)
                Text("Vibe Fishing")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(VFTheme.ink)
                Spacer()
                RelayInfoButton()
                Button { settingsPresented = true } label: {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 13, weight: .medium))
                        .foregroundStyle(VFTheme.ink)
                        .frame(width: 30, height: 30)
                        .background(VFTheme.surface, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .strokeBorder(VFTheme.line, lineWidth: 1))
                }.buttonStyle(.plain)
                    .accessibilityLabel("设置")
                    .help("设置")
            }.padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 6)
            ScrollView {
                LaunchHomeView(store: store)
                    .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 22)
            }
        }
        .foregroundStyle(VFTheme.ink)
        .background(VFTheme.canvas)
        .tint(VFTheme.accent)
        .frame(minWidth: 420, minHeight: 600)
        .sheet(isPresented: $settingsPresented) {
            RelaySettingsView(store: store)
        }
    }
}

struct RelaySettingsView: View {
    @ObservedObject var store: RelayStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("设置").font(.system(size: 18, weight: .bold, design: .rounded))
                Spacer()
                Button("完成") { dismiss() }
                    .buttonStyle(VFSmallButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }.padding(.horizontal, 22).padding(.vertical, 16)
            Rectangle().fill(VFTheme.line).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    settingsSection("权限", symbol: "hand.raised") {
                        RelaySwitchRow(title: "辅助功能", isOn: Binding(
                            get: { store.permissions.accessibilityGranted },
                            set: { store.permissions.setAccessibilityRequested($0) }
                        ))
                        rowDivider
                        RelaySwitchRow(title: "音频读取", isOn: Binding(
                            get: { store.permissions.audioCaptureGranted },
                            set: { _ in store.permissions.openAudioCaptureSettings() }
                        ))
                        footnote("通过镜像中的媒体音频信号判断播放状态。完全无声的视频可能无法在 AI 完成时自动暂停。")
                    }
                    settingsSection("快捷键", symbol: "keyboard") {
                        PlaybackShortcutRecorder(mirror: store.mirror)
                    }
                    settingsSection("提醒", symbol: "bell") {
                        RelaySwitchRow(title: "AI 窗口轮廓", isOn: $store.strongReminder)
                        rowDivider
                        RelaySwitchRow(title: "提示音", isOn: $store.soundReminder)
                            .disabled(!store.strongReminder)
                    }
                    settingsSection("窗口", symbol: "rectangle.split.2x1") {
                        RelaySwitchRow(title: "自动并排", isOn: Binding(
                            get: { store.launch.autoArrangeWindows },
                            set: { store.launch.autoArrangeWindows = $0 }
                        ))
                        Button("重新并排") {
                            store.refreshWindows()
                            store.launch.rearrange()
                        }.buttonStyle(VFSmallButtonStyle())
                    }
                    settingsSection("豆包工作接入", symbol: "link") {
                        DoubaoHookSetupView(store: store)
                    }
                    HStack {
                        Button("导出诊断") { store.exportDiagnostics() }.buttonStyle(VFQuietButtonStyle())
                        Spacer()
                        Button("卸载…") { store.uninstallEverything() }.buttonStyle(VFQuietButtonStyle())
                    }.padding(.horizontal, 4).padding(.top, 4)
                }.padding(20)
            }
        }
        .foregroundStyle(VFTheme.ink)
        .background(VFTheme.canvas)
        .frame(width: 440, height: 520).tint(VFTheme.accent)
        .onAppear { store.permissions.refresh() }
    }

    private var rowDivider: some View {
        Rectangle().fill(VFTheme.line).frame(height: 1)
    }

    private func footnote(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(VFTheme.muted)
            .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
    }

    private func settingsSection<Content: View>(_ title: String, symbol: String,
                                                @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: symbol).font(.system(size: 11, weight: .medium))
                    .foregroundStyle(VFTheme.accent)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(VFTheme.muted)
            }
            VStack(alignment: .leading, spacing: 10) { content() }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .vfCardSurface(cornerRadius: 14)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RelayInfoButton: View {
    @RelayViewState private var presented = false

    var body: some View {
        Button { presented = true } label: {
            Label("接入原理、隐私与免责声明", systemImage: "info.circle").labelStyle(.iconOnly)
                .font(.system(size: 17)).foregroundStyle(VFTheme.accent).padding(5)
        }.buttonStyle(.plain).help("接入原理、隐私与免责声明")
            .sheet(isPresented: $presented) {
                VStack(alignment: .leading, spacing: 15) {
                    Text("接入原理与使用说明").font(.title2.bold())
                    Text("桌面应用和兼容编辑器通过 macOS 辅助功能识别任务状态。Gemini、Antigravity 和同类候选窗口列出后，发送一条消息验证；只有识别到任务控件才会联动。")
                    Text("豆包工作：插件在你发送消息时传出开始事件，在主 Agent 结束整轮任务时传出结束事件。Vibe Fishing 据此复播或暂停，不读取模型的内部思考。")
                    Text("其他 Agent：只有能通过受支持的接口传递这两个事件，才可手动配置本地接入。不能传递时，不支持自动联动。")
                    Text("隐私：接力桥接器仅在本机传递任务状态及关联标识，不保存或上传聊天正文；镜像音频仅用于判断是否播放，不录音。")
                    Text("免责声明：本项目为独立开源项目，与相关 AI 工具、Apple 或视频平台无关联。客户端更新、权限变化或无声视频可能影响自动联动。")
                    HStack { Spacer(); Button("完成") { presented = false }.keyboardShortcut(.defaultAction) }
                }.font(.system(size: 13)).padding(24).frame(width: 410)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(VFTheme.ink).background(VFTheme.canvas)
            }
    }
}

struct DoubaoHookSetupView: View {
    @ObservedObject var store: RelayStore
    var onboarding = false

    private var caption: String {
        if onboarding { return "手动添加状态接力插件" }
        if store.doubaoHookVerification.verifiedRound { return "已收到同一轮的开始和结束事件" }
        if store.doubaoHookVerification.receivedStart { return "已收到开始事件，等待本轮结束" }
        if store.doubaoPluginConfirmed { return "已确认添加 · 等待豆包工作事件" }
        return "豆包工作需要手动添加插件"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(caption, systemImage: store.doubaoHookVerification.verifiedRound ? "checkmark.circle" : "puzzlepiece.extension")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                RelayInfoButton()
            }
            if onboarding || !store.doubaoHookVerification.verifiedRound {
                Text("未安装插件时，豆包工作的任务状态无法与 iPhone 镜像中的短视频播放状态联动。")
                    .font(.system(size: 12, weight: .medium)).fixedSize(horizontal: false, vertical: true)
            }
            if onboarding || !store.doubaoPluginConfirmed {
                instructions
            } else if !store.doubaoHookVerification.verifiedRound {
                Text("开始监听后，在豆包工作发起一轮任务。若收不到事件，请检查插件是否启用，并在当前对话选择「Vibe Fishing 状态接力」试一次。")
                    .font(.system(size: 12)).foregroundStyle(VFTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
            if !onboarding {
                DisclosureGroup("插件安装与排查") {
                    VStack(alignment: .leading, spacing: 8) {
                        if store.doubaoPluginConfirmed { instructions }
                        Button("选择备用事件目录…") { store.selectDoubaoQueue() }.buttonStyle(VFSmallButtonStyle())
                        if !store.doubaoQueueNote.isEmpty { Text(store.doubaoQueueNote).font(.caption) }
                    }.padding(.top, 6)
                }.font(.system(size: 12))
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("1. 保存「Vibe Fishing 状态接力」插件 ZIP（不要解压）。")
            Button { store.saveDoubaoPlugin() } label: {
                Label("保存插件 ZIP…", systemImage: "arrow.down.to.line")
            }.buttonStyle(VFSmallButtonStyle())
            if !store.doubaoPluginSaveNote.isEmpty {
                Text(store.doubaoPluginSaveNote).font(.caption)
            }
            Text("2. 在豆包工作左侧打开「插件·技能·伙伴」，点击右上角「+ 添加」→「上传插件」，选择刚保存的 ZIP。")
            if onboarding { Text("3. 添加成功后，回到 Vibe Fishing 继续连接。已添加过可直接继续。") }
        }.font(.system(size: 12)).foregroundStyle(VFTheme.muted).fixedSize(horizontal: false, vertical: true)
    }
}

/// Keep the switch on the trailing edge in both settings and guided steps.
struct RelaySwitchRow: View {
    let title: String
    let isOn: Binding<Bool>

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(.system(size: 13)).foregroundStyle(VFTheme.ink)
            Spacer(minLength: 12)
            Toggle(title, isOn: isOn)
                .labelsHidden().toggleStyle(.switch).controlSize(.small)
                .tint(VFTheme.accent)
                .accessibilityLabel(title)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Optional companion remains a status surface, never a second setup flow.
struct RelayUsageInstructions: View {
    @ObservedObject var mirror: MirrorController
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("AI 处理任务时自动播放，任务结束时暂停。")
            Text(mirror.shortcutLabel == "未设置" ? "可在设置中录入快捷键，手动暂停/播放视频" : "按下快捷键\(mirror.shortcutLabel)（可在设置中设置）可手动暂停/播放视频")
                .foregroundStyle(VFTheme.muted)
        }.font(.system(size: 13)).lineSpacing(3)
            .foregroundStyle(VFTheme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct PlaybackShortcutHint: View {
    @ObservedObject var mirror: MirrorController
    var body: some View {
        Text(mirror.shortcutLabel == "未设置" ? "快捷键未设置" : "按 \(mirror.shortcutLabel) 手动播放/暂停视频")
            .lineLimit(1)
            .help("快捷键可在详情的设置页中更改")
    }
}

struct PlaybackShortcutRecorder: View {
    @ObservedObject var mirror: MirrorController
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("播放 / 暂停").font(.system(size: 13))
                Spacer()
                Button(mirror.recordingShortcut ? "请按快捷键…" : mirror.shortcutLabel) {
                    mirror.recordingShortcut.toggle()
                }
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(mirror.recordingShortcut ? Color.white : VFTheme.ink)
                .padding(.horizontal, 12).frame(minHeight: 26)
                .background(mirror.recordingShortcut ? VFTheme.accent : VFTheme.lilac,
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(VFTheme.outline.opacity(0.55), lineWidth: 1))
                .buttonStyle(.plain)
                Button("恢复 Fn") { mirror.restorePlaybackShortcut() }.buttonStyle(VFSmallButtonStyle())
            }
            Text(mirror.recordingShortcut ? "按 Fn 或组合键（如 ⌃⌥Space）。Esc 取消，Delete 清除。" : "此快捷键只用于手动播放 / 暂停；修改或清除它不影响自动联动。")
                .font(.system(size: 11)).foregroundStyle(VFTheme.muted)
            Text("组合键须包含 ⌘、⌃ 或 ⌥。请避开系统及 AI 应用快捷键；Fn 可能同时触发系统功能。")
                .font(.system(size: 11)).foregroundStyle(VFTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }.onDisappear { mirror.recordingShortcut = false }
    }
}

struct CompanionView: View {
    @ObservedObject var store: RelayStore

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            // Row 1: the two states that matter, nothing else.
            HStack(spacing: 8) {
                Circle().fill(store.launch.isStarted ? VFTheme.accent : VFTheme.outline.opacity(0.45))
                    .frame(width: 6, height: 6)
                    .help(store.launch.isStarted ? "AI 工具与 iPhone 镜像已连接" : store.launch.detail)
                if let source = store.localAgentSource {
                    Text(source).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        .help("本地事件来源")
                } else {
                    Menu {
                        ForEach(store.windows) { window in
                            Button(RelayStore.displayName(for: window) + (window.title.isEmpty ? "" : " · " + window.title)) {
                                store.switchRelayWindow(window.id)
                            }
                        }
                    } label: {
                        Text(store.selectedWindow.map { RelayStore.displayName(for: $0) } ?? "AI 工具")
                            .font(.system(size: 12, weight: .medium))
                            .lineLimit(1)
                    }.menuStyle(.borderlessButton).fixedSize()
                        .help("点工具名切换 AI 窗口")
                }
                Text(aiStatusText)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(store.state == .running ? VFTheme.accent : VFTheme.ink)
                Spacer(minLength: 8)
                HStack(spacing: 4) {
                    Image(systemName: videoIsPlaying ? "play.fill" : "pause.fill").font(.system(size: 8))
                    Text("视频" + videoStatusText)
                }.font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(videoIsPlaying ? VFTheme.accent : VFTheme.muted)
                    .help(store.mirror.shortcutLabel == "未设置" ? "快捷键未设置" : "按 \(store.mirror.shortcutLabel) 手动播放 / 暂停")
            }
            // Row 2: quiet stats on the left, icon-only actions on the right.
            HStack(spacing: 6) {
                Text(store.launch.isStarted ? store.companionStatsLine : store.launch.detail)
                    .font(.system(size: 10)).foregroundStyle(VFTheme.muted)
                    .lineLimit(1).padding(.leading, 14)
                Spacer(minLength: 6)
                iconButton("rectangle.split.2x1", help: "重新排列窗口") { store.launch.rearrangeLayout() }
                    .disabled(!store.launch.isStarted)
                iconButton("ellipsis", help: "详情与设置") { store.onShowDetails?() }
            }
        }.padding(.horizontal, 12).padding(.vertical, 7).frame(maxWidth: .infinity)
            .background(VFTheme.canvas)
            .overlay(alignment: .bottom) { Rectangle().fill(VFTheme.line).frame(height: 1) }
            .tint(VFTheme.accent)
    }

    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 10, weight: .medium))
                .foregroundStyle(VFTheme.muted)
                .frame(width: 22, height: 18)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(help).accessibilityLabel(help)
    }

    private var aiStatusText: String {
        if store.localAgentSource != nil && !store.localAgentVerified && store.state == .idle { return "待验证事件" }
        switch store.state {
        case .running: return "任务进行中"
        case .completed: return "等待响应"
        case .needsInput: return "等待确认"
        case .failed: return "出错"
        case .cancelled: return "已取消"
        default: return "等待响应"
        }
    }

    private var videoStatusText: String {
        guard store.launch.isStarted else { return "未连接" }
        if store.mirror.stateLabel.contains("播放") { return "播放中" }
        if store.mirror.stateLabel.contains("暂停") { return "暂停" }
        return store.mirror.stateLabel
    }

    private var videoIsPlaying: Bool {
        store.launch.isStarted && store.mirror.stateLabel.contains("播放")
    }
}
