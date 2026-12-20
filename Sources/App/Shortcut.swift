#if os(iOS) || INTENT_CHECK
import AppIntents
import Foundation
import UniformTypeIdentifiers

enum Inbox {
    static var url: URL { URL.documentsDirectory.appendingPathComponent("快捷指令收件箱",isDirectory:true) }
}

struct CollectDiary: AppIntent {
    static var title: LocalizedStringResource = "加入拾页收件箱"
    static var description = IntentDescription("每次收一篇日记。传入的附件按顺序附在正文末尾；不主动读取备忘录。内容保存在「文件」中的拾页目录。")

    @Parameter(title: "日记标题")
    var heading: String
    @Parameter(title: "正文")
    var body: String
    @Parameter(title: "照片与视频（可选）")
    var files: [IntentFile]?
    @Parameter(title: "原笔记创建时间（可选）")
    var createdAt: Date?
    @Parameter(title: "原笔记修改时间（可选）")
    var modifiedAt: Date?

    func perform() async throws -> some IntentResult {
        let dir = try Disk.scratch()
        defer { try? Disk.fm.removeItem(at:dir) }
        let attachments = dir.appendingPathComponent("Attachments",isDirectory:true)
        try Disk.create(attachments)
        let name = heading.clean.isEmpty ? "未命名日记" : heading.clean
        var paragraphs = body.components(separatedBy:"\n")
        if paragraphs.first?.clean == name { paragraphs.removeFirst() }
        var md = "# \(name)\n\n" + paragraphs.joined(separator:"\n")
        for (i,file) in (files ?? []).enumerated() {
            var label = "\(i+1)-" + file.filename.safeName
            if (label as NSString).pathExtension.isEmpty, let ext = file.type?.preferredFilenameExtension { label += "." + ext }
            let target = attachments.appendingPathComponent(label)
            if let url = file.fileURL {
                try Disk.withAccess([url]) { try Disk.fm.copyItem(at:url,to:target) }
            } else { try file.data.write(to:target, options:.atomic) }
            let slug = label.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn:".-_"))) ?? label
            md += "\n\n![附件 \(i+1)](Attachments/\(slug))"
        }
        let document = dir.appendingPathComponent(name.safeName+".md")
        try md.write(to:document,atomically:true,encoding:.utf8)
        // Only stamp the new inbox file. Source notes and attachments stay untouched.
        var timestamps = [FileAttributeKey:Any]()
        if let createdAt { timestamps[.creationDate] = createdAt }
        if let modifiedAt { timestamps[.modificationDate] = modifiedAt }
        if !timestamps.isEmpty {
            try Disk.fm.setAttributes(timestamps,ofItemAtPath:document.path)
        }
        try Disk.create(Inbox.url)
        try Disk.fm.moveItem(at:dir,to:Inbox.url.appendingPathComponent(UUID().uuidString,isDirectory:true))
        return .result()
    }
}
#endif
