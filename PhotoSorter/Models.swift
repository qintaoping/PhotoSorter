import Foundation
import Photos
import UIKit

// MARK: - 分类清单（顺序即裁决优先级，与资料库《相册自动分类规则 v2.0》一致）

enum SortRule: String, CaseIterable, Identifiable, Codable {
    case screenshot
    case duplicate
    case certificate
    case karaoke
    case surveillance
    case fragrance
    case lighting
    case device
    case person
    case pet
    case scenery

    var id: String { rawValue }

    var priority: Int { SortRule.allCases.firstIndex(of: self) ?? 0 }

    var title: String {
        switch self {
        case .screenshot:   return "截图与录屏"
        case .duplicate:    return "重复照片"
        case .certificate:  return "证件"
        case .karaoke:      return "点歌机"
        case .surveillance: return "监控"
        case .fragrance:    return "香氛"
        case .lighting:     return "灯光"
        case .device:       return "设备"
        case .person:       return "人物"
        case .pet:          return "宠物"
        case .scenery:      return "风景"
        }
    }

    var subtitle: String {
        switch self {
        case .screenshot:   return "屏幕截图与录屏单独收纳"
        case .duplicate:    return "感知哈希比对，仅标记备查"
        case .certificate:  return "证件类敏感照片优先隔离"
        case .karaoke:      return "点歌界面 / 歌名 / 包厢识别"
        case .surveillance: return "监控画面 / 通道 / 时间戳"
        case .fragrance:    return "香氛 / 香薰 / 扩香器材"
        case .lighting:     return "灯光 / 调光 / 色温设备"
        case .device:       return "设备编号 / 型号 / 器材"
        case .person:       return "端侧人脸检测"
        case .pet:          return "猫狗等宠物识别"
        case .scenery:      return "山水天空花草识别"
        }
    }

    var symbol: String {
        switch self {
        case .screenshot:   return "camera.viewfinder"
        case .duplicate:    return "square.on.square"
        case .certificate:  return "creditcard"
        case .karaoke:      return "music.mic"
        case .surveillance: return "video.fill"
        case .fragrance:    return "wind"
        case .lighting:     return "lightbulb"
        case .device:       return "cpu"
        case .person:       return "person.2"
        case .pet:          return "pawprint"
        case .scenery:      return "mountain.2"
        }
    }

    var albumName: String {
        switch self {
        case .screenshot: return "整理·截图与录屏"
        case .duplicate:  return "整理·重复备查"
        default:          return "整理·\(title)"
        }
    }

    /// 可从设置页修改的默认关键词表
    var defaultKeywords: [String] {
        switch self {
        case .screenshot:
            return ["Screenshot", "屏幕快照", "截屏", "Screen Recording", "录屏"]
        case .duplicate:
            return []
        case .certificate:
            return ["身份证", "护照", "驾驶证", "行驶证", "营业执照", "户口本",
                    "港澳通行证", "社保卡", "医保卡", "证件", "姓名", "性别", "出生",
                    "公民身份号码", "ID CARD", "PASSPORT", "LICENSE"]
        case .karaoke:
            return ["点歌", "已点", "歌名", "歌手", "切歌", "曲目", "包厢", "房号",
                    "播放列表", "KTV", "点唱", "待唱", "原唱", "伴唱", "KARAOKE", "KARAOK"]
        case .surveillance:
            return ["监控", "录像", "通道", "CH01", "CAM", "REC", "CCTV", "NVR",
                    "DVR", "实时预览", "回放", "摄像头"]
        case .fragrance:
            return ["香氛", "香薰", "扩香", "芳香", "精油", "藤条", "香型", "留香",
                    "AROMA", "DIFFUSER", "FRAGRANCE", "SCENT", "CANDLE"]
        case .lighting:
            return ["灯光", "调光", "色温", "亮度", "开灯", "关灯", "场景模式",
                    "DMX", "RGB", "LIGHT", "DIMMER", "CCT"]
        case .device:
            return ["设备", "编号", "资产", "型号", "SN", "序列号", "功率", "电压",
                    "参数", "说明书", "路由器", "交换机", "功放", "音响", "投影",
                    "面板", "插座", "空调", "电视", "机顶盒", "DEVICE", "MODEL", "SERIAL"]
        case .person:
            return ["face", "人像", "合影"]
        case .pet:
            return ["cat", "dog", "kitten", "puppy", "rabbit", "hamster", "bird",
                    "fish", "tabby", "poodle", "宠物", "猫", "狗"]
        case .scenery:
            return ["mountain", "sea", "ocean", "beach", "forest", "lake", "sunset",
                    "sunrise", "valley", "sky", "cloud", "river", "island", "snow",
                    "waterfall", "flower", "garden", "风景"]
        }
    }

