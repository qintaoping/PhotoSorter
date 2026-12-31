import SwiftUI
import Photos
import UIKit

struct PlanView: View {
    let plan: AnalysisPlan
    let library: PhotoLibraryManager
    @Binding var memory: CategoryMemory
    let onComplete: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var groups: [AlbumGroup] = []
    @State private var selectedGroups: Set<String> = []
    @State private var expandedGroups: Set<String> = []
    @State private var confirming = false
    @State private var isApplying = false
    @State private var applyProgress: (done: Int, total: Int) = (0, 0)
    @State private var applyError: String?

    private let thumbColumns = [GridItem(.adaptive(minimum: 72), spacing: 4)]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                summary
                Divider()
                if isApplying {
                    applyingView
                } else {
                    groupList
                }
            }
            .navigationTitle("分类预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("返回") { dismiss() }.disabled(isApplying)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认整理") { confirming = true }
                        .disabled(selectedGroups.isEmpty || isApplying)
                }
            }
            .onAppear {
                groups = plan.sortedGroups
                selectedGroups = Set(groups.map(\.id))
            }
            .alert("确认执行整理？", isPresented: $confirming) {
                Button("取消", role: .cancel) {}
                Button("确认") { applyPlan() }
            } message: {
                Text("将新建 \(selectedGroups.count) 个「整理·」相册，并添加 \(selectedCount) 张照片。原照片不会被删除或移出原有相册。")
            }
            .alert("执行失败", isPresented: .constant(applyError != nil)) {
                Button("知道了") { applyError = nil }
            } message: {
                Text(applyError ?? "")
            }
        }
    }

    private var selectedCount: Int {
        groups.filter { selectedGroups.contains($0.id) }.reduce(0) { $0 + $1.count }
    }

    private var summary: some View {
        VStack(spacing: 10) {
            HStack(spacing: 0) {
                stat("\(plan.totalScanned)", label: "扫描照片")
                Divider().frame(height: 36)
                stat("\(groups.count)", label: "建议相册")
                Divider().frame(height: 36)
                stat("\(selectedCount)", label: "将整理")
            }
            Text("可逐组勾选或手动改判类别；改判会自动记入样本记忆，下次相似照片将自动归类。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 14)
        .padding(.horizontal)
    }

    private func stat(_ value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var groupList: some View {
        List {
            Section {
                ForEach(groups) { group in
                    DisclosureGroup(
                        isExpanded: Binding(
                            get: { expandedGroups.contains(group.id) },
                            set: { isOn in
                                if isOn { expandedGroups.insert(group.id) }
                                else { expandedGroups.remove(group.id) }
                            }
                        )
                    ) {
                        LazyVGrid(columns: thumbColumns, spacing: 4) {
                            ForEach(group.records.prefix(15)) { record in
                                ThumbnailView(localIdentifier: record.localIdentifier)
                            }
                        }
                        if group.records.count > 15 {
                            Text("等共 \(group.records.count) 张")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 4)
                        }
                        Menu {
                            ForEach(SortRule.allCases) { option in
                                Button {
                                    reassign(group, to: option)
                                } label: {
                                    Label(option.title, systemImage: option.symbol)
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "arrow.left.arrow.right")
                                Text("改判整组类别")
                            }
                            .font(.caption)
                            .foregroundStyle(.blue)
                            .padding(.top, 8)
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Button {
                                if selectedGroups.contains(group.id) {
                                    selectedGroups.remove(group.id)
                                } else {
                                    selectedGroups.insert(group.id)
                                }
                            } label: {
                                Image(systemName: selectedGroups.contains(group.id)
                                      ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selectedGroups.contains(group.id) ? .blue : .secondary)
                                    .font(.title3)
                            }
                            .buttonStyle(.plain)

                            Image(systemName: group.rule.symbol)
                                .foregroundStyle(.blue)
                                .frame(width: 24)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.name)
                                    .font(.subheadline.weight(.semibold))
                                Text("优先级 \(group.rule.priority + 1) · \(group.rule.title)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(group.count)")
                                .font(.subheadline.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                }
            } header: {
                HStack {
                    Text("待创建相册（按优先级排列）")
                    Spacer()
                    Button(selectedGroups.count == groups.count ? "全不选" : "全选") {
                        if selectedGroups.count == groups.count {
                            selectedGroups.removeAll()
                        } else {
                            selectedGroups = Set(groups.map(\.id))
                        }
                    }
                    .font(.caption)
                }
            } footer: {
                if plan.matchedCount < plan.totalScanned - plan.skippedCount {
                    Text("另有 \(plan.totalScanned - plan.skippedCount - plan.matchedCount) 张照片证据不足，未自动归类，可之后再手动整理。")
                        .font(.caption)
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private var applyingView: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView(value: Double(applyProgress.done), total: Double(max(applyProgress.total, 1)))
                .padding(.horizontal, 40)
            Text("正在创建相册并整理照片…").font(.headline)
            Text("\(applyProgress.done) / \(applyProgress.total) 个相册")
                .font(.caption).foregroundStyle(.secondary)
            Spacer()
        }
    }

    private func reassign(_ group: AlbumGroup, to rule: SortRule) {
        let allRecords = groups.flatMap(\.records)
        let hashes = Dictionary(uniqueKeysWithValues: allRecords.compactMap { r in
            r.perceptualHash.map { (r.localIdentifier, $0) }
        })
        let ocrByID = Dictionary(uniqueKeysWithValues: allRecords.compactMap { r in
            r.ocrText.map { (r.localIdentifier, $0) }
        })

        var moved = group.records
        for i in 0..<moved.count {
            moved[i].assignedRule = rule
            moved[i].targetAlbum = rule.albumName
            moved[i].matchedRules = [rule]
        }
        memory.remember(
            identifiers: moved.map(\.localIdentifier),
            rule: rule,
            hashes: hashes,
            ocrByID: ocrByID
        )

        let others = groups.filter { $0.id != group.id }
        let mergedGroup = AlbumGroup(id: rule.albumName, name: rule.albumName, rule: rule, records: moved)
        var rebuilt: [String: AlbumGroup] = [:]
        for item in others + [mergedGroup] {
            if var existing = rebuilt[item.name] {
                existing.records.append(contentsOf: item.records)
                rebuilt[item.name] = existing
            } else {
                rebuilt[item.name] = AlbumGroup(id: item.name, name: item.name, rule: item.rule, records: item.records)
            }
        }
        groups = Array(rebuilt.values).sorted { $0.rule.priority < $1.rule.priority }
        selectedGroups = Set(groups.map(\.id))
        expandedGroups.insert(rule.albumName)
    }

    private func applyPlan() {
        isApplying = true
        applyProgress = (0, selectedGroups.count)
        let chosen = groups.filter { selectedGroups.contains($0.id) }
        let reducedPlan = AnalysisPlan(
            groups: chosen,
            totalScanned: plan.totalScanned,
            matchedCount: chosen.reduce(0) { $0 + $1.count },
            skippedCount: plan.skippedCount,
            generatedAt: plan.generatedAt
        )
        Task { @MainActor in
            do {
                let added = try await library.apply(plan: reducedPlan) { done, total in
                    self.applyProgress = (done, total)
                }
                onComplete("已整理 \(added) 张照片到 \(chosen.count) 个相册")
                dismiss()
            } catch {
                applyError = error.localizedDescription
                isApplying = false
            }
        }
    }
}

// MARK: - 缩略图视图

private struct ThumbnailView: View {
    let localIdentifier: String
    @State private var image: UIImage?
    private static let cache = NSCache<NSString, UIImage>()

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.secondary.opacity(0.12)
                    .overlay(Image(systemName: "photo").foregroundStyle(.tertiary))
            }
        }
        .frame(width: 72, height: 72)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .task {
            let key = localIdentifier as NSString
            if let cached = Self.cache.object(forKey: key) {
                image = cached
                return
            }
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else { return }
            let options = PHImageRequestOptions()
            options.deliveryMode = .opportunistic
            options.resizeMode = .fast
            options.isNetworkAccessAllowed = false
            let result = await withCheckedContinuation { continuation in
                PHImageManager.default().requestImage(
                    for: asset,
                    targetSize: CGSize(width: 144, height: 144),
                    contentMode: .aspectFill,
                    options: options
                ) { img, _ in continuation.resume(returning: img) }
            }
            if let result {
                Self.cache.setObject(result, forKey: key)
                await MainActor.run { image = result }
            }
        }
    }
}
