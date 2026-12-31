import Foundation
import Photos
import CoreImage
import Vision
import UIKit

// MARK: - 单张图片的视觉特征

private struct LabelScore: Sendable {
    let identifier: String
    let confidence: Float
}

private struct ImageFeatures: Sendable {
    var sharpness: Double = 0
    var perceptualHash: UInt64? = nil
    var hasFace: Bool = false
    var visionLabels: [LabelScore] = []
    var ocrText: String? = nil
}

// MARK: - 端侧图像分析器（Vision / CoreImage，完全离线）

private final class ImageAnalyzer: @unchecked Sendable {
    static let shared = ImageAnalyzer()
    private let context = CIContext(options: nil)
    private let dctCos: [[Double]] = (0..<8).map { u in
        (0..<32).map { x in cos((2.0 * Double(x) + 1.0) * Double(u) * .pi / 64.0) }
    }

    func analyze(data: Data, needFace: Bool, needOCR: Bool) -> ImageFeatures {
        guard let image = UIImage(data: data, scale: 1.0),
              let cgImage = image.cgImage,
              let ciImage = CIImage(cgImage: cgImage) else { return ImageFeatures() }

        var features = ImageFeatures()
        features.sharpness = laplacianVariance(ciImage)
        features.perceptualHash = perceptualHash(ciImage)

        let vision = runVision(on: cgImage, needFace: needFace, needOCR: needOCR)
        features.hasFace = vision.hasFace
        features.visionLabels = vision.labels
        features.ocrText = vision.ocrText
        return features
    }

    /// 清晰度：灰度图 3x3 拉普拉斯卷积响应方差
    private func laplacianVariance(_ ciImage: CIImage) -> Double {
        let longest = max(ciImage.extent.width, ciImage.extent.height)
        guard longest > 0 else { return 0 }
        let scale = min(1.0, 128.0 / longest)
        let scaled = ciImage.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let mono = scaled.applyingFilter("CIPhotoEffectMono")

        guard let filter = CIFilter(name: "CIConvolution3X3") else { return 0 }
        filter.setValue(mono, forKey: kCIInputImageKey)
        filter.setValue(CIVector(values: [0, 1, 0, 1, -4, 1, 0, 1, 0], count: 9), forKey: "inputWeights")
        filter.setValue(0, forKey: "inputBias")
        guard let output = filter.outputImage,
              let cg = context.createCGImage(output, from: output.extent),
              let data = cg.dataProvider?.data,
              let ptr = CFDataGetBytePtr(data) else { return 0 }

        var sum = 0.0
        var sumSquares = 0.0
        var count = 0
        for y in 0..<cg.height {
            for x in 0..<cg.width {
                let value = Double(ptr[y * cg.bytesPerRow + x * 4])
                sum += value
                sumSquares += value * value
                count += 1
            }
        }
        guard count > 0 else { return 0 }
        let mean = sum / Double(count)
        return max(0, sumSquares / Double(count) - mean * mean)
    }

    /// 感知哈希：32x32 灰度 → 8x8 低频 DCT → 63 位指纹
    private func perceptualHash(_ ciImage: CIImage) -> UInt64? {
        let w = ciImage.extent.width
        let h = ciImage.extent.height
        guard w > 0, h > 0,
              let scaler = CIFilter(name: "CILanczosScaleTransform") else { return nil }
        let scaleX = 32.0 / w
        scaler.setValue(ciImage, forKey: kCIInputImageKey)
        scaler.setValue(scaleX, forKey: kCIInputScaleKey)
        scaler.setValue((32.0 / h) / scaleX, forKey: kCIInputAspectRatioKey)
        guard let resized = scaler.outputImage else { return nil }
        let mono = resized.applyingFilter("CIPhotoEffectMono")
        guard let cg = context.createCGImage(mono, from: mono.extent),
              let data = cg.dataProvider?.data,
              let ptr = CFDataGetBytePtr(data) else { return nil }

        var pixels = [Double](repeating: 0, count: 32 * 32)
        for y in 0..<min(32, cg.height) {
            for x in 0..<min(32, cg.width) {
                pixels[y * 32 + x] = Double(ptr[y * cg.bytesPerRow + x * 4])
            }
        }

        var coefficients = [Double]()
        coefficients.reserveCapacity(63)
        for u in 0..<8 {
            for v in 0..<8 {
                if u == 0 && v == 0 { continue }
                var total = 0.0
                for y in 0..<32 {
                    let cy = dctCos[v][y]
                    let row = y * 32
                    for x in 0..<32 {
                        total += pixels[row + x] * dctCos[u][x] * cy
                    }
                }
                let alphaU = u == 0 ? 1.0 / sqrt(2.0) : 1.0
                let alphaV = v == 0 ? 1.0 / sqrt(2.0) : 1.0
                coefficients.append(total * 0.25 * alphaU * alphaV)
            }
        }

        let median = coefficients.sorted()[coefficients.count / 2]
        var hash: UInt64 = 0
        for (i, value) in coefficients.enumerated() where value > median {
            hash |= (1 << i)
        }
        return hash
    }

