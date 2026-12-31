import SwiftUI
import UIKit

struct RuleEditorView: View {
    @Binding var ruleStore: CategoryRuleStore
    @Environment(\.dismiss) private var dismiss
    @State private var showingImport = false
    @State private var importText = ""
    @State private var importError: String?
    @State private var showingResetConfirm = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("这里的关键词与资料库《相册自动分类规则 v2.0》保持一致。改完后重新分析即生效，已整理过的照片不会重复处理。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("类别与关键词") {
                    ForEach(SortRule.allCases) { rule in
                        if rule != .screenshot && rule != .duplicate {
                            NavigationLink {
                                KeywordEditView(rule: rule, ruleStore: $ruleStore)
                            } label: {
                                HStack {
                                    Image(systemName: rule.symbol)
                                        .foregroundStyle(.blue)
                                        .frame(width: 24)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("\(rule.priority + 1). \(rule.title)")
                                            .font(.subheadline.weight(.semibold))
                                        Text(ruleStore.keywords(for: rule).joined(separator: "、"))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                    }
                }

                Section("规则同步") {
                    ShareLink(item: ruleStore.exportJSON(), subject: Text("相册整理师分类规则 v2.0")) {
                        Label("导出规则 JSON", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        importText = ""
                        showingImport = true
                    } label: {
                        Label("粘贴导入规则 JSON", systemImage: "square.and.arrow.down")
                    }
                    Button(role: .destructive) {
                        showingResetConfirm = true
                    } label: {
                        Label("恢复默认关键词", systemImage: "arrow.counterclockwise")
                    }
                }

                Section("规则文档") {
                    Link("打开资料库《相册自动分类规则（v2.0）》",
                         destination: URL(string: "https://www.workbuddy.cn/space/d/NnKHSWZ1DJTI6eT4XlIR7X")!)
                        .font(.subheadline)
                }
            }
            .navigationTitle("分类规则")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .sheet(isPresented: $showingImport) {
                NavigationStack {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("粘贴从资料库文档或导出功能得到的 JSON：")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        TextEditor(text: $importText)
                            .font(.caption.monospacedSystemFont(ofSize: 12, weight: .regular))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
                        if let importError {
                            Text(importError).font(.caption).foregroundStyle(.red)
                        }
                    }
                    .padding()
                    .navigationTitle("导入规则")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("取消") { showingImport = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("导入") {
                                if let imported = CategoryRuleStore.importJSON(importText) {
                                    ruleStore = imported
                                    ruleStore.save()
                                    showingImport = false
                                } else {
                                    importError = "JSON 格式不正确，请检查后重试。"
                                }
                            }
                        }
                    }
                }
            }
            .alert("恢复默认关键词？", isPresented: $showingResetConfirm) {
                Button("取消", role: .cancel) {}
                Button("恢复", role: .destructive) { ruleStore.reset() }
            } message: {
                Text("将把 11 个类别的关键词恢复为规则文档 v2.0 的默认配置。")
            }
        }
    }
}

// MARK: - 单个类别的关键词编辑

private struct KeywordEditView: View {
    let rule: SortRule
    @Binding var ruleStore: CategoryRuleStore
    @State private var newWord = ""

    private var words: [String] { ruleStore.keywords(for: rule) }

    var body: some View {
        List {
            Section {
                Text("画面 OCR 文字或照片文件名命中以下任一关键词，即会给「\(rule.title)」加分。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("关键词（\(words.count)）") {
                ForEach(words, id: \.self) { word in
                    HStack {
                        Text(word)
                        Spacer()
                        Button(role: .destructive) {
                            var updated = words
                            updated.removeAll { $0 == word }
                            ruleStore.setKeywords(updated, for: rule)
                            ruleStore.save()
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.plain)
                    }
                }
                .onDelete { offsets in
                    var updated = words
                    updated.remove(atOffsets: offsets)
                    ruleStore.setKeywords(updated, for: rule)
                    ruleStore.save()
                }
            }
            Section("添加关键词") {
                HStack {
                    TextField("输入新关键词", text: $newWord)
                    Button("添加") {
                        let trimmed = newWord.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, !words.contains(trimmed) else { return }
                        var updated = words
                        updated.append(trimmed)
                        ruleStore.setKeywords(updated, for: rule)
                        ruleStore.save()
                        newWord = ""
                    }
                    .disabled(newWord.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                Button("恢复本类默认关键词") {
                    ruleStore.setKeywords(rule.defaultKeywords, for: rule)
                    ruleStore.save()
                }
            }
        }
        .navigationTitle(rule.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