    /// 非 OCR 的视觉辅助词（仅作加分，不单独触发分类）
    var visualHints: [String] {
        switch self {
        case .certificate:  return ["card", "document", "paper", "book", "id"]
        case .karaoke:      return ["tv", "monitor", "screen", "microphone"]
        case .surveillance: return ["camera", "monitor", "screen", "cctv"]
        case .fragrance:    return ["perfume", "bottle", "candle", "vase", "jar"]
        case .lighting:     return ["lamp", "light", "lantern", "chandelier", "spotlight"]
        case .device:       return ["tv", "monitor", "computer", "keyboard", "printer", "radio", "camera"]
        case .pet:          return ["cat", "dog", "kitten", "puppy", "rabbit", "hamster", "bird", "goldfish", "tabby", "poodle"]
        case .scenery:      return ["mountain", "sea", "ocean", "beach", "forest", "lake", "sunset", "sunrise", "valley", "sky", "cloud", "river", "island", "snow", "waterfall", "flower", "garden"]
        default:            return []
        }
    }
}

// MARK: - 可编辑分类规则表（与资料库文档 v2.0 一致）

struct CategoryRuleStore: Codable {
    var version: String = "2.0"
    var keywords: [String: [String]] = SortRule.allCases.reduce(into: [:]) { result, rule in
        result[rule.rawValue] = rule.defaultKeywords
    }

    static let storageKey = "PhotoSorter.categoryRules.v2"

    static func load() -> CategoryRuleStore {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let store = try? JSONDecoder().decode(CategoryRuleStore.self, from: data) else {
            return CategoryRuleStore()
        }
        // 补齐新版新增类别的关键词
        var merged = CategoryRuleStore()
        for rule in SortRule.allCases {
            if let saved = store.keywords[rule.rawValue] {
                merged.keywords[rule.rawValue] = saved
            }
        }
        return merged
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    func keywords(for rule: SortRule) -> [String] {
        keywords[rule.rawValue] ?? rule.defaultKeywords
    }

    mutating func setKeywords(_ words: [String], for rule: SortRule) {
        keywords[rule.rawValue] = words
    }

    mutating func reset() {
        keywords = SortRule.allCases.reduce(into: [:]) { result, rule in
            result[rule.rawValue] = rule.defaultKeywords
        }
        save()
    }

    func exportJSON() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    static func importJSON(_ text: String) -> CategoryRuleStore? {
        guard let data = text.data(using: .utf8),
              let imported = try? JSONDecoder().decode(CategoryRuleStore.self, from: data) else {
            return nil
        }
        var merged = CategoryRuleStore()
        for rule in SortRule.allCases {
            if let words = imported.keywords[rule.rawValue] {
                merged.keywords[rule.rawValue] = words
            }
        }
        return merged
    }
}

// MARK: - 用户校正样本记忆（越用越准）

struct CategorySample: Codable, Identifiable {
    let id: String
    var rule: SortRule
    var hash: UInt64?
    var ocrText: String?
    var updatedAt: Date = Date()
}

struct CategoryMemory: Codable {
    var samples: [CategorySample] = []
    static let storageKey = "PhotoSorter.categoryMemory.v2"

