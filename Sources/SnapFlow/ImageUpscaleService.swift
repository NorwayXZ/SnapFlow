import AppKit
import CoreGraphics
import CoreImage
import Foundation
import SwiftUI

enum UpscaleMode: String, CaseIterable, Identifiable {
    case aiFast2x = "ai_2x"
    case aiUltra4x = "ai_4x"
    case textCrisp = "text_crisp"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aiFast2x: return "AI 高清 2×"
        case .aiUltra4x: return "AI 超清 4×"
        case .textCrisp: return "文字锐化"
        }
    }

    var subtitle: String {
        switch self {
        case .aiFast2x: return "本地 Real-ESRGAN GPU 修复 · 适合照片/截图去糊"
        case .aiUltra4x: return "本地 Real-ESRGAN 4倍重建 · 适合小图/表情包放大"
        case .textCrisp: return "0.1秒保真增强 · 专治小字文档，绝不瞎改字"
        }
    }

    var scaleFactor: Int {
        switch self {
        case .aiFast2x: return 2
        case .aiUltra4x: return 4
        case .textCrisp: return 2
        }
    }
}

enum ImageUpscaleError: LocalizedError {
    case imageEncodeFailed
    case modelDownloadFailed(String)
    case processFailed(String)
    case outputDecodeFailed

    var errorDescription: String? {
        switch self {
        case .imageEncodeFailed:
            return "无法编码原图数据"
        case .modelDownloadFailed(let detail):
            return "本地 AI 模型初始化失败：\(detail)"
        case .processFailed(let detail):
            return "本地 AI 超分处理失败：\(detail)"
        case .outputDecodeFailed:
            return "未能读取修复后的高清图像"
        }
    }
}

final class ImageUpscaleService {
    static let shared = ImageUpscaleService()

    private let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private let binDownloadURL = URL(string: "https://github.com/upscayl/upscayl-ncnn/releases/download/20251207-174704/upscayl-bin-20251207-174704-macos.zip")!
    private let modelBinURL = URL(string: "https://raw.githubusercontent.com/upscayl/upscayl/main/resources/models/upscayl-lite-4x.bin")!
    private let modelParamURL = URL(string: "https://raw.githubusercontent.com/upscayl/upscayl/main/resources/models/upscayl-lite-4x.param")!
    private let modelName = "upscayl-lite-4x"

    private init() {}

