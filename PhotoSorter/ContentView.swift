import SwiftUI
import Photos

struct ContentView: View {
    @EnvironmentObject private var library: PhotoLibraryManager
    @State private var settings = SortSettings.load()
    @State private var ruleStore = CategoryRuleStore.load()
    @State private var memory = CategoryMemory.load()
    @State private var plan: AnalysisPlan?
    @State private var isAnalyzing = false
    @State private var progress = AnalysisProgress()
    @State private var showingSettings = false
    @State private var showingRuleEditor = false
    @State private var errorMessage: String?
    @State private var applyMessage: String?

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    permissionNotice
                    ruleGrid
                    ruleSourceLink
                    safetyNote
                    analyzeButton
                    if let applyMessage {
                        Label(applyMessage, systemImage: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.green)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding()
            }
            .navigationTitle("相册整理师")
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showingRuleEditor = true
                    } label: {
                        Image(systemName: "list.bullet.rectangle")
                    }
                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView(settings: $settings)
            }
            .sheet(isPresented: $showingRuleEditor) {
                RuleEditorView(ruleStore: $ruleStore)
            }
            .sheet(item: $plan) { readyPlan in
                PlanView(plan: readyPlan, library: library, memory: $memory) { message in
                    applyMessage = message
                }
            }
            .alert("提示", isPresented: .constant(errorMessage != nil)) {
                Button("知道了") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .task { library.refreshAuthorization() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.blue)
                    .frame(width: 52, height: 52)
                    .background(.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 3) {
                    Text("11 类自动归档")
                        .font(.title2.bold())
                    Text("人物 · 宠物 · 风景 · 设备 · 香氛 · 灯光 · 监控 · 点歌机 · 证件 …")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Label("全部识别在 iPhone 本地完成，照片不会上传", systemImage: "lock.shield")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var permissionNotice: some View {
        if !library.canRead {
            VStack(spacing: 12) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 40))
                    .foregroundStyle(.blue)
                Text("需要访问你的相册才能自动分类")
                    .font(.headline)
                Text("应用只读取照片并在本地分析，不删除、不修改原图，也不联网上传。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("允许访问相册") {
                    Task {
                        let status = await library.requestAccess()
                        if status == .denied || status == .restricted {
                            errorMessage = "相册访问被拒绝，请到「设置 → 隐私与安全性 → 照片」中开启。"
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(.blue.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
        } else if library.authorizationStatus == .limited {
            HStack {
                Image(systemName: "info.circle")
                Text("当前仅允许访问部分照片，可在系统设置中选择「所有照片」")
                    .font(.footnote)
            }
            .foregroundStyle(.orange)
            .padding(12)
            .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
        }
    }

    private var ruleGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("分类类别（按优先级排列）")
                    .font(.headline)
                Spacer()
                Text("已启用 \(settings.enabledRules.count)/11")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(SortRule.allCases) { rule in
                    let isOn = settings.enabledRules.contains(rule)
                    Button {
                        withAnimation(.easeInOut(duration: 0.15)) {
                            if isOn { settings.enabledRules.remove(rule) }
                            else { settings.enabledRules.insert(rule) }
                            settings.save()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Image(systemName: rule.symbol)
                                    .font(.title3)
                                    .foregroundStyle(isOn ? .blue : .secondary)
                                Spacer()
                                Text("\(rule.priority + 1)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(isOn ? .blue : .secondary.opacity(0.5))
                            }
                            Text(rule.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(rule.subtitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, minHeight: 100, alignment: .top)
                        .background(isOn ? Color.blue.opacity(0.08) : Color.secondary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 13))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13)
                                .stroke(isOn ? Color.blue.opacity(0.45) : Color.clear, lineWidth: 1.5)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var ruleSourceLink: some View {
        Button {
            showingRuleEditor = true
        } label: {
            HStack {
                Image(systemName: "doc.text")
                Text("编辑分类关键词 / 导入导出规则")
                Spacer()
                Image(systemName: "chevron.right")
            }
            .font(.subheadline)
            .padding(12)
            .background(.blue.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
    }

    private var safetyNote: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hand.raised.app")
                .foregroundStyle(.green)
            Text("只新建「整理·」相册并添加照片，绝不删除原图。重复照片仅标记备查；证件照片全程本机处理，不提取号码、不联网。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(.green.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
    }

    private var analyzeButton: some View {
        VStack(spacing: 12) {
            Button {
                startAnalysis()
            } label: {
                HStack {
                    if isAnalyzing {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "wand.and.stars")
                    }
                    Text(isAnalyzing ? "正在分析…" : "开始智能分类")
                        .fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isAnalyzing || !library.canRead || settings.enabledRules.isEmpty)

            if isAnalyzing || progress.completed > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(progress.phase).font(.caption)
                        Spacer()
                        Text("\(progress.completed) / \(progress.total)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: progress.fraction)
                }
            }
        }
    }

    private func startAnalysis() {
        guard library.canRead, !settings.enabledRules.isEmpty else { return }
        isAnalyzing = true
        applyMessage = nil
        progress = AnalysisProgress(phase: "准备中…", completed: 0, total: 0)
        Task { @MainActor in
            let assets = library.fetchAssets(settings: settings)
            let result = await AnalysisEngine.analyze(
                assets: assets,
                settings: settings,
                ruleStore: ruleStore,
                memory: memory,
                library: library
            ) { newProgress in
                Task { @MainActor in self.progress = newProgress }
            }
            isAnalyzing = false
            plan = result
        }
    }
}

extension AnalysisPlan: Identifiable {
    public var id: Date { generatedAt }
}
