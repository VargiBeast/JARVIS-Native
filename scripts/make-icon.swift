import AppKit
import CoreGraphics
import ImageIO

// Original JARVIS branding. Render a compact luminous reactor, not another app's icon.
let side = 1024
let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                        bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: a)
}
let center = CGPoint(x: 512, y: 512)
let tile = CGPath(roundedRect: CGRect(x: 42,y: 42,width: 940,height: 940),
                  cornerWidth: 214, cornerHeight: 214, transform: nil)
context.addPath(tile); context.clip()
let palette = [color(0.13,0.31,0.43), color(0.025,0.065,0.11), color(0.015,0.025,0.055)] as CFArray
let fill = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: palette, locations: [0,0.53,1])!
context.drawLinearGradient(fill, start: CGPoint(x: 250,y: 1024), end: CGPoint(x: 800,y: 0), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [color(0.29,0.8,1,0.6),color(0.08,0.38,0.72,0.22),color(0.02,0.15,0.28,0)] as CFArray,
    locations: [0,0.43,1])!
context.drawRadialGradient(glow, startCenter: center, startRadius: 20, endCenter: center, endRadius: 410, options: [])
func ring(_ radius: CGFloat, _ width: CGFloat, _ stroke: CGColor) {
    context.setLineWidth(width); context.setStrokeColor(stroke)
    context.strokeEllipse(in: CGRect(x: 512-radius,y: 512-radius,width: 2*radius,height: 2*radius))
}
ring(349, 2, color(0.35,0.84,1,0.25))
ring(290, 5, color(0.3,0.78,1,0.7))
context.setShadow(offset: .zero, blur: 32, color: color(0.15,0.7,1))
ring(223, 16, color(0.45,0.9,1,0.94))
context.setShadow(offset: .zero, blur: 0, color: nil)
ring(185, 2, color(0.68,0.94,1,0.5))
for i in 0..<36 {
    let angle = CGFloat(i) * .pi / 18
    let inner: CGFloat = i % 3 == 0 ? 316 : 332
    context.setLineWidth(i % 3 == 0 ? 4 : 2)
    context.setStrokeColor(color(0.53,0.87,1,i % 3 == 0 ? 0.75 : 0.28))
    context.move(to: CGPoint(x: 512 + cos(angle)*inner,y: 512 + sin(angle)*inner))
    context.addLine(to: CGPoint(x: 512 + cos(angle)*342,y: 512 + sin(angle)*342)); context.strokePath()
}
let heights: [CGFloat] = [44,112,178,240,178,112,44]
for (i,h) in heights.enumerated() {
    let x = CGFloat(512 - 123 + i * 37)
    context.setFillColor(color(0.72,0.95,1,0.95))
    context.addPath(CGPath(roundedRect: CGRect(x:x,y:512-h/2,width:24,height:h),cornerWidth:12,cornerHeight:12,transform:nil))
    context.fillPath()
}
let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Icon encoding failed") }