    var upscaleDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport.appendingPathComponent("SnapFlow/upscale", isDirectory: true)
    }

    var modelsDir: URL {
        upscaleDir.appendingPathComponent("models", isDirectory: true)
    }

    var binaryURL: URL {
        upscaleDir.appendingPathComponent("upscayl-bin")
    }

    var isLocalAIReady: Bool {
        let fm = FileManager.default
        return fm.isExecutableFile(atPath: binaryURL.path)
            && fm.fileExists(atPath: modelsDir.appendingPathComponent("\(modelName).bin").path)
            && fm.fileExists(atPath: modelsDir.appendingPathComponent("\(modelName).param").path)
    }

    /// Downloads & unpacks the universal macOS GPU binary + lightweight 2.4 MB Real-ESRGAN model once into Application Support.
    func ensureLocalAIInstalled(onProgress: @escaping @Sendable (String) -> Void) async throws {
        if isLocalAIReady { return }

        let fm = FileManager.default
        try fm.createDirectory(at: modelsDir, withIntermediateDirectories: true)

        if !fm.isExecutableFile(atPath: binaryURL.path) {
            onProgress("首次使用：正在下载本地 Apple Silicon GPU 超分引擎 (~9 MB)…")
            let (zipTmp, resp) = try await URLSession.shared.download(from: binDownloadURL)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw ImageUpscaleError.modelDownloadFailed("引擎下载响应异常")
            }
            let unpackDir = fm.temporaryDirectory.appendingPathComponent("snapflow_upscayl_\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: unpackDir, withIntermediateDirectories: true)
            defer { try? fm.removeItem(at: unpackDir); try? fm.removeItem(at: zipTmp) }

            let unzip = Process()
            unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
            unzip.arguments = ["-o", zipTmp.path, "-d", unpackDir.path]
            try unzip.run()
            unzip.waitUntilExit()

            let enumerator = fm.enumerator(at: unpackDir, includingPropertiesForKeys: nil)
            var foundBin: URL?
            while let fileURL = enumerator?.nextObject() as? URL {
                if fileURL.lastPathComponent == "upscayl-bin" {
                    foundBin = fileURL
                    break
                }
            }
            guard let foundBin else {
                throw ImageUpscaleError.modelDownloadFailed("压缩包内未找到 upscayl-bin")
            }
            if fm.fileExists(atPath: binaryURL.path) {
                try? fm.removeItem(at: binaryURL)
            }
            try fm.copyItem(at: foundBin, to: binaryURL)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binaryURL.path)
        }

        let binDest = modelsDir.appendingPathComponent("\(modelName).bin")
        let paramDest = modelsDir.appendingPathComponent("\(modelName).param")
        if !fm.fileExists(atPath: binDest.path) {
            onProgress("首次使用：正在下载 Real-ESRGAN 模型权重 (2.4 MB)…")
            let (tmp, resp) = try await URLSession.shared.download(from: modelBinURL)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw ImageUpscaleError.modelDownloadFailed("模型权重下载失败")
            }
            try? fm.removeItem(at: binDest)
            try fm.moveItem(at: tmp, to: binDest)
        }
        if !fm.fileExists(atPath: paramDest.path) {
            let (tmp, resp) = try await URLSession.shared.download(from: modelParamURL)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                throw ImageUpscaleError.modelDownloadFailed("模型配置下载失败")
            }
            try? fm.removeItem(at: paramDest)
            try fm.moveItem(at: tmp, to: paramDest)
        }
    }

    /// Runs either ultra-fast deterministic CoreImage text sharpening or real GPU-accelerated Real-ESRGAN super-resolution.
    func enhance(
        cgImage: CGImage,
        mode: UpscaleMode,
        onProgress: @escaping @Sendable (String) -> Void
    ) async throws -> CGImage {
        if mode == .textCrisp {
            onProgress("正在执行保真文字锐化…")
            return try await Task.detached(priority: .userInitiated) {
                try self.enhanceTextCrispSync(cgImage: cgImage)
            }.value
        }

        try await ensureLocalAIInstalled(onProgress: onProgress)
        onProgress("正在调用本机 GPU 进行 AI \(mode.scaleFactor)× 高清重建…")

        return try await Task.detached(priority: .userInitiated) {
            try self.runLocalRealESRGAN(cgImage: cgImage, targetScale: mode.scaleFactor)
        }.value
    }

    // MARK: - CoreImage Text-Safe Crisp Enhancement (0.1s, Zero Hallucination)

    func enhanceTextCrispSync(cgImage: CGImage) throws -> CGImage {
        let input = CIImage(cgImage: cgImage)
        let maxDim = max(cgImage.width, cgImage.height)
        // Upscale 2x smoothly with Lanczos if input isn't already huge
        let scale: CGFloat = (maxDim <= 1800) ? 2.0 : 1.0

        var current = input
        if scale > 1.01, let lanczos = CIFilter(name: "CILanczosScaleTransform") {
            lanczos.setValue(current, forKey: kCIInputImageKey)
            lanczos.setValue(scale, forKey: kCIInputScaleKey)
            lanczos.setValue(1.0, forKey: kCIInputAspectRatioKey)
            if let out = lanczos.outputImage { current = out }
        }

        // Gentle noise reduction to clean JPEG ringing around letters
        if let nr = CIFilter(name: "CINoiseReduction") {
            nr.setValue(current, forKey: kCIInputImageKey)
            nr.setValue(0.015, forKey: "inputNoiseLevel")
            nr.setValue(0.45, forKey: "inputSharpness")
            if let out = nr.outputImage { current = out }
        }

        // Crisp luminance sharpen + unsharp mask tuned for UI text legibility
        if let sharp = CIFilter(name: "CISharpenLuminance") {
            sharp.setValue(current, forKey: kCIInputImageKey)
            sharp.setValue(0.55, forKey: kCIInputSharpnessKey)
            if let out = sharp.outputImage { current = out }
        }
        if let unsharp = CIFilter(name: "CIUnsharpMask") {
            unsharp.setValue(current, forKey: kCIInputImageKey)
            unsharp.setValue(1.4, forKey: kCIInputRadiusKey)
            unsharp.setValue(0.45, forKey: kCIInputIntensityKey)
            if let out = unsharp.outputImage { current = out }
        }

        let extent = current.extent.integral
        guard let outputCG = ciContext.createCGImage(current, from: extent) else {
            throw ImageUpscaleError.outputDecodeFailed
        }
        return outputCG
    }

    // MARK: - Local GPU Real-ESRGAN Subprocess

    private func runLocalRealESRGAN(cgImage: CGImage, targetScale: Int) throws -> CGImage {
        let fm = FileManager.default
        let workDir = fm.temporaryDirectory.appendingPathComponent("snapflow_hd_\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: workDir) }

        let inputURL = workDir.appendingPathComponent("in.png")
        let outputURL = workDir.appendingPathComponent("out.png")

        // Cap extreme inputs so GPU never stalls or blows memory (>2400px edge downcapped for 4x)
        let workingCG = capImageIfTooLarge(cgImage, targetScale: targetScale)
        let rep = NSBitmapImageRep(cgImage: workingCG)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw ImageUpscaleError.imageEncodeFailed
        }
        try png.write(to: inputURL, options: .atomic)

        let proc = Process()
        proc.executableURL = binaryURL
        proc.arguments = [
            "-i", inputURL.path,
            "-o", outputURL.path,
            "-m", modelsDir.path,
            "-n", modelName,
            "-s", "\(targetScale)",
            "-f", "png"
        ]
        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()

        try proc.run()
        proc.waitUntilExit()

        guard proc.terminationStatus == 0,
              fm.fileExists(atPath: outputURL.path),
              let outData = try? Data(contentsOf: outputURL),
              let src = CGImageSourceCreateWithData(outData as CFData, nil),
              let outCG = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            let errText = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw ImageUpscaleError.processFailed(errText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180).description)
        }
        return outCG
    }

    private func capImageIfTooLarge(_ cg: CGImage, targetScale: Int) -> CGImage {
        let maxInputEdge = (targetScale >= 4) ? 1400 : 2200
        let longest = max(cg.width, cg.height)
        guard longest > maxInputEdge else { return cg }
        let ratio = CGFloat(maxInputEdge) / CGFloat(longest)
        let newW = max(16, Int((CGFloat(cg.width) * ratio).rounded()))
        let newH = max(16, Int((CGFloat(cg.height) * ratio).rounded()))
        guard let cs = cg.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil, width: newW, height: newH,
                bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return cg
        }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: newW, height: newH))
        return ctx.makeImage() ?? cg
    }
}

