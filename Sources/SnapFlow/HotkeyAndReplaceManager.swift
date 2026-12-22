import AppKit
import Carbon
import Foundation

final class HotkeyAndReplaceManager {
    private let selfEventTag: Int64 = 0x534E4150 // "SNAP"
    private let doubleTapWindow: TimeInterval = 0.42
    private let pureModifierKeyCodes: Set<Int64> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var lastCmdCUptime: TimeInterval = 0

    private var isBubbleVisible: Bool = false
    private var isBubbleToast: Bool = false
    private var bubbleFrame: NSRect = .zero

    private var isClipboardPanelVisible: Bool = false
    private var clipboardPanelFrames: [NSRect] = []
    private var isScreenshotActive: Bool = false
    private var isRecordingShortcut: Bool = false

    private var activeBindings: [HotkeyAction: ShortcutBinding] = AppSettings.shared.allActiveHotkeys()
    private var hotkeysObserver: NSObjectProtocol?

    private var swallowNextRKeyUp: Bool = false
    private var swallowNextEscKeyUp: Bool = false
    private var swallowedCustomKeyCode: Int64?

    var onTriggerTranslate: ((String, NSPoint) -> Void)?
    var onPressR: (() -> Void)?
    var onDismissBubble: (() -> Void)?
    var onToggleClipboardHistory: (() -> Void)?
    var onDismissClipboardHistory: (() -> Void)?
    var onTriggerScreenshot: (() -> Void)?
    var onTriggerScrollScreenshot: (() -> Void)?
    var onTriggerScreenshotOCR: (() -> Void)?
    var onTriggerQuickTranslateOCR: (() -> Void)?
    var onTriggerPinPasteboard: (() -> Void)?
    var onToggleAllPins: (() -> Void)?

    init() {
        hotkeysObserver = NotificationCenter.default.addObserver(
            forName: .snapTranslateHotkeysDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reloadCustomHotkeys()
        }
    }

    deinit {
        if let obs = hotkeysObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func reloadCustomHotkeys() {
        activeBindings = AppSettings.shared.allActiveHotkeys()
    }

    var isRunning: Bool {
        eventTap != nil
    }

    @discardableResult
    func start() -> Bool {
        guard eventTap == nil else { return true }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.rightMouseDown.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, refcon in
                guard let refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let manager = Unmanaged<HotkeyAndReplaceManager>.fromOpaque(refcon).takeUnretainedValue()
                return manager.handleEvent(proxy: proxy, type: type, event: event)
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        return true
    }

    func stop() {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
            eventTap = nil
        }
    }

    func updateBubbleVisibility(visible: Bool, isToast: Bool, frame: NSRect) {
        isBubbleVisible = visible
        isBubbleToast = isToast
        bubbleFrame = frame
        if !visible {
            swallowNextRKeyUp = false
            swallowNextEscKeyUp = false
        }
    }

    func updateClipboardPanelVisibility(visible: Bool, frames: [NSRect]) {
        isClipboardPanelVisible = visible
        clipboardPanelFrames = frames
    }

    func updateScreenshotActive(_ active: Bool) {
        isScreenshotActive = active
    }

    func updateRecordingShortcut(_ recording: Bool) {
        isRecordingShortcut = recording
    }

    func performPasteReplace(text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        Task { @MainActor in
            ClipboardHistoryStore.shared.skipCurrentPasteboardChange()
        }
        postCommandV(delay: 0.03)
    }

