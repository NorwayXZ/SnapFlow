import AppKit
import Carbon
import SwiftUI

@MainActor
final class GeneralSettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = GeneralSettingsWindowController()

    private var window: NSWindow?
    var onRecordingStateChanged: ((Bool) -> Void)?

    private override init() {
        super.init()
    }

    func showWindow() {
        if let existing = window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            existing.orderFrontRegardless()
            return
        }

        let contentView = GeneralSettingsView(onRecordingStateChanged: { [weak self] recording in
            self?.onRecordingStateChanged?(recording)
        })
        let hosting = NSHostingController(rootView: contentView)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 580, height: 590),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "SnapFlow — 快捷键与截图保存设置"
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.contentViewController = hosting
        win.center()

        self.window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        onRecordingStateChanged?(false)
    }
}

@MainActor
final class GeneralSettingsViewModel: ObservableObject {
    @Published var saveFolderPath: String = AppSettings.shared.displayScreenshotSaveFolderPath
    @Published var directSaveWithoutPanel: Bool = AppSettings.shared.screenshotDirectSaveWithoutPanel
    @Published var hotkeys: [HotkeyAction: ShortcutBinding?] = [:]
    @Published var recordingAction: HotkeyAction? = nil
    @Published var statusTip: String = ""

    private var localKeyMonitor: Any?
    var onRecordingStateChanged: ((Bool) -> Void)?

    private let pureModifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    init() {
        reload()
    }

    func reload() {
        saveFolderPath = AppSettings.shared.displayScreenshotSaveFolderPath
        directSaveWithoutPanel = AppSettings.shared.screenshotDirectSaveWithoutPanel
        var dict: [HotkeyAction: ShortcutBinding?] = [:]
        for action in HotkeyAction.allCases {
            dict[action] = AppSettings.shared.hotkey(for: action)
        }
        hotkeys = dict
    }

    func chooseSaveFolder() {
        stopRecording()
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = AppSettings.shared.screenshotSaveDirectoryURL
        panel.prompt = "设为默认保存文件夹"
        panel.message = "选择截图与滚动长截图的默认保存位置"

        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            AppSettings.shared.screenshotSaveDirectoryURL = url
            saveFolderPath = AppSettings.shared.displayScreenshotSaveFolderPath
            statusTip = "已更新保存位置为：\(saveFolderPath)"
        }
    }

    func resetSaveFolderToDesktop() {
        stopRecording()
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        AppSettings.shared.screenshotSaveDirectoryURL = desktop
        saveFolderPath = AppSettings.shared.displayScreenshotSaveFolderPath
        statusTip = "已恢复保存到桌面（~/Desktop）"
    }

    func setDirectSave(_ enabled: Bool) {
        directSaveWithoutPanel = enabled
        AppSettings.shared.screenshotDirectSaveWithoutPanel = enabled
    }

    func startRecording(for action: HotkeyAction) {
        if recordingAction == action {
            stopRecording()
            return
        }
        stopRecording()
        recordingAction = action
        statusTip = "请按下新的快捷键组合（必须含 ⌘ / ⌥ / ⌃ 之一，按 Esc 取消，按 ⌫ 清空）"
        onRecordingStateChanged?(true)

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let target = self.recordingAction else { return event }
            let code = event.keyCode

            if self.pureModifierKeyCodes.contains(code) {
                return nil
            }

            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])

            if code == UInt16(kVK_Escape) && mods.isEmpty {
                self.stopRecording()
                self.statusTip = "已取消录制"
                return nil
            }

            if (code == UInt16(kVK_Delete) || code == UInt16(kVK_ForwardDelete)) && mods.isEmpty {
                AppSettings.shared.setHotkey(nil, for: target)
                self.stopRecording()
                self.reload()
                self.statusTip = "已清空「\(target.title)」的快捷键"
                return nil
            }

            // Require at least one primary modifier (Command, Option, or Control) so normal typing isn't hijacked
            let hasPrimaryMod = mods.contains(.command) || mods.contains(.option) || mods.contains(.control)
            let isFunctionKey = (code >= 96 && code <= 122)
            guard hasPrimaryMod || isFunctionKey else {
                self.statusTip = "请搭配 ⌘ / ⌥ / ⌃ 组合键（例如 ⌥A、⌃⌥S 或 ⇧⌘A）"
                NSSound.beep()
                return nil
            }

            let binding = ShortcutBinding(keyCode: code, nsModifierFlags: mods)
            AppSettings.shared.setHotkey(binding, for: target)
            self.stopRecording()
            self.reload()
            self.statusTip = "「\(target.title)」已设为 \(binding.displayString) ✓"
            return nil
        }
    }

    func clearHotkey(for action: HotkeyAction) {
        stopRecording()
        AppSettings.shared.setHotkey(nil, for: action)
        reload()
        statusTip = "已清空「\(action.title)」的快捷键"
    }

    func resetAllHotkeys() {
        stopRecording()
        AppSettings.shared.resetAllHotkeys()
        reload()
        statusTip = "所有快捷键已恢复默认值 ✓"
    }

    func stopRecording() {
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        if recordingAction != nil {
            recordingAction = nil
            onRecordingStateChanged?(false)
        }
    }
}

