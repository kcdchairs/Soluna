import SwiftUI
import AppKit
import CoreLocation
import AVFoundation
import ImageIO
import ServiceManagement

// MARK: - 系统壁纸资产（来自 macOS 自带航拍壁纸目录）

struct AerialAsset: Identifiable {
    var id: String          // 资产 UUID
    var shotID: String?     // 系统目录里的 shotID，如 "GG_A_DAY"、"TA_L_002"
    var name: String        // 目录里的英文名，如 "Golden Gate Day"
    var downloadURL: URL?
    var thumbnailURL: URL?
    var videoURL: URL?      // 已下载到系统目录的视频
}

struct TimeSlot: Codable, Identifiable {
    var id: String
    var name: String        // 白天 / 夕阳 / 晚上 / 夜景
    var shotID: String      // 系统壁纸 shotID，精确匹配用
    var assetKeywords: [String]
    var hour: Int
    var minute: Int
    var endHour: Int = 0
    var endMinute: Int = 0
}

struct WallpaperCollection: Codable, Identifiable {
    var id: String
    var name: String
    var slots: [TimeSlot]
}

// MARK: - 管理器

final class SolunaManager: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var collections: [WallpaperCollection] = []
    @Published var assets: [AerialAsset] = []
    @Published var selectedCollectionID: String = "golden-gate"
    @Published var activeCollectionID: String = "golden-gate"
    @Published var isEnabled: Bool = false
    @Published var followSun: Bool = false
    @Published var currentSlotName: String = "—"
    @Published var statusMessage: String = ""
    @Published var locationName: String = "未定位"
    @Published var sunriseText: String = "—"
    @Published var sunsetText: String = "—"

    private var timer: Timer?
    private var lastAppliedKey: String = ""
    private let locationManager = CLLocationManager()
    private var coordinate: CLLocationCoordinate2D?

    private var aerialsDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/aerials")
    }
    private var appDir: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Soluna", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private var storeURL: URL { appDir.appendingPathComponent("collections.json") }

    override init() {
        super.init()
        locationManager.delegate = self
        loadCollections()
        loadAssets()
        isEnabled = UserDefaults.standard.bool(forKey: "enabled")
        followSun = UserDefaults.standard.bool(forKey: "followSun")
        selectedCollectionID = UserDefaults.standard.string(forKey: "selectedCollection") ?? "golden-gate"
        activeCollectionID = UserDefaults.standard.string(forKey: "activeCollection") ?? selectedCollectionID
        if followSun { requestLocation() }
        observeWake()
        autoCheckUpdate = UserDefaults.standard.object(forKey: "autoCheckUpdate") as? Bool ?? true
        hideDockIcon = UserDefaults.standard.bool(forKey: "hideDockIcon")
        applyDockIconVisibility()
        if autoCheckUpdate {
            let last = UserDefaults.standard.double(forKey: "lastUpdateCheck")
            if Date().timeIntervalSince1970 - last > 24 * 3600 {
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "lastUpdateCheck")
                checkForUpdates(manual: false)
            }
        }
        refreshLaunchAtLogin()
        startTimer()
        refreshCurrentName()
        if isEnabled { applyCurrent(force: true) }
    }

    // MARK: 默认分组（系统壁纸：金门大桥 / 太浩湖）

    private func defaultCollections() -> [WallpaperCollection] {
        [
            // shotID 来自 macOS 27 系统壁纸目录 entries.json
            WallpaperCollection(id: "golden-gate", name: "金门大桥", slots: [
                TimeSlot(id: "gg-day", name: "白天", shotID: "GG_A_DAY",
                         assetKeywords: ["golden gate", "day"], hour: 6, minute: 0, endHour: 18, endMinute: 0),
                TimeSlot(id: "gg-sunset", name: "夕阳", shotID: "GG_A_SUNSET",
                         assetKeywords: ["golden gate", "sunset"], hour: 18, minute: 0, endHour: 19, endMinute: 30),
                TimeSlot(id: "gg-evening", name: "晚上", shotID: "GG_A_EVENING",
                         assetKeywords: ["golden gate", "evening"], hour: 19, minute: 30, endHour: 21, endMinute: 0),
                TimeSlot(id: "gg-night", name: "夜景", shotID: "GG_A_NIGHT",
                         assetKeywords: ["golden gate", "night"], hour: 21, minute: 0, endHour: 6, endMinute: 0),
            ]),
            // 太浩湖四张在系统里叫 Morning / Day / Evening / Night
            WallpaperCollection(id: "tahoe", name: "太浩湖", slots: [
                TimeSlot(id: "th-dawn", name: "清晨", shotID: "TA_L_001",
                         assetKeywords: ["tahoe", "morning"], hour: 6, minute: 0, endHour: 9, endMinute: 0),
                TimeSlot(id: "th-day", name: "白天", shotID: "TA_L_002",
                         assetKeywords: ["tahoe", "day"], hour: 9, minute: 0, endHour: 18, endMinute: 0),
                TimeSlot(id: "th-dusk", name: "傍晚", shotID: "TA_D_001",
                         assetKeywords: ["tahoe", "evening"], hour: 18, minute: 0, endHour: 21, endMinute: 0),
                TimeSlot(id: "th-night", name: "夜晚", shotID: "TA_D_002",
                         assetKeywords: ["tahoe", "night"], hour: 21, minute: 0, endHour: 6, endMinute: 0),
            ]),
            // macOS 15 红杉国家公园：系统里只有日出 / 清晨 / 夜晚三张
            WallpaperCollection(id: "sequoia", name: "红杉森林", slots: [
                TimeSlot(id: "sq-sunrise", name: "日出", shotID: "SQ_SUNRISE",
                         assetKeywords: ["sequoia", "sunrise"], hour: 6, minute: 0, endHour: 9, endMinute: 0),
                TimeSlot(id: "sq-morning", name: "清晨", shotID: "SQ_MORNING",
                         assetKeywords: ["sequoia", "morning"], hour: 9, minute: 0, endHour: 21, endMinute: 0),
                TimeSlot(id: "sq-night", name: "夜晚", shotID: "SQ_NIGHT",
                         assetKeywords: ["sequoia", "night"], hour: 21, minute: 0, endHour: 6, endMinute: 0),
            ]),
        ]
    }

    private func loadCollections() {
        // 结构以默认分组为准（shotID/关键词随版本更新），只把用户改过的时间叠回来，
        // 这样旧版本存的 collections.json 也不会让新版读不出来。
        var result = defaultCollections()
        if let data = try? Data(contentsOf: storeURL),
           let json = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            for savedCollection in json {
                guard let cid = savedCollection["id"] as? String,
                      let savedSlots = savedCollection["slots"] as? [[String: Any]],
                      let ci = result.firstIndex(where: { $0.id == cid }) else { continue }
                for savedSlot in savedSlots {
                    guard let sid = savedSlot["id"] as? String,
                          let si = result[ci].slots.firstIndex(where: { $0.id == sid })
                    else { continue }
                    if let hour = savedSlot["hour"] as? Int { result[ci].slots[si].hour = hour }
                    if let minute = savedSlot["minute"] as? Int { result[ci].slots[si].minute = minute }
                    if let eh = savedSlot["endHour"] as? Int { result[ci].slots[si].endHour = eh }
                    if let em = savedSlot["endMinute"] as? Int { result[ci].slots[si].endMinute = em }
                }
            }
        }
        collections = result
        save()
    }

    func save() {
        if let data = try? JSONEncoder().encode(collections) {
            try? data.write(to: storeURL)
        }
        UserDefaults.standard.set(selectedCollectionID, forKey: "selectedCollection")
        UserDefaults.standard.set(activeCollectionID, forKey: "activeCollection")
    }

    var selectedCollection: WallpaperCollection {
        collections.first(where: { $0.id == selectedCollectionID }) ?? collections[0]
    }
    var activeCollection: WallpaperCollection {
        collections.first(where: { $0.id == activeCollectionID }) ?? collections[0]
    }

    // MARK: 读取系统壁纸目录

    func loadAssets() {
        var found: [AerialAsset] = []
        // macOS 27 的壁纸目录清单在系统扩展资源里；用户目录下可能有下载/自定义副本。
        // 全部读一遍合并，同一资产保留信息更全的那条。
        let systemResources = URL(fileURLWithPath:
            "/System/Library/ExtensionKit/Extensions/WallpaperAerialsExtension.appex/Contents/Resources")
        let manifestCandidates = [
            aerialsDir.appendingPathComponent("custom/entries.json"),
            aerialsDir.appendingPathComponent("manifest/entries.json"),
            aerialsDir.appendingPathComponent("entries.json"),
            systemResources.appendingPathComponent("entries.json"),
            systemResources.appendingPathComponent("entries_variants.json"),
        ]
        for url in manifestCandidates {
            if let data = try? Data(contentsOf: url),
               let json = try? JSONSerialization.jsonObject(with: data) {
                collectAssets(from: json, into: &found)
            }
        }
        // 补上缩略图和已下载视频
        let thumbDir = aerialsDir.appendingPathComponent("thumbnails")
        let videoDir = aerialsDir.appendingPathComponent("videos")
        for i in found.indices {
            for ext in ["png", "jpg", "jpeg"] {
                let thumb = thumbDir.appendingPathComponent("\(found[i].id).\(ext)")
                if FileManager.default.fileExists(atPath: thumb.path) {
                    found[i].thumbnailURL = thumb
                    break
                }
            }
            let video = videoDir.appendingPathComponent("\(found[i].id).mov")
            if FileManager.default.fileExists(atPath: video.path) { found[i].videoURL = video }
        }
        // 只保留三组壁纸需要的资产，其余目录条目不常驻内存
        let neededShotIDs = Set(collections.flatMap { $0.slots.map { $0.shotID } })
        let neededKeywords = collections.flatMap { $0.slots.map { $0.assetKeywords } }
        assets = found.filter { asset in
            if let shot = asset.shotID, neededShotIDs.contains(shot) { return true }
            let lower = asset.name.lowercased()
            return neededKeywords.contains { $0.allSatisfy { lower.contains($0) } }
        }
        if assets.isEmpty {
            statusMessage = "没读到系统壁纸目录，请先在系统设置→墙纸里打开一次风景分类"
        }
    }

    /// 递归扫描目录清单 JSON，收集资产条目（id + shotID + 下载地址）
    private func collectAssets(from node: Any, into found: inout [AerialAsset]) {
        if let dict = node as? [String: Any] {
            let id = (dict["id"] as? String) ?? (dict["assetID"] as? String) ?? (dict["uuid"] as? String)
            let shotID = dict["shotID"] as? String
            let name = (dict["name"] as? String) ?? (dict["title"] as? String)
                ?? (dict["accessibilityLabel"] as? String) ?? shotID
            // 优先下 1080 版，体积小很多，抽帧做壁纸足够；没有再退到 4K
            let urlString = (dict["url-1080-SDR-240FPS"] as? String)
                ?? (dict["url-1080-H264"] as? String)
                ?? (dict["url"] as? String) ?? (dict["downloadURL"] as? String)
                ?? (dict["url-4K-SDR-240FPS"] as? String)
            if let id, let name, !name.isEmpty {
                let candidate = AerialAsset(
                    id: id, shotID: shotID, name: name,
                    downloadURL: urlString.flatMap { URL(string: $0) })
                if let existing = found.firstIndex(where: { $0.id == id }) {
                    // 已有同 id：补齐缺失字段，不重复添加
                    if found[existing].shotID == nil { found[existing].shotID = candidate.shotID }
                    if found[existing].downloadURL == nil {
                        found[existing].downloadURL = candidate.downloadURL
                    }
                } else {
                    found.append(candidate)
                }
            }
            for value in dict.values { collectAssets(from: value, into: &found) }
        } else if let array = node as? [Any] {
            for value in array { collectAssets(from: value, into: &found) }
        }
    }

    func asset(for slot: TimeSlot) -> AerialAsset? {
        // 先按 shotID 精确匹配，找不到再按英文名关键词兜底
        if let exact = assets.first(where: { $0.shotID == slot.shotID }) {
            return exact
        }
        return assets.first { asset in
            let lower = asset.name.lowercased()
            return slot.assetKeywords.allSatisfy { lower.contains($0) }
        }
    }

    func isDownloaded(_ slot: TimeSlot) -> Bool {
        guard let asset = asset(for: slot) else { return false }
        return asset.videoURL != nil || localVideoURL(asset).map {
            FileManager.default.fileExists(atPath: $0.path)
        } ?? false
    }

    private func localVideoURL(_ asset: AerialAsset) -> URL? {
        appDir.appendingPathComponent("videos/\(asset.id).mov")
    }

    private func frameURL(_ asset: AerialAsset) -> URL {
        appDir.appendingPathComponent("frames/\(asset.id).jpg")
    }

    // MARK: 下载系统壁纸视频

    /// 跳到系统设置 → 墙纸，让用户自己下载系统壁纸
    func openWallpaperSettings() {
        let urls = [
            "x-apple.systempreferences:com.apple.Wallpaper-Settings.extension",
            "x-apple.systempreferences:com.apple.preference.desktopscreeneffect",
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) {
                statusMessage = "已打开系统设置→墙纸，在「风景」里点下载，下载完回来会自动变已下载"
                return
            }
        }
        statusMessage = "打开系统设置失败，请手动打开 系统设置→墙纸"
    }

    /// 高清预览：已下载的用视频帧（4K），没下载的用系统缩略图
    func previewURL(for slot: TimeSlot) -> URL? {
        guard let asset = asset(for: slot) else { return nil }
        let frame = frameURL(asset)
        if FileManager.default.fileExists(atPath: frame.path) { return frame }
        return asset.thumbnailURL
    }

    /// 已下载但还没抽帧的，后台抽一帧做高清预览
    func ensurePreview(for slot: TimeSlot) {
        guard let asset = asset(for: slot),
              let video = asset.videoURL,
              !FileManager.default.fileExists(atPath: frameURL(asset).path) else { return }
        extractFrame(video: video, asset: asset) { [weak self] _ in
            self?.objectWillChange.send()
        }
    }

    /// 点击已下载的卡片：立即把这张设为壁纸
    func applySlot(collection: WallpaperCollection, slot: TimeSlot) {
        guard let asset = asset(for: slot) else {
            statusMessage = "系统目录里没找到「\(collection.name)\(slot.name)」"
            return
        }
        let video = asset.videoURL ?? localVideoURL(asset).flatMap {
            FileManager.default.fileExists(atPath: $0.path) ? $0 : nil
        }
        guard let video else {
            statusMessage = "「\(collection.name)\(slot.name)」还没下载，先去系统设置里下载"
            return
        }
        _ = video
        if setAerialWallpaper(assetID: asset.id) {
            currentSlotName = "\(collection.name) · \(slot.name)"
            statusMessage = "已设为动态壁纸：「\(collection.name) · \(slot.name)」"
        } else {
            statusMessage = "动态壁纸设置失败"
        }
    }

    // MARK: 时段判断

    func effectiveMinutes(for slot: TimeSlot, index: Int, collectionID: String = "golden-gate") -> Int {
        if followSun, let coord = coordinate {
            let sun = SolarCalculator.sunTimes(date: Date(), coordinate: coord)
            if collectionID == "sequoia" {
                // 红杉三张：日出(日出) / 清晨(日出+3h) / 夜晚(日落+1.5h)
                switch index {
                case 0: return sun.sunrise
                case 1: return min(sun.sunrise + 180, 12 * 60)
                default: return min(sun.sunset + 90, 23 * 60 + 59)
                }
            }
            if collectionID == "tahoe" {
                // 太浩湖：清晨(日出) / 白天(日出+3h) / 傍晚(日落) / 夜晚(日落+1.5h)
                switch index {
                case 0: return sun.sunrise
                case 1: return min(sun.sunrise + 180, 12 * 60)
                case 2: return sun.sunset
                default: return min(sun.sunset + 90, 23 * 60 + 59)
                }
            }
            // 金门大桥：白天(日出) / 夕阳(日落) / 晚上(日落+1.5h) / 夜景(日落+3h)
            // 注意不能套太浩湖的映射，否则夕阳壁纸会在上午就被切上
            switch index {
            case 0: return sun.sunrise
            case 1: return sun.sunset
            case 2: return min(sun.sunset + 90, 23 * 60 + 58)
            default: return min(sun.sunset + 180, 23 * 60 + 59)
            }
        }
        return slot.hour * 60 + slot.minute
    }

    func currentSlot() -> (collection: WallpaperCollection, slot: TimeSlot, index: Int) {
        let collection = activeCollection
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        let nowMinutes = (now.hour ?? 0) * 60 + (now.minute ?? 0)
        if followSun, coordinate != nil {
            // 跟随日出日落：按太阳时间排序判断
            let timed = collection.slots.enumerated()
                .map { (index: $0.offset,
                        start: effectiveMinutes(for: $0.element, index: $0.offset,
                                                collectionID: collection.id)) }
                .sorted { $0.start < $1.start }
            var chosen = timed.last?.index ?? 0
            for entry in timed where nowMinutes >= entry.start {
                chosen = entry.index
            }
            return (collection, collection.slots[chosen], chosen)
        }
        // 自定义时间段：每张壁纸按自己设的开始-结束区间出现，支持跨夜
        for (i, slot) in collection.slots.enumerated() {
            let start = slot.hour * 60 + slot.minute
            let end = slot.endHour * 60 + slot.endMinute
            let inside = start <= end
                ? (nowMinutes >= start && nowMinutes < end)
                : (nowMinutes >= start || nowMinutes < end)
            if inside { return (collection, slot, i) }
        }
        // 不在任何区间（用户设的时间有空档）：用最近一个已开始的时段
        let timed = collection.slots.enumerated()
            .map { (index: $0.offset, start: $0.element.hour * 60 + $0.element.minute) }
            .sorted { $0.start < $1.start }
        var chosen = timed.last?.index ?? 0
        for entry in timed where nowMinutes >= entry.start {
            chosen = entry.index
        }
        return (collection, collection.slots[chosen], chosen)
    }

    private func refreshCurrentName() {
        let (collection, slot, _) = currentSlot()
        currentSlotName = "\(collection.name) · \(slot.name)"
    }

    // MARK: 应用壁纸

    func applyCurrent(force: Bool = false) {
        let (collection, slot, _) = currentSlot()
        currentSlotName = "\(collection.name) · \(slot.name)"
        guard isEnabled || force else { return }
        guard let asset = asset(for: slot) else {
            statusMessage = "系统壁纸目录里没找到「\(collection.name)\(slot.name)」"
            return
        }
        let key = "\(collection.id)-\(slot.id)"
        if !force && key == lastAppliedKey { return }

        // 视频来源：系统已下载的，或本 App 下载的
        let video = asset.videoURL ?? localVideoURL(asset).flatMap {
            FileManager.default.fileExists(atPath: $0.path) ? $0 : nil
        }
        guard let video else {
            statusMessage = "「\(collection.name)\(slot.name)」还没下载，点「去系统设置下载壁纸」"
            return
        }
        lastAppliedKey = key
        _ = video
        // 调用系统官方动态壁纸（航拍），不是抽帧图片
        let ok = setAerialWallpaper(assetID: asset.id)
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        statusMessage = ok
            ? "已切换到动态壁纸「\(collection.name) · \(slot.name)」· \(f.string(from: Date()))"
            : "壁纸切换失败"
    }


    /// 把系统壁纸设为官方航拍动态壁纸：
    /// 写 ~/Library/Application Support/com.apple.wallpaper/Store/Index.plist，
    /// Desktop 的 Provider 改为 com.apple.wallpaper.choice.aerials，Configuration 里放 assetID，
    /// 然后重启 WallpaperAgent 让系统重新加载。格式与系统设置里手动选择时一致。
    private func currentAerialAssetID(in root: [String: Any]) -> String? {
        // 优先读 Linked 节点（macOS 27 当前壁纸），找不到再读 Desktop
        func find(_ node: [String: Any], key: String) -> String? {
            if key == "Linked" || key == "Desktop",
               let content = node["Content"] as? [String: Any],
               let choices = content["Choices"] as? [[String: Any]],
               let first = choices.first,
               first["Provider"] as? String == "com.apple.wallpaper.choice.aerials",
               let cfg = first["Configuration"] as? Data,
               let dict = (try? PropertyListSerialization.propertyList(from: cfg, options: [], format: nil)) as? [String: Any] {
                return dict["assetID"] as? String
            }
            for (k, v) in node where k != "Idle" {
                if let child = v as? [String: Any], let found = find(child, key: k) {
                    return found
                }
            }
            return nil
        }
        return find(root, key: "")
    }

    @discardableResult
    func setAerialWallpaper(assetID: String) -> Bool {
        let storeURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store/Index.plist")
        guard let data = try? Data(contentsOf: storeURL),
              var root = (try? PropertyListSerialization.propertyList(
                from: data, options: [], format: nil)) as? [String: Any] else {
            return false
        }
        // 已经是目标壁纸就什么都不做：唤醒时避免重启壁纸服务造成桌面变灰等待
        if currentAerialAssetID(in: root) == assetID { return true }
        let config = (try? PropertyListSerialization.data(
            fromPropertyList: ["assetID": assetID], format: .binary, options: 0)) ?? Data()
        let now = Date()

        // macOS 27 当前壁纸存在 Type=linked 的 Linked 节点里（桌面+锁屏共用），
        // 旧结构在 Desktop 节点。两个都改，Idle（单独屏保）不动。
        func updateNode(_ node: inout [String: Any], key: String) {
            if key == "Desktop" || key == "Linked" {
                if var content = node["Content"] as? [String: Any],
                   var choices = content["Choices"] as? [[String: Any]],
                   !choices.isEmpty {
                    choices[0]["Provider"] = "com.apple.wallpaper.choice.aerials"
                    choices[0]["Configuration"] = config
                    choices[0]["Files"] = [Any]()
                    content["Choices"] = choices
                    node["Content"] = content
                }
                node["LastSet"] = now
                node["LastUse"] = now
            }
            for k in Array(node.keys) {
                if k == "Idle" { continue }
                if var child = node[k] as? [String: Any] {
                    updateNode(&child, key: k)
                    node[k] = child
                }
            }
        }
        updateNode(&root, key: "")

        guard let out = try? PropertyListSerialization.data(
            fromPropertyList: root, format: .binary, options: 0) else {
            return false
        }
        // 写之前先备份一份，系统升级或写坏时能恢复
        let backupURL = storeURL.appendingPathExtension("soluna.bak")
        if !FileManager.default.fileExists(atPath: backupURL.path) {
            try? FileManager.default.copyItem(at: storeURL, to: backupURL)
        }
        do {
            try out.write(to: storeURL, options: .atomic)
        } catch {
            return false
        }
        // 重启壁纸服务，系统立刻加载新的动态壁纸
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        task.arguments = ["WallpaperAgent"]
        try? task.run()
        return true
    }

    private func extractFrame(video: URL, asset: AerialAsset, completion: @escaping (URL?) -> Void) {
        let dest = frameURL(asset)
        if FileManager.default.fileExists(atPath: dest.path) {
            completion(dest); return
        }
        try? FileManager.default.createDirectory(
            at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
        let avAsset = AVURLAsset(url: video)
        let generator = AVAssetImageGenerator(asset: avAsset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 2560, height: 1440)
        let time = CMTime(seconds: 5, preferredTimescale: 600)
        generator.generateCGImagesAsynchronously(forTimes: [NSValue(time: time)]) { _, cgImage, _, _, _ in
            DispatchQueue.main.async {
                guard let cgImage else { completion(nil); return }
                let rep = NSBitmapImageRep(cgImage: cgImage)
                guard let jpg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else {
                    completion(nil); return
                }
                try? jpg.write(to: dest)
                completion(dest)
            }
        }
    }

    // MARK: 唤醒 / 解锁后立即切换

    private func observeWake() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.willSleepNotification,
                           object: nil, queue: .main) { [weak self] _ in
            self?.handleSleep()
        }
        center.addObserver(forName: NSWorkspace.didWakeNotification,
                           object: nil, queue: .main) { [weak self] _ in
            self?.handleWake()
        }
        center.addObserver(forName: NSWorkspace.screensDidWakeNotification,
                           object: nil, queue: .main) { [weak self] _ in
            self?.handleWake()
        }
        // 不监听解锁：唤醒时在锁屏界面后面就完成切换，解锁后直接是新壁纸，
        // 避免解锁后再重启壁纸服务让桌面变灰等待
    }

    private var slotKeyAtSleep: String = ""

    private func handleSleep() {
        // 记下合盖时的时段，唤醒时对比：没跨时段就不切换、不重启壁纸服务
        let (collection, slot, _) = currentSlot()
        slotKeyAtSleep = "\(collection.id)-\(slot.id)"
    }

    private func handleWake() {
        refreshCurrentName()
        guard isEnabled else { return }
        let (collection, slot, _) = currentSlot()
        let key = "\(collection.id)-\(slot.id)"
        // 合盖期间没跨过壁纸时段：壁纸本来就是对的，什么都不做，用户无感
        guard key != slotKeyAtSleep else { return }
        lastAppliedKey = ""
        applyCurrent(force: true)
    }

    // MARK: 开机自动启动

    @Published var launchAtLogin: Bool = false

    func refreshLaunchAtLogin() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            if on && SMAppService.mainApp.status == .requiresApproval {
                statusMessage = "已登记开机启动，但需要在系统设置→通用→登录项里允许 Soluna"
                SMAppService.openSystemSettingsLoginItems()
            } else {
                statusMessage = on ? "已开启开机自动启动" : "已关闭开机自动启动"
            }
        } catch {
            statusMessage = "开机启动设置失败，请在系统设置→通用→登录项里手动添加 Soluna"
        }
        refreshLaunchAtLogin()
    }

    // MARK: 检查更新（GitHub Releases）

    /// 发布仓库，格式 "用户名/仓库名"。上架 GitHub 后改成你的仓库即可。
    static let githubRepo = "kcdchairs/Soluna"

    @Published var autoCheckUpdate: Bool = true
    @Published var hideDockIcon: Bool = false
    @Published var updateMessage: String = ""
    @Published var latestVersion: String? = nil
    @Published var latestReleaseURL: URL? = nil
    @Published var checkingUpdate: Bool = false

    var currentVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    func setAutoCheckUpdate(_ on: Bool) {
        autoCheckUpdate = on
        UserDefaults.standard.set(on, forKey: "autoCheckUpdate")
        if on { checkForUpdates(manual: false) }
    }

    func setHideDockIcon(_ on: Bool) {
        hideDockIcon = on
        UserDefaults.standard.set(on, forKey: "hideDockIcon")
        applyDockIconVisibility()
        statusMessage = on ? "已隐藏 Dock 图标，Soluna 在菜单栏后台运行" : "已在 Dock 显示 Soluna 图标"
    }

    private func applyDockIconVisibility() {
        // accessory = 不在 Dock 显示、只留菜单栏，后台自动切换照常运行
        NSApp.setActivationPolicy(hideDockIcon ? .accessory : .regular)
    }

    func checkForUpdates(manual: Bool) {
        guard !checkingUpdate else { return }
        checkingUpdate = true
        if manual { updateMessage = "正在检查更新…" }
        let url = URL(string: "https://api.github.com/repos/\(Self.githubRepo)/releases/latest")!
        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        URLSession.shared.dataTask(with: request) { [weak self] data, _, error in
            DispatchQueue.main.async {
                guard let self else { return }
                self.checkingUpdate = false
                guard error == nil, let data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = json["tag_name"] as? String else {
                    if manual { self.updateMessage = "检查失败，请确认网络或仓库地址" }
                    return
                }
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                self.latestReleaseURL = (json["html_url"] as? String).flatMap { URL(string: $0) }
                if self.isNewer(latest, than: self.currentVersion) {
                    self.latestVersion = latest
                    self.updateMessage = "发现新版本 v\(latest)（当前 v\(self.currentVersion)）"
                    if !manual { self.statusMessage = "Soluna 有新版本 v\(latest)，点「下载更新」" }
                } else {
                    self.latestVersion = nil
                    if manual { self.updateMessage = "已是最新版本 v\(self.currentVersion)" }
                }
            }
        }.resume()
    }

    private func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    func openLatestRelease() {
        if let url = latestReleaseURL { NSWorkspace.shared.open(url) }
    }

    // MARK: 操作

    func setEnabled(_ on: Bool) {
        isEnabled = on
        UserDefaults.standard.set(on, forKey: "enabled")
        if on { applyCurrent(force: true) }
    }

    func setFollowSun(_ on: Bool) {
        followSun = on
        UserDefaults.standard.set(on, forKey: "followSun")
        if on { requestLocation() }
        lastAppliedKey = ""
        refreshCurrentName()
        if isEnabled { applyCurrent(force: true) }
    }

    func selectCollection(_ id: String) {
        // 只浏览这一组，不动壁纸；真正启用要点「使用这一组」
        selectedCollectionID = id
        save()
    }

    func activateCollection(_ id: String) {
        activeCollectionID = id
        selectedCollectionID = id
        save()
        lastAppliedKey = ""
        refreshCurrentName()
        if isEnabled { applyCurrent(force: true) }
    }

    func updateSlotTime(collectionID: String, slotID: String, hour: Int, minute: Int) {
        guard let ci = collections.firstIndex(where: { $0.id == collectionID }),
              let si = collections[ci].slots.firstIndex(where: { $0.id == slotID }) else { return }
        collections[ci].slots[si].hour = hour
        collections[ci].slots[si].minute = minute
        save()
        lastAppliedKey = ""
        refreshCurrentName()
        if isEnabled { applyCurrent(force: true) }
    }

    func updateSlotEndTime(collectionID: String, slotID: String, hour: Int, minute: Int) {
        guard let ci = collections.firstIndex(where: { $0.id == collectionID }),
              let si = collections[ci].slots.firstIndex(where: { $0.id == slotID }) else { return }
        collections[ci].slots[si].endHour = hour
        collections[ci].slots[si].endMinute = minute
        save()
        lastAppliedKey = ""
        refreshCurrentName()
        if isEnabled { applyCurrent(force: true) }
    }

    private func startTimer() {
        // 15 秒检查一次下载状态：只查视频文件是否存在，不重复解析目录清单，省内存省电
        // 用未调度的 Timer 只加进 common 模式一次；scheduledTimer 再 add 一次会重复触发、白费电
        timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            guard let self else { return }
            var changed = false
            let videoDir = self.aerialsDir.appendingPathComponent("videos")
            for i in self.assets.indices where self.assets[i].videoURL == nil {
                let video = videoDir.appendingPathComponent("\(self.assets[i].id).mov")
                if FileManager.default.fileExists(atPath: video.path) {
                    self.assets[i].videoURL = video
                    changed = true
                }
            }
            if changed {
                self.objectWillChange.send()
                self.statusMessage = "检测到新的系统壁纸下载完成"
                if self.isEnabled { self.applyCurrent(force: true) }
            }
            self.refreshCurrentName()
            self.applyCurrent()
        }
        timer?.tolerance = 5
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    // MARK: 定位

    func requestLocation() {
        locationManager.requestWhenInUseAuthorization()
        locationManager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.first else { return }
        coordinate = loc.coordinate
        let sun = SolarCalculator.sunTimes(date: Date(), coordinate: loc.coordinate)
        sunriseText = SolarCalculator.format(sun.sunrise)
        sunsetText = SolarCalculator.format(sun.sunset)
        // 位置只在本机算日出日落，不反查地名、不上传、不保存坐标
        locationName = "已定位（本机计算）"
        lastAppliedKey = ""
        refreshCurrentName()
        if isEnabled { applyCurrent(force: true) }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        locationName = "定位失败，用设定时间"
    }
}