// MARK: - Before / After Interactive Split-Slider Compare Window

@MainActor
final class UpscaleCompareViewModel: ObservableObject {
    @Published var mode: UpscaleMode = .aiFast2x
    @Published var isProcessing: Bool = false
    @Published var statusText: String = ""
    @Published var errorText: String? = nil
    @Published var splitRatio: CGFloat = 0.5
    @Published var originalNSImage: NSImage? = nil
    @Published var enhancedNSImage: NSImage? = nil
    @Published var originalDimText: String = ""
    @Published var enhancedDimText: String = ""
    @Published var elapsedMs: Int = 0

    var originalCG: CGImage?
    var enhancedCG: CGImage?
    var basePointSize: NSSize = .zero
    private var currentTask: Task<Void, Never>?

    func load(cgImage: CGImage, pointSize: NSSize) {
        currentTask?.cancel()
        self.originalCG = cgImage
        self.basePointSize = pointSize
        self.originalNSImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        self.originalDimText = "\(cgImage.width) × \(cgImage.height)"
        self.enhancedCG = nil
        self.enhancedNSImage = nil
        self.enhancedDimText = ""
        self.errorText = nil
        self.splitRatio = 0.5
        runEnhancement(for: mode)
    }

    func switchMode(_ newMode: UpscaleMode) {
        mode = newMode
        runEnhancement(for: newMode)
    }

    func cancel() {
        currentTask?.cancel()
        currentTask = nil
    }