    /// Vision：场景标签 + 人脸 + 中英文 OCR
    private func runVision(on cgImage: CGImage, needFace: Bool, needOCR: Bool) -> (hasFace: Bool, labels: [LabelScore], ocrText: String?) {
        let classifyRequest = VNClassifyImageRequest()
        var requests: [VNRequest] = [classifyRequest]

        let faceRequest = needFace ? VNDetectFaceRectanglesRequest() : nil
        if let faceRequest { requests.append(faceRequest) }

        let ocrRequest = needOCR ? VNRecognizeTextRequest() : nil
        if let ocrRequest {
            ocrRequest.recognitionLevel = .fast
            ocrRequest.recognitionLanguages = ["zh-Hans", "en-US"]
            requests.append(ocrRequest)
        }

        try? VNImageRequestHandler(cgImage: cgImage, options: [:]).perform(requests)

        let labels: [LabelScore] = (classifyRequest.results as? [VNClassificationObservation])?
            .prefix(8)
            .map { LabelScore(identifier: $0.identifier.lowercased(), confidence: $0.confidence) }
            ?? []

        let hasFace = (faceRequest?.results as? [VNFaceObservation])?.isEmpty == false

        var ocrText: String?
        if let observations = ocrRequest?.results as? [VNRecognizedTextObservation] {
            let text = observations.compactMap { $0.topCandidates(1).first?.string }
                .joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty { ocrText = String(text.prefix(300)) }
        }
        return (hasFace, labels, ocrText)
    }
}

// MARK: - 分类主引擎

@MainActor
enum AnalysisEngine {

    static func analyze(
        assets: [PHAsset],
        settings: SortSettings,
        ruleStore: CategoryRuleStore,
        memory: CategoryMemory,
        library: PhotoLibraryManager,
        onProgress: @escaping (AnalysisProgress) -> Void
    ) async -> AnalysisPlan {
        onProgress(AnalysisProgress(phase: "正在读取照片信息…", completed: 0, total: assets.count))

        let alreadySortedIDs = settings.skipAlreadySorted
            ? collectSortedIdentifiers()
            : []
        let screenSize = UIScreen.main.nativeBounds.size

        var records: [AssetRecord] = []
        records.reserveCapacity(assets.count)
        var toAnalyze: [(Int, PHAsset)] = []

        for asset in assets {
            if alreadySortedIDs.contains(asset.localIdentifier) { continue }
            let filename = library.originalFilename(of: asset)
            let lowerName = (filename ?? "").lowercased()
            let record = AssetRecord(
                localIdentifier: asset.localIdentifier,
                creationDate: asset.creationDate,
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight,
                mediaType: asset.mediaType,
                mediaSubtypes: asset.mediaSubtypes,
                duration: asset.duration,
                filename: filename,
                latitude: asset.location?.coordinate.latitude,
                longitude: asset.location?.coordinate.longitude,
                isScreenshot: detectScreenshot(asset: asset, filename: lowerName, screenSize: screenSize),
                isScreenRecording: detectScreenRecording(asset: asset, filename: lowerName, screenSize: screenSize)
            )
            let recordIndex = records.count
            records.append(record)
            if asset.mediaType == .image { toAnalyze.append((recordIndex, asset)) }
        }

        // 分批并发分析（每批 4 张）
        let needFace = settings.enabledRules.contains(.person)
        let needOCR = needsOCR(settings: settings)
        let batchSize = 4
        var cursor = 0
        while cursor < toAnalyze.count {
            let end = min(cursor + batchSize, toAnalyze.count)
            let batch = Array(toAnalyze[cursor..<end])

            let loaded: [(Int, Data)] = await withTaskGroup(of: (Int, Data?).self) { group in
                for (recordIndex, asset) in batch {
                    group.addTask { (recordIndex, await library.imageData(for: asset)) }
                }
                var result: [(Int, Data)] = []
                for await (recordIndex, maybeData) in group {
                    if let maybeData { result.append((recordIndex, maybeData)) }
                }
                return result
            }

            let dataByIndex = Dictionary(uniqueKeysWithValues: loaded)
            let features: [(Int, ImageFeatures)] = await withTaskGroup(of: (Int, ImageFeatures).self) { group in
                for (recordIndex, _) in batch {
                    guard let data = dataByIndex[recordIndex] else { continue }
                    group.addTask {
                        let result = await Task.detached(priority: .userInitiated) {
                            ImageAnalyzer.shared.analyze(data: data, needFace: needFace, needOCR: needOCR)
                        }.value
                        return (recordIndex, result)
                    }
                }
                var result: [(Int, ImageFeatures)] = []
                for await item in group { result.append(item) }
                return result
            }

            for (recordIndex, feature) in features {
                records[recordIndex].sharpness = feature.sharpness
                records[recordIndex].perceptualHash = feature.perceptualHash
                records[recordIndex].hasFace = feature.hasFace
                records[recordIndex].visionLabels = feature.visionLabels.map { ($0.identifier, $0.confidence) }
                records[recordIndex].ocrText = feature.ocrText
            }

            cursor = end
            onProgress(AnalysisProgress(phase: "正在端侧识别文字与画面…", completed: end, total: toAnalyze.count))
        }

        let duplicateIndices = settings.enabledRules.contains(.duplicate)
            ? markDuplicates(&records, threshold: settings.duplicateThreshold)
            : []
        assignCategories(
            &records,
            settings: settings,
            ruleStore: ruleStore,
            memory: memory,
            duplicateIndices: duplicateIndices
        )

        let groups = buildGroups(records: records, settings: settings)
        var plan = AnalysisPlan()
        plan.groups = groups
        plan.totalScanned = assets.count
        plan.skippedCount = assets.count - records.count
        plan.matchedCount = groups.reduce(0) { $0 + $1.count }
        plan.generatedAt = Date()
        onProgress(AnalysisProgress(phase: "分类方案已生成", completed: assets.count, total: max(assets.count, 1)))
        return plan
    }

