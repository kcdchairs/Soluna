import AppKit

// Run with a separately signed test bundle, never the installed Skyfade.
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let id = Bundle(url: url)!.bundleIdentifier!
precondition(id.hasPrefix("test.Skyfade.Dock."))
let prefs = UserDefaults(suiteName: id)!
defer { prefs.removePersistentDomain(forName: id) }

@MainActor
func check(hidden: Bool, activate: Bool) async throws -> Bool {
    prefs.set(hidden, forKey: "hideDockIcon")
    prefs.synchronize()
    let config = NSWorkspace.OpenConfiguration()
    config.activates = activate
    config.arguments = ["-seenPhotoGuide", "YES", "-enabled", "NO", "-followSun", "NO", "-autoCheckUpdate", "NO"]
    let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
    defer { app.terminate() }

    var sawDock = false
    for _ in 0..<100 {
        sawDock = sawDock || app.activationPolicy == .regular
        try await Task.sleep(for: .milliseconds(20))
    }
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]
    let hasWindow = windows.contains {
        $0[kCGWindowOwnerPID as String] as? Int32 == app.processIdentifier &&
        $0[kCGWindowLayer as String] as? Int == 0
    }
    print("hidden=\(hidden) activate=\(activate) sawDock=\(sawDock) window=\(hasWindow) running=\(!app.isTerminated)")
    return app.localizedName == "Skyfade" && app.isFinishedLaunching && !app.isTerminated && hasWindow == !hidden &&
        (hidden ? !sawDock && app.activationPolicy == .accessory : app.activationPolicy == .regular)
}

for (hidden, activate) in [(true, false), (true, true), (false, true)] {
    guard try await check(hidden: hidden, activate: activate) else { exit(1) }
    try await Task.sleep(for: .milliseconds(500))
}