    private func runEnhancement(for mode: UpscaleMode) {
        guard let src = originalCG else { return }
        currentTask?.cancel()
        isProcessing = true
        errorText = nil
        statusText = mode == .textCrisp ? "正在执行保真文字锐化…" : "正在本地 GPU 高清重建…"
        let start = Date()

        currentTask = Task { [weak self] in
            do {
                let outCG = try await ImageUpscaleService.shared.enhance(cgImage: src, mode: mode) { msg in
                    Task { @MainActor in
                        self?.statusText = msg
                    }
                }
                guard !Task.isCancelled, let self else { return }
                let ms = Int(Date().timeIntervalSince(start) * 1000)
                self.enhancedCG = outCG
                self.enhancedNSImage = NSImage(cgImage: outCG, size: NSSize(width: outCG.width, height: outCG.height))
                self.enhancedDimText = "\(outCG.width) × \(outCG.height)"
                self.elapsedMs = ms
                self.isProcessing = false
                self.statusText = "修复完成（\(ms)ms）· 左右拖动中线对比清晰度"
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.isProcessing = false
                self.errorText = error.localizedDescription
            }
        }
    }
}

struct UpscaleCompareView: View {
    @ObservedObject var vm: UpscaleCompareViewModel
    let onCopy: () -> Void
    let onPin: () -> Void
    let onSave: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Top Mode Selector Bar
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(.blue)
                        .font(.system(size: 14, weight: .semibold))
                    Text("AI 糊图变高清")
                        .font(.system(size: 14, weight: .semibold))
                }

                Spacer()

                HStack(spacing: 5) {
                    ForEach(UpscaleMode.allCases) { mode in
                        let selected = (vm.mode == mode)
                        Button {
                            vm.switchMode(mode)
                        } label: {
                            Text(mode.title)
                                .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? .white : .primary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 5)
                                .background(selected ? Color.accentColor : Color.primary.opacity(0.08))
                                .clipShape(Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .help(mode.subtitle)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            // Center Interactive Split-Slider Comparison Canvas
            ZStack {
                Color(nsColor: .underPageBackgroundColor)

                if let orig = vm.originalNSImage {
                    GeometryReader { geo in
                        let canvasSize = geo.size
                        let imgSize = orig.size
                        let fitSize = aspectFitSize(imgSize: imgSize, in: CGSize(width: max(80, canvasSize.width - 32), height: max(80, canvasSize.height - 32)))
                        let dividerX = fitSize.width * vm.splitRatio

                        ZStack {
                            // Right side (full layer underneath): Enhanced HD Image (or original while loading)
                            Image(nsImage: vm.enhancedNSImage ?? orig)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: fitSize.width, height: fitSize.height)

                            // Left side clipped: Original blurry image
                            Image(nsImage: orig)
                                .resizable()
                                .interpolation(.none)
                                .frame(width: fitSize.width, height: fitSize.height)
                                .mask(
                                    HStack(spacing: 0) {
                                        Rectangle().frame(width: max(0, dividerX))
                                        Spacer(minLength: 0)
                                    }
                                )

                            // Corner Before / After labels
                            VStack {
                                HStack {
                                    tagBadge("原图 \(vm.originalDimText)")
                                    Spacer()
                                    tagBadge(vm.enhancedDimText.isEmpty ? "处理中…" : "\(vm.mode.title) \(vm.enhancedDimText)")
                                }
                                .padding(10)
                                Spacer()
                            }
                            .frame(width: fitSize.width, height: fitSize.height)
                            .allowsHitTesting(false)

                            // Draggable glowing vertical split divider + handle
                            ZStack {
                                Rectangle()
                                    .fill(Color.white.opacity(0.95))
                                    .frame(width: 2, height: fitSize.height)
                                    .shadow(color: .black.opacity(0.5), radius: 3)

                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 30, height: 30)
                                    .shadow(color: .black.opacity(0.35), radius: 5, y: 1)
                                    .overlay(
                                        Image(systemName: "arrow.left.and.right")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundStyle(Color.black.opacity(0.85))
                                    )
                            }
                            .position(x: dividerX, y: fitSize.height * 0.5)
                        }
                        .frame(width: fitSize.width, height: fitSize.height)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 1)
                        )
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { val in
                                    let ratio = val.location.x / max(1, fitSize.width)
                                    vm.splitRatio = min(0.98, max(0.02, ratio))
                                }
                        )
                        .position(x: canvasSize.width * 0.5, y: canvasSize.height * 0.5)
                    }
                }

                if vm.isProcessing {
                    VStack(spacing: 10) {
                        ProgressView()
                            .controlSize(.regular)
                        Text(vm.statusText)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.primary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.8)
                    )
                }

                if let err = vm.errorText {
                    VStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.orange)
                        Text(err)
                            .font(.system(size: 12.5))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 360)
                        Button("改用「文字锐化」模式") {
                            vm.switchMode(.textCrisp)
                        }
                        .controlSize(.small)
                    }
                    .padding(16)
                    .background(.ultraThinMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()

            // Bottom Action Bar
            HStack(spacing: 10) {
                Text(vm.isProcessing ? vm.mode.subtitle : vm.statusText)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                Spacer()

                Button("关闭") {
                    onClose()
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    onPin()
                } label: {
                    Label("贴到桌面", systemImage: "pin")
                }
                .disabled(vm.enhancedCG == nil || vm.isProcessing)

                Button {
                    onSave()
                } label: {
                    Label("保存高清图", systemImage: "square.and.arrow.down")
                }
                .disabled(vm.enhancedCG == nil || vm.isProcessing)

                Button {
                    onCopy()
                } label: {
                    Label("复制高清图", systemImage: "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(vm.enhancedCG == nil || vm.isProcessing)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
        }
        .frame(minWidth: 700, minHeight: 520)
    }

    private func tagBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Color.black.opacity(0.62))
            .clipShape(Capsule())
    }

    private func aspectFitSize(imgSize: CGSize, in container: CGSize) -> CGSize {
        guard imgSize.width > 0, imgSize.height > 0 else { return container }
        let ratio = min(container.width / imgSize.width, container.height / imgSize.height)
        return CGSize(width: max(80, (imgSize.width * ratio).rounded()), height: max(80, (imgSize.height * ratio).rounded()))
    }
}

