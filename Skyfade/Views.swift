import SwiftUI

extension TimeSlot {
    var symbol: String {
        if imageExtension != nil { return "photo" }
        return switch name {
        case "清晨", "日出": "sunrise.fill"
        case "白天", "上午": "sun.max.fill"
        case "夕阳", "傍晚", "晚上": "sunset.fill"
        default: "moon.stars.fill"
        }
    }

    var tint: Color {
        if imageExtension != nil {
            return .secondary
        }
        return switch name {
        case "日出": Color(red:0.95, green:0.51, blue:0.37)
        case "清晨": Color(red:0.94, green:0.65, blue:0.34)
        case "白天", "上午": Color(red:0.26, green:0.63, blue:0.88)
        case "夕阳", "傍晚": Color(red:0.94, green:0.47, blue:0.32)
        case "晚上": Color(red:0.55, green:0.45, blue:0.76)
        default: Color(red:0.23, green:0.29, blue:0.54)
        }
    }
}

private let skyColors: [Color] = [
    Color(red:0.26,green:0.32,blue:0.59), Color(red:0.48,green:0.54,blue:0.8),
    Color(red:0.97,green:0.62,blue:0.42), Color(red:0.4,green:0.74,blue:0.9),
    Color(red:0.22,green:0.59,blue:0.87), Color(red:0.94,green:0.64,blue:0.42),
    Color(red:0.92,green:0.46,blue:0.36), Color(red:0.55,green:0.45,blue:0.76)
]

private func timelineColor(_ slot:TimeSlot, start:Int) -> Color {
    slot.imageExtension == nil ? slot.tint : skyColors[(start / 180) % skyColors.count]
}

struct Landscape: View {
    @EnvironmentObject var m: SkyfadeManager
    let slot: TimeSlot
    var body: some View {
        GeometryReader { g in
            if let url = m.previewURL(for:slot), let image = PreviewImageCache.shared.image(for:url) {
                Image(nsImage:image).resizable().scaledToFill()
                    .frame(width:g.size.width, height:g.size.height).clipped().allowsHitTesting(false)
            } else {
                LinearGradient(colors:[slot.tint,slot.tint.opacity(0.5)],startPoint:.top,endPoint:.bottom)
                    .overlay { Image(systemName:slot.symbol).font(.title).foregroundStyle(.white) }
            }
        }
        .accessibilityHidden(true)
    }
}