// MARK: - 日出日落计算（NOAA 简化算法）

enum SolarCalculator {
    static func sunTimes(date: Date, coordinate: CLLocationCoordinate2D) -> (sunrise: Int, sunset: Int) {
        let calendar = Calendar.current
        let dayOfYear = Double(calendar.ordinality(of: .day, in: .year, for: date) ?? 1)
        let lngHour = coordinate.longitude / 15.0
        func calc(isSunrise: Bool) -> Int {
            let t = dayOfYear + ((isSunrise ? 6.0 : 18.0) - lngHour) / 24.0
            let m = (0.9856 * t) - 3.289
            var l = m + (1.916 * sin(m * .pi / 180)) + (0.020 * sin(2 * m * .pi / 180)) + 282.634
            l = l.truncatingRemainder(dividingBy: 360)
            if l < 0 { l += 360 }
            var ra = atan(0.91764 * tan(l * .pi / 180)) * 180 / .pi
            ra = ra.truncatingRemainder(dividingBy: 360)
            if ra < 0 { ra += 360 }
            ra += (floor(l / 90) * 90 - floor(ra / 90) * 90)
            ra /= 15
            let sinDec = 0.39782 * sin(l * .pi / 180)
            let cosDec = cos(asin(sinDec))
            let cosH = (cos(90.833 * .pi / 180) - (sinDec * sin(coordinate.latitude * .pi / 180)))
                / (cosDec * cos(coordinate.latitude * .pi / 180))
            if cosH > 1 || cosH < -1 { return isSunrise ? 6 * 60 : 18 * 60 }
            var h = isSunrise ? 360 - acos(cosH) * 180 / .pi : acos(cosH) * 180 / .pi
            h /= 15
            let localMeanTime = h + ra - (0.06571 * t) - 6.622
            var ut = localMeanTime - lngHour
            ut = ut.truncatingRemainder(dividingBy: 24)
            if ut < 0 { ut += 24 }
            let tzOffset = Double(TimeZone.current.secondsFromGMT(for: date)) / 3600.0
            var local = ut + tzOffset
            local = local.truncatingRemainder(dividingBy: 24)
            if local < 0 { local += 24 }
            return Int(local * 60)
        }
        return (calc(isSunrise: true), calc(isSunrise: false))
    }

