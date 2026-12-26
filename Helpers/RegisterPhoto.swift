import AppKit

// A standalone file selection lets Settings list each HEIC by name instead of grouping every collection under the app.
guard CommandLine.arguments.count == 2, let screen = NSScreen.main else { exit(1) }
let file = URL(fileURLWithPath:CommandLine.arguments[1])
let workspace = NSWorkspace.shared
try workspace.setDesktopImageURL(file,for:screen,options:workspace.desktopImageOptions(for:screen) ?? [:])
