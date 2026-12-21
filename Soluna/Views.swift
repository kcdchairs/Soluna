import SwiftUI

extension TimeSlot {
    var symbol: String {
        switch name {
        case "清晨", "日出": "sunrise.fill"
        case "白天", "上午": "sun.max.fill"
        case "夕阳", "傍晚", "晚上": "sunset.fill"
        default: "moon.stars.fill"
        }
    }

    var tint: Color {
        switch name {
        case "日出": Color(red:0.95, green:0.51, blue:0.37)
        case "清晨": Color(red:0.94, green:0.65, blue:0.34)
        case "白天", "上午": Color(red:0.26, green:0.63, blue:0.88)
        case "夕阳", "傍晚": Color(red:0.94, green:0.47, blue:0.32)
        case "晚上": Color(red:0.55, green:0.45, blue:0.76)
        default: Color(red:0.23, green:0.29, blue:0.54)
        }
    }
}

private struct Landscape: View {
    @EnvironmentObject var m: SolunaManager
    let slot: TimeSlot
    var body: some View {
        GeometryReader { g in
            if let url = m.previewURL(for:slot), let image = PreviewImageCache.shared.image(for:url) {
                Image(nsImage:image).resizable().scaledToFill()
                    .frame(width:g.size.width, height:g.size.height).clipped()
            } else {
                LinearGradient(colors:[slot.tint,slot.tint.opacity(0.5)],startPoint:.top,endPoint:.bottom)
                    .overlay { Image(systemName:slot.symbol).font(.title).foregroundStyle(.white) }
            }
        }
        .accessibilityHidden(true)
    }
}

struct ContentView: View {
    @EnvironmentObject var m: SolunaManager
    @Environment(\.colorScheme) private var scheme
    @State private var selection: String?
    @State private var editing: WallpaperCollection?
    private var group: WallpaperCollection { m.selectedCollection }
    private var plan: DayPlan { m.plan(for:group, on:m.now) }
    private var active: Bool { m.activeCollectionID == group.id }
    private var preview: TimeSlot {
        if let slot = group.slots.first(where: { $0.id == selection }) { return slot }
        if let id = m.currentID, let slot = group.slots.first(where: { m.asset(for:$0)?.id == id }) { return slot }
        return group.slots[plan.index(at:m.minute)]
    }