    private static func needsOCR(settings: SortSettings) -> Bool {
        let ocrRules: [SortRule] = [.certificate, .karaoke, .surveillance, .fragrance, .lighting, .device]
        return ocrRules.contains { settings.enabledRules.contains($0) }
    }

    // MARK: 截图 / 录屏识别

    private static func detectScreenshot(asset: PHAsset, filename: String, screenSize: CGSize) -> Bool {
        if filename.contains("screenshot") || filename.contains("屏幕快照") || filename.contains("截屏") {
            return true
        }
        guard asset.mediaType == .image else { return false }
        let w = CGFloat(asset.pixelWidth)
        let h = CGFloat(asset.pixelHeight)
        return (abs(w - screenSize.width) <= 2 && abs(h - screenSize.height) <= 2)
            || (abs(w - screenSize.height) <= 2 && abs(h - screenSize.width) <= 2)
    }

    private static func detectScreenRecording(asset: PHAsset, filename: String, screenSize: CGSize) -> Bool {
        guard asset.mediaType == .video else { return false }
        if filename.contains("screen recording") || filename.contains("录屏") { return true }
        return abs(CGFloat(asset.pixelWidth) - screenSize.width) <= 2
            && abs(CGFloat(asset.pixelHeight) - screenSize.height) <= 2
    }

