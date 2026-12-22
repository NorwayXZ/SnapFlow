import AppKit
import ApplicationServices
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!
    private let bubbleController = BubblePanelController()
    private let clipboardController = ClipboardHistoryPanelController()
    private let screenshotController = ScreenshotOverlayController()
    private let scrollController = ScrollCaptureController()
    private let ocrPanelController = OCRResultPanelController()
    private let hotkeyManager = HotkeyAndReplaceManager()

    private var currentTranslationTask: Task<Void, Never>?
    private var accessibilityPollTimer: Timer?
    private var didPromptAccessibility = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupStatusItem()
        setupCallbacks()
        ClipboardHistoryStore.shared.startMonitoring()
        DailyArchiveManager.shared.prepareAndBackfillIfFirstTime(
            existingItems: ClipboardHistoryStore.shared.items,
            imagesDirectory: ClipboardHistoryStore.shared.imagesDir
        )
        ClipboardHistoryStore.shared.backfillMissingImageOCR()
        startHotkeysOrPollPermission()
    }

    func applicationWillTerminate(_ notification: Notification) {
        accessibilityPollTimer?.invalidate()
        currentTranslationTask?.cancel()
        screenshotController.cancel()
        scrollController.stop()
        ocrPanelController.hide()
        PinImageManager.shared.closeAllPins()
        ClipboardHistoryStore.shared.stopMonitoring()
        hotkeyManager.stop()
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "SnapFlow")
        appMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 SnapFlow", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let icon = makeMenuBarTemplateIcon()
            button.image = icon
            button.toolTip = "SnapFlow：⌘C C 翻译 · ⌥A 截图 · ⌥O 识字 · ⇧⌘V 剪贴板"
        }

        statusMenu = NSMenu()
        statusMenu.delegate = self
        statusItem.menu = statusMenu
        rebuildMenu()
    }

    private func makeMenuBarTemplateIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setStroke()
            let cornerLen: CGFloat = 4.2
            let inset: CGFloat = 2.0
            let maxV: CGFloat = 16.0

            // 4 viewfinder corner brackets ("Snap")
            let framePath = NSBezierPath()
            framePath.lineWidth = 1.65
            framePath.lineCapStyle = .round
            framePath.lineJoinStyle = .round

            // Top-left
            framePath.move(to: NSPoint(x: inset, y: maxV - cornerLen))
            framePath.line(to: NSPoint(x: inset, y: maxV - 1.2))
            framePath.curve(to: NSPoint(x: inset + 1.2, y: maxV), controlPoint1: NSPoint(x: inset, y: maxV), controlPoint2: NSPoint(x: inset, y: maxV))
            framePath.line(to: NSPoint(x: inset + cornerLen, y: maxV))

            // Top-right
            framePath.move(to: NSPoint(x: maxV - cornerLen, y: maxV))
            framePath.line(to: NSPoint(x: maxV - 1.2, y: maxV))
            framePath.curve(to: NSPoint(x: maxV, y: maxV - 1.2), controlPoint1: NSPoint(x: maxV, y: maxV), controlPoint2: NSPoint(x: maxV, y: maxV))
            framePath.line(to: NSPoint(x: maxV, y: maxV - cornerLen))

            // Bottom-left
            framePath.move(to: NSPoint(x: inset, y: inset + cornerLen))
            framePath.line(to: NSPoint(x: inset, y: inset + 1.2))
            framePath.curve(to: NSPoint(x: inset + 1.2, y: inset), controlPoint1: NSPoint(x: inset, y: inset), controlPoint2: NSPoint(x: inset, y: inset))
            framePath.line(to: NSPoint(x: inset + cornerLen, y: inset))

            // Bottom-right
            framePath.move(to: NSPoint(x: maxV - cornerLen, y: inset))
            framePath.line(to: NSPoint(x: maxV - 1.2, y: inset))
            framePath.curve(to: NSPoint(x: maxV, y: inset + 1.2), controlPoint1: NSPoint(x: maxV, y: inset), controlPoint2: NSPoint(x: maxV, y: inset))
            framePath.line(to: NSPoint(x: maxV, y: inset + cornerLen))
            framePath.stroke()

            // Center S-wave fluid arrow ("Flow")
            let wave = NSBezierPath()
            wave.lineWidth = 1.7
            wave.lineCapStyle = .round
            wave.lineJoinStyle = .round
            wave.move(to: NSPoint(x: 5.2, y: 5.8))
            wave.curve(
                to: NSPoint(x: 12.6, y: 12.2),
                controlPoint1: NSPoint(x: 7.5, y: 10.6),
                controlPoint2: NSPoint(x: 10.6, y: 7.4)
            )
            wave.stroke()

            let arrow = NSBezierPath()
            arrow.lineWidth = 1.65
            arrow.lineCapStyle = .round
            arrow.lineJoinStyle = .round
            arrow.move(to: NSPoint(x: 9.8, y: 12.2))
            arrow.line(to: NSPoint(x: 12.7, y: 12.3))
            arrow.line(to: NSPoint(x: 12.5, y: 9.4))
            arrow.stroke()
            return true
        }
        img.isTemplate = true
        return img
    }

    private func setupCallbacks() {
        bubbleController.onVisibilityChanged = { [weak self] visible, frame in
            guard let self else { return }
            self.hotkeyManager.updateBubbleVisibility(
                visible: visible,
                isToast: self.bubbleController.state.isToast,
                frame: frame
            )
        }

        bubbleController.onRequestReplace = { [weak self] in
            self?.handlePressR()
        }

        bubbleController.onRequestCopy = { [weak self] in
            self?.handleCopyTranslation()
        }

        bubbleController.onRequestSwitchMode = { [weak self] mode in
            self?.handleSwitchBubbleMode(mode)
        }

        clipboardController.onVisibilityChanged = { [weak self] visible, frames in
            self?.hotkeyManager.updateClipboardPanelVisibility(visible: visible, frames: frames)
        }

        clipboardController.onPasteItem = { [weak self] item, previousApp, plainTextOnly in
            self?.handleSelectClipboardItem(item, previousApp: previousApp, plainTextOnly: plainTextOnly)
        }

        clipboardController.onTranslateItem = { [weak self] item, point in
            guard let text = item.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return }
            self?.startTranslation(sourceText: text, near: point)
        }

        clipboardController.onPinImageItem = { [weak self] item in
            guard let img = ClipboardHistoryStore.shared.fullImage(for: item) else {
                self?.bubbleController.showToast("无法读取这张图片")
                return
            }
            PinImageManager.shared.pin(image: img, at: nil)
        }

        clipboardController.onOCRImageItem = { [weak self] item, point in
            guard let img = ClipboardHistoryStore.shared.fullImage(for: item),
                  let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                self?.bubbleController.showToast("无法读取这张图片")
                return
            }
            self?.ocrPanelController.recognizeAndShow(cgImage: cg, near: point, autoTranslate: false)
        }

        clipboardController.onUpscaleImageItem = { [weak self] item in
            guard let img = ClipboardHistoryStore.shared.fullImage(for: item),
                  let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                self?.bubbleController.showToast("无法读取这张图片")
                return
            }
            UpscaleCompareWindowController.shared.show(cgImage: cg, pointSize: img.size)
        }

        clipboardController.onCollageImages = { [weak self] ids, direction in
            guard let collage = ClipboardHistoryStore.shared.buildCollage(itemIDs: ids, direction: direction) else {
                self?.bubbleController.showToast("拼图失败，请至少选择 2 张有效图片")
                return
            }
            ScreenCaptureService.shared.copyToPasteboard(collage.cgImage, pointSize: collage.pointSize)
            ClipboardHistoryStore.shared.checkPasteboard()
            let dirLabel = (direction == .vertical) ? "竖拼长图" : "横拼对比图"
            self?.bubbleController.showToast("\(dirLabel)（\(collage.cgImage.width) × \(collage.cgImage.height)）已复制到剪贴板 ✓")
        }

        screenshotController.onActiveStateChanged = { [weak self] _ in
            self?.syncScreenshotHotkeyState()
        }
        screenshotController.onToast = { [weak self] msg in
            self?.bubbleController.showToast(msg)
        }
        screenshotController.onRequestOCR = { [weak self] cg, pt, autoTranslate in
            self?.ocrPanelController.recognizeAndShow(cgImage: cg, near: pt, autoTranslate: autoTranslate)
        }
        screenshotController.onRequestPin = { image, rect in
            PinImageManager.shared.pin(image: image, at: rect)
        }
        screenshotController.onRequestScrollCapture = { [weak self] screen, rect in
            self?.scrollController.start(on: screen, appKitRect: rect)
        }
        screenshotController.onRequestUpscale = { cg, ptSize in
            UpscaleCompareWindowController.shared.show(cgImage: cg, pointSize: ptSize)
        }

        UpscaleCompareWindowController.shared.onToast = { [weak self] msg in
            self?.bubbleController.showToast(msg)
        }
        UpscaleCompareWindowController.shared.onRequestPin = { image, rect in
            PinImageManager.shared.pin(image: image, at: rect)
        }

        scrollController.onActiveStateChanged = { [weak self] _ in
            self?.syncScreenshotHotkeyState()
        }
        scrollController.onToast = { [weak self] msg in
            self?.bubbleController.showToast(msg)
        }
        scrollController.onRequestPin = { image, rect in
            PinImageManager.shared.pin(image: image, at: rect)
        }
        scrollController.onRequestOCR = { [weak self] cg, pt in
            self?.ocrPanelController.recognizeAndShow(cgImage: cg, near: pt, autoTranslate: false)
        }

        ocrPanelController.onTranslate = { [weak self] text, pt in
            self?.startTranslation(sourceText: text, near: pt)
        }
        ocrPanelController.onToast = { [weak self] msg in
            self?.bubbleController.showToast(msg)
        }

        PinImageManager.shared.onRequestOCR = { [weak self] cg, pt, autoTranslate in
            self?.ocrPanelController.recognizeAndShow(cgImage: cg, near: pt, autoTranslate: autoTranslate)
        }
        PinImageManager.shared.onRequestUpscale = { cg, size in
            UpscaleCompareWindowController.shared.show(cgImage: cg, pointSize: size)
        }
        PinImageManager.shared.onToast = { [weak self] msg in
            self?.bubbleController.showToast(msg)
        }

        hotkeyManager.onTriggerTranslate = { [weak self] text, mousePoint in
            self?.clipboardController.hide()
            self?.startTranslation(sourceText: text, near: mousePoint)
        }

        hotkeyManager.onPressR = { [weak self] in
            self?.handlePressR()
        }

        hotkeyManager.onDismissBubble = { [weak self] in
            self?.dismissBubble()
        }

        hotkeyManager.onToggleClipboardHistory = { [weak self] in
            self?.dismissBubble()
            self?.clipboardController.toggle()
        }

        hotkeyManager.onDismissClipboardHistory = { [weak self] in
            self?.clipboardController.hide(restorePreviousApp: false)
        }

        GeneralSettingsWindowController.shared.onRecordingStateChanged = { [weak self] recording in
            self?.hotkeyManager.updateRecordingShortcut(recording)
        }

        hotkeyManager.onTriggerScreenshot = { [weak self] in
            self?.startScreenshot(mode: .full)
        }

        hotkeyManager.onTriggerScrollScreenshot = { [weak self] in
            self?.startScreenshot(mode: .directScroll)
        }

        hotkeyManager.onTriggerScreenshotOCR = { [weak self] in
            self?.startScreenshot(mode: .quickOCR)
        }

        hotkeyManager.onTriggerQuickTranslateOCR = { [weak self] in
            self?.startScreenshot(mode: .quickTranslate)
        }

        hotkeyManager.onTriggerPinPasteboard = { [weak self] in
            self?.dismissBubble()
            self?.clipboardController.hide(restorePreviousApp: false)
            PinImageManager.shared.pinFromPasteboard()
        }

        hotkeyManager.onToggleAllPins = {
            PinImageManager.shared.toggleHideAllPins()
        }
    }

    private func syncScreenshotHotkeyState() {
        hotkeyManager.updateScreenshotActive(screenshotController.isActive || scrollController.isActive)
    }

    private func startScreenshot(mode: ScreenshotEntryMode) {
        dismissBubble()
        clipboardController.hide(restorePreviousApp: false)
        ocrPanelController.hide()
        scrollController.stop()
        screenshotController.beginCapture(mode: mode)
    }

    private func startHotkeysOrPollPermission() {
        if AXIsProcessTrusted() {
            let started = hotkeyManager.start()
            updateIconTint(ready: started)
            if !started {
                startAccessibilityPolling()
            }
            return
        }

        updateIconTint(ready: false)
        if !didPromptAccessibility {
            didPromptAccessibility = true
            let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(opts)
        }
        startAccessibilityPolling()
    }

    private func startAccessibilityPolling() {
        accessibilityPollTimer?.invalidate()
        accessibilityPollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if AXIsProcessTrusted() {
                    if self.hotkeyManager.start() {
                        self.accessibilityPollTimer?.invalidate()
                        self.accessibilityPollTimer = nil
                        self.updateIconTint(ready: true)
                        self.bubbleController.showToast("SnapFlow 已就绪！⌘C C 翻译 · ⌥A 截图 · ⇧⌘V 剪贴板")
                    }
                }
            }
        }
    }

    private func updateIconTint(ready: Bool) {
        statusItem.button?.alphaValue = ready ? 1.0 : 0.45
    }

    private func startTranslation(sourceText: String, near point: NSPoint) {
        currentTranslationTask?.cancel()
        bubbleController.showLoading(sourceText: sourceText, near: point, mode: .translate)
        runBubbleTask(sourceText: sourceText, mode: .translate)
    }

    private func handleSwitchBubbleMode(_ mode: BubbleActionMode) {
        let source = bubbleController.state.sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !source.isEmpty else { return }
        if bubbleController.state.activeMode == mode && !bubbleController.state.isLoading && bubbleController.state.errorMessage == nil {
            return
        }
        currentTranslationTask?.cancel()
        bubbleController.switchToLoading(mode: mode)
        runBubbleTask(sourceText: source, mode: mode)
    }

    private func runBubbleTask(sourceText: String, mode: BubbleActionMode) {
        let engineChoice = AppSettings.shared.engineChoice
        let direction = AppSettings.shared.direction

        currentTranslationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result: TranslationResult
                switch mode {
                case .translate:
                    result = try await TranslationService.shared.translate(
                        text: sourceText,
                        engineChoice: engineChoice,
                        direction: direction
                    )
                case .rewrite(let style):
                    result = try await TranslationService.shared.rewrite(
                        text: sourceText,
                        style: style,
                        engineChoice: engineChoice
                    )
                }
                guard !Task.isCancelled, self.bubbleController.state.isVisible else { return }

                if self.bubbleController.state.autoReplaceQueued {
                    self.bubbleController.hide()
                    self.hotkeyManager.performPasteReplace(text: result.translatedText)
                } else {
                    self.bubbleController.showResult(result)
                }
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.bubbleController.state.isVisible else { return }
                self.bubbleController.showError(error.localizedDescription)
            }
        }
    }

    private func handlePressR() {
        guard bubbleController.state.isVisible, !bubbleController.state.isToast else { return }

        if bubbleController.state.isLoading {
            bubbleController.markAutoReplaceQueued()
            return
        }

        let translated = bubbleController.state.translatedText
        guard !translated.isEmpty else { return }

        bubbleController.hide()
        hotkeyManager.performPasteReplace(text: translated)
    }

    private func handleCopyTranslation() {
        let translated = bubbleController.state.translatedText
        guard !translated.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(translated, forType: .string)
        bubbleController.showCopiedFeedbackAndDismissSoon()
    }

    private func handleSelectClipboardItem(_ item: ClipboardItem, previousApp: NSRunningApplication?, plainTextOnly: Bool) {
        guard ClipboardHistoryStore.shared.restoreToPasteboard(item, plainTextOnly: plainTextOnly) else {
            bubbleController.showToast("无法读取这条剪贴板记录")
            return
        }

        if AppSettings.shared.clipboardAutoPaste {
            if let app = previousApp, NSWorkspace.shared.frontmostApplication != app {
                app.activate(options: [])
            }
            hotkeyManager.postCommandV(delay: 0.08)
        } else {
            bubbleController.showToast(plainTextOnly ? "已复制纯净纯文本 ✓" : "已复制到剪贴板 ✓")
        }
    }

    private func dismissBubble() {
        currentTranslationTask?.cancel()
        currentTranslationTask = nil
        bubbleController.hide()
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        rebuildMenu()
    }

    private func rebuildMenu() {
        statusMenu.removeAllItems()

        let areaHK = AppSettings.shared.hotkeyDisplay(for: .areaScreenshot)
        let scrollHK = AppSettings.shared.hotkeyDisplay(for: .scrollScreenshot)
        let ocrHK = AppSettings.shared.hotkeyDisplay(for: .quickOCR)
        let transOcrHK = AppSettings.shared.hotkeyDisplay(for: .quickTranslateOCR)
        let pinHK = AppSettings.shared.hotkeyDisplay(for: .pinPasteboard)
        let togglePinsHK = AppSettings.shared.hotkeyDisplay(for: .toggleAllPins)
        let clipHK = AppSettings.shared.hotkeyDisplay(for: .clipboardHistory)

        let trusted = AXIsProcessTrusted() && hotkeyManager.isRunning
        if trusted {
            let readyItem = NSMenuItem(title: "● 已就绪：⌘C C 翻译 · \(areaHK) 截图 · \(clipHK) 剪贴板", action: nil, keyEquivalent: "")
            readyItem.isEnabled = false
            statusMenu.addItem(readyItem)
        } else {
            let permItem = NSMenuItem(
                title: "⚠️ 点击开启「辅助功能」权限…",
                action: #selector(openAccessibilitySettings),
                keyEquivalent: ""
            )
            permItem.target = self
            statusMenu.addItem(permItem)
        }

        if !ScreenCaptureService.shared.hasScreenCapturePermission() {
            let capPermItem = NSMenuItem(
                title: "⚠️ 点击开启「录屏权限」（截图 / OCR 必需）…",
                action: #selector(openScreenCaptureSettings),
                keyEquivalent: ""
            )
            capPermItem.target = self
            statusMenu.addItem(capPermItem)
        }

        statusMenu.addItem(.separator())

        let captureHeader = NSMenuItem(title: "截图与贴图", action: nil, keyEquivalent: "")
        captureHeader.isEnabled = false
        statusMenu.addItem(captureHeader)

        let areaShotItem = NSMenuItem(
            title: "区域 / 窗口截图（\(areaHK)）",
            action: #selector(menuStartAreaScreenshot),
            keyEquivalent: ""
        )
        areaShotItem.target = self
        statusMenu.addItem(areaShotItem)

        let scrollShotItem = NSMenuItem(
            title: "滚动长截图（\(scrollHK)）",
            action: #selector(menuStartScrollScreenshot),
            keyEquivalent: ""
        )
        scrollShotItem.target = self
        statusMenu.addItem(scrollShotItem)

        let ocrShotItem = NSMenuItem(
            title: "截屏识字 / 扫二维码（\(ocrHK)）",
            action: #selector(menuStartQuickOCR),
            keyEquivalent: ""
        )
        ocrShotItem.target = self
        statusMenu.addItem(ocrShotItem)

        let transShotItem = NSMenuItem(
            title: "截屏识字并直接翻译（\(transOcrHK)）",
            action: #selector(menuStartQuickTranslateOCR),
            keyEquivalent: ""
        )
        transShotItem.target = self
        statusMenu.addItem(transShotItem)

        let pinClipItem = NSMenuItem(
            title: "将剪贴板图片贴到桌面（\(pinHK)）",
            action: #selector(menuPinFromPasteboard),
            keyEquivalent: ""
        )
        pinClipItem.target = self
        statusMenu.addItem(pinClipItem)

        let upscaleClipItem = NSMenuItem(
            title: "AI 糊图变高清（修复剪贴板图片）…",
            action: #selector(menuUpscaleClipboardImage),
            keyEquivalent: ""
        )
        upscaleClipItem.target = self
        statusMenu.addItem(upscaleClipItem)

        let pinCount = PinImageManager.shared.pinCount
        if pinCount > 0 {
            let togglePinsItem = NSMenuItem(
                title: PinImageManager.shared.pinsHidden ? "恢复显示全部贴图（\(togglePinsHK)）" : "隐藏全部贴图（\(togglePinsHK)）",
                action: #selector(menuToggleAllPins),
                keyEquivalent: ""
            )
            togglePinsItem.target = self
            statusMenu.addItem(togglePinsItem)

            let closePinsItem = NSMenuItem(
                title: "关闭全部桌面贴图（共 \(pinCount) 张）",
                action: #selector(menuCloseAllPins),
                keyEquivalent: ""
            )
            closePinsItem.target = self
            statusMenu.addItem(closePinsItem)
        }

        let openShotFolderItem = NSMenuItem(
            title: "打开截图保存文件夹（\(AppSettings.shared.screenshotSaveDirectoryURL.lastPathComponent)）…",
            action: #selector(menuOpenScreenshotSaveFolder),
            keyEquivalent: ""
        )
        openShotFolderItem.target = self
        statusMenu.addItem(openShotFolderItem)

        let generalSettingsItem = NSMenuItem(
            title: "自定义快捷键与保存文件夹…",
            action: #selector(menuOpenGeneralSettings),
            keyEquivalent: ""
        )
        generalSettingsItem.target = self
        statusMenu.addItem(generalSettingsItem)

        statusMenu.addItem(.separator())

        let historyCount = ClipboardHistoryStore.shared.items.count
        let historyItem = NSMenuItem(
            title: "剪贴板历史（\(clipHK) · 共 \(historyCount) 条）",
            action: #selector(openClipboardHistory),
            keyEquivalent: ""
        )
        historyItem.target = self
        statusMenu.addItem(historyItem)

        let clipboardItem = NSMenuItem(
            title: "翻译当前剪贴板文字",
            action: #selector(translateClipboardNow),
            keyEquivalent: ""
        )
        clipboardItem.target = self
        statusMenu.addItem(clipboardItem)

        statusMenu.addItem(.separator())

        let engineHeader = NSMenuItem(title: "翻译引擎", action: nil, keyEquivalent: "")
        engineHeader.isEnabled = false
        statusMenu.addItem(engineHeader)

        let currentChoice = AppSettings.shared.engineChoice

        let googleItem = NSMenuItem(title: "谷歌极速翻译（免费）", action: #selector(selectEngine(_:)), keyEquivalent: "")
        googleItem.target = self
        googleItem.representedObject = ActiveEngineChoice.googleBuiltin.rawID
        googleItem.state = (currentChoice == .googleBuiltin) ? .on : .off
        statusMenu.addItem(googleItem)

        for provider in CustomProviderStore.shared.providers {
            let title = "\(provider.displayName) · \(provider.model)"
            let item = NSMenuItem(title: title, action: #selector(selectEngine(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = ActiveEngineChoice.custom(provider.id).rawID
            item.state = (currentChoice == .custom(provider.id)) ? .on : .off
            statusMenu.addItem(item)
        }

        let manageCustomItem = NSMenuItem(
            title: "添加 / 管理自定义模型…",
            action: #selector(openCustomProvidersWindow),
            keyEquivalent: ","
        )
        manageCustomItem.target = self
        statusMenu.addItem(manageCustomItem)

        statusMenu.addItem(.separator())

        let directionParent = NSMenuItem(title: "翻译方向：\(AppSettings.shared.direction.menuTitle)", action: nil, keyEquivalent: "")
        let directionSubmenu = NSMenu()
        let currentDirection = AppSettings.shared.direction
        for dir in TranslationDirection.allCases {
            let item = NSMenuItem(title: dir.menuTitle, action: #selector(selectDirection(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = dir.rawValue
            item.state = (dir == currentDirection) ? .on : .off
            directionSubmenu.addItem(item)
        }
        directionParent.submenu = directionSubmenu
        statusMenu.addItem(directionParent)

        let glassParent = NSMenuItem(title: "窗口玻璃质感", action: nil, keyEquivalent: "")
        let glassSubmenu = NSMenu()
        let currentGlass = AppSettings.shared.glassMode
        for mode in GlassAppearanceMode.allCases {
            let item = NSMenuItem(title: mode.menuTitle, action: #selector(selectGlassMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mode.rawValue
            item.state = (mode == currentGlass) ? .on : .off
            glassSubmenu.addItem(item)
        }
        glassParent.submenu = glassSubmenu
        statusMenu.addItem(glassParent)

        statusMenu.addItem(.separator())

        let openArchiveItem = NSMenuItem(
            title: "打开每日归档文件夹…",
            action: #selector(openDailyArchiveFolder),
            keyEquivalent: ""
        )
        openArchiveItem.target = self
        statusMenu.addItem(openArchiveItem)

        let archiveSettingsTitle = AppSettings.shared.dailyArchiveEnabled
            ? "每日归档设置（\(AppSettings.shared.archiveRetention.menuTitle)）"
            : "每日归档设置（已暂停）"
        let archiveParent = NSMenuItem(title: archiveSettingsTitle, action: nil, keyEquivalent: "")
        let archiveSubmenu = NSMenu()

        let archiveToggle = NSMenuItem(
            title: "开启每日自动归档（文字 + 图片）",
            action: #selector(toggleDailyArchive),
            keyEquivalent: ""
        )
        archiveToggle.target = self
        archiveToggle.state = AppSettings.shared.dailyArchiveEnabled ? .on : .off
        archiveSubmenu.addItem(archiveToggle)
        archiveSubmenu.addItem(.separator())

        let currentRetention = AppSettings.shared.archiveRetention
        for ret in ArchiveRetention.allCases {
            let item = NSMenuItem(title: ret.menuTitle, action: #selector(selectArchiveRetention(_:)), keyEquivalent: "")
            item.target = self
            item.tag = ret.rawValue
            item.state = (ret == currentRetention) ? .on : .off
            archiveSubmenu.addItem(item)
        }
        archiveParent.submenu = archiveSubmenu
        statusMenu.addItem(archiveParent)

        let autoPasteItem = NSMenuItem(
            title: "选剪贴板历史后自动粘贴",
            action: #selector(toggleClipboardAutoPaste),
            keyEquivalent: ""
        )
        autoPasteItem.target = self
        autoPasteItem.state = AppSettings.shared.clipboardAutoPaste ? .on : .off
        statusMenu.addItem(autoPasteItem)

        let clearHistoryItem = NSMenuItem(
            title: "清空普通剪贴板历史（保留置顶与星标）",
            action: #selector(clearUnpinnedHistory),
            keyEquivalent: ""
        )
        clearHistoryItem.target = self
        clearHistoryItem.isEnabled = ClipboardHistoryStore.shared.items.contains(where: { !$0.isProtected })
        statusMenu.addItem(clearHistoryItem)

        let loginItem = NSMenuItem(
            title: "开机自动启动",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        loginItem.target = self
        loginItem.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        statusMenu.addItem(loginItem)

        statusMenu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 SnapFlow", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        statusMenu.addItem(quitItem)
    }

    // MARK: - Menu Actions

    @objc private func openAccessibilitySettings() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        startAccessibilityPolling()
    }

    @objc private func openScreenCaptureSettings() {
        _ = ScreenCaptureService.shared.requestScreenCapturePermission()
        ScreenCaptureService.shared.openScreenCaptureSettings()
    }

    @objc private func menuStartAreaScreenshot() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.startScreenshot(mode: .full)
        }
    }

    @objc private func menuStartScrollScreenshot() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.startScreenshot(mode: .directScroll)
        }
    }

    @objc private func menuStartQuickOCR() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.startScreenshot(mode: .quickOCR)
        }
    }

    @objc private func menuStartQuickTranslateOCR() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.startScreenshot(mode: .quickTranslate)
        }
    }

    @objc private func menuPinFromPasteboard() {
        PinImageManager.shared.pinFromPasteboard()
    }

    @objc private func menuUpscaleClipboardImage() {
        let pb = NSPasteboard.general
        let types: [NSPasteboard.PasteboardType] = [.png, NSPasteboard.PasteboardType("public.jpeg"), .tiff]
        for t in types {
            if let data = pb.data(forType: t),
               let img = NSImage(data: data),
               let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                UpscaleCompareWindowController.shared.show(cgImage: cg, pointSize: img.size)
                return
            }
        }
        if let latest = ClipboardHistoryStore.shared.sortedItems.first(where: { $0.kind == .image }),
           let img = ClipboardHistoryStore.shared.fullImage(for: latest),
           let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            UpscaleCompareWindowController.shared.show(cgImage: cg, pointSize: img.size)
            return
        }
        bubbleController.showToast("剪贴板里当前没有图片可修复")
    }

    @objc private func menuToggleAllPins() {
        PinImageManager.shared.toggleHideAllPins()
    }

    @objc private func menuCloseAllPins() {
        PinImageManager.shared.closeAllPins()
    }

    @objc private func menuOpenScreenshotSaveFolder() {
        AppSettings.shared.openScreenshotSaveFolderInFinder()
    }

    @objc private func menuOpenGeneralSettings() {
        GeneralSettingsWindowController.shared.showWindow()
    }

    @objc private func openClipboardHistory() {
        dismissBubble()
        clipboardController.show()
    }

    @objc private func translateClipboardNow() {
        let raw = NSPasteboard.general.string(forType: .string) ?? ""
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            bubbleController.showToast("剪贴板里现在没有文字")
            return
        }
        startTranslation(sourceText: trimmed, near: NSEvent.mouseLocation)
    }

    @objc private func selectEngine(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String {
            AppSettings.shared.engineChoice = ActiveEngineChoice(rawID: raw)
        }
    }

    @objc private func openCustomProvidersWindow() {
        ProviderSettingsWindowController.shared.showWindow()
    }

    @objc private func selectDirection(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let dir = TranslationDirection(rawValue: raw) {
            AppSettings.shared.direction = dir
        }
    }

    @objc private func selectGlassMode(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let mode = GlassAppearanceMode(rawValue: raw) {
            AppSettings.shared.glassMode = mode
            bubbleController.refreshGlassAppearance()
            clipboardController.refreshGlassAppearance()
            ocrPanelController.refreshGlassAppearance()
        }
    }

    @objc private func openDailyArchiveFolder() {
        DailyArchiveManager.shared.openInFinder()
    }

    @objc private func toggleDailyArchive() {
        AppSettings.shared.dailyArchiveEnabled.toggle()
        let msg = AppSettings.shared.dailyArchiveEnabled ? "已恢复每日自动归档" : "已暂停每日归档（不会写入文件夹）"
        bubbleController.showToast(msg)
    }

    @objc private func selectArchiveRetention(_ sender: NSMenuItem) {
        if let ret = ArchiveRetention(rawValue: sender.tag) {
            AppSettings.shared.archiveRetention = ret
            DailyArchiveManager.shared.cleanupExpiredArchivesAsync()
        }
    }

    @objc private func toggleClipboardAutoPaste() {
        AppSettings.shared.clipboardAutoPaste.toggle()
        clipboardController.viewModel.autoPasteEnabled = AppSettings.shared.clipboardAutoPaste
    }

    @objc private func clearUnpinnedHistory() {
        ClipboardHistoryStore.shared.clearUnpinned()
        bubbleController.showToast("已清空普通历史（置顶和星标已保留）")
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            bubbleController.showToast("开机自启切换失败：\(error.localizedDescription)")
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}
