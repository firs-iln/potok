import AppKit

func drawIcon(_ size:Int, _ name:String) throws {
    let image = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,
                                samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,
                                bytesPerRow:0,bitsPerPixel:0)!
    let ctx = NSGraphicsContext(bitmapImageRep:image)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    let g = ctx.cgContext
    g.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
    func color(_ rgb:Int) -> NSColor {
        NSColor(srgbRed:CGFloat(rgb >> 16 & 255)/255, green:CGFloat(rgb >> 8 & 255)/255,
                blue:CGFloat(rgb & 255)/255,alpha:1)
    }
    let tile = NSBezierPath(roundedRect:NSRect(x:76,y:76,width:872,height:872),xRadius:205,yRadius:205)
    g.saveGState()
    g.setShadow(offset:CGSize(width:0,height:-16),blur:36,color:NSColor.black.withAlphaComponent(0.25).cgColor)
    NSColor.black.setFill()
    tile.fill()
    g.restoreGState()
    tile.addClip()
    NSGradient(colors:[color(0x425976),color(0x302C34),color(0x181A21)])!.draw(in:tile,angle:320)
    for (x,y,tint,radius) in [(132.0,557.0,0x739FCB,538.0),(850.0,836.0,0xFF9A5E,530.0),(516.0,347.0,0xDC5436,530.0)] {
        let c = color(tint)
        let glow = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),colors:[
            c.withAlphaComponent(0.94).cgColor,c.withAlphaComponent(0).cgColor
        ] as CFArray,locations:nil)!
        let center = CGPoint(x:x,y:y)
        g.drawRadialGradient(glow,startCenter:center,startRadius:0,endCenter:center,endRadius:radius,options:[])
    }
    NSColor.white.withAlphaComponent(0.28).setStroke()
    tile.lineWidth = 12
    tile.stroke()

    // The frosted control bar carries the same play and waveform glyphs as the player.
    let panel = NSBezierPath(roundedRect:NSRect(x:148,y:291,width:728,height:442),xRadius:149,yRadius:149)
    g.saveGState()
    g.setShadow(offset:CGSize(width:0,height:-22),blur:36,color:NSColor.black.withAlphaComponent(0.36).cgColor)
    color(0x222229).withAlphaComponent(0.27).setFill()
    panel.fill()
    g.restoreGState()
    NSGradient(starting:NSColor.white.withAlphaComponent(0.29),
               ending:NSColor.white.withAlphaComponent(0.07))!.draw(in:panel,angle:307)
    NSColor.white.withAlphaComponent(0.55).setStroke()
    panel.lineWidth = 9
    panel.stroke()
    let mark = NSBezierPath()
    mark.move(to:CGPoint(x:288,y:418))
    mark.line(to:CGPoint(x:288,y:606))
    mark.line(to:CGPoint(x:447,y:512))
    mark.close()
    mark.lineJoinStyle = .round
    mark.lineWidth = 32
    NSColor.white.setFill()
    NSColor.white.setStroke()
    mark.fill()
    mark.stroke()
    let wave = NSBezierPath()
    for (i,height) in [36.0,92.0,130.0,69.0,28.0].enumerated() {
        let x=550.0+53.0*CGFloat(i)
        wave.move(to:CGPoint(x:x,y:512-height))
        wave.line(to:CGPoint(x:x,y:512+height))
    }
    wave.lineWidth = size < 48 ? 41 : 33
    wave.lineCapStyle = .round
    wave.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try image.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:name))
}
for s in [16,32,128,256,512] {
    for zoom in [1,2] {
        let name = "icon_\(s)x\(s)" + (zoom == 2 ? "@2x" : "") + ".png"
        try drawIcon(s * zoom,CommandLine.arguments[1]+"/"+name)
    }
}

// Package the ten rendered sizes as PNG entries in a native icns container.
func chunk(_ code: String, _ bytes: Data) -> Data {
    var data=Data(code.utf8)
    var length=UInt32(bytes.count+8).bigEndian
    withUnsafeBytes(of: &length) { data.append(contentsOf:$0) }
    data.append(bytes)
    return data
}
let ids=["icp4","ic11","icp5","ic12","ic07","ic13","ic08","ic14","ic09","ic10"]
var all=Data()
for (i, s) in [16,32,128,256,512].enumerated() {
    for zoom in [1,2] {
        let path=CommandLine.arguments[1]+"/icon_\(s)x\(s)"+(zoom==2 ? "@2x":"")+".png"
        all.append(chunk(ids[i*2+zoom-1],try Data(contentsOf:URL(fileURLWithPath:path))))
    }
}
try chunk("icns",all).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