    static func format(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}

// MARK: - 预览图缓存（降采样到 800px，避免 4K 原图常驻内存）

final class PreviewImageCache {
    static let shared = PreviewImageCache()
    private let cache = NSCache<NSURL, NSImage>()
    private init() { cache.countLimit = 16 }

    func image(for url: URL) -> NSImage? {
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 600,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(img, forKey: url as NSURL)
        return img
    }
}

// MARK: - 液态玻璃风格

struct LiquidGlass: ViewModifier {
    var cornerRadius: CGFloat = 20
    var interactive: Bool = false
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            // Apple 官方液态玻璃：glassEffect，interactive 时点击有玻璃形变反馈
            content.glassEffect(
                .regular.interactive(interactive),
                in: .rect(cornerRadius: cornerRadius))
        } else {
            content
                .background(.ultraThinMaterial,
                            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.white.opacity(0.35), lineWidth: 1))
        }
    }
}

/// 玻璃按钮样式（macOS 26 官方 .glass / .glassProminent）
struct GlassButton: ViewModifier {
    var prominent: Bool = false
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            if prominent {
                content.buttonStyle(.glassProminent)
            } else {
                content.buttonStyle(.glass)
            }
        } else if prominent {
            content.buttonStyle(.borderedProminent)
        } else {
            content.buttonStyle(.bordered)
        }
    }
}

