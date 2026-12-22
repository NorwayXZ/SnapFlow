import AppKit
import Carbon
import Foundation
import Combine

enum APIProtocol: String, Codable {
    case openAI = "openai"
    case anthropic = "anthropic"
}

enum ProviderPreset: String, Codable, CaseIterable, Identifiable {
    case openai = "openai"
    case gemini = "gemini"
    case claude = "claude"
    case deepseek = "deepseek"
    case custom = "custom"

    var id: String { rawValue }

    var menuLabel: String {
        switch self {
        case .openai: return "ChatGPT（OpenAI 官方）"
        case .gemini: return "Gemini（Google 官方）"
        case .claude: return "Claude（Anthropic 官方）"
        case .deepseek: return "DeepSeek 官方"
        case .custom: return "自定义第三方（手动填 Base URL）"
        }
    }

    var defaultDisplayName: String {
        switch self {
        case .openai: return "ChatGPT"
        case .gemini: return "Gemini"
        case .claude: return "Claude"
        case .deepseek: return "DeepSeek"
        case .custom: return ""
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .openai: return "https://api.openai.com/v1"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta/openai"
        case .claude: return "https://api.anthropic.com/v1"
        case .deepseek: return "https://api.deepseek.com/v1"
        case .custom: return ""
        }
    }

    var apiProtocol: APIProtocol {
        switch self {
        case .claude: return .anthropic
        default: return .openAI
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .openai: return "sk-..."
        case .gemini: return "AIza..."
        case .claude: return "sk-ant-..."
        case .deepseek: return "sk-..."
        case .custom: return "sk-...（本地 Ollama 可留空）"
        }
    }

    static func infer(fromBaseURL url: String) -> ProviderPreset {
        let lower = url.lowercased()
        if lower.contains("api.openai.com") { return .openai }
        if lower.contains("generativelanguage.googleapis.com") { return .gemini }
        if lower.contains("api.anthropic.com") { return .claude }
        if lower.contains("api.deepseek.com") { return .deepseek }
        return .custom
    }
}

struct CustomProvider: Codable, Identifiable, Equatable {
    var id: UUID
    var preset: ProviderPreset
    var name: String
    var baseURL: String
    var apiKey: String
    var model: String
    var fallbackToGoogle: Bool

    init(
        id: UUID = UUID(),
        preset: ProviderPreset = .openai,
        name: String = "",
        baseURL: String = "",
        apiKey: String = "",
        model: String = "",
        fallbackToGoogle: Bool = true
    ) {
        self.id = id
        self.preset = preset
        self.name = name
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.fallbackToGoogle = fallbackToGoogle
    }

    enum CodingKeys: String, CodingKey {
        case id, preset, name, baseURL, apiKey, model, fallbackToGoogle
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? ""
        self.apiKey = try c.decodeIfPresent(String.self, forKey: .apiKey) ?? ""
        self.model = try c.decodeIfPresent(String.self, forKey: .model) ?? ""
        self.fallbackToGoogle = try c.decodeIfPresent(Bool.self, forKey: .fallbackToGoogle) ?? true
        if let decodedPreset = try c.decodeIfPresent(ProviderPreset.self, forKey: .preset) {
            self.preset = decodedPreset
        } else {
            self.preset = ProviderPreset.infer(fromBaseURL: self.baseURL)
        }
    }

    var effectiveBaseURL: String {
        if preset != .custom {
            return preset.defaultBaseURL
        }
        return baseURL
    }

    var effectiveProtocol: APIProtocol {
        if preset == .claude || effectiveBaseURL.lowercased().contains("api.anthropic.com") {
            return .anthropic
        }
        return .openAI
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        if !preset.defaultDisplayName.isEmpty {
            return preset.defaultDisplayName
        }
        let cleanedURL = effectiveBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let host = URL(string: cleanedURL)?.host, !host.isEmpty {
            return host
        }
        return "自定义模型"
    }
}

enum ActiveEngineChoice: Equatable {
    case googleBuiltin
    case custom(UUID)

