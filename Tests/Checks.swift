import Foundation

@main struct Checks {
    static func main() throws {
        func slot(_ h: Int, _ end: Int) -> TimeSlot {
            TimeSlot(id: String(h), name: "Test", shotID: "", assetKeywords: [], hour: h, minute: 0, endHour: end)
        }
        let slots = [slot(6,18),slot(18,21),slot(21,6)]
        let plan = DayPlan(slots: slots)
        precondition(plan.index(at: 0) == 2 && plan.index(at: 360) == 0)
        precondition(plan.index(at: 1259) == 1 && plan.index(at: 1260) == 2)
        precondition(plan.segments.count == 4 && plan.issue == nil && !plan.hasGap)
        precondition(DayPlan(slots: [slot(22,7),slot(6,18)]).issue != nil)
        precondition(DayPlan(slots: [slot(6,6)]).issue != nil)
        let gap = DayPlan(slots: [slot(6,12),slot(18,23)])
        precondition(gap.hasGap && gap.index(at: 930) == 0)
        let sun = DayPlan(starts: [364,1011,1200])
        precondition(plan.next(after: 1439, tomorrow: sun)?.minute == 1804)
        precondition(sun.index(at: 363) == 2 && sun.index(at: 1011) == 1)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Index.plist")
        func data(_ value: Any) throws -> Data {
            try PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0)
        }
        let node = ["Content":["Choices":[["Provider":"old","Files":[] as [String]]]]]
        let original = try data(["AllSpacesAndDisplays":["Linked":node,"Idle":node]])
        try original.write(to: file)
        let store = WallpaperStore(url: file)
        func read(_ url: URL) -> Data? { try? Data(contentsOf: url) }
        try Data("bad".utf8).write(to:store.initial)
        precondition((try? store.apply("one")) == nil && read(file) == original)
        try FileManager.default.removeItem(at:store.initial)
        _ = try store.apply("one")
        precondition(read(store.initial) == original && store.currentID == "one")
        let changed = read(file)!
        let failure = { throw CocoaError(.fileWriteUnknown) }
        precondition((try? store.apply("other", reload:failure)) == nil && read(file) == changed)

        let parsed = try PropertyListSerialization.propertyList(from:changed, format:nil) as! [String:Any]
        let group = parsed["AllSpacesAndDisplays"] as! [String:Any]
        precondition((group["Idle"] as! NSDictionary).isEqual(to:node))
        try store.backup()
        _ = try store.apply("two")
        let second = read(file)
        try store.restore(from:store.manual)
        precondition(read(file) == changed && read(store.undo) == second)
        precondition((try? store.restore(from:store.undo, reload:failure)) == nil)
        precondition(read(file) == changed && read(store.undo) == second)
        try store.restore(from:store.undo)
        precondition(read(file) == second && read(store.undo) == changed)
        try data(["unrelated":1]).write(to:store.manual)
        precondition((try? store.restore(from:store.manual)) == nil && read(file) == second)
        let legacy = try data(["AllSpacesAndDisplays":"$null", "Spaces":["space":["Default":["Linked":node]]]] as [String:Any])
        try legacy.write(to:store.initial)
        precondition((try? store.apply("legacy-test")) == true)
        try second!.write(to:file)
        let suite = "SkyfadeTests." + UUID().uuidString
        let prefs = UserDefaults(suiteName:suite)!
        defer { prefs.removePersistentDomain(forName:suite) }
        prefs.set("sequoia", forKey:"activeCollection")
        prefs.set("tahoe", forKey:"selectedCollection")
        prefs.set(true, forKey:"hideDockIcon")
        let m = SkyfadeManager(defaults:prefs, sandbox:dir)
        precondition(m.hideDockIcon)
        precondition(m.wallpaper.initial == dir.appendingPathComponent("Index.plist.soluna.bak"))
        precondition(m.wallpaper.manual == dir.appendingPathComponent("Index.plist.soluna.manual"))
        precondition(m.wallpaper.undo == dir.appendingPathComponent("Index.plist.soluna.undo"))
        precondition(m.activeCollectionID == "sequoia" && m.selectedCollectionID == "tahoe")
        let groupToUse = m.activeCollection
        let fake = groupToUse.slots.map { AerialAsset(id:$0.id, shotID:$0.shotID, name:$0.name, videoURL:file) }
        m.assets = fake
        try Data("broken".utf8).write(to:store.initial)
        m.setEnabled(true)
        m.applySlot(collection:groupToUse,slot:groupToUse.slots[1])
        precondition(m.isEnabled && read(file) == second)
        try original.write(to:store.initial)
        m.applyCurrent()
        precondition(store.currentID == m.currentSlot().slot.id)
        m.applySlot(collection:groupToUse,slot:groupToUse.slots[1])
        precondition(!m.isEnabled && !prefs.bool(forKey:"enabled"))
        m.activateCollection("tahoe")
        m.applyCurrent()
        let reopened = SkyfadeManager(defaults:prefs, sandbox:dir)
        precondition(!reopened.isEnabled && reopened.activeCollectionID == "tahoe")
        precondition(store.currentID == groupToUse.slots[1].id)
        precondition(m.currentSlotName.contains(groupToUse.slots[1].name))
        let bad = ["Content":["Choices":[["Provider":"com.apple.wallpaper.choice.aerials","Configuration":Data()]]]]
        let malformed: [[String:Any]] = [
            ["Spaces": [:], "unrelated":["Linked":node]],
            ["AllSpacesAndDisplays":["Linked":node,"Desktop":42] as [String:Any]],
            ["AllSpacesAndDisplays":["Linked":bad]]
        ]
        let good = read(file)!
        for sample in malformed {
            try data(sample).write(to:store.manual)
            precondition((try? store.restore(from:store.manual)) == nil && read(file) == good)
        }
        m.assets = m.activeCollection.slots.map { AerialAsset(id:$0.id, shotID:$0.shotID, name:$0.name, videoURL:file) }
        m.now = Date().addingTimeInterval(-12*3600)
        m.applyCurrent(force:true)
        precondition(abs(m.now.timeIntervalSinceNow) < 5 && !m.isEnabled)
        try checkCustom(m, dir:dir, prefs:prefs)
        print("PASS schedule, backup, restore, startup, retry, manual pause, switching groups and restart")
    }
}