@MainActor
final class UpscaleCompareWindowController: NSObject, NSWindowDelegate {
    static let shared = UpscaleCompareWindowController()

    private let vm = UpscaleCompareViewModel()
    private var window: NSWindow?

    var onToast: ((String) -> Void)?
    var onRequestPin: ((NSImage, NSRect?) -> Void)?

    private override init() {
        super.init()
    }

    func show(cgImage: CGImage, pointSize: NSSize) {
        if window == nil {
            let rootView = UpscaleCompareView(
                vm: vm,
                onCopy: { [weak self] in self?.handleCopy() },
                onPin: { [weak self] in self?.handlePin() },
                onSave: { [weak self] in self?.handleSave() },
                onClose: { [weak self] in self?.closeWindow() }
            )
            let hosting = NSHostingController(rootView: rootView)
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 820, height: 600),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            win.title = "SnapFlow — AI 糊图变高清对比"
            win.minSize = NSSize(width: 680, height: 480)
            win.isReleasedWhenClosed = false
            win.delegate = self
            win.contentViewController = hosting
            win.center()
            self.window = win
        }

        vm.load(cgImage: cgImage, pointSize: pointSize)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func closeWindow() {
        vm.cancel()
        window?.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) {
        vm.cancel()
    }

    private func handleCopy() {
        guard let cg = vm.enhancedCG else { return }
        let ptSize = NSSize(width: CGFloat(cg.width) * 0.5, height: CGFloat(cg.height) * 0.5)
        ScreenCaptureService.shared.copyToPasteboard(cg, pointSize: ptSize)
        ClipboardHistoryStore.shared.checkPasteboard()
        onToast?("高清图（\(cg.width) × \(cg.height)）已复制到剪贴板 ✓")
        closeWindow()
    }

    private func handlePin() {
        guard let cg = vm.enhancedCG else { return }
        let ptSize = NSSize(width: CGFloat(cg.width) * 0.5, height: CGFloat(cg.height) * 0.5)
        let img = NSImage(cgImage: cg, size: ptSize)
        closeWindow()
        onRequestPin?(img, nil)
    }

    private func handleSave() {
        guard let cg = vm.enhancedCG else { return }
        let forcePanel = NSEvent.modifierFlags.contains(.option)
        let ptSize = NSSize(width: CGFloat(cg.width) * 0.5, height: CGFloat(cg.height) * 0.5)
        if let url = ScreenCaptureService.shared.saveImage(
            cg,
            pointSize: ptSize,
            defaultAsPDF: false,
            filePrefix: "SnapFlow高清",
            forceSavePanel: forcePanel
        ) {
            let folderName = url.deletingLastPathComponent().lastPathComponent
            onToast?("高清图已保存到「\(folderName)」/\(url.lastPathComponent) ✓")
            closeWindow()
        }
    }
}