    var rawID: String {
        switch self {
        case .googleBuiltin:
            return "builtin:google"
        case .custom(let id):
            return "custom:\(id.uuidString)"
        }
    }

    init(rawID: String) {
        if rawID.hasPrefix("custom:"),
           let uuid = UUID(uuidString: String(rawID.dropFirst(7))) {
            self = .custom(uuid)
        } else {
            self = .googleBuiltin
        }
    }
}

enum GlassAppearanceMode: String, CaseIterable {
    case adaptive = "adaptive"
    case clearBalanced = "clear_balanced"
    case darkSmoked = "dark_smoked"

    var menuTitle: String {
        switch self {
        case .adaptive:
            return "自适应液态玻璃（随背景明暗自动调节）"
        case .clearBalanced:
            return "轻透水晶玻璃（较透 · 护眼衬底）"
        case .darkSmoked:
            return "深色烟熏玻璃（白底网页最清晰）"
        }
    }
}

enum ArchiveRetention: Int, CaseIterable {
    case days30 = 30
    case days90 = 90
    case forever = 0

    var menuTitle: String {
        switch self {
        case .days30: return "保留最近 30 天"
        case .days90: return "保留最近 90 天（推荐）"
        case .forever: return "永久保留（不自动清理）"
        }
    }
}

enum TranslationDirection: String, CaseIterable {
    case autoZhEn = "auto_zh_en"
    case toSimplifiedChinese = "zh_cn"
    case toEnglish = "en"
    case toJapanese = "ja"

    var menuTitle: String {
        switch self {
        case .autoZhEn:
            return "智能识别（任意外语→中 / 中文→英）"
        case .toSimplifiedChinese:
            return "始终译为简体中文"
        case .toEnglish:
            return "始终译为英文"
        case .toJapanese:
            return "始终译为日文"
        }
    }
}

struct TargetLanguageSpec: Equatable {
    let promptName: String
    let googleCode: String
    let shortBadge: String
}

struct TranslationResult {
    let translatedText: String
    let directionBadge: String
    let providerLabel: String
}

enum RewriteStyle: String, CaseIterable, Identifiable {
    case natural = "natural"
    case concise = "concise"
    case polite = "polite"

    var id: String { rawValue }

    var buttonTitle: String {
        switch self {
        case .natural: return "润色更自然"
        case .concise: return "更简洁"
        case .polite: return "更客气"
        }
    }

    var shortBadge: String {
        switch self {
        case .natural: return "润色 · 自然"
        case .concise: return "改写 · 简洁"
        case .polite: return "改写 · 客气"
        }
    }

    var instruction: String {
        switch self {
        case .natural:
            return "Rewrite the user's text in the SAME language so it reads much more natural, fluent, and idiomatic while keeping the exact original meaning."
        case .concise:
            return "Rewrite the user's text in the SAME language to be noticeably shorter, sharper, and more concise without losing key information."
        case .polite:
            return "Rewrite the user's text in the SAME language in a warm, polite, tactful, and professional tone suitable for messages or emails."
        }
    }
}

enum BubbleActionMode: Equatable {
    case translate
    case rewrite(RewriteStyle)
}