struct ContentView: View {
    @EnvironmentObject var m: SkyfadeManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("seenPhotoGuide") private var seenGuide = false
    @State private var showGuide = false
    @State private var createAfterGuide = false
    @State private var scrub: Int?
    @State private var playing = false
    @State private var confirmDelete = false
    @State private var selection: String?
    @State private var editing: WallpaperCollection?
    private var group: WallpaperCollection { m.selectedCollection }
    private var plan: DayPlan { m.plan(for:group, on:m.now) }
    private var active: Bool { m.activeCollectionID == group.id }
    private var preview: TimeSlot {
        if let scrub { return group.slots[plan.index(at:scrub)] }
        if let slot = group.slots.first(where: { $0.id == selection }) { return slot }
        if let id = m.currentID, let slot = group.slots.first(where: { m.slotID($0) == id }) { return slot }
        return group.slots[plan.index(at:m.minute)]
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min:188,ideal:210,max:255)
        } detail: {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    hero
                    if group.slots.count > 4 {
                        ScrollView(.horizontal) {
                            LazyHStack(spacing:12) { thumbnails }.padding(4)
                        }
                    } else { HStack(spacing:12) { thumbnails }.frame(maxHeight:135) }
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
                } else if #available(macOS 26, *) {
                    ToolbarItem(placement:.primaryAction) {
                        automaticSwitch.glassEffect(.regular.interactive(),in:.capsule).padding(.horizontal,6)
                    }.sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement:.primaryAction) { automaticSwitch }
                }
            }
        }
        .frame(minWidth:800,minHeight:625)
        .task {
            guard !seenGuide else { return }
            await Task.yield()
            if !Task.isCancelled { showGuide = true }
        }
        .sheet(isPresented:$showGuide,onDismiss:{ createAfterGuide = false }) {
            if createAfterGuide {
                PhotoEditor(group:.custom())
            } else {
                PhotoGuide {
                    withAnimation(reduceMotion ? nil : .smooth(duration:0.32)) { createAfterGuide = true }
                }.onAppear { seenGuide = true }
            }
        }
        .onChange(of:m.selectedCollectionID) { resetPreview() }
        .task(id:playing) {
            guard playing else { return }
            let start = ContinuousClock.now
            let steps = Set(stride(from:0,to:1440,by:5)).union(plan.segments.map(\.start)).sorted()
            for minute in steps {
                try? await Task.sleep(until:start + .seconds(Double(minute)/96),clock:.continuous)
                guard !Task.isCancelled else { return }
                scrub = minute
            }
            try? await Task.sleep(until:start + .seconds(15),clock:.continuous)
            if !Task.isCancelled { resetPreview() }
        }
        .onChange(of:m.currentID) { selection = nil }
        .sheet(item:$editing) { draft in
            if draft.mode != nil { PhotoEditor(group:draft) }
            else { ScheduleEditor(group:draft) }
        }
        .alert("移除「\(group.name)」？",isPresented:$confirmDelete) {
            Button("移除",role:.destructive) {
                do { try m.deleteCustom(group) } catch { m.statusMessage = error.localizedDescription }
            }
            Button("取消",role:.cancel) {}
        } message: {
            Text("不会删除原图。为保证桌面和备份可用，已导入的副本会保留在本机 Photos 目录。")
        }
    }

    private func resetPreview() {
        playing = false
        scrub = nil
        selection = nil
    }

    private var automaticSwitch: some View {
        Toggle("自动切换", isOn: Binding(get: { m.isEnabled }, set: m.setEnabled))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()
            .fixedSize()
            .help("自动切换壁纸")
    }

    private var sidebar: some View {
        VStack(spacing:0) {
            List(selection:Binding<String?>(get:{ group.id },set:{ if let id = $0 { m.selectCollection(id) } })) {
                Section("壁纸系列") { rows(custom:false) }
                Section("自定义合集") { rows(custom:true) }
            }.listStyle(.sidebar).clipped().padding(.top,4)
            Button { editing = .custom() } label: {
                Label("新建合集",systemImage:"plus").frame(maxWidth:.infinity)
            }.modifier(GlassAction()).padding(.horizontal,14)
            VStack(alignment:.leading,spacing:8) {
                Label(m.isEnabled ? "自动切换中" : "自动切换已暂停",
                      systemImage:m.isEnabled ? "clock.arrow.2.circlepath" : "pause.circle")
                    .font(.callout.weight(.medium)).foregroundStyle(.secondary)
                Text(m.currentSlotName).font(.headline).lineLimit(2).help(m.currentSlotName)
                if m.isEnabled {
                    Text("下次切换  ·  " + m.nextChange).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2).help(m.nextChange)
                } else {
                    Button("恢复自动切换") { m.setEnabled(true) }.modifier(GlassAction()).controlSize(.small)
                        .help("按\(m.activeCollection.name)的计划立即切换")
                }
                Divider().padding(.vertical,4)
                SettingsLink { Label("设置",systemImage:"gearshape") }.buttonStyle(.plain)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(18).layoutPriority(1)
        }
    }

    private func rows(custom:Bool) -> some View {
        ForEach(m.collections.filter { ($0.mode != nil) == custom }) { g in
            HStack(spacing:9) {
                Landscape(slot:g.slots[0]).frame(width:40,height:32).clipShape(.rect(cornerRadius:7))
                Text(g.name).lineLimit(1)
                Spacer(minLength:0)
                if g.id == m.activeCollectionID {
                    Image(systemName:"checkmark.circle.fill").help("计划使用此组")
                }
            }.padding(.vertical,4).tag(g.id)
        }
    }

    private var hero: some View {
        let slot = preview
        let ready = m.isDownloaded(slot)
        let photo = slot.imageExtension != nil
        let start = plan.starts[group.slots.firstIndex(where: { $0.id == slot.id }) ?? 0]
        let current = m.currentID != nil && m.slotID(slot) == m.currentID
        return Color.clear.aspectRatio(2.12,contentMode:.fit)
            .background {
                ZStack { Landscape(slot:slot).id(slot.id).transition(.opacity) }
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.36),value:slot.id)
            }
            .overlay { LinearGradient(colors:[.clear,.black.opacity(0.65)], startPoint:.center,endPoint:.bottom) }
            .overlay(alignment:.bottomLeading) {
                HStack(alignment:.bottom) {
                    VStack(alignment:.leading,spacing:5) {
                        let synced = current && m.solarDeadline(for:group) != nil
                        let title = group.mode == .solar && !synced ? "日照预览（估算）" : (current ? "当前壁纸" : "预览")
                        Label(photo && !synced ? title + "  ·  " + SolarCalculator.format(start) + " 起" : title,
                              systemImage:current ? "desktopcomputer" : "eye")
                            .font(.callout.weight(.medium))
                        Text(photo ? group.name : slot.name).font(.system(size:30,weight:.semibold)).lineLimit(1).truncationMode(.middle)
                            .contentTransition(.opacity)
                            .animation(reduceMotion ? nil : .easeInOut(duration:0.22),value:slot.id)
                    }.foregroundStyle(.white).shadow(radius:3)
                    Spacer()
                    if let scrub {
                        Text(SolarCalculator.format(scrub)).font(.title2.monospacedDigit()).foregroundStyle(.white)
                    } else if !ready && group.mode != nil {
                        Text("图片缺失，请重新导入").foregroundStyle(.white)
                    } else if !current {
                        Button {
                            if ready { m.applySlot(collection:group,slot:slot) }
                            else { m.openWallpaperSettings() }
                        } label: {
                            Label(ready ? "设为壁纸" : "前往下载",systemImage:ready ? "photo" : "arrow.down.circle")
                                .padding(.vertical,4).padding(.horizontal,6)
                        }
                        .fixedSize().layoutPriority(1).controlSize(.large).modifier(GlassAction())
                        .help(ready ? "手动设图后自动切换将保持暂停" : "打开系统设置中的墙纸")
                    }
                }.padding(20)
            }
            .clipShape(.rect(cornerRadius:18))
            .task(id:ready ? slot.id : "") { if ready { m.ensurePreview(for:slot) } }
    }

    private var thumbnails: some View {
        let times = plan.starts
        let selectedID = preview.id
        return ForEach(Array(group.slots.enumerated()),id:\.element.id) { i, slot in
            Button { resetPreview(); selection = slot.id } label: {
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
                            if selectedID == slot.id {
                                RoundedRectangle(cornerRadius:12).inset(by:-3).stroke(Color.accentColor,lineWidth:2)
                            }
                        }
                    HStack(spacing:3) {
                        Image(systemName:slot.symbol).foregroundStyle(timelineColor(slot,start:times[i]))
                        if group.mode == nil {
                            Text(slot.name).fontWeight(.medium)
                            Spacer(minLength:0)
                        }
                        Text(SolarCalculator.format(times[i])).fixedSize().monospacedDigit()
                            .foregroundStyle(group.mode == nil ? Color.secondary : Color.primary)
                        if group.mode != nil { Spacer(minLength:0) }
                    }.font(.callout).lineLimit(1).minimumScaleFactor(0.8)
                }.contentShape(Rectangle())
            }.frame(width:group.slots.count > 4 ? 144 : nil).buttonStyle(.plain).help("预览\(slot.name)")
            .accessibilityAddTraits(selectedID == slot.id ? .isSelected : [])
        }
    }

    private var schedule: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("今日计划").font(.title3.bold()).fixedSize()
                Spacer()
                Button(playing ? "停止" : "预览全天",systemImage:playing ? "stop.fill" : "play.fill") {
                    if playing { resetPreview() } else { playing = true }
                }.modifier(GlassAction()).controlSize(.small)
                if scrub != nil && !playing {
                    Button("返回当前") { resetPreview() }
                }
                if let mode = group.mode {
                    Text(mode.rawValue).foregroundStyle(.secondary)
                    Button("编辑合集") { resetPreview(); editing = group }.modifier(GlassAction()).controlSize(.small)
                    Menu {
                        Button("移除合集…",role:.destructive) { confirmDelete = true }.disabled(active)
                        Button("显示图片副本") {
                            if let url = m.photoURL(group.slots[0]) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        }
                    } label: { Image(systemName:"ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                    .help(active ? "移除前请先启用其他合集" : "更多操作")
                } else {
                    if !m.followSun {
                        Button("编辑时段") { resetPreview(); editing = group }.modifier(GlassAction()).controlSize(.small)
                    }
                    Picker("切换方式",selection:Binding(get:{ m.followSun },set:m.setFollowSun)) {
                        Text("自定义").tag(false)
                        Text("日出日落").tag(true)
                    }.labelsHidden().modifier(ModePickerStyle()).fixedSize().disabled(!active)
                }
            }
            Timeline(plan:plan,group:group,minute:scrub ?? m.minute)
                .animation(playing && !reduceMotion ? .linear(duration:0.052) : nil,value:scrub)
                .overlay {
                    GeometryReader { geo in
                        Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { value in
                            playing = false
                            scrub = min(1439,max(0,Int(value.location.x / max(1,geo.size.width) * 1440)))
                        })
                    }
                }
                .accessibilityAdjustableAction { direction in
                    playing = false
                    scrub = min(1439,max(0,(scrub ?? m.minute) + (direction == .increment ? 15 : -15)))
                }
            HStack {
                if group.mode == .solar {
                    Text(m.solarDeadline(for:group) == nil ? "时间轴为估算，macOS 根据太阳位置切换。" : "当前图片和下次切换已按 macOS 校准，其余时间为估算。")
                } else if !active {
                    Text("正在预览，当前计划使用\(m.activeCollection.name)。")
                } else if m.tracksSun {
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
                    Button("立即执行计划") { resetPreview(); m.applyCurrent(force:true,refreshDesktop:true) }.modifier(GlassAction()).controlSize(.small)
                        .help("执行一次，不改变自动切换开关")
                }
            }.foregroundStyle(.secondary).font(.callout)
        }
    }
}