    func postCommandV(delay: TimeInterval = 0.05) {
        let tag = self.selfEventTag
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard let source = CGEventSource(stateID: .privateState) else { return }
            guard let vDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
                  let vUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
                return
            }
            vDown.flags = .maskCommand
            vUp.flags = .maskCommand
            vDown.setIntegerValueField(.eventSourceUserData, value: tag)
            vUp.setIntegerValueField(.eventSourceUserData, value: tag)
            vDown.post(tap: .cghidEventTap)
            vUp.post(tap: .cghidEventTap)
        }
    }

    private func handleEvent(
        proxy: CGEventTapProxy,
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        if event.getIntegerValueField(.eventSourceUserData) == selfEventTag {
            return Unmanaged.passUnretained(event)
        }

        if type == .leftMouseDown || type == .rightMouseDown {
            let mouseLoc = NSEvent.mouseLocation
            if isBubbleVisible && !bubbleFrame.contains(mouseLoc) {
                DispatchQueue.main.async { [weak self] in
                    self?.onDismissBubble?()
                }
            }
            if isClipboardPanelVisible && !clipboardPanelFrames.contains(where: { $0.contains(mouseLoc) }) {
                DispatchQueue.main.async { [weak self] in
                    self?.onDismissClipboardHistory?()
                }
            }
            return Unmanaged.passUnretained(event)
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let isAutoRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let relevantModifiers = event.flags.intersection([.maskCommand, .maskShift, .maskControl, .maskAlternate])

        if type == .keyUp {
            if keyCode == Int64(kVK_ANSI_R) && swallowNextRKeyUp {
                swallowNextRKeyUp = false
                return nil
            }
            if keyCode == Int64(kVK_Escape) && swallowNextEscKeyUp {
                swallowNextEscKeyUp = false
                return nil
            }
            if let swallowed = swallowedCustomKeyCode, keyCode == swallowed {
                swallowedCustomKeyCode = nil
                return nil
            }
            return Unmanaged.passUnretained(event)
        }

        guard type == .keyDown else {
            return Unmanaged.passUnretained(event)
        }

        // Pause global hotkeys while user is recording a new shortcut in Settings or inside screenshot overlay
        if isRecordingShortcut || isScreenshotActive {
            return Unmanaged.passUnretained(event)
        }

        // Customizable global shortcut for Clipboard History (works even when clipboard panel is open, to toggle close)
        if let clipBinding = activeBindings[.clipboardHistory],
           clipBinding.matches(keyCode: keyCode, relevantModifiers: relevantModifiers) {
            if !isAutoRepeat {
                swallowedCustomKeyCode = keyCode
                DispatchQueue.main.async { [weak self] in
                    self?.onToggleClipboardHistory?()
                }
            }
            return nil
        }

        // If clipboard panel is open, let its local key monitor handle typing/navigation cleanly
        if isClipboardPanelVisible {
            return Unmanaged.passUnretained(event)
        }

        // Customizable global shortcuts for Screenshot / Scroll / OCR / Translate OCR / Pin
        let screenshotActions: [HotkeyAction] = [
            .areaScreenshot, .scrollScreenshot, .quickOCR, .quickTranslateOCR, .pinPasteboard, .toggleAllPins
        ]
        for action in screenshotActions {
            if let binding = activeBindings[action],
               binding.matches(keyCode: keyCode, relevantModifiers: relevantModifiers) {
                if !isAutoRepeat {
                    swallowedCustomKeyCode = keyCode
                    DispatchQueue.main.async { [weak self] in
                        switch action {
                        case .areaScreenshot: self?.onTriggerScreenshot?()
                        case .scrollScreenshot: self?.onTriggerScrollScreenshot?()
                        case .quickOCR: self?.onTriggerScreenshotOCR?()
                        case .quickTranslateOCR: self?.onTriggerQuickTranslateOCR?()
                        case .pinPasteboard: self?.onTriggerPinPasteboard?()
                        case .toggleAllPins: self?.onToggleAllPins?()
                        case .clipboardHistory: self?.onToggleClipboardHistory?()
                        }
                    }
                }
                return nil
            }
        }

        // Detect Command+C double-tap (Command+C C)
        if keyCode == Int64(kVK_ANSI_C) && relevantModifiers == [.maskCommand] {
            if !isAutoRepeat {
                let now = ProcessInfo.processInfo.systemUptime
                if now - lastCmdCUptime <= doubleTapWindow {
                    lastCmdCUptime = 0
                    let mousePoint = NSEvent.mouseLocation
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
                        guard let self else { return }
                        if let raw = NSPasteboard.general.string(forType: .string) {
                            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !trimmed.isEmpty {
                                self.onTriggerTranslate?(trimmed, mousePoint)
                            }
                        }
                    }
                } else {
                    lastCmdCUptime = now
                    if isBubbleVisible {
                        DispatchQueue.main.async { [weak self] in
                            self?.onDismissBubble?()
                        }
                    }
                }
            }
            return Unmanaged.passUnretained(event)
        }

        // Translation bubble active hotkeys
        if isBubbleVisible && !isBubbleToast {
            let blockingMods = event.flags.intersection([.maskCommand, .maskControl, .maskAlternate])

            if keyCode == Int64(kVK_ANSI_R) && blockingMods.isEmpty {
                if !isAutoRepeat {
                    swallowNextRKeyUp = true
                    DispatchQueue.main.async { [weak self] in
                        self?.onPressR?()
                    }
                }
                return nil
            }

            if keyCode == Int64(kVK_Escape) {
                if !isAutoRepeat {
                    swallowNextEscKeyUp = true
                    DispatchQueue.main.async { [weak self] in
                        self?.onDismissBubble?()
                    }
                }
                return nil
            }

            if !pureModifierKeyCodes.contains(keyCode) {
                DispatchQueue.main.async { [weak self] in
                    self?.onDismissBubble?()
                }
            }
        }

        return Unmanaged.passUnretained(event)
    }
}
