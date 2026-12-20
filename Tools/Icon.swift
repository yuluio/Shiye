import Foundation
import CoreGraphics
import ImageIO

let fm = FileManager.default
let root = URL(fileURLWithPath:fm.currentDirectoryPath)
let iconset = root.appendingPathComponent("tmp/build/Shiye.iconset")
let assets = root.appendingPathComponent("Config/Assets.xcassets/AppIcon.appiconset")
try fm.createDirectory(at:iconset,withIntermediateDirectories:true)
try fm.createDirectory(at:assets,withIntermediateDirectories:true)
func render(_ size:Int,_ mac:Bool,_ url:URL) {
    let space = CGColorSpaceCreateDeviceRGB()
    let ctx = CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:0,space:space,bitmapInfo:mac ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)!
    let s = CGFloat(size)/1024
    ctx.scaleBy(x:s,y:s)
    if mac {
        ctx.translateBy(x:81,y:81)
        ctx.scaleBy(x:0.84,y:0.84)
        let rect = CGPath(roundedRect:CGRect(x:0,y:0,width:1024,height:1024),cornerWidth:222,cornerHeight:222,transform:nil)
        ctx.saveGState()
        ctx.setShadow(offset:CGSize(width:0,height:-15),blur:28,color:CGColor(gray:0,alpha:0.32))
        ctx.addPath(rect); ctx.fillPath()
        ctx.restoreGState()
        ctx.addPath(rect); ctx.clip()
    }
    let g = CGGradient(colorsSpace:space,colors:[CGColor(red:0.17,green:0.56,blue:0.46,alpha:1),CGColor(red:0.02,green:0.26,blue:0.23,alpha:1)] as CFArray,locations:[0,1])!
    ctx.drawLinearGradient(g,start:CGPoint(x:150,y:1024),end:CGPoint(x:780,y:0),options:[.drawsBeforeStartLocation,.drawsAfterEndLocation])
    for side in 0..<2 {
        ctx.saveGState()
        if side == 1 { ctx.translateBy(x:1024,y:0);ctx.scaleBy(x:-1,y:1) }
        ctx.move(to:CGPoint(x:487,y:667))
        ctx.addQuadCurve(to:CGPoint(x:163,y:745),control:CGPoint(x:341,y:768))
        ctx.addLine(to:CGPoint(x:163,y:315))
        ctx.addQuadCurve(to:CGPoint(x:487,y:234),control:CGPoint(x:336,y:330))
        ctx.closePath()
        ctx.setFillColor(CGColor(red:1,green:0.98,blue:0.90,alpha:1));ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.setFillColor(CGColor(red:0.07,green:0.4,blue:0.34,alpha:1))
    ctx.fillEllipse(in:CGRect(x:640,y:620,width:255,height:255))
    ctx.setFillColor(CGColor(red:1,green:0.75,blue:0.33,alpha:1))
    ctx.fillEllipse(in:CGRect(x:676,y:656,width:183,height:183))
    let dest = CGImageDestinationCreateWithURL(url as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,ctx.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dest))
}
var items = [[String:String]]()
for dimension in [16,32,128,256,512] {
    for density in 1...2 {
        let name = "icon_\(dimension)x\(dimension)" + (density == 2 ? "@2x.png" : ".png")
        let url = iconset.appendingPathComponent(name)
        render(dimension*density,true,url)
        try Data(contentsOf:url).write(to:assets.appendingPathComponent(name))
        items.append(["idiom":"mac","filename":name,"size":"\(dimension)x\(dimension)","scale":"\(density)x"])
    }
}
render(1024,false,assets.appendingPathComponent("iOS.png"))
items.append(["idiom":"universal","platform":"ios","filename":"iOS.png","size":"1024x1024"])
let info: [String:Any] = ["author":"xcode","version":1]
try JSONSerialization.data(withJSONObject:["images":items,"info":info],options:[.prettyPrinted,.sortedKeys]).write(to:assets.appendingPathComponent("Contents.json"))
try JSONSerialization.data(withJSONObject:["info":info],options:.prettyPrinted).write(to:assets.deletingLastPathComponent().appendingPathComponent("Contents.json"))
