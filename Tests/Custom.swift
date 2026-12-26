import AppKit

func checkCustom(_ m: SkyfadeManager, dir: URL, prefs: UserDefaults) throws {
    let source = dir.appendingPathComponent("sky.png")
    let image = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:8, pixelsHigh:8,
        bitsPerSample:8, samplesPerPixel:3, hasAlpha:false, isPlanar:false,
        colorSpaceName:.deviceRGB, bytesPerRow:0, bitsPerPixel:0)!
    try image.representation(using:.png, properties:[:])!.write(to:source)
    var group = WallpaperCollection.custom()
    group.name = "天空"
    group.addImages([source,source,source,source])
    let sources = Dictionary(uniqueKeysWithValues:group.slots.map { ($0.id,source) })
    let active = m.activeCollectionID
    precondition(m.plan(for:group,on:m.now).starts == [0,360,720,1080])
    group.mode = .solar
    precondition(group.sunStarts(rise:300,set:1200) == [300,750,1200,30])
    precondition(group.sunStarts(rise:360,set:1080) == [360,720,1080,0])
    precondition(m.plan(for:group,on:m.now).starts == [360,720,1080,0])
    group.mode = .fixed
    group.slots[0].hour = 6
    precondition((try? m.saveCustom(group, sources:sources)) == nil)
    group.slots[0].hour = 1
    var edited = group
    edited.mode = .solar
    edited.addImages([source])
    edited.mode = .fixed
    precondition(edited.slots[0].start == 60 && edited.photoIssue == nil)
    precondition(edited.sunStarts(rise:300,set:1200) == [300,600,900,1200,30])
    precondition(edited.sunStarts(rise:0,set:0).count == 5)
    var bad = sources
    bad[group.slots.last!.id] = dir.appendingPathComponent("Index.plist")
    precondition((try? m.saveCustom(group,sources:bad)) == nil)
    precondition(!m.collections.contains { $0.id == group.id })
    try m.saveCustom(group,sources:sources)
    try FileManager.default.removeItem(at:source)
    precondition(m.activeCollectionID == active && !m.isEnabled)
    let reopened = SkyfadeManager(defaults:prefs,sandbox:dir)
    let g = reopened.selectedCollection
    precondition(g.id == group.id && g.slots.count == 4 && g.mode == .fixed)
    precondition(reopened.plan(for:g,on:m.now).index(at:59) == 3)
    precondition(reopened.plan(for:g,on:m.now).index(at:60) == 0)
    precondition(g.slots.allSatisfy { reopened.isDownloaded($0) && reopened.asset(for:$0) == nil })
    reopened.activateCollection(g.id)
    precondition(!reopened.isEnabled)
    typealias Node = WallpaperStore.Node
    let file = reopened.wallpaper.url
    let old = ["Content":["Choices":[["Provider":"old"]]]]
    let linked: Node = ["Type":"linked","Linked":old]
    let root: Node = ["AllSpacesAndDisplays":linked,"Spaces":Node(),"Displays":Node(),"SystemDefault":linked]
    func write(_ value: Node) throws {
        try PropertyListSerialization.data(fromPropertyList:value,format:.binary,options:0).write(to:file)
    }
    func read() throws -> Node {
        try PropertyListSerialization.propertyList(from:Data(contentsOf:file),format:nil) as! Node
    }
    func checkImage(_ node: Node, _ url: URL) throws {
        let content = node["Content"] as! Node
        let choices = content["Choices"] as! [Node]
        precondition(choices.count == 1 && choices[0]["Provider"] as? String == "com.apple.wallpaper.choice.image", "photo missing from wallpaper store")
        let config = try PropertyListSerialization.propertyList(from:choices[0]["Configuration"] as! Data,format:nil) as! Node
        precondition(config["type"] as? String == "imageFile" && (config["url"] as? Node)?["relative"] as? String == url.absoluteString, "got \(config) expected \(url.absoluteString)")
    }
    try write(root)
    reopened.setEnabled(true)
    let photo = DynamicPhoto(in:dir,group:g,plan:reopened.plan(for:g,on:m.now)).file
    let sourceHEIC = CGImageSourceCreateWithURL(photo as CFURL,nil)!
    precondition(CGImageSourceGetCount(sourceHEIC) == 4)
    let metadata = CGImageSourceCopyMetadataAtIndex(sourceHEIC,0,nil)!
    let encoded = CGImageMetadataCopyStringValueWithPath(metadata,nil,"apple_desktop:h24" as CFString)! as String
    let schedule = try PropertyListSerialization.propertyList(from:Data(base64Encoded:encoded)!,format:nil) as! Node
    let times = schedule["ti"] as! [Node]
    precondition(times.map { $0["i"] as! Int } == [3,0,1,2,3])
    precondition(times.map { Int((($0["t"] as! Double)*1440).rounded()) } == [0,60,360,720,1080])
    precondition(schedule["ap"] as! [String:Int] == ["l":2,"d":3])
    let saved = try read()
    for key in ["AllSpacesAndDisplays","SystemDefault"] {
        let group = saved[key] as! Node
        precondition(group["Type"] as? String == "linked" && group["Idle"] == nil)
        try checkImage(group["Linked"] as! Node,photo)
    }
    let before = try Data(contentsOf:file)
    let login = SkyfadeManager(defaults:prefs,sandbox:dir)
    login.applyCurrent(force:true)
    precondition((try? Data(contentsOf:file)) == before)
    login.now = Calendar.current.startOfDay(for:login.now).addingTimeInterval(7*3600)
    login.applyCurrent()
    precondition(login.currentID == g.slots[1].id && (try? Data(contentsOf:file)) == before)
    print("PASS native HEIC, midnight wrap, light/dark, no rewrite on time boundary")
    // The native setter registers the preview but can split both Spaces and Idle.
    var registrations = 0, reloads = 0
    let current = (saved["SystemDefault"] as! Node)["Linked"] as! Node
    let native: Node = ["Type":"individual","Desktop":current,"Idle":current]
    let register = {
        registrations += 1
        try write(["AllSpacesAndDisplays":"$null","Spaces":["one":["Default":native]],"SystemDefault":native])
    }
    let store = login.wallpaper
    _ = try store.applyPhoto(photo, register:register, reload:{ reloads += 1 })
    precondition(registrations == 1 && reloads == 1 && (try? Data(contentsOf:file)) == before)
    let fail = { throw CocoaError(.fileWriteUnknown) }
    precondition((try? store.applyPhoto(photo, register:register, reload:fail)) == nil)
    precondition((try? Data(contentsOf:file)) == before)
    let conflict = { try write(root) }
    precondition((try? store.applyPhoto(photo, register:conflict)) == nil)
    let other = try read()
    precondition((other as NSDictionary).isEqual(to:root))
    // A new slot after reboot must update both the shared desktop and login fallback.
    let partial = {
        try write(["AllSpacesAndDisplays":["Type":"idle","Idle":old] as Node,
                   "Spaces":["one":["Default":native]],"SystemDefault":linked])
    }
    _ = try store.applyPhoto(photo, register:partial)
    let switched = try read()
    for key in ["AllSpacesAndDisplays","SystemDefault"] {
        let group = switched[key] as! Node
        precondition(group["Type"] as? String == "linked" && group["Idle"] == nil)
        try checkImage(group["Linked"] as! Node,photo)
    }
    precondition((try? store.applyPhoto(photo)) == false)
    print("PASS native photo registration, same and changed login photo, linked restore, rollback and concurrent edit")
    let separate: Node = ["Type":"individual","Desktop":old,"Idle":old]
    try write(["AllSpacesAndDisplays":"$null","Spaces":["one":["Default":separate]],"SystemDefault":linked])
    login.applyCurrent(force:true)
    let split = try read()
    precondition(split["AllSpacesAndDisplays"] as? String == "$null")
    let space = ((split["Spaces"] as! Node)["one"] as! Node)["Default"] as! Node
    precondition((space["Idle"] as! NSDictionary).isEqual(to:old))
    try checkImage(space["Desktop"] as! Node,photo)
    for mode in [PhotoMode.even, .solar, .fixed] {
        var edited = g
        edited.mode = mode
        try reopened.saveCustom(edited,sources:[:])
        let plan = reopened.plan(for:edited,on:reopened.now)
        let target = DynamicPhoto(in:dir,group:edited,plan:plan).file
        precondition(target == photo, "each collection must keep a single URL")
        let root = try read()
        let active = ((root["Spaces"] as! Node)["one"] as! Node)["Default"] as! Node
        try checkImage(active["Desktop"] as! Node,target)
        let heic = CGImageSourceCreateWithURL(target as CFURL,nil)!
        precondition(CGImageSourceGetCount(heic) == 4)
        let meta = CGImageSourceCopyMetadataAtIndex(heic,0,nil)!
        let solar = CGImageMetadataCopyStringValueWithPath(meta,nil,"apple_desktop:solar" as CFString)
        let h24 = CGImageMetadataCopyStringValueWithPath(meta,nil,"apple_desktop:h24" as CFString)
        precondition((solar != nil) == (mode == .solar) && (h24 != nil) == (mode != .solar))
        let bytes = Data(base64Encoded:(solar ?? h24)! as String)!
        let payload = try PropertyListSerialization.propertyList(from:bytes,format:nil) as! Node
        if mode == .solar {
            let tomorrow = DynamicPhoto(in:dir,group:edited,plan:DayPlan(starts:edited.sunStarts(rise:481,set:1091)))
            precondition(tomorrow.file == photo && tomorrow.isCurrent)
            var renamed = edited
            renamed.name = "Sunset"
            precondition(DynamicPhoto(in:dir,group:renamed,plan:plan).file == photo)
            renamed.slots.reverse()
            precondition(!DynamicPhoto(in:dir,group:renamed,plan:plan).isCurrent)
            let positions = payload["si"] as! [Node]
            precondition((positions[0]["a"] as! Double) > 0 && (positions[2]["a"] as! Double) < 0,
                         "day and night samples must sit on opposite sides of the horizon")
            precondition(positions.map { $0["i"] as! Int } == [0,1,2,3])
            precondition(positions.allSatisfy { $0["a"] is Double && $0["z"] is Double && $0["t"] == nil })
        } else {
            let points = payload["ti"] as! [Node]
            precondition(points.map { Int((($0["t"] as! Double)*1440).rounded()) } == plan.segments.map(\.start))
        }
    }
    var five = g
    five.mode = .solar
    five.addImages([dir.appendingPathComponent("fifth.png")])
    let daylight = DayPlan(starts:five.sunStarts(rise:480,set:1090))
    precondition(daylight.starts == [480,683,886,1090,65])
    precondition(daylight.index(at:12*60+48) == 1)
    let test = DynamicPhoto(in:dir,group:five,plan:daylight)
    let images = g.slots.compactMap(reopened.photoURL)
    let tmp = try test.stage(images + [images[0]])
    defer { try? FileManager.default.removeItem(at:tmp) }
    let src = CGImageSourceCreateWithURL(tmp as CFURL,nil)!
    let meta = CGImageSourceCopyMetadataAtIndex(src,0,nil)!
    let tag = CGImageMetadataCopyStringValueWithPath(meta,nil,"apple_desktop:solar" as CFString)! as String
    let decoded = try PropertyListSerialization.propertyList(from:Data(base64Encoded:tag)!,format:nil) as! Node
    let entries = decoded["si"] as! [Node]
    let heights = entries.map { $0["a"] as! Double }
    let bearings = entries.map { $0["z"] as! Double }
    precondition(heights[0] > 0 && heights[0] < heights[1] && heights[1] <= 30.001)
    precondition(abs(heights[0]-heights[2]) < 0.001 && heights[3] < 0 && heights[4] < 0)
    precondition(bearings[0] < 180 && abs(bearings[1]-180) < 0.001 && bearings[2] > 180)
    precondition(daylight.index(at:17*60+28) == 2)
    let testFile = URL(fileURLWithPath:"/tmp/space x.heic")
    let log = """
    {"timestamp":"2026-12-26 17:30:47.574332+0800","processID":1,"eventMessage":"solar: index: 2 next: 2641.999720"}
    {"timestamp":"2026-12-26 17:30:47.579721+0800","processID":1,"eventMessage":"1AA200A0: BEGIN - Image cache lookup - url: file:///tmp/space%20x.heic, index: 2, maxPixelSize: 2880.0x1800.0"}
    {"timestamp":"2026-12-26 17:30:47.723297+0800","processID":1,"eventMessage":"solar: index: 2 next: 3250.999455"}
    {"timestamp":"2026-12-26 17:30:48.723297+0800","processID":2,"eventMessage":"solar: index: 1 next: 40"}
    """
    let instant = ISO8601DateFormatter().date(from:"2026-12-26T09:31:00Z")!
    func reading(_ url:URL, count:Int = 5, after:TimeInterval = 0) -> SolarReading? {
        SolarReading.parse(Data(log.utf8),file:url,count:count,since:instant.addingTimeInterval(-60),now:instant.addingTimeInterval(after))
    }
    let readingNow = reading(testFile)
    precondition(readingNow?.index == 2 && abs(readingNow!.deadline.timeIntervalSince(instant)-3238.72) < 0.02)
    precondition(reading(testFile,count:2) == nil && reading(testFile,after:3300) == nil)
    precondition(reading(dir.appendingPathComponent("other.heic")) == nil)
    print("PASS latest macOS solar deadline, process and URL matching, expiry, midnight")
    let aligned = daylight.aligned(current:2, minute:18*60+15, next:18*60+25)
    precondition(aligned.index(at:18*60+15) == 2 && aligned.index(at:18*60+25) == 3)
    precondition(daylight.aligned(current:1, minute:768, next:784).starts[2] == 784)
    precondition(daylight.aligned(current:3, minute:1439, next:80).index(at:79) == 3)
    precondition(daylight.aligned(current:4, minute:420, next:470).index(at:470) == 0)
    precondition(daylight.aligned(current:5, minute:768, next:784).starts == daylight.starts)
    print("PASS 12:48 and 17:28 estimates and solar samples")
    print("PASS switching fixed, equal and solar schedules preserves HEIC")
    precondition(reopened.currentID == reopened.currentSlot().slot.id)
    reopened.applySlot(collection:g,slot:g.slots[1])
    precondition(!reopened.isEnabled && reopened.currentID == g.slots[1].id)
    try FileManager.default.removeItem(at:reopened.previewURL(for:g.slots[0])!)
    reopened.setEnabled(true)
    reopened.applySlot(collection:g,slot:g.slots[0])
    precondition(reopened.isEnabled && !reopened.statusMessage.isEmpty)
    reopened.setEnabled(false)
    reopened.activateCollection(active)
    try reopened.deleteCustom(g)
    precondition(!SkyfadeManager(defaults:prefs,sandbox:dir).collections.contains { $0.id == g.id })
    prefs.set(g.id,forKey:"activeCollection")
    prefs.set(true,forKey:"enabled")
    let missing = SkyfadeManager(defaults:prefs,sandbox:dir)
    precondition(!missing.isEnabled && !missing.statusMessage.isEmpty)
    print("PASS custom import, invalid image, solar, fixed, even, midnight, persistence, pause, deletion")
}
