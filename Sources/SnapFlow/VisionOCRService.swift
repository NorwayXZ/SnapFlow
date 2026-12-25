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

    @Published var showTranslationPane: Bool = false
    @Published var isTranslating: Bool = false
    @Published var translatedText: String = ""
    @Published var translationMeta: String = ""
    @Published var translationError: String? = nil
    @Published var copiedTranslationToast: Bool = false
    @Published var panelWidth: CGFloat = 440
}

struct OCRPanelContentView: View {
    @ObservedObject var state: OCRPanelState
    let usesNativeGlassContainer: Bool
    let onTranslate: (String) -> Void
    let onCollapseTranslation: () -> Void
    let onCopySource: (String) -> Void
    let onCopyTranslation: (String) -> Void
    let onClose: () -> Void

    private let cornerRadius: CGFloat = 20
    private let splitEditorHeight: CGFloat = 240

    private var effectiveSourceText: String {
        let target = state.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !target.isEmpty {
            return target
        }
        return state.qrCodes.joined(separator: "\n")
    }

    private var trimmedTranslationText: String {
        state.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var headerTitle: String {
        if state.showTranslationPane {
            return state.isLoading ? "正在识别并准备翻译…" : "识别与翻译对照"
        }
        return state.isLoading ? "正在离线识别文字…" : "识别结果（可直接编辑）"
    }

    private var headerSymbol: String {
        if state.showTranslationPane {
            return "rectangle.split.2x1"
        }
        return state.qrCodes.isEmpty ? "text.viewfinder" : "qrcode.viewfinder"
    }

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 8) {
                Image(systemName: headerSymbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(headerTitle)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                if state.showTranslationPane {
                    Button(action: onCollapseTranslation) {
                        HStack(spacing: 4) {
                            Image(systemName: "sidebar.right")
                                .font(.system(size: 10.5, weight: .medium))
                            Text("收起译文")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.primary.opacity(0.08))
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("收起右侧译文栏，返回单栏识字视图")
                }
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

            if !state.isLoading && !state.qrCodes.isEmpty {
                qrCodesSection
            }

            if state.showTranslationPane {
                splitComparisonSection
                splitFooterSection
            } else {
                singlePaneSection
            }
        }
        .padding(14)
        .frame(width: state.panelWidth)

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

    // MARK: - QR Code Cards

    private var qrCodesSection: some View {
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
                        onCopySource(payload)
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

    // MARK: - Single Pane Mode (440pt)

    @ViewBuilder
    private var singlePaneSection: some View {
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

            HStack(spacing: 7) {
                Button {
                    mergeLineBreaks()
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
                    let finalStr = effectiveSourceText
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
                .disabled(effectiveSourceText.isEmpty)

                Button {
                    let finalStr = effectiveSourceText
                    if !finalStr.isEmpty {
                        onCopySource(finalStr)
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
                .disabled(effectiveSourceText.isEmpty)
            }
        }
    }

    // MARK: - Split Side-by-Side Mode (780pt)

    private var splitComparisonSection: some View {
        HStack(alignment: .top, spacing: 12) {
            // Left Pane: Editable OCR Source Text
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("原文（可编辑）")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    Button {
                        mergeLineBreaks()
                    } label: {
                        Text("合并换行")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.85))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.08))
                            .clipShape(Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isLoading || state.text.isEmpty)

                    Button {
                        let finalStr = effectiveSourceText
                        if !finalStr.isEmpty {
                            onCopySource(finalStr)
                        }
                    } label: {
                        Text(state.copiedToast ? "已复制 ✓" : "复制原文")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(state.copiedToast ? Color.green : Color.primary.opacity(0.88))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.09))
                            .clipShape(Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isLoading || effectiveSourceText.isEmpty)
                }

                Group {
                    if state.isLoading {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Apple Vision 离线识别中…")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if state.text.isEmpty && state.qrCodes.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "text.magnifyingglass")
                                .font(.system(size: 22))
                                .foregroundStyle(.secondary)
                            Text("未在画面里识别到文字或二维码")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        TextEditor(text: $state.text)
                            .font(.system(size: 13.5))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: splitEditorHeight)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                        .allowsHitTesting(false)
                )
            }
            .frame(maxWidth: .infinity)

            // Right Pane: Inline Translation Comparison
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("译文")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    if !state.translationMeta.isEmpty {
                        Text(state.translationMeta)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.07))
                            .clipShape(Capsule())
                    }
                    Spacer(minLength: 4)
                    Button {
                        if !trimmedTranslationText.isEmpty {
                            onCopyTranslation(state.translatedText)
                        }
                    } label: {
                        Text(state.copiedTranslationToast ? "已复制 ✓" : "复制译文")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(state.copiedTranslationToast ? Color.green : Color.primary.opacity(0.88))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.09))
                            .clipShape(Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(state.isTranslating || trimmedTranslationText.isEmpty)
                }

                Group {
                    if state.isLoading {
                        VStack(spacing: 6) {
                            ProgressView()
                                .controlSize(.small)
                            Text("识别完成后将自动翻译…")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if state.isTranslating {
                        VStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("正在翻译…")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if let err = state.translationError {
                        VStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(.orange)
                            Text(err)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                                .lineLimit(4)
                                .padding(.horizontal, 14)
                            if !effectiveSourceText.isEmpty {
                                Button {
                                    onTranslate(effectiveSourceText)
                                } label: {
                                    Text("重试")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 4.5)
                                        .background(Color.primary.opacity(0.14))
                                        .clipShape(Capsule())
                                        .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if state.text.isEmpty && state.qrCodes.isEmpty {
                        Text("无可翻译内容")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        TextEditor(text: $state.translatedText)
                            .font(.system(size: 13.5))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: splitEditorHeight)
                .background(Color.primary.opacity(0.06))
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75)
                        .allowsHitTesting(false)
                )
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var splitFooterSection: some View {
        HStack(spacing: 8) {
            Text("修改左侧原文或合并换行后可点「重新翻译」· 两侧均支持划选 ⌘C")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            Button {
                let finalStr = effectiveSourceText
                if !finalStr.isEmpty {
                    onTranslate(finalStr)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("重新翻译")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.10))
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.75)
                        .allowsHitTesting(false)
                )
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(state.isLoading || state.isTranslating || effectiveSourceText.isEmpty)

            Button {
                let finalStr = effectiveSourceText
                if !finalStr.isEmpty {
                    onCopySource(finalStr)
                }
            } label: {
                Text(state.copiedToast ? "已复制 ✓" : "复制原文")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(state.copiedToast ? Color.green : Color.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.10))
                    .clipShape(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(state.isLoading || effectiveSourceText.isEmpty)

            Button {
                if !trimmedTranslationText.isEmpty {
                    onCopyTranslation(state.translatedText)
                }
            } label: {
                Text(state.copiedTranslationToast ? "已复制译文 ✓" : "复制译文")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(
                        LinearGradient(
                            colors: (state.isTranslating || trimmedTranslationText.isEmpty)
                                ? [Color.primary.opacity(0.22), Color.primary.opacity(0.18)]
                                : [Color(red: 0.14, green: 0.72, blue: 0.36), Color(red: 0.10, green: 0.62, blue: 0.31)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75)
                            .allowsHitTesting(false)
                    )
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(state.isTranslating || trimmedTranslationText.isEmpty)
        }
    }

    private func mergeLineBreaks() {
        state.text = state.text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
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
    private var translateTask: Task<Void, Never>?
    private var copySourceResetWorkItem: DispatchWorkItem?
    private var copyTranslationResetWorkItem: DispatchWorkItem?
    private var lastAnchorPoint: NSPoint?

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
        var collapseTranslationHandler: (() -> Void)?
        var copySourceHandler: ((String) -> Void)?
        var copyTranslationHandler: ((String) -> Void)?
        var closeHandler: (() -> Void)?

        let view = OCRPanelContentView(
            state: state,
            usesNativeGlassContainer: useNativeGlass,
            onTranslate: { text in translateHandler?(text) },
            onCollapseTranslation: { collapseTranslationHandler?() },
            onCopySource: { text in copySourceHandler?(text) },
            onCopyTranslation: { text in copyTranslationHandler?(text) },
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
            self?.translateInline(text)
        }
        collapseTranslationHandler = { [weak self] in
            self?.collapseTranslationPane()
        }
        copySourceHandler = { [weak self] text in
            self?.copyTextToPasteboard(text, isTranslation: false)
        }
        copyTranslationHandler = { [weak self] text in
            self?.copyTextToPasteboard(text, isTranslation: true)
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
        translateTask?.cancel()
        translateTask = nil
        let anchor = point ?? NSEvent.mouseLocation
        lastAnchorPoint = anchor

        state.isLoading = true
        state.text = ""
        state.qrCodes = []
        state.copiedToast = false
        state.showTranslationPane = autoTranslate
        state.isTranslating = false
        state.translatedText = ""
        state.translationMeta = ""
        state.translationError = nil
        state.copiedTranslationToast = false
        state.panelWidth = targetPanelWidth(near: anchor, preserveCurrentCenter: false)

        showPanel(near: anchor)

        ocrTask = Task { [weak self] in
            let result = await VisionOCRService.shared.recognize(cgImage: cgImage, accurate: true)
            guard !Task.isCancelled, let self, self.panel.isVisible else { return }
            self.state.isLoading = false
            self.state.text = result.text
            self.state.qrCodes = result.qrCodes
            self.scheduleLayoutPanel(anchor: anchor, preserveCurrentCenter: true)

            if autoTranslate {
                let source = result.combinedText.trimmingCharacters(in: .whitespacesAndNewlines)
                if source.isEmpty {
                    self.state.translationError = "未识别到可翻译的文字"
                    self.onToast?("画面里没有识别到可翻译的文字")
                } else {
                    self.translateInline(source)
                }
            }
        }
    }

    func hide() {
        ocrTask?.cancel()
        ocrTask = nil
        translateTask?.cancel()
        translateTask = nil
        copySourceResetWorkItem?.cancel()
        copySourceResetWorkItem = nil
        copyTranslationResetWorkItem?.cancel()
        copyTranslationResetWorkItem = nil
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
        panel.orderOut(nil)
    }

    private func translateInline(_ rawText: String) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        translateTask?.cancel()
        let wasExpanded = state.showTranslationPane
        state.showTranslationPane = true
        state.isTranslating = true
        state.translationError = nil
        state.copiedTranslationToast = false

        if !wasExpanded {
            state.panelWidth = targetPanelWidth(near: nil, preserveCurrentCenter: true)
            scheduleLayoutPanel(anchor: nil, preserveCurrentCenter: true)
        }

        let engineChoice = AppSettings.shared.engineChoice
        let direction = AppSettings.shared.direction
        let startedAt = Date()

        translateTask = Task { [weak self] in
            do {
                let res = try await TranslationService.shared.translate(
                    text: trimmed,
                    engineChoice: engineChoice,
                    direction: direction
                )
                guard !Task.isCancelled, let self, self.panel.isVisible else { return }
                let elapsedMs = max(1, Int(Date().timeIntervalSince(startedAt) * 1000))
                self.state.isTranslating = false
                self.state.translatedText = res.translatedText
                self.state.translationMeta = "\(res.providerLabel) · \(res.directionBadge) · \(elapsedMs)ms"
                self.state.translationError = nil
                self.scheduleLayoutPanel(anchor: nil, preserveCurrentCenter: true)
            } catch is CancellationError {
                return
            } catch let urlErr as URLError where urlErr.code == .cancelled {
                return
            } catch {
                guard !Task.isCancelled, let self, self.panel.isVisible else { return }
                self.state.isTranslating = false
                self.state.translationError = error.localizedDescription
                self.scheduleLayoutPanel(anchor: nil, preserveCurrentCenter: true)
            }
        }
    }

    private func collapseTranslationPane() {
        translateTask?.cancel()
        translateTask = nil
        state.isTranslating = false
        state.showTranslationPane = false
        state.panelWidth = targetPanelWidth(near: nil, preserveCurrentCenter: true)
        scheduleLayoutPanel(anchor: nil, preserveCurrentCenter: true)
    }

    private func copyTextToPasteboard(_ text: String, isTranslation: Bool) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)

        if isTranslation {
            state.copiedTranslationToast = true
            onToast?("已复制译文 ✓")
            copyTranslationResetWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.state.copiedTranslationToast = false
            }
            copyTranslationResetWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: item)
        } else {
            state.copiedToast = true
            onToast?("已复制识别文字 ✓")
            copySourceResetWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.state.copiedToast = false
            }
            copySourceResetWorkItem = item
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: item)
        }
    }

    private func showPanel(near anchor: NSPoint) {
        refreshGlassAppearance()
        layoutPanel(near: anchor, preserveCurrentCenter: false)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        scheduleLayoutPanel(anchor: anchor, preserveCurrentCenter: true)

        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isVisible, self.panel.isKeyWindow else { return event }
            if event.keyCode == 53 { // Esc
                if let textView = self.panel.firstResponder as? NSTextView, textView.hasMarkedText() {
                    return event
                }
                self.hide()
                return nil
            }
            return event
        }
    }

    private func scheduleLayoutPanel(anchor: NSPoint?, preserveCurrentCenter: Bool) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isVisible else { return }
            self.layoutPanel(near: anchor, preserveCurrentCenter: preserveCurrentCenter)
        }
    }

    private func targetPanelWidth(near anchor: NSPoint?, preserveCurrentCenter: Bool) -> CGFloat {
        let center: NSPoint
        if preserveCurrentCenter && panel.isVisible {
            center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        } else {
            center = anchor ?? lastAnchorPoint ?? NSEvent.mouseLocation
        }
        let screen = NSScreen.screens.first(where: { $0.frame.contains(center) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = (screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            .insetBy(dx: 16, dy: 16)
        let desiredWidth: CGFloat = state.showTranslationPane ? 780 : 440
        return min(desiredWidth, visible.width)
    }

    private func layoutPanel(near anchor: NSPoint?, preserveCurrentCenter: Bool) {
        let center: NSPoint
        if preserveCurrentCenter && panel.isVisible {
            center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        } else {
            center = anchor ?? lastAnchorPoint ?? NSEvent.mouseLocation
        }

        let screen = NSScreen.screens.first(where: { $0.frame.contains(center) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        let visible = (screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800))
            .insetBy(dx: 16, dy: 16)

        let desiredWidth: CGFloat = state.showTranslationPane ? 780 : 440
        let width = min(desiredWidth, visible.width)
        if abs(state.panelWidth - width) > 0.5 {
            state.panelWidth = width
        }

        hostingView.invalidateIntrinsicContentSize()
        hostingView.layoutSubtreeIfNeeded()
        let fit = hostingView.fittingSize
        let maxHeight = min(state.showTranslationPane ? 540 : 440, visible.height)
        let height = max(180, min(maxHeight, ceil(fit.height)))

        var x = center.x - width * 0.5
        var y = center.y - height * 0.5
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
