import AppKit
import ImageIO
import UniformTypeIdentifiers

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let iconset = directory.appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ r: CGFloat,_ g: CGFloat,_ b: CGFloat,_ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}
let center = CGPoint(x: 512,y: 518)
func gradient(_ colors: [CGColor], _ stops: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: rgb,colors: colors as CFArray,locations: stops)!
}
func ring(_ ctx: CGContext, radius: CGFloat, colors: [CGColor], stops: [CGFloat]) {
    let box = CGRect(x: center.x-radius,y: center.y-radius,width: radius*2,height: radius*2)
    ctx.saveGState(); ctx.addEllipse(in: box); ctx.clip()
    ctx.drawLinearGradient(gradient(colors,stops),start: CGPoint(x: box.minX,y: box.maxY),
                           end: CGPoint(x: box.maxX,y: box.minY),options: [.drawsAfterEndLocation,.drawsBeforeStartLocation])
    ctx.restoreGState()
}
func drawIcon(_ size: Int) -> CGImage {
    let ctx = CGContext(data: nil,width: size,height: size,bitsPerComponent: 8,bytesPerRow: 0,space: rgb,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size)/1024; ctx.scaleBy(x: scale,y: scale)
    let tile = CGPath(roundedRect: CGRect(x: 88,y: 88,width: 848,height: 848),cornerWidth: 190,cornerHeight: 190,transform: nil)
    ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0,height: -11),blur: 20,color: color(0,0,0,0.45))
    ctx.setFillColor(color(0.08,0.08,0.10)); ctx.addPath(tile); ctx.fillPath(); ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(tile); ctx.clip()
    ctx.drawLinearGradient(gradient([color(0.29,0.30,0.33),color(0.13,0.13,0.15),color(0.055,0.05,0.07)],[0,0.43,1]),
        start: CGPoint(x: 150,y: 953),end: CGPoint(x: 800,y: 50),options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
    ctx.restoreGState()
    ctx.setLineWidth(3);ctx.setStrokeColor(color(0.73,0.73,0.79,0.30));ctx.addPath(tile);ctx.strokePath()
    ring(ctx,radius: 332,colors: [color(0.8,0.81,0.86),color(0.16,0.17,0.19),color(0.04,0.04,0.05),color(0.49,0.49,0.54)],stops: [0,0.29,0.68,1])
    ring(ctx,radius: 324,colors: [color(0.06,0.06,0.08),color(0.26,0.27,0.30),color(0.08,0.08,0.10)],stops: [0,0.48,1])
    if size >= 64 {
        for r in stride(from: 277,to: 323,by: 7) {
            let d = CGFloat(r);ctx.setLineWidth(2);ctx.setStrokeColor(color(0.63,0.66,0.72,0.19))
            ctx.strokeEllipse(in: CGRect(x: center.x-d,y: center.y-d,width: 2*d,height: 2*d))
        }
    }
    ring(ctx,radius: 268,colors: [color(0.88,0.87,0.94),color(0.22,0.23,0.28),color(0.56,0.52,0.67)],stops: [0,0.48,1])
    ring(ctx,radius: 261,colors: [color(0.02,0.025,0.045),color(0.15,0.13,0.23)],stops: [0,1])
    let glass = CGRect(x: 258,y: 264,width: 508,height: 508)
    ctx.saveGState();ctx.addEllipse(in: glass);ctx.clip()
    ctx.drawRadialGradient(gradient([color(0.029,0.018,0.072),color(0.073,0.045,0.15),color(0.22,0.15,0.39),
                                    color(0.047,0.045,0.11)],[0,0.49,0.83,1]),startCenter: center,startRadius: 0,
                           endCenter: center,endRadius: 255,options: [.drawsAfterEndLocation])
    for i in 0..<7 {
        let angle = Double(i)*2*Double.pi/7
        func point(_ r: Double,_ a: Double) -> CGPoint { CGPoint(x: center.x+r*cos(a),y: center.y+r*sin(a)) }
        ctx.beginPath();ctx.move(to: point(105,angle));ctx.addLine(to: point(245,angle+0.62))
        ctx.addQuadCurve(to: point(105,angle+0.90),control: point(212,angle+1.07));ctx.closePath()
        ctx.setFillColor(color(0.57,0.44,0.86,0.065 + CGFloat(i % 3)*0.018));ctx.fillPath()
    }
    let glow = CGPoint(x: 388,y: 691)
    ctx.drawRadialGradient(gradient([color(0.80,0.74,1,0.88),color(0.57,0.42,0.97,0.65),color(0.45,0.32,0.91,0)],[0,0.33,1]),
        startCenter: glow,startRadius: 0,endCenter: glow,endRadius: 145,options: [])
    let glow2 = CGPoint(x: 652,y: 337)
    ctx.drawRadialGradient(gradient([color(0.60,0.52,0.97,0.68),color(0.36,0.22,0.78,0)],[0,1]),
        startCenter: glow2,startRadius: 0,endCenter: glow2,endRadius: 116,options: [])
    ctx.restoreGState()
    return ctx.makeImage()!
}
func writePNG(_ image: CGImage,to url: URL) {
    let dst = CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(dst,image,nil); precondition(CGImageDestinationFinalize(dst))
}
for base in [16,32,128,256,512] {
    for density in [1,2] {
        let name = "icon_\(base)x\(base)" + (density == 2 ? "@2x" : "") + ".png"
        writePNG(drawIcon(base*density),to: iconset.appendingPathComponent(name))
    }
}
// Original monochrome viewfinder outline, drawn at the menu bar's logical size.
var box = CGRect(x: 0,y: 0,width: 19,height: 19)
let target = directory.appendingPathComponent("MenuMirrorTemplate.pdf")
let ctx = CGContext(target as CFURL,mediaBox: &box,nil)!
ctx.beginPDFPage(nil)
ctx.setStrokeColor(CGColor(gray: 0,alpha: 1));ctx.setLineWidth(1.55)
ctx.addPath(CGPath(roundedRect: CGRect(x: 1.25,y: 3.5,width: 16.5,height: 12),cornerWidth: 3.7,cornerHeight: 3.7,transform: nil))
ctx.strokePath();ctx.strokeEllipse(in: CGRect(x: 6,y: 6,width: 7,height: 7))
ctx.setFillColor(CGColor(gray: 0,alpha: 1));ctx.fillEllipse(in: CGRect(x: 13.8,y: 12.2,width: 1.55,height: 1.55))
ctx.endPDFPage();ctx.closePDF()
