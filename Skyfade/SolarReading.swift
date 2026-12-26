import Foundation

extension DayPlan {
    // The extension reports a frame and a deadline, not the entire day's schedule.
    func aligned(current: Int, minute: Int, next: Int) -> DayPlan {
        let n = starts.count
        guard n > 1, starts.indices.contains(current), (0..<1440).contains(minute),
              (0..<1440).contains(next) else { return self }
        let duration = (next - minute + 1440) % 1440
        guard duration > 0, duration <= 1441-n else { return self }
        var adjusted = starts
        // Walk forward from the deadline, keeping estimates in cyclic order.
        var offset = duration
        for step in 1...n {
            let i = (current+step)%n
            if step > 1 {
                let estimate = (starts[i]-minute+1440)%1440
                let desired = step == n && estimate < duration ? 1440 : estimate
                offset = min(1440-(n-step),max(offset+1,desired))
            }
            adjusted[i] = (minute+offset)%1440
        }
        return DayPlan(starts:adjusted)
    }
}

struct SolarReading {
    let index: Int
    let deadline: Date

    // Limit access to the wallpaper extension's solar events and image lookups.
    // A denied request or an unfamiliar format leaves the normal preview intact.
    static func read(file: URL, count: Int, since: Date) -> SolarReading? {
        let task = Process(), pipe = Pipe()
        task.executableURL = URL(fileURLWithPath:"/usr/bin/log")
        let seconds = max(10,min(120,Int(-since.timeIntervalSinceNow)+2))
        task.arguments = ["show","--last","\(seconds)s","--style","ndjson","--predicate",
            #"process == "WallpaperImageExtension" AND (category == "solar" OR (category == "image-cache" AND eventMessage CONTAINS "BEGIN - Image cache lookup"))"#]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { return nil }
        return parse(data,file:file,count:count,since:since,now:Date())
    }

    static func parse(_ data: Data, file: URL, count: Int, since: Date, now: Date) -> SolarReading? {
        struct Event: Decodable {
            let timestamp: String
            let processID: Int
            let eventMessage: String
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier:"en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSSSSSZ"
        let decoder = JSONDecoder()
        var samples = [Int:SolarReading]()
        var match: (pid:Int, index:Int)?
        for line in data.split(separator:10) {
            guard let event = try? decoder.decode(Event.self,from:line),
                  let date = formatter.date(from:event.timestamp), date >= since, date <= now else { continue }
            let message = event.eventMessage
            if message.hasPrefix("solar: index: ") {
                let fields = message.split(separator:" ")
                guard fields.count == 5, fields[3] == "next:", let index = Int(fields[2]),
                      (0..<count).contains(index), let delay = Double(fields[4]), delay > 0, delay <= 86400
                else { samples[event.processID] = nil; continue }
                samples[event.processID] = SolarReading(index:index,deadline:date.addingTimeInterval(delay))
            } else if let marker = message.range(of:"BEGIN - Image cache lookup - url: ") {
                let tail = message[marker.upperBound...]
                guard let end = tail.range(of:", index: "),
                      URL(string:String(tail[..<end.lowerBound]))?.standardizedFileURL == file.standardizedFileURL,
                      let index = Int(tail[end.upperBound...].prefix(while:{ $0.isNumber }))
                else { if match?.pid == event.processID { match = nil }; continue }
                match = (event.processID,index)
            }
        }
        guard let match, let sample = samples[match.pid], sample.index == match.index,
              sample.deadline > now else { return nil }
        return sample
    }
}
