import Foundation
import CoreGraphics
import CoreText
import ImageIO
import AVFoundation

enum Pictures {
    static func read(_ url: URL, maxEdge: Int? = nil) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL,
            [kCGImageSourceShouldCache: false] as CFDictionary),
            let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString:Any],
            let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        let edge = min(maxEdge ?? max(w,h), max(w,h))
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        if orientation == 1 && edge == max(w,h), ["jpg","jpeg"].contains(url.pathExtension.lowercased()),
           let provider = CGDataProvider(url: url as CFURL),
           let image = CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) {
            return image
        }
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways:true,
            kCGImageSourceCreateThumbnailWithTransform:true,
            kCGImageSourceShouldCacheImmediately:true,
            kCGImageSourceThumbnailMaxPixelSize:edge
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        if ["png","gif","tiff","tif"].contains(url.pathExtension.lowercased()) { return image }
        // Supply a JPEG stream, not a giant uncompressed bitmap per HEIC.
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return image }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: maxEdge == nil ? 0.97 : 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(dest), let provider = CGDataProvider(data: data) else { return image }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) ?? image
    }

    static func poster(_ url: URL) async -> CGImage? {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 1920, height: 1920)
        return try? await gen.image(at: .zero).image
    }
}

struct PaperReport {
    var pages = 0
    var images = 0
    var warnings: [String] = []
}

final class Paper {
    static let size = CGSize(width: 595.28, height: 841.89)
    private let margin: CGFloat = 47
    private var column: CGFloat { Self.size.width - 2*margin }
    private var bottom: CGFloat { Self.size.height - 64 }
    private var top: CGFloat = 0
    private let ink = CGColor(red: 0.12,green: 0.15,blue: 0.16,alpha: 1)
    private let muted = CGColor(red: 0.36,green: 0.42,blue: 0.40,alpha: 1)
    private let green = CGColor(red: 0.07,green: 0.36,blue: 0.30,alpha: 1)
    private let ochre = CGColor(red: 0.76,green: 0.48,blue: 0.18,alpha: 1)
    private var context: CGContext
    private var title = ""
    private var report = PaperReport()
    private var open = false
    private var quality: Quality

    private init(_ url: URL, _ quality: Quality) throws {
        var box = CGRect(origin: .zero,size: Self.size)
        guard let cg = CGContext(url as CFURL, mediaBox: &box, nil) else { throw JournalError("PDF 创建失败，请检查保存位置。") }
        self.context = cg; self.quality = quality
    }

