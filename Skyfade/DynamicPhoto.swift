import Foundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

struct DynamicPhoto {
    let file: URL
    let key: String
    let solar: Bool
    let plan: DayPlan

    init(in directory: URL, group: WallpaperCollection, plan: DayPlan) {
        self.plan = plan
        solar = group.mode == .solar
        let dir = directory.appendingPathComponent("Dynamic").appendingPathComponent(group.id).appendingPathComponent("Current")
        // Keep the original filename even if the collection is renamed in Skyfade.
        let name = group.name.replacingOccurrences(of:"/",with:"-").drop(while:{ $0 == "." }).prefix(60)
        let existing = try? FileManager.default.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
        let filename = existing?.first { $0.pathExtension == "heic" }?.lastPathComponent
        file = dir.appendingPathComponent(filename ?? (name.isEmpty ? "Skyfade" : String(name))+".heic")
        let ids = group.slots.map(\.id).joined(separator:",")
        let timing = solar ? "solar-center-v3" : "h24-\(plan.starts)"
        key = SHA256.hash(data:Data("\(group.id):\(ids):\(timing)".utf8)).map { String(format:"%02x",$0) }.joined()
    }

    private func payload(count: Int) -> [String:Any] {
        if solar {
            // macOS switches between samples. Center each one in its interval and
            // keep the reference noon low enough for short winter days.
            let day = (count+1)/2
            let latitude = 60.0 * Double.pi / 180
            let positions: [[String:Any]] = (0..<count).map { i in
                let daytime = i < day
                let phase = daytime ? (Double(i)+0.5)/Double(day) : 1+(Double(i-day)+0.5)/Double(count-day)
                let theta = phase * Double.pi
                let altitude = asin(cos(latitude)*sin(theta)) * 180 / Double.pi
                let azimuth = atan2(cos(theta),-sin(latitude)*sin(theta)) * 180 / Double.pi
                return ["i":i,"a":altitude,"z":(azimuth+360).truncatingRemainder(dividingBy:360),"o":daytime ? 1 : 0]
            }
            return ["si":positions,"ap":["l":day/2,"d":count-1]]
        }
        let light = plan.index(at:720)
        let night = plan.index(at:1320)
        let dark = night == light ? (light + 1) % count : night
        let times: [[String:Any]] = plan.segments.map { ["i":$0.index,"t":Double($0.start)/1440] }
        return ["ti":times,"ap":["l":light,"d":dark]]
    }

    private func metadata(at url:URL) -> CGImageMetadata? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil), CGImageSourceGetCount(source) == plan.starts.count
        else { return nil }
        return CGImageSourceCopyMetadataAtIndex(source,0,nil)
    }

    var isCurrent: Bool {
        guard let saved = metadata(at:file) else { return false }
        return CGImageMetadataCopyStringValueWithPath(saved,nil,"skyfade:revision" as CFString) as String? == key
    }

    private func write(_ urls:[URL], to output:URL) throws {
        let tag = (solar ? "apple_desktop:solar" : "apple_desktop:h24") as CFString
        let data = try PropertyListSerialization.data(fromPropertyList:payload(count:urls.count),format:.binary,options:0)
        let metadata = CGImageMetadataCreateMutable()
        let failure = PhotoError("无法生成动态壁纸，请检查图片和剩余空间。")
        guard CGImageMetadataRegisterNamespaceForPrefix(metadata,"http://ns.apple.com/namespace/1.0/" as CFString,
                                                        "apple_desktop" as CFString,nil),
              CGImageMetadataRegisterNamespaceForPrefix(metadata,"https://skyfade.local/metadata/1.0/" as CFString,"skyfade" as CFString,nil),
              CGImageMetadataSetValueWithPath(metadata,nil,"skyfade:revision" as CFString,key as CFString),
              CGImageMetadataSetValueWithPath(metadata,nil,tag,data.base64EncodedString() as CFString),
              let destination = CGImageDestinationCreateWithURL(output as CFURL,UTType.heic.identifier as CFString,urls.count,nil)
        else { throw failure }
        for (i,url) in urls.enumerated() {
            try autoreleasepool {
                guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
                      let image = CGImageSourceCreateThumbnailAtIndex(source,0,[
                        kCGImageSourceCreateThumbnailFromImageAlways:true,
                        kCGImageSourceCreateThumbnailWithTransform:true,
                        kCGImageSourceThumbnailMaxPixelSize:8192
                      ] as CFDictionary) else { throw failure }
                let options = [kCGImageDestinationLossyCompressionQuality:0.94] as CFDictionary
                if i == 0 { CGImageDestinationAddImageAndMetadata(destination,image,metadata,options) }
                else { CGImageDestinationAddImage(destination,image,options) }
            }
        }
        guard CGImageDestinationFinalize(destination),
              let saved = self.metadata(at:output),
              CGImageMetadataCopyStringValueWithPath(saved,nil,"skyfade:revision" as CFString) as String? == key,
              CGImageMetadataCopyStringValueWithPath(saved,nil,tag) as String? == data.base64EncodedString()
        else { throw failure }
    }

    func stage(_ urls:[URL]) throws -> URL {
        let dir = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        let temporary = dir.appendingPathComponent("."+UUID().uuidString+".heic")
        do {
            try write(urls,to:temporary)
            return temporary
        } catch {
            try? FileManager.default.removeItem(at:temporary)
            throw error
        }
    }
}
