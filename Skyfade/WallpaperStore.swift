import Foundation

struct WallpaperStore {
    typealias Node = [String: Any]
    let url: URL
    var initial: URL { url.appendingPathExtension("soluna.bak") }
    var manual: URL { url.appendingPathExtension("soluna.manual") }
    var undo: URL { url.appendingPathExtension("soluna.undo") }
    private let imageProvider = "com.apple.wallpaper.choice.image"
    private let provider = "com.apple.wallpaper.choice.aerials"

    private func visit(_ root: inout Node, top: Bool = true, _ action: (inout Node) -> Void) {
        for key in Array(root.keys) where key != "Idle" && key != "SystemDefault" {
            if top && !["AllSpacesAndDisplays", "Spaces", "Displays"].contains(key) { continue }
            // macOS uses "$null" when each space has its own wallpaper.
            if top && key == "AllSpacesAndDisplays" && root[key] as? String == "$null" { continue }
            guard var child = root[key] as? Node else {
                if top || key == "Desktop" || key == "Linked" {
                    var invalid = Node()
                    action(&invalid)
                }
                continue
            }
            if key == "Desktop" || key == "Linked" {
                action(&child)
            } else {
                visit(&child, top:false, action)
            }
            root[key] = child
        }
    }

    private func decode(_ data: Data) throws -> Node {
        guard var root = try PropertyListSerialization.propertyList(from:data, format:nil) as? Node,
              ["AllSpacesAndDisplays", "Spaces", "Displays"].contains(where: { root[$0] is Node })
        else { throw CocoaError(.fileReadCorruptFile) }
        var count = 0, valid = true
        visit(&root) { node in
            guard let content = node["Content"] as? Node, let choices = content["Choices"] as? [Node],
                  let choice = choices.first, let kind = choice["Provider"] as? String, !kind.isEmpty,
                  kind != provider || !(asset(node) ?? "").isEmpty else {
                valid = false
                return
            }
            count += 1
        }
        guard valid, count > 0 else { throw CocoaError(.fileReadCorruptFile) }
        return root
    }

    private func asset(_ node: Node) -> String? {
        guard let content = node["Content"] as? Node, let choices = content["Choices"] as? [Node],
              let first = choices.first, first["Provider"] as? String == provider,
              let config = first["Configuration"] as? Data,
              let values = try? PropertyListSerialization.propertyList(from:config, format:nil) as? Node
        else { return nil }
        return values["assetID"] as? String
    }

    var currentID: String? {
        guard var root = try? decode(Data(contentsOf:url)) else { return nil }
        var ids = Set<String>()
        visit(&root) { ids.insert(asset($0) ?? "") }
        return ids.count == 1 ? ids.first : nil
    }

    private func verifiedCopy(_ data: Data, to destination: URL) throws {
        _ = try decode(data)
        try data.write(to:destination, options:.atomic)
        guard try Data(contentsOf:destination) == data else { throw CocoaError(.fileWriteUnknown) }
    }

    func backup() throws { try verifiedCopy(Data(contentsOf:url), to:manual) }

    func restore(from source: URL, reload: () throws -> Void = {}) throws {
        let snapshot = try Data(contentsOf: source)
        _ = try decode(snapshot)
        let before = try Data(contentsOf: url)
        let pending = undo.appendingPathExtension("pending")
        try verifiedCopy(before, to:pending)
        try install(snapshot, replacing:before, reload:reload) {
            try verifiedCopy(before, to:undo)
        }
        try? FileManager.default.removeItem(at:pending)
    }

    private func install(_ data: Data, replacing before: Data, rollback: Data? = nil, reload: () throws -> Void,
                         finish: () throws -> Void = {}) throws {
        guard try Data(contentsOf:url) == before else { throw CocoaError(.fileWriteFileExists) }
        try data.write(to:url, options:.atomic)
        do {
            try reload()
            try finish()
        } catch {
            // Only roll back our own write, never a concurrent edit by System Settings.
            if try Data(contentsOf:url) == data {
                try (rollback ?? before).write(to:url, options:.atomic)
                try? reload()
            }
            throw error
        }
    }

