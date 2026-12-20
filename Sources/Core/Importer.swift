import Foundation
import UniformTypeIdentifiers

private func scan(_ pattern: String, _ text: String, _ consume: (String, [String]?) -> Void) {
    let regex = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    let ns = text as NSString
    var index = 0
    for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        if m.range.location > index { consume(ns.substring(with: NSRange(location: index, length: m.range.location-index)), nil) }
        let groups = (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        consume(ns.substring(with: m.range), groups)
        index = NSMaxRange(m.range)
    }
    if index < ns.length { consume(ns.substring(from: index), nil) }
}

extension String {
    fileprivate var decoded: String {
        var out = ""
        scan(#"&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos|nbsp|hellip|ndash|mdash|lsquo|rsquo|ldquo|rdquo);"#, self) { part, match in
            guard let key = match?.first?.lowercased() else { out += part; return }
            if key.first == "#" {
                let hex = key.hasPrefix("#x")
                if let value = UInt32(key.dropFirst(hex ? 2 : 1), radix: hex ? 16 : 10), let scalar = UnicodeScalar(value) { out.unicodeScalars.append(scalar); return }
            }
            out += ["amp":"&", "lt":"<", "gt":">","quot":"\"","apos":"'","nbsp":" ","hellip":"…","ndash":"–","mdash":"—","lsquo":"‘","rsquo":"’","ldquo":"“","rdquo":"”"][key] ?? part
        }
        return out
    }
}

private struct Composer {
    var title: String
    var prose = ""
    var blocks: [Block] = []
    mutating func flush() {
        let text = prose.replacingOccurrences(of: "\u{fffc}", with: "").replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        var rows = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        while rows.first?.clean.isEmpty == true { rows.removeFirst() }
        if blocks.isEmpty && rows.first?.clean == title.clean { rows.removeFirst() }
        let body = rows.joined(separator: "\n").trimmingCharacters(in: .newlines)
        if !body.clean.isEmpty { blocks.append(.text(body)) }
        prose = ""
    }
    mutating func append(_ item: Block) { flush(); blocks.append(item) }
    mutating func finish() -> Entry { flush(); return Entry(title: title, blocks: blocks) }
}

struct ImportResult: Sendable {
    var entries = [Entry]()
    var notices = [String]()
}

enum Importer {
    struct Attachment {
        var cid: String
        var block: Block
        var reference: String = ""
        var media: Medium? { if case .media(let file) = block { return file }; return nil }
    }

