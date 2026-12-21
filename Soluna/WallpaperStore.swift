import Foundation

struct WallpaperStore {
    typealias Node = [String: Any]
    let url: URL
    var initial: URL { url.appendingPathExtension("soluna.bak") }
    var manual: URL { url.appendingPathExtension("soluna.manual") }
    var undo: URL { url.appendingPathExtension("soluna.undo") }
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

    private func install(_ data: Data, replacing before: Data, reload: () throws -> Void,
                         finish: () throws -> Void = {}) throws {
        guard try Data(contentsOf:url) == before else { throw CocoaError(.fileWriteFileExists) }
        try data.write(to:url, options:.atomic)
        do {
            try reload()
            try finish()
        } catch {
            // Only roll back our own write, never a concurrent edit by System Settings.
            if try Data(contentsOf:url) == data {
                try before.write(to:url, options:.atomic)
                try? reload()
            }
            throw error
        }
    }

    func apply(_ id: String, reload: () throws -> Void = {}) throws -> Bool {
        let before = try Data(contentsOf:url)
        var root = try decode(before)
        let config = try PropertyListSerialization.data(fromPropertyList:["assetID":id], format:.binary, options:0)
        let now = Date()
        var modified = false
        visit(&root) { node in
            guard asset(node) != id, var content = node["Content"] as? Node,
                  var choices = content["Choices"] as? [Node], !choices.isEmpty else { return }
            choices[0]["Provider"] = provider
            choices[0]["Configuration"] = config
            choices[0]["Files"] = [String]()
            content["Choices"] = choices
            node["Content"] = content
            node["LastSet"] = now
            node["LastUse"] = now
            modified = true
        }
        guard modified else { return false }
        if FileManager.default.fileExists(atPath: initial.path) {
            _ = try decode(Data(contentsOf:initial))
        } else {
            try verifiedCopy(before, to:initial)
        }
        let result = try PropertyListSerialization.data(fromPropertyList:root, format:.binary, options:0)
        try install(result, replacing:before, reload:reload)
        return true
    }
}