struct Timeline: View {
    let plan: DayPlan
    let group: WallpaperCollection
    let minute: Int
    var body: some View {
        VStack(spacing:5) {
            GeometryReader { g in
                let unit = g.size.width / 1440
                HStack(spacing:0) {
                    ForEach(plan.segments,id:\.start) { s in
                        timelineColor(group.slots[s.index],start:plan.starts[s.index]).frame(width:CGFloat(s.end-s.start)*unit)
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
    @EnvironmentObject var m: SkyfadeManager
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
                }.modifier(GlassAction(prominent:true)).keyboardShortcut(.defaultAction).disabled(plan.issue != nil)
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

private struct SettingsSwitch: View {
    let title: String
    @Binding var isOn: Bool

    init(_ title: String, isOn: Binding<Bool>) {
        self.title = title
        _isOn = isOn
    }

    var body: some View {
        LabeledContent(title) {
            let control = Toggle(title,isOn:$isOn).toggleStyle(.switch).labelsHidden().fixedSize()
            if #available(macOS 26, *) {
                control.glassEffect(.regular.interactive(),in:.capsule)
            } else { control }
        }
    }
}

struct PreferencesView: View {
    @EnvironmentObject var m: SkyfadeManager
    @State private var pending: URL?
    @State private var confirmBackup = false
    @State private var guide = false

    var body: some View {
        Form {
            Section("通用") {
                SettingsSwitch("登录时启动 Skyfade",isOn:Binding(get:{ m.launchAtLogin },set:m.setLaunchAtLogin))
                SettingsSwitch("隐藏 Dock 图标，仅保留菜单栏",isOn:Binding(get:{ m.hideDockIcon },set:m.setHideDockIcon))
                Button("新功能与使用指南…") { guide = true }.modifier(GlassAction())
                Button("打开系统墙纸设置") { m.openWallpaperSettings() }
                if !m.statusMessage.isEmpty { Text(m.statusMessage).font(.callout).foregroundStyle(.secondary) }
            }
            Section("软件更新") {
                SettingsSwitch("每天检查更新",isOn:Binding(get:{ m.autoCheckUpdate },set:m.setAutoCheckUpdate))
                HStack {
                    Text("Skyfade \(m.currentVersion)").foregroundStyle(.secondary)
                    Spacer()
                    if m.checkingUpdate { ProgressView().controlSize(.small) }
                    Button("检查更新") { m.checkForUpdates(manual:true) }.disabled(m.checkingUpdate)
                    if m.latestVersion != nil { Button("下载更新") { m.openLatestRelease() }.modifier(GlassAction(prominent:true)) }
                }
                if !m.updateMessage.isEmpty { Text(m.updateMessage).font(.callout) }
            }
            Section("系统墙纸备份") {
                Text("保存本机的桌面、关联锁屏及显示器配置。备份不含视频和图片，也不会改变 Skyfade 的时段设置。")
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
        }.formStyle(.grouped).controlSize(.regular).frame(width:530,height:595)
        .sheet(isPresented:$guide) { PhotoGuide() }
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
    @EnvironmentObject var m: SkyfadeManager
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
        Button("立即执行计划") { m.applyCurrent(force:true,refreshDesktop:true) }
        Divider()
        Button("打开 Skyfade") {
            openWindow(id:"main")
            NSApp.activate(ignoringOtherApps:true)
        }
        Button("设置…") {
            openSettings()
            NSApp.activate(ignoringOtherApps:true)
        }.keyboardShortcut(",")
        Divider()
        Button("退出 Skyfade") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

#if !TESTING
@main
struct SkyfadeApp: App {
    @StateObject private var manager = SkyfadeManager()
    var body: some Scene {
        Window("Skyfade",id:"main") {
            ContentView().environmentObject(manager)
        }.defaultSize(width:990,height:740)
        .defaultLaunchBehavior(manager.hideDockIcon ? .suppressed : .automatic)
        .restorationBehavior(manager.hideDockIcon ? .disabled : .automatic)
        Settings { PreferencesView().environmentObject(manager) }
            .restorationBehavior(manager.hideDockIcon ? .disabled : .automatic)
        MenuBarExtra("Skyfade",systemImage:"sun.and.horizon.fill") {
            MenuBarView().environmentObject(manager)
        }
    }
}
#endif

struct GlassAction: ViewModifier {
    var prominent = false
    func body(content:Content) -> some View {
        if #available(macOS 26, *) {
            if prominent { content.buttonStyle(.glassProminent) }
            else { content.buttonStyle(.glass) }
        } else if prominent { content.buttonStyle(.borderedProminent) }
        else { content.buttonStyle(.bordered) }
    }
}

struct ModePickerStyle: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.4)
        if #available(macOS 27, *) {
            content.pickerStyle(.tabs).controlSize(.large).glassEffect()
        } else {
            content.pickerStyle(.segmented)
        }
        #else
        content.pickerStyle(.segmented)
        #endif
    }
}
