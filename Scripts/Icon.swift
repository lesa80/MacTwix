import AppKit

// MacTwix glass strips. Draw each icon size from the same vector paths.
typealias F = CGFloat
typealias P = NSBezierPath
let white = NSColor.white
func c(_ hex:Int, _ a:F=1) -> NSColor {
    NSColor(srgbRed:F(hex>>16)/255,green:F(hex>>8 & 255)/255,blue:F(hex & 255)/255,alpha:a)
}
func r(_ x:F,_ y:F,_ w:F,_ h:F,_ d:F)->P {
    P(roundedRect:NSRect(x:x,y:y,width:w,height:h),xRadius:d,yRadius:d)
}
func oval(_ x:F,_ y:F,_ w:F,_ h:F)->P {
    P(ovalIn:NSRect(x:x,y:y,width:w,height:h))
}
func group(_ x:F=0,_ y:F=0,_ zoom:F=1,_ angle:F=0, _ body:()->Void) {
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext.current!.cgContext
    g.translateBy(x:x,y:y); g.scaleBy(x:zoom,y:zoom); g.rotate(by:angle * .pi / 180)
    body()
    NSGraphicsContext.restoreGraphicsState()
}
func fill(_ p:P,_ color:NSColor) { color.setFill(); p.fill() }
func stroke(_ p:P,_ color:NSColor,_ width:F) {
    color.setStroke(); p.lineWidth=width; p.lineCapStyle = .round; p.lineJoinStyle = .round;p.stroke()
}
func grad(_ p:P,_ colors:[NSColor],_ angle:F = -63) { NSGradient(colors:colors)!.draw(in:p, angle:angle) }
func cast(_ p:P,_ color:NSColor,_ dy:F,_ blur:F) {
    group {
        let g=NSGraphicsContext.current!.cgContext, s=abs(g.ctm.a)
        g.setShadow(offset:CGSize(width:0,height:-dy*s),blur:blur*s,color:color.cgColor)
        fill(p,color.withAlphaComponent(0.96))
    }
}
func glass(_ path:P,_ colors:[NSColor],_ shadow:NSColor,_ angle:F) {
    // Cast a shadow only outside the translucent strip.
    group {
        let outside = P(rect:path.bounds.insetBy(dx:-20,dy:-20))
        outside.windingRule = .evenOdd
        outside.append(path)
        outside.addClip()
        cast(path,shadow,2.5,4.2)
    }
    grad(path,colors,angle)
    group {
        path.addClip()
        stroke(path,c(0xffffff,0.40),1.65)
        let bright=path.copy() as! P
        var offset=AffineTransform();offset.translate(x:0,y: -0.82);bright.transform(using:offset)
        let rim=P();rim.windingRule = .evenOdd;rim.append(path);rim.append(bright)
        grad(rim,[white,c(0xffffff,0.08)],-82)
    }
}
func base() {
    let palette = [0x53479e,0x25225e,0x131637,0x080e21]
    let tile = r(-50,-50,100,100,23)
    cast(tile,c(0x172341,0.23),3.8,5)
    grad(tile,palette.map { c($0) },-59)
    group {
        tile.addClip()
        group(-15,0,1,24) {
            let ribbon = oval(-120,-118,245,129)
            grad(ribbon,[c(0xffffff,0.21),c(0x162369,0.02)],-36)
            stroke(ribbon,c(0xffffff,0.15),0.5)
        }
        let top=oval(-84,8,158,96)
        grad(top,[c(0xffffff,0.37),c(0xffffff,0.015)],-85)
        let sheen = oval(-31,-116,166,162)
        grad(sheen,[c(0xffffff,0.24),c(0xffffff,0.0)],-140)
        stroke(sheen,c(0xffffff,0.1),0.6)
        for n in 1...12 {
            stroke(tile,c(0xffffff,0.018),F(n)*0.88)
        }
        stroke(tile,c(0xffffff,0.41),1.7)
    }
}
func png(_ path:String,_ w:Int,_ h:Int,_ body:()->Void) throws {
    let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:w,pixelsHigh:h,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:bitmap)!
    body()
    NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path))
}

// The two strips share local coordinates. Their holes have a dark inner wall
// and a fine lower reflection, so the material feels perforated even at 64 pt.
func perforation(_ x:F,_ y:F,_ d:F,_ tint:Int,_ angle:F) {
    group(x,y,1,-angle) {
        let hole=oval(-d/2,-d/2,d,d)
        fill(oval(-d/2,-d/2-0.32,d,d),c(0xffffff,0.7))
        grad(hole,[c(0x080a35,0.73),c(tint,0.63)],-70)
        stroke(hole,c(0x17205c,0.1),0.22)
    }
}
let patchTilt: F = -12
func strip(top:Bool) {
    let angle:F = (top ? 46.3 : -46.3) + patchTilt
    let width:F = 22.4
    let radius:F = 7.8
    let path=r(-41,-width/2,82,width,radius)
    let bottom=[c(0xffc1ff),c(0xd272ff),c(0x5734f4),c(0xa175ff)]
    let front=[c(0x4475ff),c(0x3eacff),c(0x5af6f4),c(0xdfffff)]
    let colors = top ? front : bottom
    var t = AffineTransform()
    t.rotate(byDegrees: angle)
    path.transform(using:t)
    let alpha:[F] = top ? [0.83,0.60,0.55,0.84] : [0.86,0.74,0.70,0.83]
    let tints = zip(colors,alpha).map { $0.withAlphaComponent($1) }
    glass(path,tints,c(0x060338,top ? 0.36 : 0.56),angle)
    group {
        NSGraphicsContext.current!.cgContext.setBlendMode(.screen)
        grad(path,colors.map { $0.withAlphaComponent(top ? 0.28 : 0.15) },angle)
    }
    group {
        path.addClip()
        for j in 1...8 { stroke(path,c(0xffffff,0.022),F(j)*0.64) }
    }
    group {
        path.addClip()
        let curve=oval(-78,1,148,65)
        grad(curve,[c(0xffffff,0.2),c(0xffffff,0.015)],-73)
        stroke(curve,c(0xffffff,0.11),0.23)
    }
    group(0,0,1,angle) {
        for side:F in [-1,1] {
            let tint = top ? 0x1844a0 : 0x49267d
            for x:F in [21.7,28.2,34.7] {
                for y:F in [-3.15,3.15] {
                    perforation(side*x,y,3.0,tint,angle)
                }
            }
        }
    }
}

let output = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let pixels = size * factor
        let filename = "icon_\(size)x\(size)" + (factor == 1 ? ".png" : "@2x.png")
        try png(output.appendingPathComponent(filename).path, pixels, pixels) {
            let center = F(pixels) / 2
            group(center, center, 8.24 * F(pixels) / 1024) {
                base()
                strip(top: false)
                strip(top: true)
            }
        }
    }
}
