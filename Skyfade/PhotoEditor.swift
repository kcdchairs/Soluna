import SwiftUI
import UniformTypeIdentifiers

struct PhotoEditor: View {
    @EnvironmentObject var m: SkyfadeManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State var group: WallpaperCollection
    @State private var sources: [String:URL] = [:]
    @State private var message = ""
    @State private var selected: String?
    @State private var picking = false
    @State private var targeted = false
    @State private var dragging: String?
    @State private var origin = 0

    private var plan: DayPlan { m.plan(for:group,on:m.now) }
    private var index: Int { group.slots.firstIndex { $0.id == selected } ?? 0 }

    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                TextField("输入合集名称",text:$group.name).font(.title2.bold()).textFieldStyle(.plain)
                if !group.slots.isEmpty {
                    Button("添加照片…",systemImage:"photo.badge.plus") { picking = true }.fixedSize().modifier(GlassAction())
                }
            }
            if group.slots.isEmpty {
                dropZone
            } else {
                let current = group.slots[index]
                ZStack { image(current,height:205,radius:16).id(current.id).transition(.opacity) }
                    .allowsHitTesting(false)
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.30),value:current.id)
                controls
                strip
                timeline
                Text(hint).font(.callout).foregroundStyle(.secondary)
            }
            Spacer(minLength:0)
            Divider()
            HStack {
                Text(message.isEmpty ? "原图不变。移除后仍保留本机副本，供桌面和备份使用。" : message)
                    .font(.caption).foregroundStyle(message.isEmpty ? Color.secondary : Color.red)
                    .lineLimit(2).help(message)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    do {
                        try m.saveCustom(group,sources:sources)
                        dismiss()
                    } catch { message = error.localizedDescription }
                }.keyboardShortcut(.defaultAction).modifier(GlassAction(prominent:true))
                .disabled(group.slots.isEmpty || group.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
            }
        }.padding(22).frame(width:680,height:600)
        .animation(reduceMotion ? nil : .smooth(duration:0.26),value:group.slots.isEmpty)
        .animation(reduceMotion ? nil : .smooth(duration:0.22),value:group.mode)
        .animation(reduceMotion ? nil : .smooth(duration:0.22),value:targeted)
        .overlay { if targeted { RoundedRectangle(cornerRadius:20).strokeBorder(Color.accentColor,lineWidth:3) } }
        .fileImporter(isPresented:$picking,allowedContentTypes:[.jpeg,.png,.heic,.heif,.tiff],allowsMultipleSelection:true) { result in
            do { _ = add(try result.get()) }
            catch { message = error.localizedDescription }
        }
        .dropDestination(for:URL.self) { urls,_ in add(urls) } isTargeted:{ targeted = $0 }
        .onChange(of:group.name) { message = "" }
    }

    private var dropZone: some View {
        VStack(spacing:12) {
            Spacer()
            ZStack {
                ForEach([0,3,1],id:\.self) { i in
                    let side:CGFloat = i == 0 ? -1 : (i == 3 ? 1 : 0)
                    Landscape(slot:m.collections[1].slots[i])
                        .frame(width:166,height:110).clipShape(.rect(cornerRadius:13))
                        .overlay { RoundedRectangle(cornerRadius:13).strokeBorder(.white.opacity(0.42),lineWidth:1) }
                        .shadow(color:.black.opacity(0.18),radius:10,y:6)
                        .rotationEffect(.degrees(side * (targeted ? 14 : 9)))
                        .offset(x:side * (targeted ? 120 : 103),y:side == 0 ? -9 : 5)
                }
            }.padding(.bottom,20)
            Text(targeted ? "松开即可添加" : "把照片拖到这里").font(.title2.bold())
            Text("JPEG、PNG、HEIC 或 TIFF").foregroundStyle(.secondary)
            Button("选择照片…",systemImage:"photo.badge.plus") { picking = true }
                .controlSize(.large).modifier(GlassAction(prominent:true)).padding(.top,8)
            Spacer()
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(LinearGradient(colors:[.blue.opacity(0.09),.indigo.opacity(0.04),.orange.opacity(0.08)],
                                   startPoint:.topLeading,endPoint:.bottomTrailing),in:.rect(cornerRadius:18))
    }

    private var controls: some View {
        HStack {
            Picker("切换方式",selection:Binding(get:{ group.mode ?? .even },set:{ mode in
                group.mode = mode
                message = ""
                if mode == .solar { m.requestLocation() }
            })) {
                ForEach(PhotoMode.allCases,id:\.self) { Text($0.rawValue).tag($0) }
            }.modifier(ModePickerStyle()).labelsHidden().fixedSize()
            Spacer()
            if group.mode == .fixed, let slot = group.slots.first(where: { $0.id == selected }) ?? group.slots.first {
                DatePicker("开始",selection:Binding(get:{
                    Calendar.current.date(from:DateComponents(year:2001,month:1,day:15,hour:slot.hour,
                                                              minute:slot.minute)) ?? Date()
                },set:{ date in
                    let cal = Calendar.current
                    guard let i = group.slots.firstIndex(where:{ $0.id == slot.id }) else { return }
                    group.slots[i].startMinute = cal.component(.hour,from:date)*60 + cal.component(.minute,from:date)
                    message = ""
                }),displayedComponents:.hourAndMinute).datePickerStyle(.field).fixedSize()
            }
            Button { move(-1) } label:{ Image(systemName:"chevron.left") }.disabled(index == 0).help("前移")
            Button { move(1) } label:{ Image(systemName:"chevron.right") }.disabled(index+1 >= group.slots.count).help("后移")
            Button {
                let item = group.slots.remove(at:index)
                sources[item.id] = nil
                selected = group.slots.first?.id
                message = ""
            } label:{ Image(systemName:"minus.circle") }.help("移除此照片")
        }
    }

    private func move(_ step:Int) {
        let i = index, j = i+step
        selected = group.slots[i].id
        let start = group.slots[i].start, other = group.slots[j].start
        withAnimation(reduceMotion ? nil : .smooth(duration:0.24)) {
            group.slots.swapAt(i,j)
            group.slots[i].startMinute = start
            group.slots[j].startMinute = other
        }
    }

    private var hint: String {
        switch group.mode {
        case .solar:
            "按白天到夜晚排序。时间轴为估算，实际切换由 macOS 依太阳位置决定。"
        case .fixed: "拖动上方时间轴中的照片调整开始时间，也可以直接输入。跨午夜自动衔接。"
        default: "从零点开始均分 24 小时。选中照片后，使用左右按钮调整顺序。"
        }
    }

    private var strip: some View {
        let times = plan.starts
        return ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing:10) {
                    ForEach(Array(group.slots.enumerated()),id:\.element.id) { i,slot in
                        Button { selected = slot.id } label:{
                            VStack(spacing:5) {
                                image(slot,height:52,radius:8)
                                    .overlay { if i == index { RoundedRectangle(cornerRadius:10).inset(by:-2).stroke(Color.accentColor,lineWidth:2) } }
                                Text(SolarCalculator.format(times[i])).font(.caption.monospacedDigit())
                            }.frame(width:94)
                        }.buttonStyle(.plain).id(slot.id).help(slot.name)
                    }
                }.padding(4)
            }.frame(height:92)
            .onChange(of:selected) { if let selected { proxy.scrollTo(selected,anchor:.center) } }
        }
    }

    private var timeline: some View {
        let times = plan.starts
        return VStack(spacing:0) {
            GeometryReader { geo in
                let unit = max(1,geo.size.width)/1440
                if group.mode == .fixed {
                    ForEach(Array(group.slots.enumerated()),id:\.element.id) { i,slot in
                        image(slot,height:23,radius:5).frame(width:35)
                            .overlay { RoundedRectangle(cornerRadius:5).stroke(i == index ? Color.accentColor : .clear,lineWidth:2) }
                            .offset(x:min(geo.size.width-35,max(0,CGFloat(times[i])*unit-17.5)))
                            .zIndex(i == index ? 1 : 0)
                            .gesture(DragGesture(minimumDistance:0,coordinateSpace:.named("clock")).onChanged { drag in
                                if dragging != slot.id { dragging = slot.id; origin = slot.start; selected = slot.id }
                                group.slots[i].startMinute = min(1439,max(0,origin+Int((drag.translation.width/unit).rounded())))
                                message = ""
                            }.onEnded { _ in dragging = nil })
                    }
                }
            }.frame(height:27).coordinateSpace(name:"clock")
            Timeline(plan:plan,group:group,minute:times[index])
        }
    }

    private func image(_ slot:TimeSlot,height:CGFloat,radius:CGFloat) -> some View {
        GeometryReader { geo in
            if let url = sources[slot.id] ?? m.photoURL(slot), let photo = PreviewImageCache.shared.image(for:url) {
                Image(nsImage:photo).resizable().scaledToFill().frame(width:geo.size.width,height:height)
            } else {
                Image(systemName:"exclamationmark.triangle").frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }.frame(height:height).clipShape(.rect(cornerRadius:radius)).contentShape(Rectangle()).accessibilityLabel(slot.name)
    }

    private func add(_ urls:[URL]) -> Bool {
        guard !urls.isEmpty, group.slots.count + urls.count <= 1440 else { message = "每个合集最多容纳 1440 张照片。"; return false }
        guard urls.allSatisfy({ $0.isFileURL && ["jpg","jpeg","png","heic","heif","tif","tiff"].contains($0.pathExtension.lowercased()) })
        else { message = "请使用本地 JPEG、PNG、HEIC 或 TIFF 图片。"; return false }
        let start = group.slots.count
        group.addImages(urls)
        for (i,url) in urls.enumerated() { sources[group.slots[start+i].id] = url }
        selected = group.slots[start].id
        message = ""
        return true
    }
}