    private static func key(_ raw: String) -> String {
        let decoded = raw.removingPercentEncoding ?? raw
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn:"<>"))
        var value = decoded.trimmingCharacters(in:trim).lowercased()
        if value.hasPrefix("cid:") {
            value = String(value.dropFirst(4))
            if value.hasPrefix("//") { value = String(value.dropFirst(2)) }
        }
        return value.trimmingCharacters(in:trim)
    }

    private struct Slot {
        var ids = Set<String>()
        var names = Set<String>()
        var kind: Medium.Kind?

        init(tag: String, attributes: String) {
            if tag == "img" { kind = .photo }
            if tag == "video" { kind = .movie }
            scan(#"(?:^|\s)([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))"#,attributes) { _, fields in
                guard let fields else { return }
                let attr = fields[0].lowercased()
                let value = Importer.key(fields.dropFirst().joined().decoded)
                guard !value.isEmpty else { return }
                switch attr {
                case "type" where kind == nil:
                    if value.hasPrefix("image/") || UTType(value)?.conforms(to:.image) == true { kind = .photo }
                    if value.hasPrefix("video/") || UTType(value)?.conforms(to:.movie) == true { kind = .movie }
                    if value.hasPrefix("audio/") || ["com.adobe.pdf","application/pdf","public.audio"].contains(value) { kind = .other }
                case "data","src","data-id","data-attachment-id","data-content-id","content-id","id":
                    ids.insert(value)
                    let path = value.prefix { $0 != "?" && $0 != "#" }
                    if let last = path.split(separator:"/").last, last.contains(".") { names.insert(String(last)) }
                case "filename","data-filename","title","alt":
                    if value.contains(".") { names.insert(value) }
                default: break
                }
            }
        }
    }

    // Resolve all strong matches before assigning any unknown position. A slot near
    // the start of a note must not consume an attachment referenced later on.
    private static func match(_ slots: [Slot], _ files: [Attachment]) -> (indices: [Int?], ordered: Int, extras: [Int]) {
        var indices = [Int?](repeating:nil,count:slots.count)
        var available = Set(files.indices)
        func assignUnique(_ references: [Set<String>], _ keys: [Set<String>]) {
            var lookup: [String:Set<Int>] = [:]
            for i in available {
                for value in keys[i] where !value.isEmpty { lookup[value,default:[]].insert(i) }
            }
            var proposals = [Int:[Int]]()
            for s in slots.indices where indices[s] == nil {
                let candidates = references[s].reduce(into:Set<Int>()) { result, ref in
                    if let found = lookup[ref] { result.formUnion(found) }
                }
                if candidates.count == 1, let file = candidates.first { proposals[file,default:[]].append(s) }
            }
            for (file, positions) in proposals where positions.count == 1 {
                indices[positions[0]] = file
                available.remove(file)
            }
        }
        assignUnique(slots.map(\.ids),files.map { [key($0.cid),key($0.reference)] })
        assignUnique(slots.map(\.names),files.map { [key($0.media?.file.lastPathComponent ?? "")] })

        let gaps = slots.indices.filter { indices[$0] == nil }
        let rest = files.indices.filter { available.contains($0) }
        guard !gaps.isEmpty, gaps.count == rest.count, rest.allSatisfy({ files[$0].media != nil }) else {
            return (indices,0,rest)
        }
        // Plan the entire fallback first. Prefer like media and keep Notes' order
        // within each type. Do not shift later photos across a missing attachment.
        var plan = [Int:Int]()
        for s in gaps {
            guard let kind = slots[s].kind else { continue }
            guard let file = rest.first(where: { available.contains($0) && files[$0].media?.kind == kind }) else {
                return (indices,0,rest)
            }
            plan[s] = file
            available.remove(file)
        }
        for (s,file) in zip(gaps.filter({ plan[$0] == nil }),rest.filter({ available.contains($0) })) { plan[s] = file }
        for (s,file) in plan { indices[s] = file }
        return (indices,plan.count,[])
    }

    static func apple(title: String, html: String, attachments: [Attachment]) -> Entry {
        var slots: [Slot] = []
        var prose = [""]
        var container: String?
        let normalizedHTML = html.replacingOccurrences(of: #"(?s)>\s*[\n\r]\s*<"#, with: "><", options: .regularExpression)
        scan(#"<\s*(/?)\s*([a-z0-9]+)\b((?:"[^"]*"|'[^']*'|[^'">])*)>"#, normalizedHTML) { part, m in
            guard let m else {
                prose[slots.count] += part.decoded
                if !part.clean.isEmpty { container = nil }
                return
            }
            let tag = m[1].lowercased()
            if m[0] == "/", tag == container { container = nil }
            switch (m[0],tag) {
            case ("","br"), ("/","div"), ("/","p"), ("/","li"), ("/","tr"), ("/","h1"), ("/","h2"), ("/","h3"):
                prose[slots.count] += "\n"
                container = nil
            case ("/","td"): prose[slots.count] += "  "
            case ("","li"): prose[slots.count] += "• "
            case ("","img"), ("","object"), ("","video"), ("","source"):
                let slot = Slot(tag:tag,attributes:m[2])
                if container != nil && (tag == "img" || tag == "source") {
                    // An object's fallback image or a video's source is not a second photo.
                    let i = slots.count-1
                    if slots[i].ids.isEmpty { slots[i].ids = slot.ids }
                    slots[i].names.formUnion(slot.names)
                    if slots[i].kind == nil { slots[i].kind = slot.kind }
                } else if tag != "source" {
                    slots.append(slot)
                    prose.append("")
                    container = (tag != "img" && !m[2].clean.hasSuffix("/")) ? tag : nil
                }
            default: break
            }
        }
        let layout = match(slots,attachments)
        var composed = Composer(title: title.clean.isEmpty ? "未命名日记" : title.clean)
        for i in slots.indices {
            composed.prose += prose[i]
            if let file = layout.indices[i] { composed.append(attachments[file].block) }
            else { composed.prose += "\n" }
        }
        composed.prose += prose[slots.count]
        for file in layout.extras { composed.append(attachments[file].block) }
        var result = composed.finish()
        result.orderedAttachments = layout.ordered
        let unresolved = layout.indices.filter { $0 == nil }.count
        let appended = layout.extras.filter { attachments[$0].media != nil }.count
        var issues = [String]()
        if unresolved > 0 { issues.append("\(unresolved) 个位置未匹配") }
        if appended > 0 { issues.append("\(appended) 个附件已保留在文末") }
        if !issues.isEmpty { result.placementIssue = issues.joined(separator:"，") + "，请对照原笔记核对。" }
        return result
    }

    // Read the original file's metadata while security-scoped access is active.
    private static func dated(_ entry: Entry, source: URL) -> Entry {
        let values = try? source.resourceValues(forKeys:[.creationDateKey,.contentModificationDateKey])
        var result = entry
        result.createdAt = values?.creationDate
        result.modifiedAt = values?.contentModificationDate
        return result
    }

    static func files(_ urls: [URL], into workspace: URL) throws -> ImportResult {
        try Disk.withAccess(urls) {
            var result = ImportResult()
            var direct = [URL]()
            var docs = [(URL, URL?)]()
            var selected = [URL]()
            let types = ["md","markdown","txt"]
            for url in urls {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    let root = url.standardizedFileURL.resolvingSymlinksInPath()
                    let walker = Disk.fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
                        options: [.skipsHiddenFiles, .skipsPackageDescendants], errorHandler: { url,error in
                            result.notices.append("\(url.lastPathComponent)：\(error.localizedDescription)")
                            return true
                        })
                    while let file = walker?.nextObject() as? URL {
                        try Task.checkCancellation()
                        if ["attachments","media","附件"].contains(file.lastPathComponent.lowercased()) {
                            walker?.skipDescendants(); continue
                        }
                        guard types.contains(file.pathExtension.lowercased()),
                              let meta = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                              meta.isRegularFile == true, meta.isSymbolicLink != true else { continue }
                        docs.append((file,root))
                    }
                } else if types.contains(url.pathExtension.lowercased()) {
                    docs.append((url,nil))
                } else { selected.append(url) }
            }
            var referenced = Set<URL>()
            for (doc, root) in docs.sorted(by: { $0.0.path.localizedStandardCompare($1.0.path) == .orderedAscending }) {
                try Task.checkCancellation()
                do {
                    var input = try String(contentsOf: doc, encoding: .utf8)
                    input = input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\u{feff}"))
                    let stem = doc.deletingPathExtension().lastPathComponent
                    if doc.pathExtension.lowercased() == "txt" {
                        var c = Composer(title: stem); c.prose = input
                        result.entries.append(dated(c.finish(),source:doc))
                    } else {
                        let entry = markdown(input, title: stem) { path in
                            let url = doc.deletingLastPathComponent().appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
                            let explicitlySelected = selected.first { $0.standardizedFileURL.resolvingSymlinksInPath() == url }
                            let allowed = root.map { url.path.hasPrefix($0.path + "/") } ?? false
                            guard allowed || explicitlySelected != nil else { throw JournalError("请连同附件文件夹一起导入") }
                            let media = try Disk.copy(explicitlySelected ?? url, into: workspace)
                            if let explicitlySelected { referenced.insert(explicitlySelected) }
                            return media
                        }
                        result.entries.append(dated(entry,source:doc))
                    }
                } catch { result.notices.append("\(doc.lastPathComponent)：\(error.localizedDescription)") }
            }
            direct = selected.filter { !referenced.contains($0) }
            if !direct.isEmpty {
                var blocks: [Block] = []
                for file in direct {
                    try Task.checkCancellation()
                    do { blocks.append(.media(try Disk.copy(file, into: workspace))) }
                    catch { blocks.append(.missing("未能读取 \(file.lastPathComponent)")) }
                }
                if result.entries.count == 1 { result.entries[0].blocks += blocks }
                else { result.entries.append(dated(Entry(title: direct[0].deletingPathExtension().lastPathComponent, blocks: blocks),source:direct[0])) }
            }
            if result.entries.isEmpty && result.notices.isEmpty { throw JournalError("没有找到日记。请选择含 .md 或 .txt 的文件夹，或直接多选照片和视频。") }
            return result
        }
    }

    static func markdown(_ input: String, title: String, read: (String) throws -> Medium) -> Entry {
        var body = input.trimmingCharacters(in: .newlines)
        var name = title
        if let first = body.split(separator: "\n", omittingEmptySubsequences: false).first, first.hasPrefix("# ") {
            name = String(first.dropFirst(2)).clean
            body = String(body.dropFirst(first.count))
        }
        var c = Composer(title: name.isEmpty ? title : name)
        let pattern = #"(!?)\[([^\]\n]*)\]\(\s*(<[^>\n]*>|(?:[^()\n]|\([^()\n]*\))+)\s*\)|<(?:img|video|source)\b[^>]*?\bsrc=['"]([^'"]+)['"][^>]*>"#
        scan(pattern,body) { part, m in
            guard let m else { c.prose += part; return }
            let raw = (m[3].isEmpty ? m[2] : m[3]).clean.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
            let path = (raw.removingPercentEncoding ?? raw).decoded
            if path.contains("://") || path.hasPrefix("/") || path.hasPrefix("mailto:") || path.hasPrefix("#") {
                c.prose += m[1].isEmpty ? path : "\(m[1])（\(path)）"
                if m[0] == "!" || !m[3].isEmpty { c.append(.missing("外部图片或视频未载入")) }
            } else {
                do { c.append(.media(try read(path))) }
                catch { c.append(.missing("附件未载入：\((path as NSString).lastPathComponent) · \(error.localizedDescription)")) }
            }
        }
        return c.finish()
    }
}
