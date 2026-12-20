import Foundation
import CoreGraphics
import ImageIO

// Original offline test pages, not based on anyone's private Notes library.
enum Example {
    static func make(_ dir: URL) throws -> [Entry] {
        let pages = [
            ("2026.10.18", "在码头等最后一班渡船。太阳快要落到山背后，湖面上还留着一道亮光。有人把小船划进光里，整个湖就只剩下桨落进水里的声音。", "回家的路上，衣服上都是松针的味道。"),
            ("2026.10.19", "六点半醒了，山还是蓝色的。沿湖走了一段，昨天停着小船的地方，今天多了一群鸟。", "带的咖啡凉了，风倒是很暖和。"),
            ("2026.10.20", "临走前，又去了一趟湖边。雾很薄，远处小岛的轮廓一点一点浮了出来。", "把这几天的照片印出来，夹在书里。")
        ]
        return try pages.enumerated().map { i,row in
            let url = dir.appendingPathComponent("湖上-\(i+1).jpg")
            try landscape(url,variant:i)
            let created = JournalOrder.diaryDay(row.0)?.addingTimeInterval(3600)
            let updated = created?.addingTimeInterval(i == 0 ? 3 * 86400 : 1800)
            return Entry(title:row.0,blocks:[.text(row.1),.media(Medium(file:url)),.text(row.2)],
                         createdAt:created,modifiedAt:updated)
        }
    }

    static func landscape(_ url: URL, variant: Int, width: Int = 2000, height: Int = 1333) throws {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let c = CGContext(data:nil,width:width,height:height,bitsPerComponent:8,bytesPerRow:0,
                                space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw JournalError("示例创建失败") }
        let sun = CGFloat([650,351,536][variant % 3])
        let scale = max(CGFloat(width)/1000, CGFloat(height)/666)
        c.scaleBy(x:scale, y:scale)
        let available = CGFloat(width)/scale
        c.translateBy(x:-min(max(0,1000-available),max(0,sun-available*0.53)),y:0)
        func color(_ rgb:Int, _ alpha:CGFloat = 1) -> CGColor {
            CGColor(red:CGFloat((rgb >> 16) & 255)/255,green:CGFloat((rgb >> 8) & 255)/255,blue:CGFloat(rgb & 255)/255,alpha:alpha)
        }
        let palettes = [[0xe19a6e,0xffdfac,0xc48360,0x905955,0x643f45,0x38383e,0x202e32,0xc67450],
                        [0x5b8daf,0xfde1c1,0xc2b5b0,0x858c9a,0x616885,0x3c536a,0x203449,0x568098],
                        [0x75aca7,0xfbf1c7,0xbac5a0,0x82a596,0x4b827c,0x2c5859,0x193a3e,0x4e968f]]
        let p = palettes[variant % 3]
        func gradient(_ a:Int,_ b:Int,from y:CGFloat,to end:CGFloat) {
            let g = CGGradient(colorsSpace:space,colors:[color(a),color(b)] as CFArray,locations:[0,1])!
            c.drawLinearGradient(g,start:CGPoint(x:0,y:y),end:CGPoint(x:0,y:end),options:[])
        }
        var seed = UInt64(8721+variant)
        func rand() -> CGFloat {
            seed = seed &* 6364136223846793005 &+ 1
            return CGFloat(seed >> 40)/16777215
        }
        func line(_ a:CGPoint,_ b:CGPoint,_ ink:CGColor,_ w:CGFloat = 1) {
            c.setStrokeColor(ink); c.setLineWidth(w); c.move(to:a);c.addLine(to:b);c.strokePath()
        }
        gradient(p[0],p[1],from:666,to:300)
        c.setFillColor(color(0xfff5ce))
        c.fillEllipse(in:CGRect(x:sun-61,y:416,width:122,height:122))
        for _ in 0..<80 {
            let x = rand()*1100-100, y = 302+rand()*250
            line(CGPoint(x:x,y:y),CGPoint(x:x+rand()*200,y:y+rand()*5),color(0xfff0c8,0.12),rand()*4)
        }
        for plane in 0..<4 {
            let phase = CGFloat(plane*7+variant)
            c.beginPath();c.move(to:CGPoint(x:0,y:246))
            for j in 0...500 {
                let x = CGFloat(j)*2
                var ridge = CGFloat(405-38*plane)
                ridge += sin(x/109+phase*2)*38 + cos(x/51+phase)*17
                ridge += cos(x/22+phase)*5 + rand()*4
                c.addLine(to:CGPoint(x:x,y:max(250,ridge)))
            }
            c.addLine(to:CGPoint(x:1000,y:246)); c.closePath()
            c.setFillColor(color(p[2+plane])); c.fillPath()
        }
        gradient(p[1],p[7],from:247,to:0)
        for _ in 0..<1800 {
            let x = rand()*1050-50, y = rand()*247
            let lit = abs(x-sun) < rand()*130
            line(CGPoint(x:x,y:y),CGPoint(x:x+rand()*53+1,y:y),color(lit ? 0xfff1b8 : p[5],lit ? 0.7 : rand()*0.22),rand()*2+0.2)
        }
        func pine(_ x:CGFloat,_ y:CGFloat,_ h:CGFloat) {
            let dark = color(p[6])
            line(CGPoint(x:x,y:y),CGPoint(x:x,y:y+h),dark,h*0.019)
            for i in 0..<85 {
                let d = CGFloat(i)/106
                let pt = CGPoint(x:x,y:y+(1-d)*h)
                let w = (rand()*0.10+0.11)*d*h
                line(pt,CGPoint(x:x+(i%2 == 0 ? -w:w),y:pt.y-w*0.62),dark,1+h*0.012)
            }
        }
        c.setFillColor(color(p[6]))
        c.fillEllipse(in:CGRect(x:-235,y:-127,width:720,height:272))
        for i in 0..<74 {
            let x = CGFloat(i)*6
            pine(x, 134-x*0.22, (1-x/460)*(70+rand()*230))
        }
        pine(79,87,408);pine(152,97,324)
        let bx = sun-43
        c.setFillColor(color(p[6]))
        c.move(to:CGPoint(x:bx,y:155));c.addLine(to:CGPoint(x:bx+82,y:155))
        c.addLine(to:CGPoint(x:bx+71,y:146));c.addLine(to:CGPoint(x:bx+10,y:146));c.closePath();c.fillPath()
        c.fillEllipse(in:CGRect(x:bx+39,y:155,width:9,height:21))
        c.fillEllipse(in:CGRect(x:bx+40,y:174,width:7,height:7))
        line(CGPoint(x:bx+36,y:168),CGPoint(x:bx+62,y:141),color(p[6]),2)
        for i in 0..<6 {
            let x = 343+CGFloat(i)*33, y = 487+rand()*66
            let span = 7+rand()*10
            line(CGPoint(x:x-span,y:y+6),CGPoint(x:x,y:y),color(p[5]),2)
            line(CGPoint(x:x+span,y:y+7),CGPoint(x:x,y:y),color(p[5]),2)
        }
        for _ in 0..<49000 {
            c.setFillColor(color(rand() > 0.5 ? 0xffffff : 0x30251a,0.078))
            c.fill(CGRect(x:rand()*1000,y:rand()*666,width:1.4,height:1.2))
        }
        guard let image = c.makeImage(), let dest = CGImageDestinationCreateWithURL(url as CFURL,"public.jpeg" as CFString,1,nil)
        else { throw JournalError("示例图片创建失败") }
        CGImageDestinationAddImage(dest,image,[kCGImageDestinationLossyCompressionQuality:0.94] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw JournalError("示例图片写入失败") }
    }
}
