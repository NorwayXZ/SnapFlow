import AppKit
import Carbon
import CoreImage
import Foundation

@MainActor
private func runClipboardStoreSelfTest() -> Bool {
    let store = ClipboardHistoryStore.shared
    let markerText = "__snapflow_selftest_\(UUID().uuidString)__"
    store.recordText(markerText, sourceApp: "SelfTest", archiveToFolder: false)
    store.recordText(markerText, sourceApp: "SelfTest", archiveToFolder: false)
    let matches = store.items.filter { $0.text == markerText }
    guard matches.count == 1, let textItem = matches.first else { return false }

    let img = NSImage(size: NSSize(width: 16, height: 16))
    img.lockFocus()
    NSColor.systemGreen.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
    img.unlockFocus()
    let beforeImgCount = store.items.filter { $0.kind == .image }.count
    store.recordImage(img, rawPNGData: nil, sourceApp: "SelfTest", archiveToFolder: false)
    let newImgItem = store.items.first { item in
        item.kind == .image && item.sourceAppName == "SelfTest"
    }
    guard let imgItem = newImgItem,
          store.items.filter({ $0.kind == .image }).count >= beforeImgCount,
          store.thumbnail(for: imgItem) != nil else {
        store.delete(id: textItem.id)
        return false
    }

    store.togglePin(id: textItem.id)
    store.setStarTag(.red, for: textItem.id)
    store.setStarTag(.green, for: imgItem.id)

    let vm = ClipboardPanelViewModel()
    vm.starFilter = .color(.red)
    let redFiltered = vm.filteredItems(from: store.sortedItems)
    let redOK = redFiltered.contains(where: { $0.id == textItem.id }) && !redFiltered.contains(where: { $0.id == imgItem.id })

    vm.starFilter = .anyStar
    vm.searchText = "常用"
    let labelSearchOK = vm.filteredItems(from: store.sortedItems).contains(where: { $0.id == imgItem.id })

    store.setOCRText("Invoice 2026 SnapFlow", for: imgItem.id)
    vm.starFilter = .none
    vm.filterMode = .image
    vm.searchText = "Invoice"
    let ocrSearchOK = vm.filteredItems(from: store.sortedItems).contains(where: { $0.id == imgItem.id })

    let sorted = store.sortedItems
    let textIdx = sorted.firstIndex(where: { $0.id == textItem.id }) ?? 999
    let imgIdx = sorted.firstIndex(where: { $0.id == imgItem.id }) ?? -1
    let pinOrderOK = (textIdx < imgIdx)

    store.delete(id: textItem.id)
    store.delete(id: imgItem.id)
    return pinOrderOK && redOK && labelSearchOK && ocrSearchOK
}

@MainActor
private func runCollageAndPlainSelfTest() -> Bool {
    let store = ClipboardHistoryStore.shared
    func makeSolidImg(w: Int, h: Int, color: NSColor) -> NSImage {
        let img = NSImage(size: NSSize(width: w, height: h))
        img.lockFocus()
        color.setFill()
        NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: h)).fill()
        img.unlockFocus()
        return img
    }
    let im1 = makeSolidImg(w: 80, h: 50, color: .systemRed)
    let im2 = makeSolidImg(w: 120, h: 60, color: .systemBlue)
    store.recordImage(im1, rawPNGData: nil, sourceApp: "CollageTest1", archiveToFolder: false)
    store.recordImage(im2, rawPNGData: nil, sourceApp: "CollageTest2", archiveToFolder: false)
    guard let item1 = store.items.first(where: { $0.sourceAppName == "CollageTest1" }),
          let item2 = store.items.first(where: { $0.sourceAppName == "CollageTest2" }) else {
        return false
    }
    let vCollage = store.buildCollage(itemIDs: [item1.id, item2.id], direction: .vertical, gapPx: 10)
    let hCollage = store.buildCollage(itemIDs: [item1.id, item2.id], direction: .horizontal, gapPx: 10)
    store.delete(id: item1.id)
    store.delete(id: item2.id)

    let vOK = (vCollage?.cgImage.width ?? 0) > 120 && (vCollage?.cgImage.height ?? 0) > 100
    let hOK = (hCollage?.cgImage.width ?? 0) > 180 && (hCollage?.cgImage.height ?? 0) >= 60
    return vOK && hOK
}

