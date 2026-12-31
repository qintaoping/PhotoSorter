import Foundation
import Photos
import UIKit

@MainActor
final class PhotoLibraryManager: ObservableObject {
    @Published private(set) var authorizationStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)

    private let imageManager = PHImageManager.default()
    private let thumbnailCache = NSCache<NSString, UIImage>()

    init() {
        thumbnailCache.countLimit = 400
    }

    // MARK: 权限

    func requestAccess() async -> PHAuthorizationStatus {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        authorizationStatus = status
        return status
    }

    func refreshAuthorization() {
        authorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    var canRead: Bool {
        authorizationStatus == .authorized || authorizationStatus == .limited
    }

    // MARK: 读取照片

    /// 按设置拉取待分析的照片。仅读取元数据，不导出图片内容。
    func fetchAssets(settings: SortSettings) -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeHiddenAssets = false
        options.includeAllBurstAssets = false

        if settings.recentMonths > 0,
           let monthsAgo = Calendar.current.date(byAdding: .month, value: -settings.recentMonths, to: Date()) {
            options.predicate = NSPredicate(format: "creationDate >= %@", monthsAgo as NSDate)
        }

        let result = PHAsset.fetchAssets(with: options)
        var assets: [PHAsset] = []
        assets.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            assets.append(asset)
        }

        if settings.maxAssets > 0 && assets.count > settings.maxAssets {
            assets = Array(assets.prefix(settings.maxAssets))
        }
        return assets
    }

    /// 获取照片的原始文件名（用于识别截图 / 录屏，无需读取像素）
    func originalFilename(of asset: PHAsset) -> String? {
        let resources = PHAssetResource.assetResources(for: asset)
        return resources.first(where: { $0.type == .photo || $0.type == .video })?.originalFilename
            ?? resources.first?.originalFilename
    }

    /// 获取图片像素数据，用于 Vision / 清晰度 / 感知哈希分析（纯读取，不依赖主 Actor 状态）
    nonisolated func imageData(for asset: PHAsset) async -> Data? {
        let options = PHImageRequestOptions()
        options.version = .current
        options.deliveryMode = .fastFormat
        options.isNetworkAccessAllowed = false
        options.resizeMode = .fast
        options.isSynchronous = false

        return await withCheckedContinuation { continuation in
            imageManager.requestImageDataAndOrientation(
                for: asset,
                options: options
            ) { data, _, _, info in
                if let data, info?[PHImageErrorKey] == nil {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    /// 异步加载列表缩略图，带内存缓存
    func thumbnail(for asset: PHAsset, size: CGSize = CGSize(width: 160, height: 160)) async -> UIImage? {
        let key = "\(asset.localIdentifier)_\(Int(size.width))" as NSString
        if let cached = thumbnailCache.object(forKey: key) { return cached }

        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false

        return await withCheckedContinuation { continuation in
            imageManager.requestImage(
                for: asset,
                targetSize: size,
                contentMode: .aspectFill,
                options: options
            ) { image, _ in
                if let image {
                    self.thumbnailCache.setObject(image, forKey: key)
                }
                continuation.resume(returning: image)
            }
        }
    }

    // MARK: 相册操作

    func findAlbum(named title: String) -> PHAssetCollection? {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "localizedTitle == %@", title)
        let collections = PHAssetCollection.fetchAssetCollections(
            with: .album,
            subtype: .any,
            options: options
        )
        return collections.firstObject
    }

    /// 确保目标相册存在；返回相册本地标识
    func ensureAlbum(named title: String) async throws -> String {
        if let existing = findAlbum(named: title) {
            return existing.localIdentifier
        }
        var createdIdentifier: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            createdIdentifier = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let identifier = createdIdentifier else {
            throw PhotoLibraryError.albumCreationFailed(title)
        }
        return identifier
    }

    /// 将计划中的照片添加到对应分类相册（只添加，不删除、不移动出原相册）
    /// - Returns: 实际成功写入的照片条数
    func apply(plan: AnalysisPlan, onProgress: @escaping (Int, Int) -> Void) async throws -> Int {
        var added = 0
        let total = plan.groups.reduce(0) { $0 + $1.records.count }

        for (index, group) in plan.groups.enumerated() {
            guard !group.records.isEmpty else {
                onProgress((index + 1), max(plan.groups.count, 1))
                continue
            }

            let albumID = try await ensureAlbum(named: group.name)
            guard let collection = PHAssetCollection.fetchAssetCollections(
                withLocalIdentifiers: [albumID],
                options: nil
            ).firstObject else { continue }

            let identifiers = group.records.map(\.localIdentifier)
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)

            try await PHPhotoLibrary.shared().performChanges {
                guard let editRequest = PHAssetCollectionChangeRequest(for: collection) else { return }
                editRequest.addAssets(assets)
            }
            added += assets.count
            onProgress(index + 1, max(plan.groups.count, 1))
        }
        return added
    }
}

enum PhotoLibraryError: LocalizedError {
    case albumCreationFailed(String)
    case unauthorized

    var errorDescription: String? {
        switch self {
        case .albumCreationFailed(let title): return "无法创建相册「\(title)」"
        case .unauthorized: return "未获得相册访问权限"
        }
    }
}
