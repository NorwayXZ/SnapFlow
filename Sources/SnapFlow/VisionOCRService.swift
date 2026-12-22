import AppKit
import CoreImage
import Foundation
import SwiftUI
import Vision

struct OCRRecognitionResult: Equatable {
    let text: String
    let qrCodes: [String]

    var combinedText: String {
        if !text.isEmpty && !qrCodes.isEmpty {
            return qrCodes.joined(separator: "\n") + "\n\n" + text
        }
        if !qrCodes.isEmpty {
            return qrCodes.joined(separator: "\n")
        }
        return text
    }

    var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && qrCodes.isEmpty
    }
}

final class VisionOCRService {
    static let shared = VisionOCRService()

    private init() {}

    /// Offline Apple Vision OCR + CoreImage QR code decoding (runs on background thread).
    func recognize(cgImage: CGImage, accurate: Bool = true) async -> OCRRecognitionResult {
        await Task.detached(priority: accurate ? .userInitiated : .utility) {
            let qrCodes = Self.detectQRCodes(in: cgImage)
            let text = Self.recognizeTextSync(in: cgImage, accurate: accurate)
            return OCRRecognitionResult(text: text, qrCodes: qrCodes)
        }.value
    }

    /// Lightweight background OCR text extractor for clipboard history search indexing.
    func quickIndexText(fromPNGData data: Data) async -> String? {
        await Task.detached(priority: .utility) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                return nil
            }
            // Skip tiny icons or gigantic images that would waste CPU
            guard cgImage.width >= 32, cgImage.height >= 20 else { return nil }
            let result = OCRRecognitionResult(
                text: Self.recognizeTextSync(in: cgImage, accurate: true),
                qrCodes: Self.detectQRCodes(in: cgImage)
            )
            let combined = result.combinedText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !combined.isEmpty else { return nil }
            return combined.count > 4000 ? String(combined.prefix(4000)) : combined
        }.value
    }

    static func detectQRCodes(in cgImage: CGImage) -> [String] {
        let ciImage = CIImage(cgImage: cgImage)
        guard let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: nil,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        ) else {
            return []
        }
        let features = detector.features(in: ciImage)
        var payloads: [String] = []
        for feature in features {
            if let qr = feature as? CIQRCodeFeature,
               let msg = qr.messageString?.trimmingCharacters(in: .whitespacesAndNewlines),
               !msg.isEmpty,
               !payloads.contains(msg) {
                payloads.append(msg)
            }
        }
        return payloads
    }

    private static func recognizeTextSync(in cgImage: CGImage, accurate: Bool) -> String {
        var collected: [(box: CGRect, text: String)] = []

        let request = VNRecognizeTextRequest { req, _ in
            guard let observations = req.results as? [VNRecognizedTextObservation] else { return }
            for obs in observations {
                if let best = obs.topCandidates(1).first {
                    let s = best.string.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !s.isEmpty {
                        collected.append((obs.boundingBox, s))
                    }
                }
            }
        }

        request.recognitionLevel = accurate ? .accurate : .fast
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = true
        request.recognitionLanguages = [
            "zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR",
            "fr-FR", "de-DE", "es-ES", "it-IT", "pt-BR"
        ]
        request.minimumTextHeight = 0.001

        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
        try? handler.perform([request])

        guard !collected.isEmpty else { return "" }

        // Sort top-to-bottom (Vision origin is bottom-left, so higher maxY = higher on page)
        let sorted = collected.sorted { lhs, rhs in
            let lineTolerance = min(lhs.box.height, rhs.box.height) * 0.55
            if abs(lhs.box.midY - rhs.box.midY) <= max(0.008, lineTolerance) {
                return lhs.box.minX < rhs.box.minX
            }
            return lhs.box.midY > rhs.box.midY
        }

        // Merge segments on the same visual line with a space, different lines with newline
        var lines: [[(box: CGRect, text: String)]] = []
        for item in sorted {
            if let lastLine = lines.last, let ref = lastLine.first {
                let tol = max(0.008, min(ref.box.height, item.box.height) * 0.55)
                if abs(ref.box.midY - item.box.midY) <= tol {
                    lines[lines.count - 1].append(item)
                    continue
                }
            }
            lines.append([item])
        }

        return lines
            .map { line in
                line.sorted(by: { $0.box.minX < $1.box.minX })
                    .map(\.text)
                    .joined(separator: " ")
            }
            .joined(separator: "\n")
    }
}

// MARK: - OCR Result Liquid Glass Floating Panel

