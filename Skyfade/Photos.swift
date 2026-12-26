import AppKit
import ImageIO
import UniformTypeIdentifiers

enum PhotoMode: String, Codable, CaseIterable {
    case fixed = "固定时间", even = "均匀分配", solar = "跟随日照"
}

extension WallpaperCollection {
    static func custom() -> Self {
        Self(id:UUID().uuidString, name:"", slots:[], mode:.even)
    }

    mutating func addImages(_ urls: [URL]) {
        let firstImport = slots.isEmpty
        for url in urls {
            let name = url.deletingPathExtension().lastPathComponent
            let slot = TimeSlot(id:UUID().uuidString, name:name, shotID:"", assetKeywords:[],
                                hour:0, minute:0, imageExtension:url.pathExtension.lowercased())
            slots.append(slot)
            if !firstImport {
                let used = Set(slots.dropLast().map(\.start))
                let previous = slots.dropLast().last?.start ?? -60
                if let free = (0..<1440).lazy.map({ (previous + 60 + $0) % 1440 }).first(where:{ !used.contains($0) }) {
                    slots[slots.count-1].startMinute = free
                }
            }
        }
        if firstImport { distribute() }
    }

    mutating func distribute() {
        for i in slots.indices { slots[i].startMinute = i * 1440 / slots.count }
    }

    // First photo at sunrise, first night photo at sunset. The night wraps through midnight.
    func sunStarts(rise: Int, set: Int) -> [Int] {
        let day = (slots.count + 1) / 2
        let night = slots.count - day
        let light = (set - rise + 1440) % 1440
        guard light >= day, 1440-light >= night else {
            return slots.indices.map { (360 + $0 * 1440 / slots.count) % 1440 }
        }
        return slots.indices.map { i in
            let minute = i < day ? rise + light * i / day : set + (1440-light) * (i-day) / night
            return minute % 1440
        }
    }

    var photoIssue: String? {
        guard mode != nil, UUID(uuidString:id) != nil,
              !name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return "请输入合集名称。" }
        guard (1...1440).contains(slots.count) else { return "请选择 1 至 1440 张图片。" }
        guard slots.allSatisfy({ UUID(uuidString:$0.id) != nil && $0.validPhotoType &&
            (0..<24).contains($0.hour) && (0..<60).contains($0.minute) }),
            Set(slots.map(\.id)).count == slots.count else { return "请使用 JPEG、PNG、HEIC 或 TIFF 图片。" }
        if mode == .fixed && Set(slots.map(\.start)).count < slots.count { return "每张壁纸的开始时间需要不同。" }
        return nil
    }
}

extension TimeSlot {
    var validPhotoType: Bool {
        ["jpg","jpeg","png","heic","heif","tif","tiff"].contains(imageExtension ?? "")
    }
    var startMinute: Int {
        get { start }
        set { hour = newValue / 60; minute = newValue % 60 }
    }
}

struct PhotoError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension SkyfadeManager {
    private var photos: URL { appDir.appendingPathComponent("Photos",isDirectory:true) }
    private var catalog: URL { photos.appendingPathComponent("collections.json") }

    func photoURL(_ slot: TimeSlot) -> URL? {
        guard let ext = slot.imageExtension, slot.validPhotoType, UUID(uuidString:slot.id) != nil else { return nil }
        return photos.appendingPathComponent(slot.id).appendingPathExtension(ext)
    }

    func loadCustom() throws -> [WallpaperCollection] {
        guard FileManager.default.fileExists(atPath:catalog.path) else { return [] }
        let groups = try JSONDecoder().decode([WallpaperCollection].self,from:Data(contentsOf:catalog))
        guard groups.allSatisfy({ $0.photoIssue == nil }), Set(groups.map(\.id)).count == groups.count
        else { throw PhotoError("自定义合集文件损坏。") }
        return groups
    }

    private func writeCustom(_ updated: [WallpaperCollection]) throws {
        let old = try loadCustom()
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard try encoder.encode(old) == encoder.encode(collections.filter { $0.mode != nil }) else {
            throw PhotoError("合集已在其他窗口中更改，请重新打开应用。")
        }
        try encoder.encode(updated.filter { $0.mode != nil }).write(to:catalog,options:.atomic)
        collections = updated
        updateCurrentName()
    }

    func saveCustom(_ group: WallpaperCollection, sources: [String:URL]) throws {
        if let issue = group.photoIssue { throw PhotoError(issue) }
        let fm = FileManager.default
        try fm.createDirectory(at:photos,withIntermediateDirectories:true)
        var copied = [URL]()
        do {
            for slot in group.slots {
                guard let url = photoURL(slot) else { throw PhotoError("图片格式无效。") }
                if let source = sources[slot.id] {
                    guard source.isFileURL, (try source.resourceValues(forKeys:[.isRegularFileKey])).isRegularFile == true,
                          let image = CGImageSourceCreateWithURL(source as CFURL,nil),
                          let type = CGImageSourceGetType(image) as String?,
                          [UTType.jpeg,.png,.heic,.heif,.tiff].contains(where: { $0.identifier == type }),
                          PreviewImageCache.shared.image(for:source) != nil else {
                        throw PhotoError("无法读取「\(slot.name)」，请换一张图片。")
                    }
                    try fm.copyItem(at:source, to:url)
                    copied.append(url)
                } else if !fm.fileExists(atPath:url.path) {
                    throw PhotoError("找不到「\(slot.name)」，请移除后重新添加。")
                }
            }
            var updated = collections
            if let i = updated.firstIndex(where:{ $0.id == group.id }) { updated[i] = group }
            else { updated.append(group) }
            try writeCustom(updated)
        } catch {
            for url in copied { try? fm.removeItem(at:url) }
            throw error
        }
        selectCollection(group.id)
        if group.id == activeCollectionID {
            if group.mode == .solar { requestLocation() }
            applyCurrent()
        }
    }

    func deleteCustom(_ group: WallpaperCollection) throws {
        guard group.mode != nil, group.id != activeCollectionID else { throw PhotoError("请先启用其他合集。") }
        // The desktop and its backups may still reference these copies.
        try writeCustom(collections.filter { $0.id != group.id })
        if selectedCollectionID == group.id { selectCollection(activeCollectionID) }
    }
}
