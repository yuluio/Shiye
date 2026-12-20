import Foundation

struct Receipt: Sendable {
    var folder: URL
    var count: Int
    var media = 0
    var photos = 0
    var pages = 0
    var warnings = [String]()
    var summary: String {
        var parts = ["\(count) 篇日记", "\(media) 个原始附件"]
        if pages > 0 { parts += ["PDF 共 \(pages) 页", "\(photos) 张内嵌照片"] }
        return parts.joined(separator: " · ")
    }
}

enum Exporter {
    // Keep the diary's own date spelling, including leading zeroes if present.
    // Old exported files may already have a numbered prefix when re-imported.
    private static let diaryDate = try! NSRegularExpression(
        pattern: #"^(?:\d{3,}\s+)?(\d{4}(?:[./-](?:0?[1-9]|1[0-2])[./-](?:0?[1-9]|[12]\d|3[01])|年(?:0?[1-9]|1[0-2])月(?:0?[1-9]|[12]\d|3[01])日))(?!\d)"#)

    // Allocate once per batch. Document names and Media references share this mapping.
    static func stems(for entries: [Entry]) -> [String] {
        var used: Set<String> = ["请核对附件"]
        var nextNumber = [String:Int]()
        return entries.map { entry in
            let title = entry.title.clean as NSString
            let match = diaryDate.firstMatch(in:title as String,range:NSRange(location:0,length:title.length))
            let base = (match.map { title.substring(with:$0.range(at:1)) } ?? (title as String)).safeName
            let key = base.lowercased()
            var name = base
            var number = nextNumber[key] ?? 2
            while !used.insert(name.lowercased()).inserted {
                name = "\(base) (\(number))"
                number += 1
            }
            nextNumber[key] = number
            return name
        }
    }
    static func fileName(_ item: Medium, _ index: Int) -> String {
        String(format:"%03d-",index) + item.file.lastPathComponent.safeName
    }

    static func run(_ entries: [Entry], settings: Settings, in destination: URL,
                    progress: @escaping @Sendable (String) -> Void = { _ in }) async throws -> Receipt {
        guard !entries.isEmpty && !settings.formats.isEmpty else { throw JournalError("请先选择日记和导出格式。") }
        let access = destination.startAccessingSecurityScopedResource()
        defer { if access { destination.stopAccessingSecurityScopedResource() } }
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier:"en_US_POSIX")
        stamp.dateFormat = "yyyyMMdd-HHmmss"
        let tag = UUID().uuidString
        let root = destination.appendingPathComponent("拾页 \(stamp.string(from:Date()))-\(tag.prefix(4))",isDirectory:true)
        let staging = destination.appendingPathComponent(".Shiye-\(tag)",isDirectory:true)
        try Disk.create(staging)
        var committed = false
        defer { if !committed { try? Disk.fm.removeItem(at: staging) } }
        var report = Receipt(folder:root,count:entries.count)
        let names = stems(for:entries)
        for (n,entry) in entries.enumerated() {
            try Task.checkCancellation()
            let stem = names[n]
            progress("正在整理  \(n+1) / \(entries.count)  ·  \(entry.title)")
            report.warnings += entry.warnings.map { "\(stem) · \($0)" }
            let mediaRoot = "Media/" + stem
            let mediaDir = staging.appendingPathComponent(mediaRoot,isDirectory:true)
            if !entry.media.isEmpty { try Disk.create(mediaDir) }
            for (i,item) in entry.media.enumerated() {
                try Task.checkCancellation()
                let target = mediaDir.appendingPathComponent(fileName(item,i+1))
                try Disk.fm.copyItem(at:item.file,to:target)
                let original = try item.file.resourceValues(forKeys:[.fileSizeKey]).fileSize
                guard let bytes = try target.resourceValues(forKeys:[.fileSizeKey]).fileSize, bytes == original, bytes > 0 else {
                    throw JournalError("附件复制不完整：\(target.lastPathComponent)")
                }
                report.media += 1
            }
            for format in Output.allCases where settings.formats.contains(format) {
                let url = staging.appendingPathComponent(stem+"."+format.ext)
                if format == .pdf {
                    if settings.merged { continue }
                    let info = try await Paper.write([entry],url:url,quality:settings.quality,stems:[stem])
                    report.photos += info.images; report.pages += info.pages; report.warnings += info.warnings
                } else {
                    try document(entry,format:format,mediaRoot:mediaRoot).write(to:url,atomically:true,encoding:.utf8)
                }
            }
        }
        if settings.formats.contains(.pdf) && settings.merged {
            progress("正在合订 \(entries.count) 篇日记…")
            let info = try await Paper.write(entries,url:staging.appendingPathComponent("日记合订本.pdf"),quality:settings.quality,stems:names)
            report.photos = info.images; report.pages = info.pages; report.warnings += info.warnings
        }
        try Task.checkCancellation()
        if !report.warnings.isEmpty {
            try report.warnings.joined(separator:"\n").write(to:staging.appendingPathComponent("请核对附件.txt"),atomically:true,encoding:.utf8)
        }
        try Disk.fm.moveItem(at:staging,to:root)
        committed = true
        return report
    }

    private static func document(_ entry: Entry, format: Output, mediaRoot: String) -> String {
        var parts = [String]()
        var index = 0
        let html = format == .html
        if html {
            parts.append("""
            <!doctype html><html lang="zh-Hans"><head><meta charset="utf-8">
            <meta name="viewport" content="width=device-width,initial-scale=1">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src 'self' file:; media-src 'self' file:; style-src 'unsafe-inline'">
            <title>\(entry.title.escaped)</title><style>
            body{margin:3em auto;padding:0 6%;max-width:760px;color:#222b29;font:17px/1.85 -apple-system,sans-serif}
            p{white-space:pre-wrap;overflow-wrap:anywhere}h1{line-height:1.3}img,video{display:block;max-width:100%;margin:1.5em auto .5em}a{color:#216451}
            </style></head><body><h1>\(entry.title.escaped)</h1>
            """)
        } else { parts.append((format == .markdown ? "# " : "") + entry.title) }
        for block in entry.blocks {
            switch block {
            case .text(let text):
                parts.append(html ? "<p>\(text.escaped)</p>" : text)
            case .missing(let msg):
                parts.append(html ? "<p>〔\(msg.escaped)〕</p>" : "〔\(msg)〕")
            case .media(let media):
                index += 1
                let name = fileName(media,index)
                let path = mediaRoot + "/" + name
                let encoded = path.addingPercentEncoding(withAllowedCharacters: CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-._/"))) ?? path
                let label = "\(media.kind.rawValue) \(index)"
                if format == .text { parts.append("\(label)：\(path)") }
                if format == .markdown { parts.append((media.kind == .photo ? "!" : "")+"[\(label)](\(encoded))") }
                if html {
                    if media.kind == .photo { parts.append("<img src=\"\(encoded.escaped)\" alt=\"\(label)\" loading=\"lazy\">") }
                    if media.kind == .movie { parts.append("<video controls playsinline preload=\"metadata\" src=\"\(encoded.escaped)\"></video>") }
                    parts.append("<a href=\"\(encoded.escaped)\">\(name.escaped)</a>")
                }
            }
        }
        if html { parts.append("</body></html>") }
        return parts.joined(separator:"\n\n")+"\n"
    }
}