extension View {
    func glassButton(prominent: Bool = false) -> some View {
        modifier(GlassButton(prominent: prominent))
    }
}

extension View {
    func liquidGlass(cornerRadius: CGFloat = 20, interactive: Bool = false) -> some View {
        modifier(LiquidGlass(cornerRadius: cornerRadius, interactive: interactive))
    }
}

// MARK: - 界面

struct TimeField: View {
    var hour: Int
    var minute: Int
    var onChange: (Int, Int) -> Void

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                ForEach(0..<24, id: \.self) { h in
                    Button(String(format: "%02d", h)) { onChange(h, minute) }
                }
            } label: {
                Text(String(format: "%02d", hour))
                    .font(.headline.monospacedDigit())
                    .frame(width: 28)
            }
            Text(":").font(.headline)
            Menu {
                ForEach([0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55], id: \.self) { m in
                    Button(String(format: "%02d", m)) { onChange(hour, m) }
                }
            } label: {
                Text(String(format: "%02d", minute))
                    .font(.headline.monospacedDigit())
                    .frame(width: 28)
            }
        }
        .menuStyle(.borderlessButton)
        .foregroundStyle(.white)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(Color.black.opacity(0.35),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .frame(width: 96)
    }
}

struct ContentView: View {
    @EnvironmentObject var manager: SolunaManager

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.16, blue: 0.38),
                         Color(red: 0.45, green: 0.30, blue: 0.55),
                         Color(red: 0.95, green: 0.55, blue: 0.35)],
                startPoint: .topLeading, endPoint: .bottomTrailing)
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    header
                    collectionPicker
                    if manager.selectedCollectionID != manager.activeCollectionID {
                        Button("使用这一组自动切换") {
                            manager.activateCollection(manager.selectedCollectionID)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    slotsGrid
                    controls
                }
                .padding(20)
            }
        }
        .frame(minWidth: 640, idealWidth: 780, minHeight: 520, idealHeight: 780)
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 30)).foregroundStyle(.yellow)
                    .offset(x: -12, y: 4)
                Image(systemName: "moon.fill")
                    .font(.system(size: 26)).foregroundStyle(.white)
                    .offset(x: 14, y: -6)
            }
            .frame(width: 64, height: 52)
            .liquidGlass(cornerRadius: 16)

            VStack(alignment: .leading, spacing: 3) {
                Text("Soluna").font(.title.bold()).foregroundStyle(.white)
                Text("系统壁纸按时段自动切换 · 当前：\(manager.currentSlotName)")
                    .font(.subheadline).foregroundStyle(.white.opacity(0.85))
                Text(manager.statusMessage.isEmpty ? " " : manager.statusMessage)
                    .font(.caption).foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1).truncationMode(.tail)
                    .frame(height: 14, alignment: .leading)
            }
            Spacer()
            Toggle("", isOn: Binding(
                get: { manager.isEnabled },
                set: { manager.setEnabled($0) }))
                .toggleStyle(.switch).labelsHidden()
            Text(manager.isEnabled ? "自动更换中" : "已暂停")
                .foregroundStyle(.white).font(.subheadline)
        }
        .padding(16)
        .liquidGlass()
    }

    private var collectionPicker: some View {
        HStack(spacing: 12) {
            ForEach(manager.collections) { collection in
                Button { manager.selectCollection(collection.id) } label: {
                    HStack {
                        Image(systemName: collection.id == "golden-gate" ? "water.waves" : "mountain.2.fill")
                        Text(collection.name).font(.headline)
                        if manager.activeCollectionID == collection.id {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        }
                    }
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        manager.selectedCollectionID == collection.id
                            ? Color.white.opacity(0.28) : Color.white.opacity(0.10),
                        in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.white.opacity(0.35), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var slotsGrid: some View {
        let collection = manager.selectedCollection
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
            ForEach(Array(collection.slots.enumerated()), id: \.element.id) { index, slot in
                slotCard(collection: collection, slot: slot, index: index)
            }
        }
    }

    private func slotIcon(_ name: String) -> String {
        switch name {
        case "清晨", "日出": return "sunrise.fill"
        case "白天", "上午": return "sun.max.fill"
        case "夕阳", "傍晚", "晚上": return "sunset.fill"
        default: return "moon.stars.fill"
        }
    }

    private func slotCard(collection: WallpaperCollection, slot: TimeSlot, index: Int) -> some View {
        let isCurrent = manager.activeCollectionID == collection.id && manager.currentSlot().slot.id == slot.id
        return VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                if let preview = manager.previewURL(for: slot),
                   let img = PreviewImageCache.shared.image(for: preview) {
                    Image(nsImage: img)
                        .resizable()
                        .interpolation(.high)
                        .antialiased(true)
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity)
                        .frame(height: 150)
                        .clipped()
                } else {
                    Rectangle().fill(Color.black.opacity(0.35)).frame(height: 150)
                    Text("系统目录未找到").foregroundStyle(.white.opacity(0.7))
                        .frame(maxWidth: .infinity)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.55)],
                               startPoint: .center, endPoint: .bottom)
                    .frame(height: 150)
                HStack {
                    Image(systemName: slotIcon(slot.name))
                    Text("\(collection.name)\(slot.name)").font(.headline)
                    if isCurrent {
                        Text("使用中").font(.caption.bold())
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(.green, in: Capsule())
                    }
                }
                .foregroundStyle(.white).padding(10).shadow(radius: 4)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            HStack {
                Text("开始时间").foregroundStyle(.white.opacity(0.85)).font(.subheadline)
                Spacer()
                if manager.followSun {
                    Text(SolarCalculator.format(manager.effectiveMinutes(for: slot, index: index, collectionID: collection.id)))
                        .font(.headline).foregroundStyle(.white)
                } else {
                    TimeField(hour: slot.hour, minute: slot.minute) { h, m in
                        manager.updateSlotTime(collectionID: collection.id, slotID: slot.id,
                                               hour: h, minute: m)
                    }
                }
            }
            if !manager.followSun {
                HStack {
                    Text("结束时间").foregroundStyle(.white.opacity(0.85)).font(.subheadline)
                    Spacer()
                    TimeField(hour: slot.endHour, minute: slot.endMinute) { h, m in
                        manager.updateSlotEndTime(collectionID: collection.id, slotID: slot.id,
                                                  hour: h, minute: m)
                    }
                }
            }

            HStack {
                if manager.isDownloaded(slot) {
                    Label("已下载，可点击", systemImage: "checkmark.circle.fill")
                        .font(.caption).foregroundStyle(.green)
                } else {
                    Label("未下载", systemImage: "arrow.down.circle")
                        .font(.caption).foregroundStyle(.orange)
                }
                Spacer()
                if manager.isDownloaded(slot) {
                    Button("设为壁纸") {
                        manager.applySlot(collection: collection, slot: slot)
                    }
                    .glassButton(prominent: true).controlSize(.small)
                } else {
                    Button("去系统设置下载") {
                        manager.openWallpaperSettings()
                    }
                    .glassButton().controlSize(.small)
                }
            }
        }
        .padding(12)
        .liquidGlass(cornerRadius: 18, interactive: true)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(isCurrent ? Color.green.opacity(0.8) : Color.clear, lineWidth: 2))
        .contentShape(Rectangle())
        .onAppear { manager.ensurePreview(for: slot) }
        .onTapGesture {
            if manager.isDownloaded(slot) {
                manager.applySlot(collection: collection, slot: slot)
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 12) {
        HStack(spacing: 16) {
            Toggle(isOn: Binding(
                get: { manager.followSun },
                set: { manager.setFollowSun($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("跟随位置日出日落").foregroundStyle(.white).font(.subheadline.bold())
                    Text(manager.followSun
                         ? "\(manager.locationName) · 日出 \(manager.sunriseText) · 日落 \(manager.sunsetText)"
                         : "按上面设定的时间切换")
                        .font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            }
            .toggleStyle(.switch)
            Toggle(isOn: Binding(
                get: { manager.launchAtLogin },
                set: { manager.setLaunchAtLogin($0) })) {
                Text("开机自动启动").foregroundStyle(.white).font(.subheadline.bold())
            }
            .toggleStyle(.switch)
            Spacer()
            Button("去系统设置下载壁纸") {
                manager.openWallpaperSettings()
            }
            .glassButton()
            Button {
                manager.applyCurrent(force: true)
            } label: {
                Label("立即切换到当前时段", systemImage: "arrow.triangle.2.circlepath")
            }
            .glassButton(prominent: true)
        }
        HStack(spacing: 16) {
            Toggle(isOn: Binding(
                get: { manager.autoCheckUpdate },
                set: { manager.setAutoCheckUpdate($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自动检查更新").foregroundStyle(.white).font(.subheadline.bold())
                    Text(manager.updateMessage.isEmpty
                         ? "当前版本 v\(manager.currentVersion)，每天自动检查一次"
                         : manager.updateMessage)
                        .font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            }
            .toggleStyle(.switch)
            Toggle(isOn: Binding(
                get: { manager.hideDockIcon },
                set: { manager.setHideDockIcon($0) })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("隐藏 Dock 图标").foregroundStyle(.white).font(.subheadline.bold())
                    Text("只留菜单栏，后台继续自动切换").font(.caption).foregroundStyle(.white.opacity(0.7))
                }
            }
            .toggleStyle(.switch)
            Spacer()
            if manager.checkingUpdate {
                ProgressView().controlSize(.small)
            }
            Button("手动检查更新") { manager.checkForUpdates(manual: true) }
                .glassButton()
            if manager.latestVersion != nil {
                Button("下载更新") { manager.openLatestRelease() }
                    .glassButton(prominent: true)
            }
        }
        }
        .padding(14)
        .liquidGlass()
    }
}

struct MenuBarView: View {
    @EnvironmentObject var manager: SolunaManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("当前：\(manager.currentSlotName)")
        Divider()
        ForEach(manager.collections) { collection in
            Button("\(manager.selectedCollectionID == collection.id ? "✓ " : "")\(collection.name)") {
                manager.selectCollection(collection.id)
            }
        }
        Divider()
        Button(manager.isEnabled ? "暂停自动更换" : "开始自动更换") {
            manager.setEnabled(!manager.isEnabled)
        }
        Button("立即切换到当前时段") { manager.applyCurrent(force: true) }
        Divider()
        Button(manager.hideDockIcon ? "在 Dock 显示图标" : "隐藏 Dock 图标") {
            manager.setHideDockIcon(!manager.hideDockIcon)
        }
        Button("打开设置…") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        Button("退出Soluna") { NSApp.terminate(nil) }
    }
}

@main
struct SolunaApp: App {
    @StateObject private var manager = SolunaManager()

    var body: some Scene {
        WindowGroup("Soluna", id: "main") {
            ContentView().environmentObject(manager)
        }
        .windowResizability(.automatic)

        MenuBarExtra("Soluna", systemImage: "sun.and.horizon.fill") {
            MenuBarView().environmentObject(manager)
        }
    }
}