final class OCRFloatingPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        self.isFloatingPanel = true
        self.hidesOnDeactivate = false
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        self.isOpaque = false
        self.backgroundColor = .clear
        self.hasShadow = false
        self.isMovableByWindowBackground = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class OCRPanelState: ObservableObject {
    @Published var isLoading: Bool = false
    @Published var text: String = ""
    @Published var qrCodes: [String] = []
    @Published var copiedToast: Bool = false
}

struct OCRPanelContentView: View {
    @ObservedObject var state: OCRPanelState
    let usesNativeGlassContainer: Bool
    let onTranslate: (String) -> Void
    let onCopy: (String) -> Void
    let onClose: () -> Void

    private let cornerRadius: CGFloat = 20

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: state.qrCodes.isEmpty ? "text.viewfinder" : "qrcode.viewfinder")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(state.isLoading ? "正在离线识别文字…" : "识别结果（可直接编辑）")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Color.primary.opacity(0.08))
                        .clipShape(Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .help("关闭（Esc）")
            }

            if state.isLoading {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Apple Vision 离线识别中…")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                // QR code cards if any
                if !state.qrCodes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(state.qrCodes, id: \.self) { payload in
                            HStack(spacing: 8) {
                                Image(systemName: "qrcode")
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                                Text(payload)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(.primary)
                                    .lineLimit(2)
                                    .textSelection(.enabled)
                                Spacer(minLength: 4)
                                if let url = URL(string: payload),
                                   let scheme = url.scheme?.lowercased(),
                                   scheme == "http" || scheme == "https" {
                                    Button {
                                        NSWorkspace.shared.open(url)
                                    } label: {
                                        Text("打开链接")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3.5)
                                            .background(Color.primary.opacity(0.14))
                                            .clipShape(Capsule())
                                            .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                                Button {
                                    onCopy(payload)
                                } label: {
                                    Text("复制")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3.5)
                                        .background(Color.primary.opacity(0.08))
                                        .clipShape(Capsule())
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.primary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }

                // Editable text area
                if state.text.isEmpty && state.qrCodes.isEmpty {
                    VStack(spacing: 6) {
                        Image(systemName: "text.magnifyingglass")
                            .font(.system(size: 24))
                            .foregroundStyle(.secondary)
                        Text("未在画面里识别到文字或二维码")
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 130)
                } else {
                    TextEditor(text: $state.text)
                        .font(.system(size: 13.5))
                        .scrollContentBackground(.hidden)
                        .padding(8)
                        .frame(maxWidth: .infinity, minHeight: 165, maxHeight: 260)
                        .background(Color.primary.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                                .allowsHitTesting(false)
                        )
                }

                // Action footer
                HStack(spacing: 7) {
                    Button {
                        state.text = state.text
                            .components(separatedBy: .newlines)
                            .map { $0.trimmingCharacters(in: .whitespaces) }
                            .filter { !$0.isEmpty }
                            .joined(separator: " ")
                    } label: {
                        Text("合并换行")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4.5)
                            .background(Color.primary.opacity(0.08))
                            .clipShape(Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.text.isEmpty)

                    Spacer()

                    Button {
                        let target = state.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        let fallback = state.qrCodes.joined(separator: "\n")
                        let finalStr = target.isEmpty ? fallback : target
                        if !finalStr.isEmpty {
                            onTranslate(finalStr)
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "translate")
                                .font(.system(size: 11, weight: .semibold))
                            Text("一键翻译")
                                .font(.system(size: 12, weight: .semibold))
                        }
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(0.16))
                        .clipShape(Capsule())
                        .overlay(
                            Capsule()
                                .strokeBorder(Color.primary.opacity(0.26), lineWidth: 0.75)
                                .allowsHitTesting(false)
                        )
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && state.qrCodes.isEmpty)

                    Button {
                        let target = state.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        let fallback = state.qrCodes.joined(separator: "\n")
                        let finalStr = target.isEmpty ? fallback : target
                        if !finalStr.isEmpty {
                            onCopy(finalStr)
                        }
                    } label: {
                        Text(state.copiedToast ? "已复制 ✓" : "复制文字")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(state.copiedToast ? Color.green : Color.primary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(Color.primary.opacity(0.11))
                            .clipShape(Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && state.qrCodes.isEmpty)
                }
            }
        }
        .padding(14)
        .frame(width: 440)

        if usesNativeGlassContainer {
            content
                .background(Color.clear)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.45),
                                    Color.white.opacity(0.10),
                                    Color.white.opacity(0.24)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                        .allowsHitTesting(false)
                )
        } else {
            content
                .background(LegacyVisualEffectBackground(material: .popover))
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                        .allowsHitTesting(false)
                )
        }
    }
}