    func apply(_ id: String, reload: () throws -> Void = {}) throws -> Bool {
        try applyChoice(provider, configuration:["assetID":id], reload:reload)
    }

    func applyPhoto(_ photo: URL, register: (() throws -> Void)? = nil, reload: () throws -> Void = {}) throws -> Bool {
        guard FileManager.default.isReadableFile(atPath:photo.path) else { throw PhotoError("找不到图片，请重新导入。") }
        let config: Node = ["type":"imageFile","url":["relative":photo.absoluteString]]
        return try applyChoice(imageProvider, configuration:config, register:register, reload:reload)
    }

    private func applyChoice(_ kind: String, configuration: Node, register: (() throws -> Void)? = nil, reload: () throws -> Void) throws -> Bool {
        let before = try Data(contentsOf:url)
        let original = try decode(before)
        var root = original
        let config = try PropertyListSerialization.data(fromPropertyList:configuration, format:.binary, options:0)
        let now = Date()
        func matches(_ choice: Node) -> Bool {
            guard choice["Provider"] as? String == kind, let data = choice["Configuration"] as? Data,
                  let actual = try? PropertyListSerialization.propertyList(from:data, format:nil) as? NSDictionary
            else { return false }
            return actual.isEqual(to:configuration)
        }
        var modified = false
        func update(_ node: inout Node) {
            guard var content = node["Content"] as? Node,
                  var choices = content["Choices"] as? [Node], !choices.isEmpty else { return }
            let photo = kind == imageProvider
            if (!photo || choices.count == 1), matches(choices[0]) { return }
            choices[0]["Provider"] = kind
            choices[0]["Configuration"] = config
            choices[0]["Files"] = [String]()
            if photo {
                choices = [choices[0]]
                content["Shuffle"] = "$null"
            }
            content["Choices"] = choices
            node["Content"] = content
            node["LastSet"] = now
            node["LastUse"] = now
            modified = true
        }
        // Keep the existing Linked or Desktop/Idle layout, including the login fallback.
        visit(&root, update)
        if var fallback = root["SystemDefault"] as? Node {
            visit(&fallback, top:false, update)
            root["SystemDefault"] = fallback
        }
        guard modified || register != nil else { return false }
        if FileManager.default.fileExists(atPath: initial.path) {
            _ = try decode(Data(contentsOf:initial))
        } else {
            try verifiedCopy(before, to:initial)
        }
        var expected = before
        if let register {
            guard try Data(contentsOf:url) == before else { throw CocoaError(.fileWriteFileExists) }
            try register()
            // WallpaperAgent persists the native selection asynchronously, often after 500 ms.
            let deadline = ProcessInfo.processInfo.systemUptime + 2
            repeat {
                expected = try Data(contentsOf:url)
                if expected != before { break }
                Thread.sleep(forTimeInterval:0.025)
            } while ProcessInfo.processInfo.systemUptime < deadline
            if expected != before {
                var native = try decode(expected)
                var registered: Node?
                visit(&native) { node in
                    if let content = node["Content"] as? Node,
                       let choice = (content["Choices"] as? [Node])?.first, matches(choice) {
                        registered = content
                    }
                }
                guard let content = registered else { throw CocoaError(.fileWriteFileExists) }
                // Settings identifies the registered choice by its original bytes, including key order.
                func adopt(_ node: inout Node) {
                    guard node["Content"] is Node else { return }
                    node["Content"] = content
                }
                visit(&root, adopt)
                if var fallback = root["SystemDefault"] as? Node {
                    visit(&fallback, top:false, adopt)
                    root["SystemDefault"] = fallback
                }
            }
        }
        let result = (root as NSDictionary).isEqual(to:original) ? before : try PropertyListSerialization.data(fromPropertyList:root, format:.binary, options:0)
        try install(result, replacing:expected, rollback:before, reload:reload)
        return true
    }
}
