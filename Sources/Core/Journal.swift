import Foundation
import UniformTypeIdentifiers

struct JournalError: LocalizedError {
    var errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

struct Medium: Equatable, Sendable {
    let file: URL
    var kind: Kind {
        let type = UTType(filenameExtension: file.pathExtension)
        if type?.conforms(to: .image) == true { return .photo }
        if type?.conforms(to: .movie) == true || type?.conforms(to: .video) == true { return .movie }
        return .other
    }
    enum Kind: String { case photo = "照片", movie = "视频", other = "附件" }
}

enum Block: Equatable, Sendable {
    case text(String), media(Medium), missing(String)
}

protocol JournalItem {
    var title: String { get }
    var createdAt: Date? { get }
    var modifiedAt: Date? { get }
}

struct JournalOrder: Codable, Hashable, Sendable {
    enum Field: String, CaseIterable, Codable, Sendable {
        case diary, title, created, modified
        var label: String {
            switch self {
            case .diary: return "日记日期"
            case .title: return "名称"
            case .created: return "创建时间"
            case .modified: return "修改时间"
            }
        }
    }
    var field: Field = .diary
    var ascending = false

    func direction(_ up: Bool) -> String {
        field == .title ? (up ? "名称升序" : "名称降序") : (up ? "最早在前" : "最新在前")
    }

    // A diary day is a civil date, not a point in the user's local time zone.
    private static let datePattern = try! NSRegularExpression(
        pattern: #"(?<![0-9])([0-9]{4})[./年-]([0-9]{1,2})[./月-]([0-9]{1,2})(?![0-9])"#)
    private static let gregorian: Calendar = {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(secondsFromGMT:0)!
        return cal
    }()
    static func diaryDay(_ title: String) -> Date? {
        let text = title as NSString
        guard let hit = datePattern.firstMatch(in:title,range:NSRange(location:0,length:text.length)),
              let y = Int(text.substring(with:hit.range(at:1))), y > 0,
              let m = Int(text.substring(with:hit.range(at:2))),
              let d = Int(text.substring(with:hit.range(at:3))) else { return nil }
        let parts = DateComponents(year:y,month:m,day:d)
        guard parts.isValidDate(in:gregorian) else { return nil }
        return gregorian.date(from:parts)
    }
    private func date<T: JournalItem>(_ item: T) -> Date? {
        switch field {
        case .diary: return Self.diaryDay(item.title)
        case .created: return item.createdAt
        case .modified: return item.modifiedAt
        case .title: return nil
        }
    }
    func timestamp<T: JournalItem>(_ item: T) -> String? {
        guard field == .created || field == .modified else { return nil }
        guard let value = date(item) else { return "无" + field.label }
        return value.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits).hour().minute())
    }
    func ordered<T: JournalItem>(_ items: [T]) -> [T] {
        // Parse each title just once. Unknown dates stay last in both directions.
        let keyed = items.map { (item:$0, stamp:date($0)) }
        let direction: ComparisonResult = ascending ? .orderedAscending : .orderedDescending
        return keyed.sorted { a,b in
            switch (a.stamp,b.stamp) {
            case let (x?,y?) where x != y: return ascending ? x < y : x > y
            case (_?,nil): return true
            case (nil,_?): return false
            default:
                return a.item.title.localizedStandardCompare(b.item.title) == direction
            }
        }.map(\.item)
    }
}

struct Entry: Identifiable, Sendable, JournalItem {
    var id = UUID()
    var title: String
    var blocks: [Block]
    // Import diagnostics are not part of a diary's printable contents.
    var orderedAttachments = 0
    var placementIssue: String?
    var notesID: String?
    var createdAt: Date?
    var modifiedAt: Date?
    var media: [Medium] { blocks.compactMap { if case .media(let item) = $0 { return item }; return nil } }
    var photos: Int { media.filter { $0.kind == .photo }.count }
    var movies: Int { media.filter { $0.kind == .movie }.count }
    var warnings: [String] {
        var result: [String] = blocks.compactMap { if case .missing(let msg) = $0 { return msg }; return nil }
        if let placementIssue { result.append(placementIssue) }
        return result
    }
    var bodyText: String { blocks.compactMap { if case .text(let s) = $0 { return s }; return nil }.joined(separator: " ") }
    var summary: String {
        var parts = [String]()
        if photos > 0 { parts.append("\(photos) 张照片") }
        if movies > 0 { parts.append("\(movies) 段视频") }
        if parts.isEmpty { parts.append(media.isEmpty ? "\(bodyText.count) 字" : "\(media.count) 个附件") }
        if !warnings.isEmpty { parts.append("\(warnings.count) 处待核对") }
        return parts.joined(separator: " · ")
    }
}

enum Output: String, CaseIterable, Sendable {
    case pdf = "PDF", markdown = "Markdown", html = "HTML", text = "TXT"
    var ext: String { self == .markdown ? "md" : rawValue.lowercased() }
    var subtitle: String {
        switch self {
        case .pdf: return "图文排版，可搜索"
        case .markdown: return "可编辑，含附件链接"
        case .html: return "网页阅读，视频控件"
        case .text: return "纯文字与附件路径"
        }
    }
}
enum Quality: String, CaseIterable, Sendable {
    case full = "原尺寸", print = "打印", compact = "轻量"
    var limit: Int? { self == .full ? nil : (self == .print ? 3200 : 1600) }
    var info: String {
        switch self {
        case .full: return "保留照片像素尺寸，适合放大查看。"
        case .print: return "长边上限 3200 像素，兼顾打印和体积。"
        case .compact: return "长边上限 1600 像素，适合快速分享。"
        }
    }
}
struct Settings: Sendable {
    var formats: Set<Output> = [.pdf]
    var quality: Quality = .full
    var merged = false
}

extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var safeName: String {
        let illegal = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let stem = components(separatedBy: illegal).joined(separator: "-").trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        var result = ""
        for c in stem.prefix(72) {
            if result.utf8.count + String(c).utf8.count > 176 { break }
            result.append(c)
        }
        return result.isEmpty ? "未命名" : result
    }
    var escaped: String {
        replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
}

enum Disk {
    static let fm = FileManager.default
    static func create(_ dir: URL) throws {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    static func scratch(in dir: URL = fm.temporaryDirectory) throws -> URL {
        let child = dir.appendingPathComponent("Shiye-" + UUID().uuidString, isDirectory: true)
        try create(child)
        return child
    }
    static func copy(_ url: URL, into dir: URL) throws -> Medium {
        guard !url.lastPathComponent.isEmpty, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw JournalError("附件不是普通文件")
        }
        let dest = try scratch(in: dir).appendingPathComponent(url.lastPathComponent.safeName)
        try fm.copyItem(at: url, to: dest)
        return Medium(file: dest)
    }
    static func withAccess<T>(_ urls: [URL], _ work: () throws -> T) rethrows -> T {
        let opened = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer { for url in opened { url.stopAccessingSecurityScopedResource() } }
        return try work()
    }
}