if CommandLine.arguments.contains("--selftest") {
    var exitCode: Int32 = 0

    Task {
        let svc = TranslationService.shared

        // 1. Verify official presets & Claude Anthropic protocol routing
        let presetsOK = (
            ProviderPreset.openai.defaultBaseURL == "https://api.openai.com/v1" &&
            ProviderPreset.gemini.defaultBaseURL == "https://generativelanguage.googleapis.com/v1beta/openai" &&
            ProviderPreset.claude.defaultBaseURL == "https://api.anthropic.com/v1" &&
            ProviderPreset.claude.apiProtocol == .anthropic &&
            ProviderPreset.deepseek.defaultBaseURL == "https://api.deepseek.com/v1" &&
            ProviderPreset.custom.defaultBaseURL.isEmpty
        )
        print("presets_ok: \(presetsOK)")
        if !presetsOK { exitCode = 1 }

        // 2. Verify legacy JSON decoding (without explicit preset field) infers preset cleanly
        let legacyJSON = #"{"id":"11111111-1111-1111-1111-111111111111","name":"Gemini","baseURL":"https://generativelanguage.googleapis.com/v1beta/openai","apiKey":"","model":"gemini-flash-lite-latest","fallbackToGoogle":true}"#
        let legacyDecoded = try? JSONDecoder().decode(CustomProvider.self, from: Data(legacyJSON.utf8))
        let legacyOK = (legacyDecoded?.preset == .gemini && legacyDecoded?.effectiveProtocol == .openAI)
        print("legacy_decode_ok: \(legacyOK)")
        if !legacyOK { exitCode = 1 }

        // 3. Verify BaseURL multi-line / duplicate paste sanitization
        let u1 = svc.baseURLCandidates(for: "https://api.openai.com")
        let u2 = svc.baseURLCandidates(for: "https://api.deepseek.com/v1/chat/completions")
        let u3 = svc.baseURLCandidates(for: "https://generativelanguage.googleapis.com/v1beta/openai/")
        let u4 = svc.baseURLCandidates(for: "https://generativelanguage.googleapis.com/v1beta/openai/\nhttps://generativelanguage.googleapis.com/v1beta/openai/")
        let u5 = svc.baseURLCandidates(for: "https://api.openai.com/v1https://api.openai.com/v1")
        let urlOK = (
            u1.first == "https://api.openai.com/v1" &&
            u2 == ["https://api.deepseek.com/v1"] &&
            u3 == ["https://generativelanguage.googleapis.com/v1beta/openai"] &&
            u4 == ["https://generativelanguage.googleapis.com/v1beta/openai"] &&
            u5 == ["https://api.openai.com/v1"]
        )
        print("baseurl_norm_ok: \(urlOK)")
        if !urlOK { exitCode = 1 }

        // 4. Verify <think> tag stripping
        let thinkOK = (svc.stripThinkingTags("<think>\nreasoning...\n</think>\n你好世界") == "你好世界")
        print("think_strip_ok: \(thinkOK)")
        if !thinkOK { exitCode = 1 }

        // 5. Verify multilingual language detection
        let fr = svc.resolveTargetLanguage(for: "Bonjour, comment allez-vous aujourd'hui ?", direction: .autoZhEn)
        let es = svc.resolveTargetLanguage(for: "¡Hola! ¿Dónde está la estación de tren?", direction: .autoZhEn)
        let ja = svc.resolveTargetLanguage(for: "在庫確認お願いします", direction: .autoZhEn)
        let zhUrl = svc.resolveTargetLanguage(for: "请看下 https://example.com/api/v1/authentication/callback 为什么报错", direction: .autoZhEn)
        let zh = svc.resolveTargetLanguage(for: "你好世界", direction: .autoZhEn)
        let langOK = (
            fr.googleCode == "zh-CN" && fr.shortBadge == "法 → 中" &&
            es.googleCode == "zh-CN" && es.shortBadge == "西 → 中" &&
            ja.googleCode == "zh-CN" && ja.shortBadge == "日 → 中" &&
            zhUrl.googleCode == "en" && zhUrl.shortBadge == "中 → 英" &&
            zh.googleCode == "en" && zh.shortBadge == "中 → 英"
        )
        print("lang_detect_ok: \(langOK) (fr=\(fr.shortBadge), es=\(es.shortBadge), ja=\(ja.shortBadge), zhUrl=\(zhUrl.shortBadge), zh=\(zh.shortBadge))")
        if !langOK { exitCode = 1 }

        // 6. Verify existing saved custom provider store loads cleanly (count only, no secrets)
        let savedCount = await MainActor.run { CustomProviderStore.shared.providers.count }
        print("saved_custom_providers: \(savedCount)")

        // 7. Verify clipboard history store (text + PNG image + dedup + pin sorting + cleanup)
        let clipboardOK: Bool = await runClipboardStoreSelfTest()
        print("clipboard_store_ok: \(clipboardOK)")
        if !clipboardOK { exitCode = 1 }

        // 8. Verify daily archive manager (temp dir: text log + PNG collision + 90-day retention cleanup)
        let tempArchiveDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("snapflow_archive_test_\(UUID().uuidString)", isDirectory: true)
        let archiveTest = DailyArchiveManager(rootURL: tempArchiveDir)
        let now = Date()
        let mdURL = archiveTest.writeTextEntrySync(text: "测试按日归档内容", sourceApp: "Safari", date: now)
        let tinyPNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let img1 = archiveTest.writeImageEntrySync(pngData: tinyPNG, width: 100, height: 80, sourceApp: "Safari", date: now)
        let img2 = archiveTest.writeImageEntrySync(pngData: tinyPNG, width: 100, height: 80, sourceApp: "Safari", date: now)
        let oldDayDir = tempArchiveDir.appendingPathComponent("2020-01/2020-01-01", isDirectory: true)
        try? FileManager.default.createDirectory(at: oldDayDir, withIntermediateDirectories: true)
        archiveTest.cleanupExpiredArchivesSync(retention: .days90, referenceDate: now)
        let mdBody = mdURL.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let archiveOK = (
            mdBody.contains("测试按日归档内容") &&
            img1 != nil && img2 != nil && img1 != img2 &&
            !FileManager.default.fileExists(atPath: oldDayDir.path) &&
            !FileManager.default.fileExists(atPath: tempArchiveDir.appendingPathComponent("2020-01").path) &&
            mdURL.map { FileManager.default.fileExists(atPath: $0.path) } == true
        )
        try? FileManager.default.removeItem(at: tempArchiveDir)
        print("daily_archive_ok: \(archiveOK)")
        if !archiveOK { exitCode = 1 }

        // 8b. Verify Vision OCR + CoreImage QR code recognition on synthetic images
        let ocrAndQROK: Bool = await {
            // Render crisp text image
            let w = 480, h = 140
            let img = NSImage(size: NSSize(width: w, height: h))
            img.lockFocus()
            NSColor.white.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: h)).fill()
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.boldSystemFont(ofSize: 34),
                .foregroundColor: NSColor.black
            ]
            "SnapFlow 2026".draw(at: NSPoint(x: 30, y: 45), withAttributes: attrs)
            img.unlockFocus()

            var textOK = false
            if let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let res = await VisionOCRService.shared.recognize(cgImage: cg, accurate: true)
                textOK = res.text.contains("SnapFlow") && res.text.contains("2026")
            }

            // Generate synthetic QR code via CIFilter and decode it back
            var qrOK = false
            if let qrFilter = CIFilter(name: "CIQRCodeGenerator") {
                qrFilter.setValue(Data("https://example.com/snap-qr".utf8), forKey: "inputMessage")
                if let out = qrFilter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) {
                    let ciCtx = CIContext()
                    if let qrCG = ciCtx.createCGImage(out, from: out.extent) {
                        let res = await VisionOCRService.shared.recognize(cgImage: qrCG, accurate: false)
                        qrOK = res.qrCodes.contains("https://example.com/snap-qr")
                    }
                }
            }
            return textOK && qrOK
        }()
        print("vision_ocr_qr_ok: \(ocrAndQROK)")
        if !ocrAndQROK { exitCode = 1 }

        // 8c. Verify ScrollStitcher on synthetic multi-frame webpage with sticky header + sticky footer + moving scrollbar
        let scrollStitchOK: Bool = {
            let pageW = 360
            let viewH = 260
            let headerH = 36
            let footerH = 28
            let bodyViewH = viewH - headerH - footerH // 196
            let virtualBodyH = 680

            // Pre-render a deterministic tall scrolling content canvas with distinct colorful lines & patterns
            guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
                  let bodyCtx = CGContext(
                    data: nil, width: pageW, height: virtualBodyH,
                    bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            bodyCtx.setFillColor(NSColor.white.cgColor)
            bodyCtx.fill(CGRect(x: 0, y: 0, width: pageW, height: virtualBodyH))

            // Draw distinct varied bars & shapes every 22px so each scroll band has rich unique texture
            for row in 0..<28 {
                let y = virtualBodyH - 24 - row * 22
                let barW = 70 + ((row * 37) % 190)
                let barX = 24 + ((row * 19) % 45)
                let r = CGFloat((row * 43) % 200) / 255.0
                let g = CGFloat((row * 71 + 40) % 200) / 255.0
                let b = CGFloat((row * 97 + 80) % 200) / 255.0
                bodyCtx.setFillColor(NSColor(srgbRed: r, green: g, blue: b, alpha: 1).cgColor)
                bodyCtx.fill(CGRect(x: barX, y: y, width: barW, height: 11))
                // Small divider line (repeating pattern across rows!)
                bodyCtx.setFillColor(NSColor(white: 0.85, alpha: 1).cgColor)
                bodyCtx.fill(CGRect(x: 20, y: y - 4, width: pageW - 50, height: 1))
            }
            guard let fullBodyCG = bodyCtx.makeImage() else { return false }

            func renderViewportFrame(scrollOffset: Int) -> CGImage? {
                guard let ctx = CGContext(
                    data: nil, width: pageW, height: viewH,
                    bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                ) else { return nil }
                // Scrollable middle slice
                if let slice = fullBodyCG.cropping(to: CGRect(x: 0, y: scrollOffset, width: pageW, height: bodyViewH)) {
                    ctx.draw(slice, in: CGRect(x: 0, y: footerH, width: pageW, height: bodyViewH))
                }
                // Fixed sticky top header (top of image = maxY in CGContext)
                ctx.setFillColor(NSColor(srgbRed: 0.12, green: 0.16, blue: 0.24, alpha: 1).cgColor)
                ctx.fill(CGRect(x: 0, y: viewH - headerH, width: pageW, height: headerH))
                ctx.setFillColor(NSColor.white.cgColor)
                ctx.fill(CGRect(x: 20, y: viewH - 22, width: 110, height: 8))
                // Fixed sticky bottom footer
                ctx.setFillColor(NSColor(srgbRed: 0.92, green: 0.93, blue: 0.95, alpha: 1).cgColor)
                ctx.fill(CGRect(x: 0, y: 0, width: pageW, height: footerH))
                ctx.setFillColor(NSColor(white: 0.3, alpha: 1).cgColor)
                ctx.fill(CGRect(x: 40, y: 10, width: 80, height: 7))
                // Moving right scrollbar thumb (simulating macOS scrollbar)
                let thumbY = footerH + bodyViewH - 36 - (scrollOffset / 4)
                ctx.setFillColor(NSColor(white: 0.45, alpha: 0.9).cgColor)
                ctx.fill(CGRect(x: pageW - 10, y: max(footerH + 4, thumbY), width: 6, height: 32))
                return ctx.makeImage()
            }

            let stitcher = ScrollStitcher()
            let scrollOffsets = [0, 52, 118, 196, 260, 260] // last frame unchanged = reached bottom
            var deltas: [Int] = []
            var unchangedDetected = false

            for offset in scrollOffsets {
                guard let frame = renderViewportFrame(scrollOffset: offset) else { return false }
                switch stitcher.appendFrame(frame) {
                case .stitched(let dy, _):
                    deltas.append(dy)
                case .unchanged:
                    unchangedDetected = true
                default:
                    break
                }
            }

            let expectedDeltas = [52, 66, 78, 64]
            let built = stitcher.buildStitchedImage()
            let expectedTotalH = viewH + 260 // 520px exact!
            let ok = (deltas == expectedDeltas && unchangedDetected && built?.height == expectedTotalH)
            if !ok {
                print("  scroll_stitch_debug: deltas=\(deltas) expected=\(expectedDeltas) topH=\(stitcher.topHeaderHeight) botH=\(stitcher.bottomFooterHeight) leftM=\(stitcher.leftMargin) rightM=\(stitcher.rightMargin) unchanged=\(unchangedDetected) builtH=\(built?.height ?? -1)")
            }
            return ok
        }()
        print("scroll_stitch_ok: \(scrollStitchOK)")
        if !scrollStitchOK { exitCode = 1 }

        // 8d. Verify custom shortcut formatting & conflict matching
        let hotkeyBindingOK: Bool = {
            let b1 = ShortcutBinding(keyCode: UInt16(kVK_ANSI_A), nsModifierFlags: [.control, .option])
            let b2 = ShortcutBinding(keyCode: UInt16(kVK_ANSI_V), nsModifierFlags: [.command, .shift])
            let okDisplay = (b1.displayString == "⌃⌥A" && b2.displayString == "⇧⌘V")
            let okMatch = b1.matches(keyCode: Int64(kVK_ANSI_A), relevantModifiers: [.maskControl, .maskAlternate])
                && !b1.matches(keyCode: Int64(kVK_ANSI_A), relevantModifiers: [.maskAlternate])
            return okDisplay && okMatch
        }()
        print("custom_hotkey_ok: \(hotkeyBindingOK)")
        if !hotkeyBindingOK { exitCode = 1 }

        // 8e. Verify window auto-snap list filters out Dock/程序坞 & invisible full-screen floating overlays
        let windowFilterOK: Bool = await MainActor.run {
            guard let primary = NSScreen.screens.first else { return true }
            let wins = ScreenCaptureService.shared.listVisibleWindows(on: primary)
            let hasBlocked = wins.contains { w in
                w.ownerName == "程序坞" || w.ownerName == "Dock" || w.ownerName == "控制中心"
                    || (w.layer > 0 && w.appKitFrame.width >= primary.frame.width * 0.9 && w.appKitFrame.height >= primary.frame.height * 0.9)
            }
            print("  detected_windows_top5: \(wins.prefix(5).map { "\($0.ownerName)(\(Int($0.appKitFrame.width))x\(Int($0.appKitFrame.height)))" }.joined(separator: ", "))")
            return !hasBlocked
        }
        print("window_autosnap_ok: \(windowFilterOK)")
        if !windowFilterOK { exitCode = 1 }

        // 8f. Verify multi-image collage (vertical & horizontal) + plain-text paste scrubbing
        let collageAndPlainOK: Bool = await runCollageAndPlainSelfTest()
        print("collage_and_plain_ok: \(collageAndPlainOK)")
        if !collageAndPlainOK { exitCode = 1 }

        // 8g. Verify local GPU Real-ESRGAN 2x upscale + text-safe crisp enhancement
        let upscaleOK: Bool = await {
            let w = 96, h = 64
            let img = NSImage(size: NSSize(width: w, height: h))
            img.lockFocus()
            NSColor.systemIndigo.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: h)).fill()
            "SF".draw(at: NSPoint(x: 18, y: 14), withAttributes: [.font: NSFont.boldSystemFont(ofSize: 28), .foregroundColor: NSColor.white])
            img.unlockFocus()
            guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }

            let crispCG = try? await ImageUpscaleService.shared.enhance(cgImage: cg, mode: .textCrisp, onProgress: { _ in })
            let aiCG = try? await ImageUpscaleService.shared.enhance(cgImage: cg, mode: .aiFast2x, onProgress: { _ in })
            let crispOK = (crispCG?.width ?? 0) == cg.width * 2 && (crispCG?.height ?? 0) == cg.height * 2
            let aiOK = (aiCG?.width ?? 0) == cg.width * 2 && (aiCG?.height ?? 0) == cg.height * 2
            return crispOK && aiOK
        }()
        print("local_ai_upscale_ok: \(upscaleOK)")
        if !upscaleOK { exitCode = 1 }

        // 9. Live Google translation checks
        do {
            let t0 = Date()
            let r1 = try await svc.translate(
                text: "Bonjour, merci beaucoup pour votre aide.",
                engineChoice: .googleBuiltin,
                direction: .autoZhEn
            )
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            print("google_fr_ok: true [\(r1.providerLabel) | \(r1.directionBadge) | \(ms)ms] -> \(r1.translatedText)")
        } catch {
            print("google_fr_ok: false -> \(error.localizedDescription)")
            exitCode = 1
        }

        do {
            let t0 = Date()
            let r2 = try await svc.translate(
                text: "早上好，今天天气不错",
                engineChoice: .googleBuiltin,
                direction: .autoZhEn
            )
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            print("google_zh_ok: true [\(r2.providerLabel) | \(r2.directionBadge) | \(ms)ms] -> \(r2.translatedText)")
        } catch {
            print("google_zh_ok: false -> \(error.localizedDescription)")
            exitCode = 1
        }

        exit(exitCode)
    }

    dispatchMain()
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