enum HotkeyAction: String, CaseIterable, Identifiable, Codable {
    case areaScreenshot = "area_screenshot"
    case scrollScreenshot = "scroll_screenshot"
    case quickOCR = "quick_ocr"
    case quickTranslateOCR = "quick_translate_ocr"
    case pinPasteboard = "pin_pasteboard"
    case toggleAllPins = "toggle_all_pins"
    case clipboardHistory = "clipboard_history"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .areaScreenshot: return "区域 / 窗口截图"
        case .scrollScreenshot: return "滚动长截图"
        case .quickOCR: return "截屏识字 / 扫二维码"
        case .quickTranslateOCR: return "截屏识字并直译"
        case .pinPasteboard: return "将剪贴板图片贴到桌面"
        case .toggleAllPins: return "隐藏 / 显示全部贴图"
        case .clipboardHistory: return "打开剪贴板历史"
        }
    }

    var subtitle: String {
        switch self {
        case .areaScreenshot: return "含放大镜取色、全套标注、贴图与长截图入口"
        case .scrollScreenshot: return "框选滚动区域后自动或手动滚屏拼长图"
        case .quickOCR: return "框选屏幕任意位置离线识别文字或二维码"
        case .quickTranslateOCR: return "框选文字离线识别后直接弹出 SnapFlow 翻译"
        case .pinPasteboard: return "把刚复制的图片钉在屏幕最顶层方便对照"
        case .toggleAllPins: return "一键藏起或恢复桌面上所有的悬浮贴图"
        case .clipboardHistory: return "呼出历史文字与图片列表（支持搜图内文字）"
        }
    }

    var defaultBinding: ShortcutBinding {
        let opt = CGEventFlags.maskAlternate.rawValue
        let cmdShift = CGEventFlags([.maskCommand, .maskShift]).rawValue
        switch self {
        case .areaScreenshot: return ShortcutBinding(keyCode: UInt16(kVK_ANSI_A), modifierRawValue: opt)
        case .scrollScreenshot: return ShortcutBinding(keyCode: UInt16(kVK_ANSI_L), modifierRawValue: opt)
        case .quickOCR: return ShortcutBinding(keyCode: UInt16(kVK_ANSI_O), modifierRawValue: opt)
        case .quickTranslateOCR: return ShortcutBinding(keyCode: UInt16(kVK_ANSI_T), modifierRawValue: opt)
        case .pinPasteboard: return ShortcutBinding(keyCode: UInt16(kVK_ANSI_S), modifierRawValue: opt)
        case .toggleAllPins: return ShortcutBinding(keyCode: UInt16(kVK_ANSI_H), modifierRawValue: opt)
        case .clipboardHistory: return ShortcutBinding(keyCode: UInt16(kVK_ANSI_V), modifierRawValue: cmdShift)
        }
    }
}

struct ShortcutBinding: Codable, Equatable {
    static let relevantMask: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate]

    var keyCode: UInt16
    var modifierRawValue: UInt64

    var cgFlags: CGEventFlags {
        CGEventFlags(rawValue: modifierRawValue).intersection(Self.relevantMask)
    }

    init(keyCode: UInt16, modifierRawValue: UInt64) {
        self.keyCode = keyCode
        self.modifierRawValue = CGEventFlags(rawValue: modifierRawValue).intersection(Self.relevantMask).rawValue
    }

    init(keyCode: UInt16, nsModifierFlags: NSEvent.ModifierFlags) {
        var cg: CGEventFlags = []
        if nsModifierFlags.contains(.control) { cg.insert(.maskControl) }
        if nsModifierFlags.contains(.option) { cg.insert(.maskAlternate) }
        if nsModifierFlags.contains(.shift) { cg.insert(.maskShift) }
        if nsModifierFlags.contains(.command) { cg.insert(.maskCommand) }
        self.keyCode = keyCode
        self.modifierRawValue = cg.rawValue
    }

    func matches(keyCode: Int64, relevantModifiers: CGEventFlags) -> Bool {
        Int64(self.keyCode) == keyCode && relevantModifiers == self.cgFlags
    }

    var displayString: String {
        var s = ""
        let flags = cgFlags
        if flags.contains(.maskControl) { s += "⌃" }
        if flags.contains(.maskAlternate) { s += "⌥" }
        if flags.contains(.maskShift) { s += "⇧" }
        if flags.contains(.maskCommand) { s += "⌘" }
        s += Self.keyLabel(for: keyCode)
        return s
    }

    static func keyLabel(for keyCode: UInt16) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_Space: return "Space"
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Grave: return "`"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        default: return "Key\(keyCode)"
        }
    }
}

private struct StoredShortcutRecord: Codable {
    var binding: ShortcutBinding?
}

extension Notification.Name {
    static let snapTranslateHotkeysDidChange = Notification.Name("snaptranslate.hotkeys_did_change")
}

final class AppSettings {
    static let shared = AppSettings()