    var body: some View {
        NavigationSplitView {
            sidebar.foregroundStyle(scheme == .dark ? Color.white : Color.black)
                .navigationSplitViewColumnWidth(min:188,ideal:210,max:255)
        } detail: {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    hero
                    thumbnails
                    Divider()
                    schedule
                    if !m.statusMessage.isEmpty {
                        Label(m.statusMessage,systemImage:"info.circle").font(.callout).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                .padding(.horizontal,24).padding(.vertical,16)
            }
            .frame(minWidth:560)
            .navigationTitle(group.name)
            .toolbar {
                if !active {
                    ToolbarItem(placement:.primaryAction) {
                        Button("启用此组") { m.activateCollection(group.id) }
                            .help("将此组用于计划，暂停状态保持不变")
                    }
                } else if #available(macOS 26.0, *) {
                    ToolbarItem(placement:.primaryAction) { automaticSwitch }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement:.primaryAction) { automaticSwitch }
                }
            }
        }
        .frame(minWidth:800,minHeight:625)
        .onChange(of:m.selectedCollectionID) { selection = nil }
        .onChange(of:m.currentID) { selection = nil }
        .sheet(item:$editing) { group in ScheduleEditor(group:group) }
    }

    private var automaticSwitch: some View {
        Toggle("自动切换", isOn: Binding(get: { m.isEnabled }, set: m.setEnabled))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .fixedSize()
            .padding(.horizontal, 6)
            .help("自动切换壁纸")
    }

    private var sidebar: some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:5) {
                Text("壁纸系列").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    .padding(.leading,9).padding(.bottom,4)
                ForEach(m.collections) { g in
                    let selected = g.id == group.id
                    Button { m.selectCollection(g.id) } label: {
                        HStack(spacing:9) {
                            Landscape(slot:g.slots[0]).frame(width:40,height:32).clipShape(.rect(cornerRadius:7))
                            Text(g.name).lineLimit(1).fontWeight(selected ? .medium : .regular)
                            Spacer(minLength:0)
                            if g.id == m.activeCollectionID {
                                Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.accentColor)
                                    .help("计划使用此组")
                            }
                        }
                        .padding(8)
                        .background(selected ? Color.accentColor.opacity(0.16) : .clear,in:.rect(cornerRadius:12))
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                }
            }.padding(.horizontal,10).padding(.top,18)
            Spacer()
            VStack(alignment:.leading,spacing:8) {
                Label(m.isEnabled ? "自动切换中" : "自动切换已暂停",
                      systemImage:m.isEnabled ? "clock.arrow.2.circlepath" : "pause.circle")
                    .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                Text(m.currentSlotName).font(.headline)
                if m.isEnabled {
                    Text("下次切换  ·  " + m.nextChange).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                } else {
                    Button("恢复自动切换") { m.setEnabled(true) }.controlSize(.small)
                        .help("按\(m.activeCollection.name)的计划立即切换")
                }
                Divider().padding(.vertical,4)
                SettingsLink { Label("设置",systemImage:"gearshape") }.buttonStyle(.plain)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(18)
        }
    }

    private var hero: some View {
        let slot = preview
        let ready = m.isDownloaded(slot)
        let current = m.currentID != nil && m.asset(for:slot)?.id == m.currentID
        return Color.clear.aspectRatio(2.12,contentMode:.fit)
            .background { Landscape(slot:slot) }
            .overlay { LinearGradient(colors:[.clear,.black.opacity(0.65)], startPoint:.center,endPoint:.bottom) }
            .overlay(alignment:.bottomLeading) {
                HStack(alignment:.bottom) {
                    VStack(alignment:.leading,spacing:5) {
                        Label(current ? "当前壁纸" : "预览",systemImage:current ? "desktopcomputer" : "eye")
                            .font(.callout.weight(.medium))
                        Text(slot.name).font(.system(size:30,weight:.semibold))
                    }.foregroundStyle(.white).shadow(radius:3)
                    Spacer()
                    if !current {
                        Button {
                            if ready { m.applySlot(collection:group,slot:slot) }
                            else { m.openWallpaperSettings() }
                        } label: {
                            Label(ready ? "设为壁纸" : "前往下载",systemImage:ready ? "photo" : "arrow.down.circle")
                                .padding(.vertical,10).padding(.horizontal,17).contentShape(Capsule())
                        }
                        .buttonStyle(.plain).foregroundStyle(.white).background(.black.opacity(0.52),in:Capsule()).modifier(LiquidGlass(cornerRadius:22,interactive:true))
                        .help(ready ? "手动设图后自动切换将保持暂停" : "打开系统设置中的墙纸")
                    }
                }.padding(20)
            }
            .clipShape(.rect(cornerRadius:18))
            .task(id:ready ? slot.id : "") { if ready { m.ensurePreview(for:slot) } }
    }

    private var thumbnails: some View {
        let times = plan.starts
        return HStack(spacing:12) {
            ForEach(Array(group.slots.enumerated()),id:\.element.id) { i, slot in
                Button { selection = slot.id } label: {
                    VStack(alignment:.leading, spacing:7) {
                        Color.clear.aspectRatio(2.05,contentMode:.fit)
                            .background { Landscape(slot:slot) }
                            .overlay(alignment:.bottomTrailing) {
                                if !m.isDownloaded(slot) {
                                    Image(systemName:"arrow.down.circle.fill").foregroundStyle(.white,.black.opacity(0.5)).padding(6)
                                }
                            }
                            .clipShape(.rect(cornerRadius:9))
                            .overlay {
                                if preview.id == slot.id {
                                    RoundedRectangle(cornerRadius:12).inset(by:-3).stroke(Color.accentColor,lineWidth:2)
                                }
                            }
                        HStack(spacing:3) {
                            Image(systemName:slot.symbol).foregroundStyle(slot.tint)
                            Text(slot.name).fontWeight(.medium)
                            Spacer(minLength:0)
                            Text(SolarCalculator.format(times[i])).monospacedDigit().foregroundStyle(.secondary)
                        }.font(.callout).lineLimit(1).minimumScaleFactor(0.8)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help("预览\(slot.name)")
                .accessibilityAddTraits(preview.id == slot.id ? .isSelected : [])
            }
        }
    }

    private var schedule: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("今日计划").font(.title3.bold())
                Spacer()
                if !m.followSun {
                    Button("编辑时段") { editing = group }.controlSize(.small)
                }
                Picker("切换方式",selection:Binding(get:{ m.followSun },set:m.setFollowSun)) {
                    Text("自定义").tag(false)
                    Text("日出日落").tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize().disabled(!active)
            }
            Timeline(plan:plan,group:group,minute:m.minute)
            HStack {
                if !active {
                    Text("正在预览，当前计划使用\(m.activeCollection.name)。")
                } else if m.followSun {
                    if m.sunriseText == "—" { Text(m.locationName) }
                    else {
                        Label(m.sunriseText,systemImage:"sunrise")
                        Label(m.sunsetText,systemImage:"sunset")
                    }
                } else {
                    Text(plan.issue ?? (plan.hasGap ? "空档延续上一张壁纸" : "按本地时间切换"))
                }
                Spacer()
                if active {
                    Button("立即执行计划") { m.applyCurrent(force:true) }.controlSize(.small)
                        .help("执行一次，不改变自动切换开关")
                }
            }.foregroundStyle(.secondary).font(.callout)
        }
    }
}

