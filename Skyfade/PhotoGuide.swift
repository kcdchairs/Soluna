import SwiftUI

struct PhotoGuide: View {
    @EnvironmentObject var m: SkyfadeManager
    @Environment(\.dismiss) private var dismiss
    var create: (() -> Void)? = nil

    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("让照片随一天的光线变化").font(.largeTitle.bold())
            HStack(spacing:3) {
                ForEach(m.collections[1].slots) { slot in
                    Landscape(slot:slot)
                        .overlay { LinearGradient(colors:[.clear,.black.opacity(0.62)],startPoint:.center,endPoint:.bottom) }
                        .overlay(alignment:.bottomLeading) {
                            Text(slot.name).font(.headline).foregroundStyle(.white).padding(10)
                        }
                }
            }.frame(height:116).clipShape(.rect(cornerRadius:16))
            step("photo.badge.plus","1  新建合集","点侧栏「新建合集」并命名。拖入照片或点「选择照片」，用左右箭头排序。")
            step("clock","2  安排时间","选「均匀分配」自动排满一天，或选「固定时间」拖动时间轴上的照片。选「跟随日照」时，按日出到夜晚排序并允许定位。")
            step("play.circle","3  保存并预览","点「保存」，再点「预览全天」用 15 秒看完一天。拖动彩色时间轴可查看任意时刻，预览不会更换桌面。")
            step("switch.2","4  开始自动切换","启用此组并打开自动切换。多张照片会合成动态壁纸，可在系统设置中选动态、浅色或深色。手动设为单张会暂停计划。")
            Divider()
            HStack {
                Text("可在「设置」中重新查看").font(.callout).foregroundStyle(.secondary)
                Spacer()
                if let create {
                    Button("稍后再试") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("新建合集") { create() }.modifier(GlassAction(prominent:true)).keyboardShortcut(.defaultAction)
                } else {
                    Button("完成") { dismiss() }.modifier(GlassAction(prominent:true)).keyboardShortcut(.defaultAction)
                }
            }
        }.padding(26).frame(width:550)
    }

    private func step(_ symbol:String,_ title:String,_ detail:String) -> some View {
        HStack(alignment:.top,spacing:14) {
            Image(systemName:symbol).font(.title2).foregroundStyle(Color.accentColor).frame(width:28)
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
}
