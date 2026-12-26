import Foundation
struct TimeSlot: Codable, Identifiable {
    var id: String
    var name: String        // 白天 / 夕阳 / 晚上 / 夜景
    var shotID: String      // 系统壁纸 shotID，精确匹配用
    var assetKeywords: [String]
    var hour: Int
    var minute: Int
    var endHour: Int = 0
    var endMinute: Int = 0
    var imageExtension: String?
}

struct WallpaperCollection: Codable, Identifiable {
    var id: String
    var name: String
    var slots: [TimeSlot]
    var mode: PhotoMode?
}

extension TimeSlot {
    var start: Int { hour * 60 + minute }
    var end: Int { endHour * 60 + endMinute }
    func contains(_ minute: Int) -> Bool {
        start <= end ? (start..<end).contains(minute) : minute >= start || minute < end
    }
}

struct DayPlan {
    struct Segment {
        let start: Int
        var end: Int
        let index: Int
    }
    let starts: [Int]
    private(set) var segments: [Segment] = []
    private(set) var issue: String?
    private(set) var hasGap = false

    init(slots: [TimeSlot]) {
        self.init(starts: slots.map(\.start), custom: slots)
    }

    init(starts: [Int], custom: [TimeSlot] = []) {
        self.starts = starts
        if custom.isEmpty, !starts.isEmpty {
            var atMinute = [Int:Int]()
            for i in starts.indices.reversed() { atMinute[starts[i]] = i }
            let ordered = atMinute.keys.sorted()
            if let first = ordered.first, first > 0, let last = ordered.last {
                segments.append(Segment(start:0,end:first,index:atMinute[last]!))
            }
            for (start,end) in zip(ordered,ordered.dropFirst() + [1440]) {
                segments.append(Segment(start:start,end:end,index:atMinute[start]!))
            }
            return
        }
        if custom.contains(where: { $0.start == $0.end }) {
            issue = "开始和结束时间不能相同。"
        }
        let boundaries = Set(starts + custom.map(\.end) + [0,1440]).sorted()
        for (a,b) in zip(boundaries,boundaries.dropFirst()) {
            let matches = custom.indices.filter { custom[$0].contains(a) }
            if matches.count > 1 {
                issue = "\(custom[matches[0]].name)与\(custom[matches[1]].name)的时段重叠。"
            }
            if !custom.isEmpty && matches.isEmpty { hasGap = true }
            let previous = starts.indices.max { (starts[$0] <= a ? starts[$0] : starts[$0] - 1440)
                                              < (starts[$1] <= a ? starts[$1] : starts[$1] - 1440) }
            let i = matches.first ?? previous ?? 0
            if segments.last?.index == i {
                segments[segments.count-1].end = b
            } else {
                segments.append(Segment(start:a, end:b, index:i))
            }
        }
    }

    func index(at minute: Int) -> Int {
        segments.last(where: { $0.start <= minute })?.index ?? 0
    }

    func next(after minute: Int, tomorrow: DayPlan) -> (minute: Int, index: Int)? {
        let now = index(at: minute)
        if let s = segments.first(where: { $0.start > minute && $0.index != now }) {
            return (s.start, s.index)
        }
        if let s = tomorrow.segments.first(where: { $0.index != now }) {
            return (1440 + s.start, s.index)
        }
        return nil
    }
}