    private let selectedEngineKey = "snaptranslate.selected_engine_id"
    private let directionKey = "snaptranslate.direction"
    private let clipboardAutoPasteKey = "snaptranslate.clipboard_auto_paste"
    private let glassModeKey = "snaptranslate.glass_mode"
    private let dailyArchiveEnabledKey = "snaptranslate.daily_archive_enabled"
    private let archiveRetentionKey = "snaptranslate.archive_retention_days"
    private let screenshotRoundedShadowKey = "snaptranslate.screenshot_rounded_shadow"
    private let lastScreenshotRectKey = "snaptranslate.last_screenshot_rect"
    private let customHotkeysKey = "snaptranslate.custom_hotkeys_v1"
    private let screenshotSaveFolderKey = "snaptranslate.screenshot_save_folder_path"
    private let screenshotDirectSaveKey = "snaptranslate.screenshot_direct_save_without_panel"

    init() {
        migrateLegacyPreferencesIfNeeded()
    }

    private func migrateLegacyPreferencesIfNeeded() {
        let marker = "snapflow.migrated_from_snaptranslate_v1"
        guard !UserDefaults.standard.bool(forKey: marker) else { return }
        if let legacy = UserDefaults(suiteName: "com.norwayx.snaptranslate") {
            let keysToCopy = [
                selectedEngineKey, directionKey, clipboardAutoPasteKey, glassModeKey,
                dailyArchiveEnabledKey, archiveRetentionKey, screenshotRoundedShadowKey,
                lastScreenshotRectKey, customHotkeysKey, screenshotSaveFolderKey, screenshotDirectSaveKey
            ]
            for key in keysToCopy {
                if UserDefaults.standard.object(forKey: key) == nil, let val = legacy.object(forKey: key) {
                    UserDefaults.standard.set(val, forKey: key)
                }
            }
        }
        UserDefaults.standard.set(true, forKey: marker)
    }

    var engineChoice: ActiveEngineChoice {
        get {
            if let raw = UserDefaults.standard.string(forKey: selectedEngineKey) {
                return ActiveEngineChoice(rawID: raw)
            }
            return .googleBuiltin
        }
        set {
            UserDefaults.standard.set(newValue.rawID, forKey: selectedEngineKey)
        }
    }

