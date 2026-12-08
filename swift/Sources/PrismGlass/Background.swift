import Foundation
import CoreGraphics
import CoreImage
import CoreText
import ImageIO

enum PrismBackgroundPainter {
    private static func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(colorSpace: (CGColorSpace(name:CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()), components: [r/255, g/255, b/255, a])!
    }
    static func make(scene: PrismBackground, size: CGSize, scale: CGFloat,
                     custom: CGImage?) throws -> CGImage {
        let w = max(1, Int(ceil(size.width * scale))), h = max(1, Int(ceil(size.height * scale)))
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                bytesPerRow: w * 4, space: (CGColorSpace(name:CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PrismGlassError.unsupported("Cannot allocate the scene bitmap")
        }
        c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: scale, y: -scale)
        let rect = CGRect(origin: .zero, size: size), width = size.width, height = size.height
        func fill(_ color: CGColor) { c.setFillColor(color); c.fill(rect) }
        func radial(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat,
                    _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ alpha: CGFloat) {
            guard let gradient = CGGradient(colorsSpace: (CGColorSpace(name:CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()),
                                           colors: [color(r,g,b,alpha), color(r,g,b,0)] as CFArray,
                                           locations: [0,1]) else { return }
            c.drawRadialGradient(gradient, startCenter: CGPoint(x: x,y: y), startRadius: 0,
                                 endCenter: CGPoint(x: x,y: y), endRadius: max(1,radius),
                                 options: [.drawsAfterEndLocation])
        }
        if scene == .paper { fill(color(255,255,255)) }
        else if scene == .garden || (scene == .custom && custom != nil) {
            let image: CGImage
            if let custom, scene == .custom { image = custom }
            else {
                let url = try PrismResources.url("garden.png")
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let loaded = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
                    throw PrismGlassError.invalidResource("garden.png")
                }
                image = loaded
            }
            let fit = max(width / CGFloat(image.width), height / CGFloat(image.height))
            let imageRect = CGRect(x: (width-CGFloat(image.width)*fit)/2,
                                   y: (height-CGFloat(image.height)*fit)/2,
                                   width: CGFloat(image.width)*fit, height: CGFloat(image.height)*fit)
            c.saveGState(); c.translateBy(x: 0, y: height); c.scaleBy(x: 1,y: -1)
            c.draw(image, in: CGRect(x: imageRect.minX, y: height-imageRect.maxY,
                                    width: imageRect.width,height: imageRect.height)); c.restoreGState()
            fill(scene == .garden ? color(11,31,31,0.25) : color(255,255,255,0.10))
        } else if scene == .grid {
            fill(color(232,237,239)); radial(width*0.8,height*0.2,width*0.7,175,212,238,0.7)
            for (step,lineWidth,ink) in [(CGFloat(32),CGFloat(0.65),color(57,90,112,0.22)),
                                         (CGFloat(128),CGFloat(1.2),color(25,59,82,0.36))] {
                c.beginPath(); c.setStrokeColor(ink); c.setLineWidth(lineWidth)
                for x in stride(from: CGFloat(0), through: width, by: step) {
                    c.move(to: CGPoint(x:x,y:0)); c.addLine(to: CGPoint(x:x,y:height))
                }
                for y in stride(from: CGFloat(0), through: height, by: step) {
                    c.move(to: CGPoint(x:0,y:y)); c.addLine(to: CGPoint(x:width,y:y))
                }
                c.strokePath()
            }
            let bars: [CGColor] = [color(33,60,86),color(92,150,201),color(160,194,199),
                                   color(231,171,122),color(247,232,189)]
            for (index,ink) in bars.enumerated() {
                c.setFillColor(ink); c.fill(CGRect(x:width*0.08+CGFloat(index)*14,
                                                y:height*0.59,width:7,height:min(160,height*0.23)))
            }
            drawText("Aa", in: c, point: CGPoint(x:width*0.61,y:height*0.74),
                     size:min(width*0.22,240), color:color(27,61,80,0.13))
        } else if scene == .dusk {
            fill(color(21,23,47))
            radial(width*0.78,height*0.20,width*0.62,109,81,170,0.81)
            radial(width*0.19,height*0.84,width*0.67,30,110,146,0.66)
            radial(width*0.96,height*0.95,width*0.5,152,67,101,0.39)
            ribbons(c,width,height,true)
        } else {
            let gradient = CGGradient(colorsSpace: (CGColorSpace(name:CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()),
                                      colors: [color(234,243,245),color(226,237,240),color(220,231,238)] as CFArray,
                                      locations:[0,0.52,1])!
            c.drawLinearGradient(gradient,start: .zero,end: CGPoint(x:width,y:height),options:[])
            radial(width*0.17,height*0.34,width*0.67,148,219,211,0.58)
            radial(width*0.84,height*0.23,width*0.56,192,183,232,0.56)
            radial(width*0.79,height*0.91,width*0.42,245,215,168,0.48)
            radial(width*0.51,height*0.60,width*0.39,255,255,255,0.70)
            ribbons(c,width,height,false)
        }
        if scene != .paper {
            drawText("P R I S M",in:c,point:CGPoint(x:max(8,width-100),y:height-23),size:10,
                     color:scene.isDark ? color(255,255,255,0.27) : color(42,74,89,0.23))
        }
        guard let result = c.makeImage() else { throw PrismGlassError.unsupported("Cannot finish scene bitmap") }
        return result
    }
    private static func drawText(_ text: String,in c: CGContext,point: CGPoint,size: CGFloat,color: CGColor) {
        c.saveGState(); c.translateBy(x: point.x,y: point.y); c.scaleBy(x:1,y:-1)
        let font = CTFontCreateUIFontForLanguage(.system,size,nil)!
        let attrs = [kCTFontAttributeName:font,kCTForegroundColorAttributeName:color] as CFDictionary
        let string = CFAttributedStringCreate(nil,text as CFString,attrs)!
        CTLineDraw(CTLineCreateWithAttributedString(string),c); c.restoreGState()
    }
    private static func ribbons(_ c: CGContext,_ w: CGFloat,_ h: CGFloat,_ dark: Bool) {
        let points: [[CGFloat]] = [[-0.15,0.86,0.25,1.12,0.37,-0.17,1.18,0.38,0.13],
                                   [-0.13,0.10,0.29,-0.25,0.55,1.14,1.19,0.60,0.095]]
        for (i,p) in points.enumerated() {
            c.saveGState(); c.setLineCap(.round); c.setLineWidth(max(40,h*p[8])); c.beginPath()
            c.move(to:CGPoint(x:p[0]*w,y:p[1]*h))
            c.addCurve(to:CGPoint(x:p[6]*w,y:p[7]*h),control1:CGPoint(x:p[2]*w,y:p[3]*h),control2:CGPoint(x:p[4]*w,y:p[5]*h))
            c.replacePathWithStrokedPath(); c.clip()
            let colors: [CGColor] = dark ? [i == 0 ? color(100,208,222,0.16) : color(154,100,155,0.12),
                                             color(180,198,239,0.17),color(190,153,240,0.08)] :
                [i == 0 ? color(135,197,214,0.26) : color(194,218,237,0.28),color(255,255,255,0.68),
                 i == 0 ? color(183,211,229,0.25) : color(212,205,241,0.32)]
            let gradient = CGGradient(colorsSpace:(CGColorSpace(name:CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()),colors:colors as CFArray,locations:[0,dark ? 0.48 : 0.52,1])!
            c.drawLinearGradient(gradient,start:CGPoint(x:0,y:h),end:CGPoint(x:w,y:0),options:[])
            c.restoreGState()
        }
    }
    /// Match the web engine's quarter-resolution, padded 1.4-pixel soft texture.
    static func soft(_ source: CGImage) throws -> CGImage {
        let width=max(1,Int((Double(source.width)/4).rounded()))
        let height=max(1,Int((Double(source.height)/4).rounded()))
        guard let context=CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:width*4,
                                    space:(CGColorSpace(name:CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw PrismGlassError.unsupported("Cannot allocate soft texture")
        }
        context.interpolationQuality = .high
        context.draw(source,in:CGRect(x:-3,y:-3,width:width+6,height:height+6))
        guard let down=context.makeImage() else { throw PrismGlassError.unsupported("Cannot downsample background") }
        let ci=CIImage(cgImage:down).clampedToExtent().applyingFilter("CIGaussianBlur",parameters:[kCIInputRadiusKey:1.4])
        let ciContext=CIContext(options:[.workingColorSpace:NSNull(),.outputColorSpace:(CGColorSpace(name:CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB())])
        guard let result=ciContext.createCGImage(ci,from:CGRect(x:0,y:0,width:width,height:height)) else {
            throw PrismGlassError.unsupported("Cannot create soft background")
        }
        return result
    }
}
