import SwiftUI
import UIKit

struct SettingsView: View {
    @Binding var settings: SortSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("识别参数") {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("重复照片相似度")
                            Spacer()
                            Text("≤ \(settings.duplicateThreshold) bit")
                                .foregroundStyle(.secondary)
                                .font(.caption.monospacedDigit())
                        }
                        Slider(value: Binding(
                            get: { Double(settings.duplicateThreshold) },
                            set: { settings.duplicateThreshold = Int($0); settings.save() }
                        ), in: 3...18, step: 1)
                        Text("感知哈希汉明距离阈值，越小越严格；仅标记备查，不自动删除。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("人物 / 宠物 / 风景置信度")
                            Spacer()
                            Text("\(Int(settings.visionConfidence * 100))%")
                                .foregroundStyle(.secondary)
                                .font(.caption.monospacedDigit())
                        }
                        Slider(value: $settings.visionConfidence, in: 0.25...0.9, step: 0.05) { _ in
                            settings.save()
                        }
                        Text("端侧视觉标签的最低置信度；业务类（点歌机、香氛等）主要依赖关键词。")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    Stepper(value: $settings.minimumGroupSize, in: 1...20) {
                        HStack {
                            Text("相册最少照片数")
                            Spacer()
                            Text("\(settings.minimumGroupSize)")
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: settings.minimumGroupSize) { _ in settings.save() }
                }

                Section("分析范围") {
                    Picker("时间范围", selection: $settings.recentMonths) {
                        Text("全部照片").tag(0)
                        Text("最近 3 个月").tag(3)
                        Text("最近 6 个月").tag(6)
                        Text("最近 1 年").tag(12)
                        Text("最近 2 年").tag(24)
                    }
                    .onChange(of: settings.recentMonths) { _ in settings.save() }

                    Picker("最多分析", selection: $settings.maxAssets) {
                        Text("不限").tag(0)
                        Text("500 张").tag(500)
                        Text("2000 张").tag(2000)
                        Text("5000 张").tag(5000)
                    }
                    .onChange(of: settings.maxAssets) { _ in settings.save() }

                    Toggle("跳过已在「整理·」相册中的照片", isOn: $settings.skipAlreadySorted)
                        .onChange(of: settings.skipAlreadySorted) { _ in settings.save() }
                }

                Section("隐私与安全") {
                    Label("所有识别均调用 iPhone 内置 Vision / CoreImage 框架，照片不离开设备，不需要账号或网络。",
                          systemImage: "lock.shield")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Button("恢复默认设置") {
                        settings = .default
                        settings.save()
                    }
                    .foregroundStyle(.orange)

                    Button("打开系统照片权限设置") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }
}
