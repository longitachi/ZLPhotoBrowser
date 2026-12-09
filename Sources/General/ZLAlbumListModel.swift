//
//  ZLAlbumListModel.swift
//  ZLPhotoBrowser
//
//  Created by long on 2020/8/11.
//
//  Copyright (c) 2020 Long Zhang <495181165@qq.com>
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
//  THE SOFTWARE.

import UIKit
import Photos

public class ZLAlbumListModel: NSObject {
    public let title: String
    
    public var count: Int {
        return result.count
    }
    
    public var result: PHFetchResult<PHAsset>
    
    public let collection: PHAssetCollection
    
    public let option: PHFetchOptions
    
    public let isCameraRoll: Bool
    
    public var headImageAsset: PHAsset? {
        return result.lastObject
    }
    
    public var models: [ZLPhotoModel] = []
    
    private var currentLoadIndex: Int
    
    // 根据最小公倍数计算出一个接近pageSize的值
    private var onceLoadCount: Int { Int(ceil(Double(ZLPhotoUIConfiguration.default().pageSize) / Double(lcmColumns))) * lcmColumns }
    
    // 竖屏列数和横屏列数的最小公倍数
    private var lcmColumns = 12
    
    var columnCounts = (portrait: 4, landscape: 6) {
        didSet {
            lcmColumns = lcm(columnCounts.portrait, columnCounts.landscape)
        }
    }
    
    // 暂未用到
    private var selectedModels: [ZLPhotoModel] = []
    
    // 暂未用到
    private var selectedCount = 0
    
    public init(
        title: String,
        result: PHFetchResult<PHAsset>,
        collection: PHAssetCollection,
        option: PHFetchOptions,
        isCameraRoll: Bool
    ) {
        self.title = title
        self.result = result
        self.collection = collection
        self.option = option
        self.isCameraRoll = isCameraRoll
        currentLoadIndex = result.count
    }
    
    private func gcd(_ a: Int, _ b: Int) -> Int {
        var a = a, b = b
        while b != 0 {
            (a, b) = (b, a % b)
        }
        return a
    }

    private func lcm(_ a: Int, _ b: Int) -> Int {
        return a * b / gcd(a, b)
    }
    
    @discardableResult
    public func preloadPhotos(loadAll: Bool = false) -> [ZLPhotoModel] {
        let request = makePreloadRequest(loadAll: loadAll)
        let models = request.fetchModels()
        commitPreload(request, models: models)
        return models
    }
    
    /// 计算下一页需要加载的范围，不修改自身状态，需在主线程调用。
    /// `fetchModels()` 可以在任意线程执行，完成后回到主线程调用 `commitPreload(_:models:)` 写入结果。
    func makePreloadRequest(loadAll: Bool) -> PreloadRequest {
        let snapshot = result
        let config = ZLPhotoConfiguration.default()
        var request = PreloadRequest(
            snapshot: snapshot,
            indexSet: IndexSet(),
            nextLoadIndex: currentLoadIndex,
            resetModels: false,
            ascending: ZLPhotoUIConfiguration.default().sortAscending,
            allowSelectImage: config.allowSelectImage,
            allowSelectVideo: config.allowSelectVideo
        )

        // 受限访问时，如果首次未选择任何照片，currentLoadIndex会为0，那么后续再添加照片的时候，需要重置该值来触发重新加载
        // bug: https://github.com/longitachi/ZLPhotoBrowser/issues/1016
        if request.nextLoadIndex == 0, models.count != snapshot.count {
            request.nextLoadIndex = snapshot.count
            request.resetModels = true
        }
        
        guard request.nextLoadIndex > 0 else { return request }

        let loadEndIndex = min(request.nextLoadIndex, snapshot.count)
        guard loadEndIndex > 0 else { return request }
        
        var loadCount = onceLoadCount
        let isFirstLoad = loadEndIndex == snapshot.count
        if isFirstLoad {
            // mod横竖屏列数的最小公倍数，并在第一次加载时候把余数给加载了，从而使后续分页加载的数据均为整数行
            let mod = snapshot.count % lcmColumns
            loadCount = onceLoadCount + mod
        }
        
        let minIndex = loadAll ? 0 : max(0, loadEndIndex - loadCount)
        request.indexSet = IndexSet(minIndex..<loadEndIndex)
        request.nextLoadIndex = minIndex
        return request
    }
    
    /// 将 `fetchModels()` 的结果写入，需在主线程调用。
    func commitPreload(_ request: PreloadRequest, models: [ZLPhotoModel]) {
        if request.resetModels {
            self.models.removeAll()
        }
        currentLoadIndex = request.nextLoadIndex
        
        if request.ascending {
            self.models.insert(contentsOf: models, at: 0)
        } else {
            self.models.append(contentsOf: models)
        }
    }
    
    struct PreloadRequest {
        fileprivate let snapshot: PHFetchResult<PHAsset>
        fileprivate var indexSet: IndexSet
        fileprivate var nextLoadIndex: Int
        fileprivate var resetModels: Bool
        fileprivate let ascending: Bool
        fileprivate let allowSelectImage: Bool
        fileprivate let allowSelectVideo: Bool
        
        /// 只读取快照，不访问 `ZLAlbumListModel` 的可变状态，可在任意线程调用。
        func fetchModels() -> [ZLPhotoModel] {
            guard !indexSet.isEmpty else { return [] }
            
            return ZLPhotoManager.fetchPhoto(
                in: snapshot,
                ascending: ascending,
                allowSelectImage: allowSelectImage,
                allowSelectVideo: allowSelectVideo,
                indexSet: indexSet
            )
        }
    }
    
    func refreshResult() {
        result = PHAsset.fetchAssets(in: collection, options: option)
    }
}

public extension ZLAlbumListModel {
    override func isEqual(_ object: Any?) -> Bool {
        guard let object = object as? ZLAlbumListModel else {
            return false
        }
        
        return title == object.title &&
            count == object.count &&
            headImageAsset?.localIdentifier == object.headImageAsset?.localIdentifier
    }
}