    static func load() -> CategoryMemory {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let memory = try? JSONDecoder().decode(CategoryMemory.self, from: data) else {
            return CategoryMemory()
        }
        return memory
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    /// 相似画面（感知哈希近似 或 OCR 高度重合）优先继承用户校正过的类别
    func rememberedRule(hash: UInt64?, ocrText: String?) -> SortRule? {
        guard hash != nil || (ocrText?.isEmpty == false) else { return nil }
        for sample in samples {
            if let h = hash, let sh = sample.hash, (h ^ sh).nonzeroBitCount <= 5 {
                return sample.rule
            }
            if let ocr = ocrText, let socr = sample.ocrText,
               !ocr.isEmpty, !socr.isEmpty,
               ocr == socr || ocr.contains(socr) || socr.contains(ocr) {
                return sample.rule
            }
        }
        return nil
    }

    mutating func remember(identifiers: [String], rule: SortRule, hashes: [String: UInt64], ocrByID: [String: String]) {
        for id in identifiers.prefix(8) {
            let sample = CategorySample(
                id: id,
                rule: rule,
                hash: hashes[id],
                ocrText: ocrByID[id]
            )
            if let idx = samples.firstIndex(where: { $0.id == id }) {
                samples[idx] = sample
            } else {
                samples.append(sample)
            }
        }
        if samples.count > 500 { samples = Array(samples.suffix(500)) }
        save()
    }
}

// MARK: - 用户设置

struct SortSettings: Codable {
    var enabledRules: Set<SortRule> = Set(SortRule.allCases)
    /// 感知汉明距离阈值，越小越严格（建议 3~18，默认 8）
    var duplicateThreshold: Int = 8
    /// Vision 场景标签最低置信度
    var visionConfidence: Double = 0.45
    /// 每个类别至少多少张才建立相册（默认 1）
    var minimumGroupSize: Int = 1
    var recentMonths: Int = 0
    var maxAssets: Int = 0
    var skipAlreadySorted: Bool = true

    static let `default` = SortSettings()

    static func load() -> SortSettings {
        guard let data = UserDefaults.standard.data(forKey: "PhotoSorter.settings"),
              let settings = try? JSONDecoder().decode(SortSettings.self, from: data) else {
            return .default
        }
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "PhotoSorter.settings")
        }
    }
}

// MARK: - 单张照片分析结果

struct AssetRecord: Identifiable {
    let localIdentifier: String
    let creationDate: Date?
    let pixelWidth: Int
    let pixelHeight: Int
    let mediaType: PHAssetMediaType
    let mediaSubtypes: PHAssetMediaSubtype
    let duration: TimeInterval
    let filename: String?
    let latitude: Double?
    let longitude: Double?

    var isScreenshot: Bool = false
    var isScreenRecording: Bool = false
    var hasFace: Bool = false
    var visionLabels: [(String, Float)] = []
    var ocrText: String? = nil
    var sharpness: Double = 0
    var perceptualHash: UInt64? = nil

    /// 最终归入的相册；nil 表示未匹配，留待人工确认
    var targetAlbum: String? = nil
    var assignedRule: SortRule? = nil
    var matchedRules: [SortRule] = []

    var id: String { localIdentifier }

    var isVideo: Bool {
        mediaType == .video || mediaSubtypes.contains(.photoLive)
            || mediaSubtypes.contains(.videoHighFrameRate)
            || mediaSubtypes.contains(.videoTimelapse)
    }
}

// MARK: - 分组结果

struct AlbumGroup: Identifiable {
    let id: String
    let name: String
    let rule: SortRule
    var records: [AssetRecord]
    var note: String? = nil

    var count: Int { records.count }
}

// MARK: - 分析计划

struct AnalysisPlan {
    var groups: [AlbumGroup] = []
    var totalScanned: Int = 0
    var matchedCount: Int = 0
    var skippedCount: Int = 0
    var generatedAt: Date = Date()

    var sortedGroups: [AlbumGroup] {
        groups.sorted { $0.rule.priority < $1.rule.priority }
    }
}

// MARK: - 分析进度

struct AnalysisProgress {
    var phase: String = ""
    var completed: Int = 0
    var total: Int = 0
    var fraction: Double {
        guard total > 0 else { return 0 }
        return Double(completed) / Double(total)
    }
}