private struct Timeline: View {
    let plan: DayPlan
    let group: WallpaperCollection
    let minute: Int
    var body: some View {
        VStack(spacing:5) {
            GeometryReader { g in
                let unit = g.size.width / 1440
                HStack(spacing:0) {
                    ForEach(plan.segments,id:\.start) { s in
                        group.slots[s.index].tint.frame(width:CGFloat(s.end-s.start)*unit)
                            .help("\(group.slots[s.index].name)  \(SolarCalculator.format(s.start)) – \(SolarCalculator.format(s.end))")
                    }
                }.frame(height:12).clipShape(Capsule()).offset(y:5)
                Capsule().fill(.primary).frame(width:3,height:22)
                    .overlay(Capsule().stroke(.background,lineWidth:1))
                    .offset(x:max(0,min(g.size.width-3,CGFloat(minute)*unit-1.5)))
            }.frame(height:22)
            HStack {
                ForEach([0,6,12,18,24],id:\.self) { hour in
                    if hour > 0 { Spacer() }
                    Text(SolarCalculator.format(hour*60))
                }
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }.accessibilityElement(children:.ignore).accessibilityLabel("时间轴，当前 \(SolarCalculator.format(minute))")
    }
}

private struct ScheduleEditor: View {
    @EnvironmentObject var m: SolunaManager
    @Environment(\.dismiss) private var dismiss
    @State var group: WallpaperCollection
    @State private var failed = false

    var body: some View {
        let plan = DayPlan(slots:group.slots)
        VStack(alignment:.leading, spacing:16) {
            Text("\(group.name) · 编辑时段").font(.title2.bold())
            Timeline(plan:plan,group:group,minute:m.minute)
            ForEach($group.slots) { $slot in
                HStack {
                    Label(slot.name,systemImage:slot.symbol)
                    Spacer()
                    time("开始",hour:$slot.hour,minute:$slot.minute)
                    Text("至")
                    time("结束",hour:$slot.endHour,minute:$slot.endMinute)
                }
            }
            Text(failed ? "保存失败，请检查文件权限。" : plan.issue ?? (plan.hasGap ? "空档会延续前一张壁纸。" : "结束时间早于开始时间时，时段跨越午夜。"))
                .foregroundStyle(failed || plan.issue != nil ? Color.red : Color.secondary)
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if m.saveSchedule(group) { dismiss() } else { failed = true }
                }.keyboardShortcut(.defaultAction).disabled(plan.issue != nil)
            }
        }.padding(24).frame(width:480)
    }

    private func time(_ title:String, hour: Binding<Int>, minute: Binding<Int>) -> some View {
        let cal = Calendar.current
        let date = Binding<Date>(get:{
            cal.date(from:DateComponents(year:2001,month:1,day:15,hour:hour.wrappedValue,minute:minute.wrappedValue)) ?? Date()
        },set:{
            hour.wrappedValue = cal.component(.hour, from:$0)
            minute.wrappedValue = cal.component(.minute, from:$0)
        })
        return DatePicker(title,selection:date,displayedComponents:.hourAndMinute)
            .datePickerStyle(.field).labelsHidden().fixedSize()
    }
}

struct PreferencesView: View {
    @EnvironmentObject var m: SolunaManager
    @State private var pending: URL?
    @State private var confirmBackup = false