struct GeneralSettingsView: View {
    @StateObject private var vm = GeneralSettingsViewModel()
    let onRecordingStateChanged: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Section 1: Screenshot Save Folder
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "folder.fill")
                            .foregroundStyle(.blue)
                        Text("截图与长截图保存文件夹")
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        Button("打开文件夹") {
                            AppSettings.shared.openScreenshotSaveFolderInFinder()
                        }
                        .controlSize(.small)
                    }

                    HStack(spacing: 8) {
                        Text(vm.saveFolderPath)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(nsColor: .textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                            )

                        Button("选择文件夹…") {
                            vm.chooseSaveFolder()
                        }
                        .controlSize(.regular)

                        Button("恢复桌面") {
                            vm.resetSaveFolderToDesktop()
                        }
                        .controlSize(.regular)
                    }

                    Toggle(isOn: Binding(
                        get: { vm.directSaveWithoutPanel },
                        set: { vm.setDirectSave($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("点「保存」时直接存入默认文件夹（零弹窗秒存）")
                                .font(.system(size: 12.5, weight: .medium))
                            Text("关闭后会每次弹出保存窗口（默认定位到上方文件夹）；开启时按住 ⌥ 点保存仍可弹窗另存")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)

                    Text("提示：截图后点「复制」会同时进入剪贴板历史（⇧⌘V）及「~/Documents/SnapFlow剪贴板归档/」按日期保存。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(6)
            }

            // Section 2: Global Hotkeys
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "keyboard")
                            .foregroundStyle(.blue)
                        Text("全局快捷键（点右侧按钮直接按键录制）")
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        Button("恢复全部默认") {
                            vm.resetAllHotkeys()
                        }
                        .controlSize(.small)
                    }

                    Divider()

                    VStack(spacing: 6) {
                        ForEach(HotkeyAction.allCases) { action in
                            hotkeyRow(for: action)
                        }
                    }

                    Divider()

                    HStack(spacing: 6) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text("划词翻译固定使用「连按两次 ⌘C C」，弹出译文后按「R」一键替换原文。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(6)
            }

            if !vm.statusTip.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .font(.system(size: 12))
                    Text(vm.statusTip)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }

            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(width: 580, height: 590)
        .onAppear {
            vm.onRecordingStateChanged = onRecordingStateChanged
            vm.reload()
        }
        .onDisappear {
            vm.stopRecording()
        }
    }

    private func hotkeyRow(for action: HotkeyAction) -> some View {
        let isRecording = (vm.recordingAction == action)
        let current = vm.hotkeys[action] ?? nil

        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1.5) {
                Text(action.title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.primary)
                Text(action.subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                vm.startRecording(for: action)
            } label: {
                Text(isRecording ? "请按键…" : (current?.displayString ?? "点击设置"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(isRecording ? .white : (current == nil ? .secondary : .primary))
                    .frame(minWidth: 92)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(isRecording ? Color.accentColor : Color.primary.opacity(0.09))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(isRecording ? Color.accentColor : Color.primary.opacity(0.18), lineWidth: 0.8)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                vm.clearHotkey(for: action)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary.opacity(current == nil ? 0.25 : 0.75))
            }
            .buttonStyle(.plain)
            .disabled(current == nil)
            .help("清空此快捷键")
        }
        .padding(.vertical, 2)
    }
}