    var direction: TranslationDirection {
        get {
            if let raw = UserDefaults.standard.string(forKey: directionKey),
               let value = TranslationDirection(rawValue: raw) {
                return value
            }
            return .autoZhEn
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: directionKey)
        }
    }

    var clipboardAutoPaste: Bool {
        get {
            if UserDefaults.standard.object(forKey: clipboardAutoPasteKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: clipboardAutoPasteKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: clipboardAutoPasteKey)
        }
    }

    var glassMode: GlassAppearanceMode {
        get {
            if let raw = UserDefaults.standard.string(forKey: glassModeKey),
               let mode = GlassAppearanceMode(rawValue: raw) {
                return mode
            }
            return .adaptive
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: glassModeKey)
        }
    }

    var dailyArchiveEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: dailyArchiveEnabledKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: dailyArchiveEnabledKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: dailyArchiveEnabledKey)
        }
    }

    var archiveRetention: ArchiveRetention {
        get {
            if UserDefaults.standard.object(forKey: archiveRetentionKey) == nil {
                return .days90
            }
            let raw = UserDefaults.standard.integer(forKey: archiveRetentionKey)
            return ArchiveRetention(rawValue: raw) ?? .days90
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: archiveRetentionKey)
        }
    }

    var screenshotRoundedShadow: Bool {
        get {
            if UserDefaults.standard.object(forKey: screenshotRoundedShadowKey) == nil {
                return false
            }
            return UserDefaults.standard.bool(forKey: screenshotRoundedShadowKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: screenshotRoundedShadowKey)
        }
    }

    var lastScreenshotRect: NSRect? {
        get {
            guard let str = UserDefaults.standard.string(forKey: lastScreenshotRectKey) else { return nil }
            let rect = NSRectFromString(str)
            return (rect.width >= 10 && rect.height >= 10) ? rect : nil
        }
        set {
            if let rect = newValue {
                UserDefaults.standard.set(NSStringFromRect(rect), forKey: lastScreenshotRectKey)
            } else {
                UserDefaults.standard.removeObject(forKey: lastScreenshotRectKey)
            }
        }
    }

    var screenshotSaveDirectoryURL: URL {
        get {
            if let savedPath = UserDefaults.standard.string(forKey: screenshotSaveFolderKey),
               !savedPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return URL(fileURLWithPath: savedPath, isDirectory: true)
            }
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
        }
        set {
            UserDefaults.standard.set(newValue.path, forKey: screenshotSaveFolderKey)
        }
    }

    /// When true, clicking Save immediately writes into `screenshotSaveDirectoryURL` without popping NSSavePanel every time.
    var screenshotDirectSaveWithoutPanel: Bool {
        get {
            if UserDefaults.standard.object(forKey: screenshotDirectSaveKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: screenshotDirectSaveKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: screenshotDirectSaveKey)
        }
    }

    var displayScreenshotSaveFolderPath: String {
        let path = screenshotSaveDirectoryURL.path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + path.dropFirst(home.count)
        }
        return path
    }

    func openScreenshotSaveFolderInFinder() {
        let url = screenshotSaveDirectoryURL
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    // MARK: - Custom Hotkeys Persistence

    private func loadStoredHotkeyRecords() -> [String: StoredShortcutRecord] {
        guard let data = UserDefaults.standard.data(forKey: customHotkeysKey),
              let decoded = try? JSONDecoder().decode([String: StoredShortcutRecord].self, from: data) else {
            return [:]
        }
        return decoded
    }

    private func saveStoredHotkeyRecords(_ map: [String: StoredShortcutRecord]) {
        if let data = try? JSONEncoder().encode(map) {
            UserDefaults.standard.set(data, forKey: customHotkeysKey)
        }
        NotificationCenter.default.post(name: .snapTranslateHotkeysDidChange, object: nil)
    }

    func hotkey(for action: HotkeyAction) -> ShortcutBinding? {
        let records = loadStoredHotkeyRecords()
        if let entry = records[action.rawValue] {
            return entry.binding
        }
        return action.defaultBinding
    }

    func allActiveHotkeys() -> [HotkeyAction: ShortcutBinding] {
        let records = loadStoredHotkeyRecords()
        var out: [HotkeyAction: ShortcutBinding] = [:]
        for action in HotkeyAction.allCases {
            if let entry = records[action.rawValue] {
                if let b = entry.binding {
                    out[action] = b
                }
            } else {
                out[action] = action.defaultBinding
            }
        }
        return out
    }

    func setHotkey(_ binding: ShortcutBinding?, for action: HotkeyAction) {
        var records = loadStoredHotkeyRecords()
        // If assigning a non-nil shortcut already used by another action, clear it from the conflicting action
        if let binding {
            for other in HotkeyAction.allCases where other != action {
                if hotkey(for: other) == binding {
                    records[other.rawValue] = StoredShortcutRecord(binding: nil)
                }
            }
        }
        records[action.rawValue] = StoredShortcutRecord(binding: binding)
        saveStoredHotkeyRecords(records)
    }

    func resetAllHotkeys() {
        UserDefaults.standard.removeObject(forKey: customHotkeysKey)
        NotificationCenter.default.post(name: .snapTranslateHotkeysDidChange, object: nil)
    }

    func hotkeyDisplay(for action: HotkeyAction) -> String {
        hotkey(for: action)?.displayString ?? "未设置"
    }
}

@MainActor
final class BubbleState: ObservableObject {
    @Published var isVisible: Bool = false
    @Published var isLoading: Bool = false
    @Published var isToast: Bool = false
    @Published var autoReplaceQueued: Bool = false
    @Published var activeMode: BubbleActionMode = .translate
    @Published var sourceText: String = ""
    @Published var translatedText: String = ""
    @Published var errorMessage: String? = nil
    @Published var badgeText: String = ""
    @Published var copiedFeedback: Bool = false
}