    private func attributed(_ text: String, size: CGFloat, color: CGColor, bold: Bool = false) -> NSAttributedString {
        let fontName = bold ? "PingFangSC-Semibold" : "PingFangSC-Regular"
        return NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String):CTFontCreateWithName(fontName as CFString,size,nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String):color
        ])
    }
    private func draw(_ line: CTLine, x: CGFloat, baseline: CGFloat) {
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: x,y: Self.size.height-baseline)
        CTLineDraw(line,context)
    }
    private func label(_ value: String, size: CGFloat, color: CGColor, x: CGFloat, at y: CGFloat, maxWidth: CGFloat) {
        let full = CTLineCreateWithAttributedString(attributed(value,size:size,color:color))
        let token = CTLineCreateWithAttributedString(attributed("…",size:size,color:color))
        let line = CTLineCreateTruncatedLine(full,Double(maxWidth),.end,token) ?? full
        draw(line,x:x,baseline:y)
    }

    private func page() {
        if open { context.endPDFPage() }
        context.beginPDFPage(nil); open = true
        report.pages += 1
        context.setFillColor(CGColor(gray:1,alpha:1))
        context.fill(CGRect(origin:.zero,size: Self.size))
        context.setFillColor(CGColor(gray:0.83,alpha:1))
        context.fill(CGRect(x: margin,y: 46,width: column,height: 0.55))
        context.setFillColor(green)
        context.fill(CGRect(x:margin,y:46,width:19,height:1.5))
        label(title,size:9,color:muted,x:margin,at:Self.size.height-26,maxWidth:column-60)
        label(String(format:"%02d",report.pages),size:10,color:green,x:margin+column-23,at:Self.size.height-26,maxWidth:36)
        top = margin
    }
    private func ensure(_ height: CGFloat) {
        if top + height > bottom && top > margin { page() }
    }
    private func paragraph(_ raw: String, heading: Bool = false, warning: Bool = false) {
        let size: CGFloat = heading ? 29 : (warning ? 11 : 14.5)
        let leading: CGFloat = heading ? 40 : (warning ? 19 : 25)
        let color = warning ? ochre : ink
        for part in raw.components(separatedBy: .newlines) {
            if part.clean.isEmpty { top += 8; continue }
            let str = attributed(part.clean,size:size,color:color,bold:heading)
            let typesetter = CTTypesetterCreateWithAttributedString(str)
            var offset = 0
            while offset < str.length {
                ensure(leading)
                let indent: CGFloat = (offset == 0 && !heading && !warning && str.length >= 24) ? 2*size : 0
                let count = CTTypesetterSuggestLineBreak(typesetter,offset,Double(column-indent))
                guard count > 0 else { break }
                let line = CTTypesetterCreateLine(typesetter, CFRange(location:offset,length:count))
                draw(line,x:margin+indent,baseline:top+size)
                offset += count; top += leading
            }
            top += heading ? 13 : 5
        }
        if !heading { top += 6 }
    }

    private func place(_ image: CGImage, caption: String? = nil) {
        let available = bottom-margin
        let extra: CGFloat = caption == nil ? 0 : 24
        let ratio = CGFloat(image.width) / CGFloat(image.height)
        let desired = min(column/ratio,available-extra)
        // Keep each photo intact. If close to fitting, scale slightly to avoid an almost empty sheet.
        if top + desired + extra > bottom && bottom-top-extra < desired*0.80 { page() }
        let h = min(desired,bottom-top-extra)
        let w = h*ratio
        let x = margin + (column-w)/2
        if caption == nil && CGFloat(image.width)*72/w < 120 {
            report.warnings.append("\(title) · 第 \(report.pages) 页图片只有 \(image.width) × \(image.height) 像素，建议检查原图。")
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x:x,y:Self.size.height-top-h,width:w,height:h))
        top += h
        if let caption {
            label(caption,size:10.5,color:green,x:margin,at:top+16,maxWidth:column)
            top += extra
        }
        top += 16
    }

    private func append(_ entry: Entry, mediaRoot: String) async throws {
        title = entry.title
        page()
        paragraph(title,heading:true)
        var index = 0
        for block in entry.blocks {
            try Task.checkCancellation()
            switch block {
            case .text(let text): paragraph(text)
            case .missing(let msg): paragraph("〔\(msg)〕",warning:true)
            case .media(let media):
                index += 1
                let ref = mediaRoot + "/" + Exporter.fileName(media,index)
                switch media.kind {
                case .photo:
                    autoreleasepool {
                        if let image = Pictures.read(media.file,maxEdge:quality.limit) {
                            place(image); report.images += 1
                        } else {
                            report.warnings.append("\(title) · 照片解码失败：\(ref)")
                            paragraph("〔照片未能显示，请查看 \(ref)〕",warning:true)
                        }
                    }
                case .movie:
                    if let poster = await Pictures.poster(media.file) {
                        place(poster,caption:"视频  /  \(ref)")
                    } else {
                        report.warnings.append("\(title) · 视频封面不可用：\(ref)")
                        paragraph("视频  /  \(ref)",warning:true)
                    }
                case .other: paragraph("附件  /  \(ref)",warning:true)
                }
            }
        }
    }

    static func write(_ entries: [Entry], url: URL, quality: Quality, stems: [String]? = nil) async throws -> PaperReport {
        guard !entries.isEmpty else { throw JournalError("请至少勾选一篇日记。") }
        let names = stems ?? Exporter.stems(for:entries)
        guard names.count == entries.count else { throw JournalError("导出文件名数量与日记不符。") }
        let pdf = try Paper(url,quality)
        do {
            for (i,entry) in entries.enumerated() {
                let root = "Media/"+names[i]
                try await pdf.append(entry,mediaRoot:root)
            }
        } catch {
            if pdf.open { pdf.context.endPDFPage() }
            pdf.context.closePDF()
            throw error
        }
        if pdf.open { pdf.context.endPDFPage() }
        pdf.context.closePDF()
        guard let file = CGPDFDocument(url as CFURL), file.numberOfPages == pdf.report.pages else {
            throw JournalError("PDF 写入不完整，请检查剩余空间后重试。")
        }
        return pdf.report
    }
}