    var body: some View {
        Form {
            Section("通用") {
                Toggle("登录时启动 Soluna",isOn:Binding(get:{ m.launchAtLogin },set:m.setLaunchAtLogin))
                Toggle("隐藏 Dock 图标，仅保留菜单栏",isOn:Binding(get:{ m.hideDockIcon },set:m.setHideDockIcon))
                Button("打开系统墙纸设置") { m.openWallpaperSettings() }
                if !m.statusMessage.isEmpty { Text(m.statusMessage).font(.callout).foregroundStyle(.secondary) }
            }
            Section("软件更新") {
                Toggle("每天检查更新",isOn:Binding(get:{ m.autoCheckUpdate },set:m.setAutoCheckUpdate))
                HStack {
                    Text("Soluna \(m.currentVersion)").foregroundStyle(.secondary)
                    Spacer()
                    if m.checkingUpdate { ProgressView().controlSize(.small) }
                    Button("检查更新") { m.checkForUpdates(manual:true) }.disabled(m.checkingUpdate)
                    if m.latestVersion != nil { Button("下载更新") { m.openLatestRelease() } }
                }
                if !m.updateMessage.isEmpty { Text(m.updateMessage).font(.callout) }
            }
            Section("系统墙纸备份") {
                Text("保存本机的桌面、关联锁屏及显示器配置。备份不含视频和图片，也不会改变 Soluna 的时段设置。")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                Button("备份当前配置") {
                    if FileManager.default.fileExists(atPath:m.wallpaper.manual.path) { confirmBackup = true }
                    else { m.backup() }
                }
                entry("首次切换前",m.wallpaper.initial)
                entry("手动备份",m.wallpaper.manual)
                entry("上次恢复前",m.wallpaper.undo)
                if !m.backupMessage.isEmpty { Text(m.backupMessage).font(.callout) }
            }
        }.formStyle(.grouped).frame(width:510,height:555)
        .onAppear { m.refreshLaunchAtLogin() }
        .alert("覆盖上一次手动备份？",isPresented:$confirmBackup) {
            Button("覆盖",role:.destructive) { m.backup() }
            Button("取消",role:.cancel) {}
        }
        .alert("恢复系统墙纸配置？",isPresented:Binding(get:{ pending != nil },set:{ if !$0 { pending = nil } }),
               presenting:pending) { url in
            Button("恢复",role:.destructive) { m.restore(url) }
            Button("取消",role:.cancel) {}
        } message: { _ in
            Text("所有空间、显示器、关联锁屏及屏保配置都会回到备份状态。会先保存当前配置到「上次恢复前」，覆盖原有副本，并暂停自动切换。")
        }
    }

    @ViewBuilder private func entry(_ name:String, _ url:URL) -> some View {
        if let date = try? url.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate {
            HStack {
                Text(name)
                Spacer()
                Text(date.formatted(date:.numeric,time:.shortened)).foregroundStyle(.secondary)
                Button("恢复…") { pending = url }
            }
        }
    }
}

private struct MenuBarView: View {
    @EnvironmentObject var m: SolunaManager
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Text("当前：\(m.currentSlotName)")
        Text(m.nextChange)
        if !m.statusMessage.isEmpty { Text(m.statusMessage) }
        Divider()
        Menu("计划系列 · \(m.activeCollection.name)") {
            ForEach(m.collections) { g in
                Button { m.activateCollection(g.id) } label: {
                    if m.activeCollectionID == g.id { Label(g.name,systemImage:"checkmark") }
                    else { Text(g.name) }
                }
            }
        }
        Button(m.isEnabled ? "暂停自动切换" : "恢复自动切换") { m.setEnabled(!m.isEnabled) }
        Button("立即执行计划") { m.applyCurrent(force:true) }
        Divider()
        Button("打开 Soluna") {
            openWindow(id:"main")
            NSApp.activate(ignoringOtherApps:true)
        }
        Button("设置…") {
            openSettings()
            NSApp.activate(ignoringOtherApps:true)
        }.keyboardShortcut(",")
        Divider()
        Button("退出 Soluna") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

#if !TESTING
@main
struct SolunaApp: App {
    @StateObject private var manager = SolunaManager()
    var body: some Scene {
        Window("Soluna",id:"main") {
            ContentView().environmentObject(manager)
        }.defaultSize(width:990,height:740)
        Settings { PreferencesView().environmentObject(manager) }
        MenuBarExtra("Soluna",systemImage:"sun.and.horizon.fill") {
            MenuBarView().environmentObject(manager)
        }
    }
}
#endif
