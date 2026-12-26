import AppKit

let bounds = NSRect(x:0,y:0,width:600,height:365)
let image = NSImage(size:bounds.size)
func rgb(_ value:Int, _ alpha:CGFloat = 1) -> NSColor {
    NSColor(srgbRed:CGFloat(value>>16)/255,green:CGFloat((value>>8)&255)/255,blue:CGFloat(value&255)/255,alpha:alpha)
}
func label(_ text:String,_ size:CGFloat,_ weight:NSFont.Weight,_ y:CGFloat) {
    let attr:[NSAttributedString.Key:Any] = [.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:rgb(0x25304d)]
    text.draw(at:NSPoint(x:(600-text.size(withAttributes:attr).width)/2,y:y),withAttributes:attr)
}

for scale in [1,2] {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:600*scale,pixelsHigh:365*scale,bitsPerSample:8,
        samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    rep.size = bounds.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
    NSGradient(colors:[rgb(0x91caff),rgb(0xd7d2ff),rgb(0xffd6be)])!.draw(in:bounds,angle:-28)
    for i in 0...4 {
        let d = CGFloat(i)*17
        let path = NSBezierPath()
        path.move(to:.init(x:0,y:95+d))
        path.curve(to:.init(x:600,y:165-d),controlPoint1:.init(x:250,y:235-d),controlPoint2:.init(x:340,y:5+d))
        path.line(to:.init(x:600,y:0)); path.line(to:.zero); path.close()
        rgb(0xffffff,0.12).setFill(); path.fill()
    }
    // Leave room for Finder when the user keeps the path bar visible.
    NSGraphicsContext.current?.cgContext.translateBy(x:0,y:23)
    label("Skyfade",34,.bold,282)
    label("将 Skyfade 拖入 Applications 文件夹",14,.medium,249)
    for x in [159,441] {
        let rect = NSRect(x:x-85,y:55,width:170,height:161)
        let tile = NSBezierPath(roundedRect:rect,xRadius:32,yRadius:32)
        NSGradient(starting:rgb(0xffffff,0.58),ending:rgb(0xffffff,0.24))!.draw(in:tile,angle:-90)
        rgb(0xffffff,0.76).setStroke(); tile.stroke()
    }
    let arrow = NSBezierPath()
    arrow.move(to:.init(x:278,y:145)); arrow.line(to:.init(x:322,y:145))
    arrow.move(to:.init(x:309,y:158)); arrow.line(to:.init(x:322,y:145)); arrow.line(to:.init(x:309,y:132))
    arrow.lineWidth = 4; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    rgb(0x455782,0.8).setStroke(); arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()
    image.addRepresentation(rep)
}
try image.tiffRepresentation!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
