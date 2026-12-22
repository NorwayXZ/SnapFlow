import AppKit
import SwiftUI

@MainActor
final class ProviderSettingsWindowController {
    static let shared = ProviderSettingsWindowController()

    private var window: NSWindow?

    private init() {}

    func showWindow() {
        if let existing = window {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            existing.orderFrontRegardless()
            return
        }

        let contentView = ProviderSettingsView()
        let hosting = NSHostingController(rootView: contentView)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 500),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = "SnapFlow — 自定义翻译引擎与模型"
        win.minSize = NSSize(width: 640, height: 440)
        win.isReleasedWhenClosed = false
        win.contentViewController = hosting
        win.center()

        self.window = win
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
        win.orderFrontRegardless()
    }
}

private enum BannerTone {
    case info
    case success
    case error
}

struct ProviderSettingsView: View {
    @ObservedObject private var store = CustomProviderStore.shared

    @State private var selectedID: UUID? = nil
    @State private var activeEngineID: String = AppSettings.shared.engineChoice.rawID

    @State private var draftID: UUID = UUID()
    @State private var draftPreset: ProviderPreset = .openai
    @State private var draftName: String = "ChatGPT"
    @State private var draftCustomBaseURL: String = ""
    @State private var draftAPIKey: String = ""
    @State private var draftModel: String = ""
    @State private var draftFallbackToGoogle: Bool = true

    @State private var revealAPIKey: Bool = false
    @State private var fetchedModels: [String] = []
    @State private var modelFilter: String = ""
    @State private var isFetchingModels: Bool = false
    @State private var isTesting: Bool = false

    @State private var statusMessage: String = ""
    @State private var statusTone: BannerTone = .info

    private var isEditingExisting: Bool {
        selectedID != nil && store.provider(for: draftID) != nil
    }

    private var effectiveDraftBaseURL: String {
        draftPreset == .custom ? draftCustomBaseURL : draftPreset.defaultBaseURL
    }