    private static func collectSortedIdentifiers() -> Set<String> {
        let collections = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        var ids = Set<String>()
        collections.enumerateObjects { collection, _, _ in
            guard (collection.localizedTitle ?? "").hasPrefix("整理·") else { return }
            PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in
                ids.insert(asset.localIdentifier)
            }
        }
        return ids
    }

    // MARK: 重复照片检测

    private static func markDuplicates(_ records: inout [AssetRecord], threshold: Int) -> Set<Int> {
        struct BucketKey: Hashable { let size: String; let day: String }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"

        var buckets: [BucketKey: [Int]] = [:]
        for idx in records.indices {
            guard records[idx].perceptualHash != nil else { continue }
            let size = "\(records[idx].pixelWidth)x\(records[idx].pixelHeight)"
            let day = records[idx].creationDate.map { formatter.string(from: $0) } ?? "unknown"
            buckets[BucketKey(size: size, day: day), default: []].append(idx)
        }

        var duplicates = Set<Int>()
        for (_, indices) in buckets where indices.count >= 2 {
            var remaining = indices
            while remaining.count >= 2 {
                let anchor = remaining.removeFirst()
                var cluster = [anchor]
                var cursor = 0
                while cursor < remaining.count {
                    let other = remaining[cursor]
                    if let ha = records[anchor].perceptualHash,
                       let hb = records[other].perceptualHash,
                       (ha ^ hb).nonzeroBitCount <= threshold {
                        cluster.append(other)
                        remaining.remove(at: cursor)
                    } else {
                        cursor += 1
                    }
                }
                if cluster.count >= 2 {
                    let keeper = cluster.max { records[$0].sharpness < records[$1].sharpness } ?? anchor
                    for idx in cluster where idx != keeper {
                        records[idx].matchedRules.append(.duplicate)
                        duplicates.insert(idx)
                    }
                }
            }
        }
        return duplicates
    }

    // MARK: 按规则表与优先级裁决类别

    private static func assignCategories(
        _ records: inout [AssetRecord],
        settings: SortSettings,
        ruleStore: CategoryRuleStore,
        memory: CategoryMemory,
        duplicateIndices: Set<Int>
    ) {
        let enabled = settings.enabledRules
        let confidence = Float(settings.visionConfidence)

        for i in 0..<records.count {
            let record = records[i]
            var chosen: SortRule?

            // 1. 截图与录屏（最高优先）
            if enabled.contains(.screenshot) && (record.isScreenshot || record.isScreenRecording) {
                chosen = .screenshot
            }
            // 2. 重复照片
            if chosen == nil && enabled.contains(.duplicate) && duplicateIndices.contains(i) {
                chosen = .duplicate
            }
            // 3. 用户校正样本记忆（最高业务权重）
            if chosen == nil, let remembered = memory.rememberedRule(hash: record.perceptualHash, ocrText: record.ocrText),
               enabled.contains(remembered), remembered != .screenshot, remembered != .duplicate {
                chosen = remembered
            }
            // 4. 按优先级表逐个评分，取第一个达到阈值的类别
            if chosen == nil {
                for rule in SortRule.allCases where enabled.contains(rule) {
                    if rule == .screenshot || rule == .duplicate { continue }
                    let score = score(for: rule, record: record, store: ruleStore, confidence: confidence)
                    if score >= 3 {
                        chosen = rule
                        break
                    }
                }
            }

            if let chosen {
                records[i].assignedRule = chosen
                records[i].targetAlbum = chosen.albumName
                records[i].matchedRules.append(chosen)
            }
        }
    }

    /// 证据打分：OCR/文件名关键词、Vision 标签、人脸与画面特征
    private static func score(
        for rule: SortRule,
        record: AssetRecord,
        store: CategoryRuleStore,
        confidence: Float
    ) -> Int {
        let ocr = (record.ocrText ?? "").lowercased()
        let filename = (record.filename ?? "").lowercased()
        let keywords = store.keywords(for: rule)
        var score = 0
        var keywordHits = 0
        var filenameHit = false

        for raw in keywords {
            let word = raw.lowercased()
            if !ocr.isEmpty && ocr.contains(word) { keywordHits += 1 }
            if !filename.isEmpty && filename.contains(word) { filenameHit = true }
        }
        if filenameHit { score += 4 }
        if keywordHits > 0 { score += min(keywordHits, 2) * 3 }

        let strongVisual = record.visionLabels.contains { label, conf in
            conf >= confidence && rule.visualHints.contains { hint in label.contains(hint) }
        }

        switch rule {
        case .person:
            if record.hasFace { score += 5 }
        case .pet, .scenery:
            if strongVisual { score += 4 }
        case .certificate:
            if strongVisual && ocr.count >= 8 { score += 2 }
        case .surveillance:
            if containsTimestamp(ocr) { score += 2 }
        case .lighting:
            if ocr.range(of: "\\b\\d{3,4}k\\b", options: .regularExpression) != nil {
                score += 3
            }
        default:
            break
        }

        // 业务特定物体必须有文字/文件名证据，视觉标签只做辅助加分，避免误判
        let businessRules: [SortRule] = [.certificate, .karaoke, .surveillance, .fragrance, .lighting, .device]
        if businessRules.contains(rule) && keywordHits == 0 && !filenameHit {
            return 0
        }
        if strongVisual && businessRules.contains(rule) { score += 1 }
        return score
    }

    private static func containsTimestamp(_ text: String) -> Bool {
        text.range(of: "20\\d{2}[-/.]\\d{1,2}[-/.]\\d{1,2}", options: .regularExpression) != nil
            || text.range(of: "\\d{2}:\\d{2}:\\d{2}", options: .regularExpression) != nil
    }

    // MARK: 组装相册分组

    private static func buildGroups(records: [AssetRecord], settings: SortSettings) -> [AlbumGroup] {
        var grouped: [String: AlbumGroup] = [:]
        for record in records {
            guard let rule = record.assignedRule, let name = record.targetAlbum else { continue }
            if var group = grouped[name] {
                group.records.append(record)
                grouped[name] = group
            } else {
                grouped[name] = AlbumGroup(id: name, name: name, rule: rule, records: [record])
            }
        }
        return Array(grouped.values)
            .filter { $0.count >= settings.minimumGroupSize }
            .sorted { $0.rule.priority < $1.rule.priority }
    }
}
