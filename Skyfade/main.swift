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


// MARK: - 管理器

final class SkyfadeManager: NSObject, ObservableObject, CLLocationManagerDelegate {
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

    private let defaults: UserDefaults
    let sandbox: URL?
    let wallpaper: WallpaperStore
    @Published var now = Date()
    @Published var currentID: String?
    @Published var backupMessage = ""
    private var timer: Timer?
    private var preparing: String?
    private let photoQueue = DispatchQueue(label:"Skyfade.HEIC",qos:.userInitiated)
    private var lastAppliedKey: String = ""
    private let locationManager = CLLocationManager()
    private var solarRequest = UUID()
    private let solarQueue = DispatchQueue(label:"Skyfade.Solar",qos:.utility)
    @Published private var calibration: (id:String, slots:[String], plan:DayPlan, reading:SolarReading)?
    private var coordinate: CLLocationCoordinate2D?

    private var aerialsDir: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/aerials")
    }
    var appDir: URL {
        if let sandbox { return sandbox }
        // 沿用旧版的计划和缓存目录，升级时无需搬迁数据。
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Soluna", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private var storeURL: URL { appDir.appendingPathComponent("collections.json") }

    init(defaults: UserDefaults = .standard, sandbox: URL? = nil) {
        self.defaults = defaults
        self.sandbox = sandbox
        let folder = sandbox ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/com.apple.wallpaper/Store")
        wallpaper = WallpaperStore(url: folder.appendingPathComponent("Index.plist"))
        super.init()
        selectedCollectionID = defaults.string(forKey: "selectedCollection") ?? "golden-gate"
        activeCollectionID = defaults.string(forKey: "activeCollection") ?? selectedCollectionID
        loadCollections()
        isEnabled = defaults.bool(forKey: "enabled")
        followSun = defaults.bool(forKey: "followSun")
        autoCheckUpdate = defaults.object(forKey: "autoCheckUpdate") as? Bool ?? true
        hideDockIcon = defaults.bool(forKey: "hideDockIcon")
        loadAssets()
        refreshCurrentName()
        guard sandbox == nil else { return }
        locationManager.delegate = self
        if tracksSun { requestLocation() }
        observeWake()
        applyDockIconVisibility()
        checkIfDue()
        refreshLaunchAtLogin()
        startTimer()
        if isEnabled { applyCurrent(force: true) }
    }

    private func checkIfDue() {
        guard autoCheckUpdate, Date().timeIntervalSince1970 - defaults.double(forKey:"lastUpdateCheck") >= 86400 else { return }
        checkForUpdates(manual:false)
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
                    if let hour = savedSlot["hour"] as? Int, (0..<24).contains(hour) { result[ci].slots[si].hour = hour }
                    if let minute = savedSlot["minute"] as? Int, (0..<60).contains(minute) { result[ci].slots[si].minute = minute }
                    if let eh = savedSlot["endHour"] as? Int, (0..<24).contains(eh) { result[ci].slots[si].endHour = eh }
                    if let em = savedSlot["endMinute"] as? Int, (0..<60).contains(em) { result[ci].slots[si].endMinute = em }
                }
            }
        }
        do { result += try loadCustom() }
        catch {
            statusMessage = "自定义合集加载失败，已暂停计划。" + error.localizedDescription
            defaults.set(false, forKey:"enabled")
        }
        collections = result
        if !result.contains(where: { $0.id == activeCollectionID }) {
            defaults.set(false,forKey:"enabled")
            if statusMessage.isEmpty { statusMessage = "找不到当前合集，已暂停自动切换。" }
            activeCollectionID = result[0].id
        }
        if !result.contains(where: { $0.id == selectedCollectionID }) { selectedCollectionID = activeCollectionID }
    }

    private func saveSelection() {
        defaults.set(selectedCollectionID, forKey: "selectedCollection")
        defaults.set(activeCollectionID, forKey: "activeCollection")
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
        let builtIn = collections.filter { $0.mode == nil }.flatMap(\.slots)
        let neededShotIDs = Set(builtIn.map(\.shotID))
        let neededKeywords = builtIn.map(\.assetKeywords)
        assets = found.filter { asset in
            if let shot = asset.shotID, neededShotIDs.contains(shot) { return true }
            let lower = asset.name.lowercased()
            return neededKeywords.contains { $0.allSatisfy { lower.contains($0) } }
        }
        if assets.isEmpty && statusMessage.isEmpty {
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
        guard slot.imageExtension == nil else { return nil }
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
        if let url = photoURL(slot) { return FileManager.default.isReadableFile(atPath:url.path) }
        guard let asset = asset(for: slot) else { return false }
        return (asset.videoURL.map { FileManager.default.fileExists(atPath:$0.path) } ?? false) || localVideoURL(asset).map {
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
        if let url = photoURL(slot) { return url }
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

    func applySlot(collection: WallpaperCollection, slot: TimeSlot) {
        if apply(collection, slot) {
            pauseSchedule()
            statusMessage = "已手动设为壁纸，自动切换已暂停。"
        }
    }

    // MARK: 时段判断

    func effectiveMinutes(for slot: TimeSlot, index: Int, collectionID: String, date: Date) -> Int {
        if followSun, let coord = coordinate {
            let sun = SolarCalculator.sunTimes(date: date, coordinate: coord)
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

    func solarDeadline(for group: WallpaperCollection) -> Date? {
        guard isEnabled, group.id == activeCollectionID, group.mode == .solar,
              let state = calibration, state.id == group.id, state.slots == group.slots.map(\.id),
              state.reading.deadline > now else { return nil }
        return state.reading.deadline
    }

    private func syncSolar(_ target: DynamicPhoto, since: Date, previous: DayPlan? = nil, retry: Bool = true) {
        guard sandbox == nil, target.solar else { return }
        let request = UUID()
        solarRequest = request
        solarQueue.asyncAfter(deadline:.now()+(retry ? 3 : 6)) { [weak self] in
            let sample = SolarReading.read(file:target.file,count:target.plan.starts.count,since:since)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.solarRequest == request, self.isEnabled,
                      self.lastAppliedKey == target.key, self.desktopURL == target.file.standardizedFileURL else { return }
                guard let sample, sample.deadline > Date() else {
                    if retry { self.syncSolar(target,since:since,previous:previous,retry:false) }
                    return
                }
                let group = self.activeCollection
                guard group.mode == .solar, group.slots.indices.contains(sample.index),
                      DynamicPhoto(in:self.appDir,group:group,plan:target.plan).key == target.key else { return }
                self.now = Date()
                let cal = Calendar.current
                let boundary = cal.dateInterval(of:.minute,for:sample.deadline)?.end ?? sample.deadline
                let next = cal.component(.hour,from:boundary)*60 + cal.component(.minute,from:boundary)
                let base = previous ?? self.plan(for:group,on:self.now)
                let aligned = base.aligned(current:sample.index,minute:self.minute,next:next)
                self.calibration = (group.id,group.slots.map(\.id),aligned,sample)
                self.currentID = group.slots[sample.index].id
                self.updateCurrentName()
                DispatchQueue.main.asyncAfter(deadline:.now()+sample.deadline.timeIntervalSinceNow) { [weak self] in
                    guard let self, self.solarRequest == request, self.isEnabled,
                          self.lastAppliedKey == target.key, self.desktopURL == target.file.standardizedFileURL else { return }
                    self.now = Date()
                    self.syncSolar(target,since:sample.deadline.addingTimeInterval(-3),previous:aligned)
                }
            }
        }
    }

    var tracksSun: Bool { activeCollection.mode.map { $0 == .solar } ?? followSun }

    func plan(for collection: WallpaperCollection, on date: Date) -> DayPlan {
        if let mode = collection.mode {
            switch mode {
            case .fixed: return DayPlan(starts:collection.slots.map(\.start))
            case .even: return DayPlan(starts:collection.slots.indices.map { $0 * 1440 / collection.slots.count })
            case .solar:
                if Calendar.current.isDate(date,inSameDayAs:now), solarDeadline(for:collection) != nil,
                   let calibration { return calibration.plan }
                let sun = coordinate.map { SolarCalculator.sunTimes(date:date,coordinate:$0) }
                return DayPlan(starts:collection.sunStarts(rise:sun?.sunrise ?? 360,set:sun?.sunset ?? 1080))
            }
        }
        guard followSun, coordinate != nil else { return DayPlan(slots: collection.slots) }
        return DayPlan(starts: collection.slots.enumerated().map {
            effectiveMinutes(for: $0.element, index: $0.offset, collectionID: collection.id, date: date)
        })
    }

    var minute: Int {
        let c = Calendar.current
        return c.component(.hour, from: now) * 60 + c.component(.minute, from: now)
    }

    func currentSlot() -> (collection: WallpaperCollection, slot: TimeSlot, index: Int) {
        let group = activeCollection
        let i = plan(for: group, on: now).index(at: minute)
        return (group, group.slots[i], i)
    }

    var nextChange: String {
        guard isEnabled else { return "已暂停，恢复后按计划切换" }
        if let deadline = solarDeadline(for:activeCollection) {
            return deadline.formatted(date:.omitted,time:.standard) + " · macOS 日照计划"
        }
        if activeCollection.mode == .solar { return "由 macOS 根据太阳位置切换" }
        let cal = Calendar.current
        let group = activeCollection
        let tomorrow = cal.date(byAdding: .day, value:1, to:now) ?? now
        guard let next = plan(for:group, on:now).next(after:minute, tomorrow:plan(for:group, on:tomorrow)) else {
            return "暂无下一时段"
        }
        let time = next.minute % 1440
        let day = next.minute >= 1440 ? tomorrow : now
        let target = cal.date(bySettingHour: time / 60, minute: time % 60, second: 0, of: day) ?? day
        let left = max(1, Int(ceil(target.timeIntervalSince(now) / 60)))
        let remaining = left >= 60 ? "\(left / 60) 小时 \(left % 60) 分钟" : "\(left) 分钟"
        return "\(remaining)后  ·  \(SolarCalculator.format(time)) \(group.slots[next.index].name)"
    }

    func slotID(_ slot: TimeSlot) -> String? {
        slot.imageExtension == nil ? asset(for:slot)?.id : slot.id
    }

    private var desktopURL: URL? {
        guard sandbox == nil, let screen = NSScreen.main else { return nil }
        return NSWorkspace.shared.desktopImageURL(for:screen)?.standardizedFileURL
    }

    private var desktopID: String? {
        if let url = desktopURL {
            let parent = url.deletingLastPathComponent()
            if parent.path == appDir.appendingPathComponent("Photos").standardizedFileURL.path {
                return url.deletingPathExtension().lastPathComponent
            }
            let groupDir = parent.deletingLastPathComponent()
            if groupDir.deletingLastPathComponent().path == appDir.appendingPathComponent("Dynamic").standardizedFileURL.path,
               let group = collections.first(where:{ $0.id == groupDir.lastPathComponent }) {
                return group.slots[plan(for:group,on:now).index(at:minute)].id
            }
        }
        return wallpaper.currentID
    }

    func refreshCurrentName() {
        currentID = desktopID
        updateCurrentName()
    }

    func updateCurrentName() {
        for group in collections {
            if let slot = group.slots.first(where: { slotID($0) == currentID && currentID != nil }) {
                currentSlotName = "\(group.name) · \(slot.name)"
                return
            }
        }
        currentSlotName = "系统壁纸"
    }

    func applyCurrent(force: Bool = false, refreshDesktop: Bool = false) {
        guard isEnabled || force else { return }
        if force { now = Date() }
        let (collection, slot, _) = currentSlot()
        if isEnabled, collection.mode != nil, collection.slots.count > 1 {
            let schedule = plan(for:collection,on:now)
            let target = DynamicPhoto(in:appDir,group:collection,plan:schedule)
            if preparing != target.key { preparing = nil }
            if !force && target.key == lastAppliedKey {
                if currentID != slot.id && (sandbox != nil || desktopURL == target.file.standardizedFileURL) {
                    currentID = slot.id
                    updateCurrentName()
                }
                return
            }
            guard preparing == nil else { return }
            let urls = collection.slots.compactMap(photoURL)
            guard urls.count == collection.slots.count else { statusMessage = "图片路径无效。"; return }
            preparing = target.key
            if target.isCurrent {
                finishDynamic(target,result:.success(nil),refresh:refreshDesktop)
            } else if sandbox == nil {
                statusMessage = "正在生成「\(collection.name)」动态壁纸…"
                photoQueue.async { [self] in
                    let result = Result<URL?,Error> { try target.stage(urls) }
                    DispatchQueue.main.async { self.finishDynamic(target,result:result) }
                }
            } else {
                finishDynamic(target,result:Result { try target.stage(urls) })
            }
            return
        }
        preparing = nil
        let key = "\(collection.id)-\(slot.id)"
        guard force || key != lastAppliedKey else { return }
        lastAppliedKey = apply(collection,slot) ? key : ""
    }

    private func finishDynamic(_ target: DynamicPhoto, result: Result<URL?,Error>, refresh: Bool = false) {
        defer {
            if let temporary = try? result.get() { try? FileManager.default.removeItem(at:temporary) }
        }
        guard preparing == target.key, isEnabled else { return }
        preparing = nil
        let (collection,slot,_) = currentSlot()
        guard DynamicPhoto(in:appDir,group:collection,plan:plan(for:collection,on:now)).key == target.key else { return }
        do {
            let staged = try result.get()
            if let staged {
                guard rename(staged.path,target.file.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue:errno) ?? .EIO) }
            }
            let since = Date().addingTimeInterval(refresh || staged != nil ? -0.5 : -120)
            lastAppliedKey = apply(collection,slot,photo:target.file,refresh:refresh || staged != nil) ? target.key : ""
            if lastAppliedKey == target.key {
                if !target.solar || staged != nil { calibration = nil }
                syncSolar(target,since:since)
            }
        } catch {
            statusMessage = error.localizedDescription
            lastAppliedKey = ""
        }
    }

    private func apply(_ collection: WallpaperCollection, _ slot: TimeSlot, photo: URL? = nil, refresh: Bool = false) -> Bool {
        if let url = photo ?? photoURL(slot) {
            do {
                let register = sandbox == nil && (refresh || desktopURL != url.standardizedFileURL)
                _ = try wallpaper.applyPhoto(url, register:register ? { try Self.registerPhoto(url) } : nil,
                                             reload:reloadWallpaper)
                currentID = slot.id
                currentSlotName = "\(collection.name) · \(slot.name)"
                statusMessage = ""
                return true
            } catch {
                statusMessage = "设置图片失败。" + error.localizedDescription
                return false
            }
        }
        guard let asset = asset(for:slot), isDownloaded(slot) else {
            statusMessage = "\(collection.name) · \(slot.name) 尚未下载，请前往系统设置。"
            return false
        }
        do {
            _ = try wallpaper.apply(asset.id, reload:reloadWallpaper)
            currentID = asset.id
            currentSlotName = "\(collection.name) · \(slot.name)"
            statusMessage = ""
            return true
        } catch {
            statusMessage = "壁纸切换失败，检查配置及备份。\(error.localizedDescription)"
            return false
        }
    }

    static func registerPhoto(_ url: URL) throws {
        guard let screen = NSScreen.main else { throw PhotoError("没有可用显示器。") }
        if url.deletingLastPathComponent().lastPathComponent == "Current",
           let helper = Bundle.main.url(forAuxiliaryExecutable:"RegisterPhoto") {
            let task = Process()
            task.executableURL = helper
            task.arguments = [url.path]
            try task.run()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { throw PhotoError("系统未能登记动态壁纸。") }
            return
        }
        let workspace = NSWorkspace.shared
        try workspace.setDesktopImageURL(url, for:screen, options:workspace.desktopImageOptions(for:screen) ?? [:])
    }

    private func reloadWallpaper() throws {
        guard sandbox == nil else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        task.arguments = ["-u", NSUserName(), "WallpaperAgent"]
        try task.run()
        task.waitUntilExit()
        if task.terminationStatus != 0 { throw CocoaError(.executableRuntimeMismatch) }
    }

    func backup() {
        do {
            try wallpaper.backup()
            backupMessage = "已备份当前系统墙纸配置。"
        } catch { backupMessage = "备份失败。\(error.localizedDescription)" }
    }

    func restore(_ url: URL) {
        do {
            try wallpaper.restore(from:url, reload:reloadWallpaper)
            pauseSchedule()
            refreshCurrentName()
            statusMessage = ""
            backupMessage = "已恢复，自动切换已暂停。"
        } catch { backupMessage = "无法恢复，请检查备份。\(error.localizedDescription)" }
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
        now = Date()
        refreshCurrentName()
        guard isEnabled else { return }
        let (collection, slot, _) = currentSlot()
        let key = "\(collection.id)-\(slot.id)"
        // 合盖期间没跨过壁纸时段：壁纸本来就是对的，什么都不做，用户无感
        guard key != slotKeyAtSleep else {
            if collection.mode == .solar, collection.slots.count > 1 {
                let target = DynamicPhoto(in:appDir,group:collection,plan:plan(for:collection,on:now))
                if desktopURL == target.file.standardizedFileURL { syncSolar(target,since:now.addingTimeInterval(-120)) }
            }
            return
        }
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
                statusMessage = "已登记开机启动，但需要在系统设置→通用→登录项里允许 Skyfade"
                SMAppService.openSystemSettingsLoginItems()
            } else {
                statusMessage = on ? "已开启开机自动启动" : "已关闭开机自动启动"
            }
        } catch {
            statusMessage = "开机启动设置失败，请在系统设置→通用→登录项里手动添加 Skyfade"
        }
        refreshLaunchAtLogin()
    }

    // MARK: 检查更新（GitHub Releases）

    /// 发布仓库，格式 "用户名/仓库名"。上架 GitHub 后改成你的仓库即可。
    static let githubRepo = "kcdchairs/Skyfade"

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
        defaults.set(on, forKey: "autoCheckUpdate")
        if on { checkForUpdates(manual: false) }
    }

    func setHideDockIcon(_ on: Bool) {
        hideDockIcon = on
        defaults.set(on, forKey: "hideDockIcon")
        applyDockIconVisibility()
        statusMessage = on ? "已隐藏 Dock 图标，Skyfade 在菜单栏后台运行" : "已在 Dock 显示 Skyfade 图标"
    }

    private func applyDockIconVisibility() {
        // accessory = 不在 Dock 显示、只留菜单栏，后台自动切换照常运行
        NSApp.setActivationPolicy(hideDockIcon ? .accessory : .regular)
    }

    func checkForUpdates(manual: Bool) {
        guard !checkingUpdate else { return }
        defaults.set(Date().timeIntervalSince1970, forKey:"lastUpdateCheck")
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
                    if !manual { self.statusMessage = "Skyfade 有新版本 v\(latest)，请前往设置下载" }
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

    private func pauseSchedule() {
        solarRequest = UUID()
        calibration = nil
        preparing = nil
        isEnabled = false
        defaults.set(false,forKey:"enabled")
    }

    func setEnabled(_ on: Bool) {
        if !on {
            // A native dynamic wallpaper keeps changing even when the app stops scheduling.
            if isEnabled, activeCollection.mode != nil, activeCollection.slots.count > 1,
               let url = desktopURL, url.path.hasPrefix(appDir.appendingPathComponent("Dynamic").path + "/") {
                now = Date()
                let (group,slot,_) = currentSlot()
                guard apply(group,slot) else { return }
            }
            pauseSchedule()
            return
        }
        now = Date()
        isEnabled = true
        defaults.set(true, forKey: "enabled")
        applyCurrent(force: true)
    }

    func setFollowSun(_ on: Bool) {
        followSun = on
        defaults.set(on, forKey: "followSun")
        if on { requestLocation() }
        lastAppliedKey = ""
        refreshCurrentName()
        if isEnabled { applyCurrent(force: true) }
    }

    func selectCollection(_ id: String) {
        // 只浏览这一组，不动壁纸；真正启用要点「使用这一组」
        selectedCollectionID = id
        saveSelection()
    }

    func activateCollection(_ id: String) {
        activeCollectionID = id
        if tracksSun { requestLocation() }
        selectedCollectionID = id
        saveSelection()
        lastAppliedKey = ""
        refreshCurrentName()
        if isEnabled { applyCurrent(force: true) }
    }

    func saveSchedule(_ group: WallpaperCollection) -> Bool {
        guard let i = collections.firstIndex(where: { $0.id == group.id }),
              DayPlan(slots:group.slots).issue == nil else { return false }
        var updated = collections
        updated[i] = group
        do {
            try JSONEncoder().encode(updated.filter { $0.mode == nil }).write(to:storeURL, options:.atomic)
        } catch { return false }
        collections = updated
        if group.id == activeCollectionID && !followSun { applyCurrent() }
        return true
    }

    private func startTimer() {
        // 15 秒检查一次下载状态：只查视频文件是否存在，不重复解析目录清单，省内存省电
        // 用未调度的 Timer 只加进 common 模式一次；scheduledTimer 再 add 一次会重复触发、白费电
        timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.now = Date()
            self.checkIfDue()
            if let coordinate = self.coordinate, self.tracksSun { self.refreshSun(coordinate) }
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
            if self.calibration != nil && (self.solarDeadline(for:self.activeCollection) == nil || self.desktopURL?.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent != self.activeCollectionID) {
                self.calibration = nil
            }
            if self.desktopID != self.currentID { self.refreshCurrentName() }
            self.applyCurrent()
        }
        timer?.tolerance = 5
        if let timer { RunLoop.main.add(timer, forMode: .common) }
    }

    // MARK: 定位

    func requestLocation() {
        guard sandbox == nil else { return }
        locationManager.requestWhenInUseAuthorization()
        locationManager.requestLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.first else { return }
        coordinate = loc.coordinate
        refreshSun(loc.coordinate)
        if isEnabled && tracksSun { applyCurrent() }
    }

    private func refreshSun(_ coordinate: CLLocationCoordinate2D) {
        let sun = SolarCalculator.sunTimes(date: now, coordinate: coordinate)
        sunriseText = SolarCalculator.format(sun.sunrise)
        sunsetText = SolarCalculator.format(sun.sunset)
        // 位置只在本机算日出日落，不反查地名、不上传、不保存坐标
        locationName = "已定位（本机计算）"
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        coordinate = nil
        sunriseText = "—"
        sunsetText = "—"
        locationName = "定位失败，使用备用时间"
        if isEnabled && activeCollection.mode == .solar { applyCurrent() }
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
            kCGImageSourceThumbnailMaxPixelSize: 1600,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(img, forKey: url as NSURL)
        return img
    }
}