    private var canFetchModels: Bool {
        let base = effectiveDraftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty else { return false }
        if draftPreset != .custom {
            return !draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }

    private var canSaveOrTest: Bool {
        let base = effectiveDraftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = draftModel.trimmingCharacters(in: .whitespacesAndNewlines)
        return !base.isEmpty && !model.isEmpty
    }

    private var filteredModels: [String] {
        let query = modelFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = query.isEmpty
            ? fetchedModels
            : fetchedModels.filter { $0.lowercased().contains(query) }
        if !draftModel.isEmpty && !base.contains(draftModel) {
            return [draftModel] + base
        }
        return base
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 220)
                .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            editorPanel
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 640, minHeight: 440)
        .onAppear {
            activeEngineID = AppSettings.shared.engineChoice.rawID
            if let first = store.providers.first {
                loadProvider(first)
            } else {
                startNewDraft()
            }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("我的模型")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(store.providers.count)")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.07))
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Divider()

            if store.providers.isEmpty {
                VStack(spacing: 8) {
                    Spacer()
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 24))
                        .foregroundStyle(.tertiary)
                    Text("还没有添加模型")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("在右侧选好服务商（ChatGPT / Gemini / Claude / DeepSeek 或自定义），填好 API Key 即可")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(store.providers) { provider in
                            sidebarRow(for: provider)
                        }
                    }
                    .padding(8)
                }
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    startNewDraft()
                } label: {
                    Label("新建", systemImage: "plus")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)

                Spacer()

                Button(role: .destructive) {
                    deleteSelected()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                }
                .buttonStyle(.bordered)
                .disabled(!isEditingExisting)
                .help("删除当前选中的模型")
            }
            .padding(10)
        }
    }

    private func sidebarRow(for provider: CustomProvider) -> some View {
        let isSelected = (selectedID == provider.id)
        let isActive = (activeEngineID == ActiveEngineChoice.custom(provider.id).rawID)

        return Button {
            loadProvider(provider)
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(provider.displayName)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if isActive {
                            Text("使用中")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.green)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Color.green.opacity(0.14))
                                .clipShape(Capsule())
                        }
                    }
                    Text(provider.model)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var editorPanel: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(isEditingExisting ? "编辑翻译模型" : "添加新的翻译模型")
                            .font(.system(size: 15, weight: .semibold))
                        Spacer()
                    }

                    // Provider preset selector
                    VStack(alignment: .leading, spacing: 5) {
                        Text("服务商")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        Picker("服务商", selection: $draftPreset) {
                            ForEach(ProviderPreset.allCases) { preset in
                                Text(preset.menuLabel).tag(preset)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .onChange(of: draftPreset) { oldPreset, newPreset in
                            handlePresetChange(from: oldPreset, to: newPreset)
                        }

                        if draftPreset != .custom {
                            Text("已自动配好官方地址：\(draftPreset.defaultBaseURL)")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .textSelection(.enabled)
                        }
                    }

                    // Name
                    VStack(alignment: .leading, spacing: 5) {
                        Text("显示名称（选填）")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        TextField("例如：ChatGPT、Gemini、硅基流动", text: $draftName)
                            .textFieldStyle(.roundedBorder)
                    }

                    // Base URL (ONLY shown when user chooses Custom!)
                    if draftPreset == .custom {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Base URL")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("例如：https://api.siliconflow.cn/v1（只填域名也会自动补 /v1）", text: $draftCustomBaseURL)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: draftCustomBaseURL) { _, newValue in
                                    if newValue.contains("\n") || newValue.contains("\r") || newValue.lowercased().components(separatedBy: "http").count > 2 {
                                        let cleaned = TranslationService.shared.sanitizeSingleLineURL(newValue)
                                        if cleaned != newValue {
                                            draftCustomBaseURL = cleaned
                                        }
                                    }
                                }
                        }
                    }

                    // API Key
                    VStack(alignment: .leading, spacing: 5) {
                        Text("API Key")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            Group {
                                if revealAPIKey {
                                    TextField(draftPreset.keyPlaceholder, text: $draftAPIKey)
                                } else {
                                    SecureField(draftPreset.keyPlaceholder, text: $draftAPIKey)
                                }
                            }
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: draftAPIKey) { _, newValue in
                                if newValue.contains("\n") || newValue.contains("\r") {
                                    let cleaned = TranslationService.shared.sanitizeSingleLineToken(newValue)
                                    if cleaned != newValue {
                                        draftAPIKey = cleaned
                                    }
                                }
                            }

                            Button {
                                revealAPIKey.toggle()
                            } label: {
                                Image(systemName: revealAPIKey ? "eye.slash" : "eye")
                                    .frame(width: 22)
                            }
                            .buttonStyle(.bordered)
                            .help(revealAPIKey ? "隐藏 API Key" : "显示 API Key")
                        }
                    }

                    // Model section
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("模型（Model）")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                fetchModelsNow()
                            } label: {
                                HStack(spacing: 5) {
                                    if isFetchingModels {
                                        ProgressView()
                                            .controlSize(.small)
                                    } else {
                                        Image(systemName: "arrow.clockwise")
                                    }
                                    Text(isFetchingModels ? "正在获取…" : "自动获取模型列表")
                                }
                                .font(.system(size: 12))
                            }
                            .buttonStyle(.bordered)
                            .disabled(isFetchingModels || !canFetchModels)
                        }

                        if !fetchedModels.isEmpty {
                            if fetchedModels.count > 8 {
                                TextField("搜索筛选模型（共 \(fetchedModels.count) 个）…", text: $modelFilter)
                                    .textFieldStyle(.roundedBorder)
                            }

                            Picker("从列表选择", selection: $draftModel) {
                                ForEach(filteredModels, id: \.self) { m in
                                    Text(m).tag(m)
                                }
                            }
                            .pickerStyle(.menu)
                        }

                        TextField("当前模型 ID（点上方自动获取选择，或直接手填）", text: $draftModel)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: draftModel) { _, newValue in
                                if newValue.contains("\n") || newValue.contains("\r") {
                                    let cleaned = TranslationService.shared.sanitizeSingleLineToken(newValue)
                                    if cleaned != newValue {
                                        draftModel = cleaned
                                    }
                                }
                            }
                    }

                    Toggle("该模型报错或超时时，自动用免费谷歌翻译兜底", isOn: $draftFallbackToGoogle)
                        .font(.system(size: 12.5))
                        .padding(.top, 2)

                    if !statusMessage.isEmpty {
                        statusBanner
                    }
                }
                .padding(18)
            }

            Divider()

            HStack(spacing: 10) {
                Button {
                    testTranslationNow()
                } label: {
                    HStack(spacing: 5) {
                        if isTesting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "bolt.fill")
                        }
                        Text(isTesting ? "测试中…" : "测试翻译")
                    }
                }
                .buttonStyle(.bordered)
                .disabled(isTesting || !canSaveOrTest)

                Spacer()

                if isEditingExisting {
                    Button("仅保存") {
                        saveDraft(activate: false)
                    }
                    .buttonStyle(.bordered)
                    .disabled(!canSaveOrTest)
                }

                Button("保存并设为当前引擎") {
                    saveDraft(activate: true)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!canSaveOrTest)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
    }

    private var statusBanner: some View {
        let color: Color = {
            switch statusTone {
            case .info: return .secondary
            case .success: return .green
            case .error: return .orange
            }
        }()

        let iconName: String = {
            switch statusTone {
            case .info: return "info.circle.fill"
            case .success: return "checkmark.circle.fill"
            case .error: return "exclamationmark.triangle.fill"
            }
        }()

        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: iconName)
                .foregroundStyle(color)
                .font(.system(size: 13))
                .padding(.top, 1)
            Text(statusMessage)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(color.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    // MARK: - Actions

    private func handlePresetChange(from oldPreset: ProviderPreset, to newPreset: ProviderPreset) {
        let trimmedName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedName.isEmpty || trimmedName == oldPreset.defaultDisplayName {
            draftName = newPreset.defaultDisplayName
        }
        fetchedModels = []
        modelFilter = ""
        statusMessage = ""
    }

    private func startNewDraft() {
        selectedID = nil
        draftID = UUID()
        draftPreset = .openai
        draftName = ProviderPreset.openai.defaultDisplayName
        draftCustomBaseURL = ""
        draftAPIKey = ""
        draftModel = ""
        draftFallbackToGoogle = true
        fetchedModels = []
        modelFilter = ""
        statusMessage = ""
    }

    private func loadProvider(_ provider: CustomProvider) {
        selectedID = provider.id
        draftID = provider.id
        draftPreset = provider.preset
        draftName = provider.name
        draftCustomBaseURL = (provider.preset == .custom) ? provider.baseURL : ""
        draftAPIKey = provider.apiKey
        draftModel = provider.model
        draftFallbackToGoogle = provider.fallbackToGoogle
        fetchedModels = []
        modelFilter = ""
        statusMessage = ""
    }

    private func deleteSelected() {
        guard let id = selectedID else { return }
        store.delete(id: id)
        activeEngineID = AppSettings.shared.engineChoice.rawID
        if let first = store.providers.first {
            loadProvider(first)
        } else {
            startNewDraft()
        }
        statusTone = .info
        statusMessage = "已删除该自定义模型"
    }

    private func fetchModelsNow() {
        let baseURL = effectiveDraftBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = draftAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let proto = draftPreset.apiProtocol
        guard !baseURL.isEmpty else { return }

        isFetchingModels = true
        statusTone = .info
        statusMessage = "正在向接口请求模型列表…"

        Task {
            do {
                let (models, resolved) = try await TranslationService.shared.fetchModels(
                    baseURL: baseURL,
                    apiKey: apiKey,
                    apiProtocol: proto
                )
                await MainActor.run {
                    self.isFetchingModels = false
                    if self.draftPreset == .custom {
                        self.draftCustomBaseURL = resolved
                    }
                    self.fetchedModels = models
                    self.modelFilter = ""
                    if self.draftModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let first = models.first {
                        self.draftModel = first
                    }
                    self.statusTone = .success
                    self.statusMessage = "成功获取到 \(models.count) 个模型"
                }
            } catch {
                await MainActor.run {
                    self.isFetchingModels = false
                    self.statusTone = .error
                    self.statusMessage = "自动获取模型失败：\(error.localizedDescription)（如果服务商关闭了 /models 接口，也可以直接在下方手动输入模型名）"
                }
            }
        }
    }

    private func testTranslationNow() {
        let provider = makeDraftProvider()
        isTesting = true
        statusTone = .info
        statusMessage = "正在用 \(provider.model) 试翻一句法语…"

        Task {
            let t0 = Date()
            do {
                let res = try await TranslationService.shared.translateWithCustomProvider(
                    text: "Bonjour, comment allez-vous ?",
                    provider: provider,
                    direction: .autoZhEn,
                    allowFallback: false
                )
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                await MainActor.run {
                    self.isTesting = false
                    self.statusTone = .success
                    self.statusMessage = "测试通过（\(ms)ms）！法语试翻结果：\(res.translatedText)"
                }
            } catch {
                await MainActor.run {
                    self.isTesting = false
                    self.statusTone = .error
                    self.statusMessage = "测试失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func saveDraft(activate: Bool) {
        let provider = makeDraftProvider()
        guard !provider.effectiveBaseURL.isEmpty, !provider.model.isEmpty else {
            statusTone = .error
            statusMessage = "请先把必填项填完整"
            return
        }

        store.upsert(provider)
        selectedID = provider.id
        draftID = provider.id
        draftName = provider.name
        if provider.preset == .custom {
            draftCustomBaseURL = provider.baseURL
        }

        if activate {
            AppSettings.shared.engineChoice = .custom(provider.id)
            activeEngineID = AppSettings.shared.engineChoice.rawID
            statusTone = .success
            statusMessage = "已保存「\(provider.displayName) · \(provider.model)」并切换为当前翻译引擎 ✓"
        } else {
            statusTone = .success
            statusMessage = "已保存修改 ✓"
        }
    }

    private func makeDraftProvider() -> CustomProvider {
        let rawBase = effectiveDraftBaseURL
        let cleanBase = TranslationService.shared.baseURLCandidates(for: rawBase).first
            ?? rawBase.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKey = TranslationService.shared.sanitizeSingleLineToken(draftAPIKey)
        let cleanModel = TranslationService.shared.sanitizeSingleLineToken(draftModel)
        var cleanName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanName.isEmpty {
            if !draftPreset.defaultDisplayName.isEmpty {
                cleanName = draftPreset.defaultDisplayName
            } else if let host = URL(string: cleanBase)?.host, !host.isEmpty {
                cleanName = host
            }
        }
        return CustomProvider(
            id: draftID,
            preset: draftPreset,
            name: cleanName,
            baseURL: cleanBase,
            apiKey: cleanKey,
            model: cleanModel,
            fallbackToGoogle: draftFallbackToGoogle
        )
    }
}