@MainActor
final class OCRResultPanelController {
    private let state = OCRPanelState()
    private let panel: OCRFloatingPanel
    private let hostingView: FirstMouseHostingView<OCRPanelContentView>
    private let rootView: NSView
    private let glassView: NSView?
    private var localKeyMonitor: Any?
    private var ocrTask: Task<Void, Never>?

    var onTranslate: ((String, NSPoint) -> Void)?
    var onToast: ((String) -> Void)?

    init() {
        let initialSize = NSSize(width: 440, height: 280)
        let inset = LiquidGlassWindowHelper.shadowHaloInset
        self.panel = OCRFloatingPanel(
            contentRect: NSRect(x: 0, y: 0, width: initialSize.width + inset * 2, height: initialSize.height + inset * 2)
        )

        let useNativeGlass: Bool
        if #available(macOS 26.0, *) {
            useNativeGlass = true
        } else {
            useNativeGlass = false
        }

        var translateHandler: ((String) -> Void)?
        var copyHandler: ((String) -> Void)?
        var closeHandler: (() -> Void)?

        let view = OCRPanelContentView(
            state: state,
            usesNativeGlassContainer: useNativeGlass,
            onTranslate: { text in translateHandler?(text) },
            onCopy: { text in copyHandler?(text) },
            onClose: { closeHandler?() }
        )
        let hosting = FirstMouseHostingView(rootView: view)
        self.hostingView = hosting

        let attached = LiquidGlassWindowHelper.attach(
            hostingView: hosting,
            to: panel,
            contentSize: initialSize,
            cornerRadius: 20
        )
        self.rootView = attached.rootView
        self.glassView = attached.glassView

        translateHandler = { [weak self] text in
            guard let self else { return }
            let anchor = NSEvent.mouseLocation
            self.hide()
            self.onTranslate?(text, anchor)
        }
        copyHandler = { [weak self] text in
            guard let self else { return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            self.state.copiedToast = true
            self.onToast?("已复制识别文字 ✓")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [weak self] in
                self?.state.copiedToast = false
            }
        }
        closeHandler = { [weak self] in
            self?.hide()
        }
    }

    func refreshGlassAppearance() {
        LiquidGlassWindowHelper.applyGlassMode(AppSettings.shared.glassMode, to: glassView, panel: panel)
    }

    func recognizeAndShow(cgImage: CGImage, near point: NSPoint? = nil, autoTranslate: Bool = false) {
        ocrTask?.cancel()
        let anchor = point ?? NSEvent.mouseLocation

        if autoTranslate {
            onToast?("正在离线识别图中文字…")
            ocrTask = Task { [weak self] in
                let result = await VisionOCRService.shared.recognize(cgImage: cgImage, accurate: true)
                guard !Task.isCancelled, let self else { return }
                let text = result.combinedText.trimmingCharacters(in: .whitespacesAndNewlines)
                if text.isEmpty {
                    self.onToast?("画面里没有识别到可翻译的文字")
                } else {
                    self.onTranslate?(text, anchor)
                }
            }
            return
        }

        state.isLoading = true
        state.text = ""
        state.qrCodes = []
        state.copiedToast = false
        showPanel(near: anchor)

        ocrTask = Task { [weak self] in
            let result = await VisionOCRService.shared.recognize(cgImage: cgImage, accurate: true)
            guard !Task.isCancelled, let self else { return }
            self.state.isLoading = false
            self.state.text = result.text
            self.state.qrCodes = result.qrCodes
            self.layoutPanel(near: anchor)
        }
    }

    func hide() {
        ocrTask?.cancel()
        ocrTask = nil
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        panel.orderOut(nil)
    }

    private func showPanel(near anchor: NSPoint) {
        refreshGlassAppearance()
        layoutPanel(near: anchor)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()

        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isVisible else { return event }
            if event.keyCode == 53 { // Esc
                self.hide()
                return nil
            }
            return event
        }
    }

    private func layoutPanel(near anchor: NSPoint) {
        hostingView.layoutSubtreeIfNeeded()
        let fit = hostingView.fittingSize
        let width: CGFloat = 440
        let height = max(180, min(420, ceil(fit.height)))

        let screen = NSScreen.screens.first(where: { $0.frame.contains(anchor) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = (screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            .insetBy(dx: 16, dy: 16)

        var x = anchor.x - width * 0.5
        var y = anchor.y - height * 0.5
        x = min(max(x, visible.minX), max(visible.minX, visible.maxX - width))
        y = min(max(y, visible.minY), max(visible.minY, visible.maxY - height))

        let visualFrame = NSRect(x: x, y: y, width: width, height: height)
        LiquidGlassWindowHelper.layout(
            panel: panel,
            rootView: rootView,
            glassView: glassView,
            hostingView: hostingView,
            visualFrame: visualFrame
        )
    }
}
